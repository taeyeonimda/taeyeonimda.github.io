---
title: "Salesforce DX와 GitHub Actions를 활용한 무인 CI/CD 배포 파이프라인 구축 가이드"
description: "Change Sets의 한계를 극복하고 sfdx-git-delta와 JWT 인증 기반 GitHub Actions로 무인 검증 및 증분 배포 파이프라인을 구축하는 실무 완벽 가이드."
date: 2027-01-01 14:25:02 +0900
categories: ["IT & Cloud", "DevOps & CI/CD"]
tags: ["ci-cd", "github-actions", "sfdx", "devops", "deployment"]
mermaid: true
toc: true
---

## 변경 세트(Change Sets)의 늪과 소스 중심 개발로의 전환

정기 배포일 밤 11시, 수십 개의 클래스와 수백 개의 커스텀 필드를 클릭으로 일일이 추가하다가 프로필 권한 하나를 빠뜨려 전체 배포가 롤백된 경험은 Salesforce 엔지니어라면 누구나 겪어보았을 문제입니다. 

Salesforce의 전통적인 **Change Sets** 배포 방식은 다음과 같은 치명적인 한계를 가집니다:

1. **사람의 수작업 의존**: 의존성(Dependencies) 분석을 수동으로 수행해야 하므로 휴먼 에러가 빈번합니다.
2. **이력 관리 불가**: 특정 시점에 누가 어떤 메타데이터를 수정했는지 추적하기 어렵고 충돌(Conflict) 해결이 불가능합니다.
3. **배포 시간 지연**: 소스 전체를 매번 배포하거나 검증해야 하므로 Org 규모가 커질수록 테스트 실행 시간(Apex Tests)만 수 시간에 달합니다.

이 문제를 해결하기 위해 엔터프라이즈 환경에서는 Git을 단일 진실 공급원(Single Source of Truth)으로 삼는 **Source-Driven Development(SFDX)**와 CI/CD 자동화를 도입합니다.

```mermaid
flowchart LR
    subgraph Local["개발자 로컬"]
        DEV["기능 개발 (Feature Branch)"] --> PUSH["Git Push"]
    end

    subgraph GitHub["GitHub Repository"]
        PUSH --> PR["Pull Request 생성"]
        PR --> GHA["GitHub Actions Trigger"]
    end

    subgraph Actions["CI/CD Runner"]
        GHA --> AUTH["JWT Headless 인증"]
        AUTH --> DELTA["sfdx-git-delta 증분 추출"]
        DELTA --> VALID["Check-Only 배포 & Apex Test"]
    end

    subgraph TargetOrg["Salesforce Org"]
        VALID -.->|"검증 성공 시 PR 병합 가능"| PROD["Production / Staging Org"]
    end
```

---

## 1. Headless 무인 인증: JWT Bearer Flow 구성

CI/CD 파이프라인 러너(GitHub Actions Runner)는 사람이 웹 브라우저를 띄워 로그인할 수 없으므로, 비대화형(Headless) 인증 표준인 **OAuth 2.0 JWT Bearer Flow**를 사용해야 합니다.

### 1) 인증서 생성 (OpenSSL)

로컬 터미널에서 RSA 개인 키와 인증서를 생성합니다.

```bash
# 1. 개인 키 생성 (2048 bit)
openssl genrsa -out server.key 2048

# 2. 인증서 서명 요청(CSR) 및 자체 서명 인증서(CRT) 생성
openssl req -new -x509 -key server.key -out server.crt -days 3650
```

### 2) Salesforce Connected App 설정
1. **Setup > App Manager > New Connected App**으로 이동합니다.
2. **Enable OAuth Settings** 체크:
   - **Callback URL**: `http://localhost:1717/OauthRedirect` 입력
   - **Use digital signatures** 체크 후 위에서 생성한 `server.crt` 업로드
   - **Selected OAuth Scopes**: `Manage user data via APIs (api)`, `Perform requests at any time (refresh_token, offline_access)` 선택
3. 저장 후 **Manage Consumer Details**에서 **Consumer Key(Client ID)**를 복사합니다.
4. **Manage Connected Apps > Edit Policies**로 이동하여:
   - **Permitted Users**: `Admin approved users are pre-authorized`로 변경합니다. (매우 중요)
   - **Profiles / Permission Sets**: 파이프라인 실행용 배포 계정(Integration User)이 속한 프로필 또는 권한 세트를 할당합니다.

> `Admin approved users are pre-authorized`를 설정하지 않으면 CI 실행 시 `user hasn't approved this consumer` 에러가 발생하며 인증이 실패합니다.
{: .prompt-danger }

### 3) GitHub Secrets 등록
GitHub Repository의 **Settings > Secrets and variables > Actions**에 다음 환경 변수를 등록합니다.

- `SF_CONSUMER_KEY`: Connected App의 Consumer Key
- `SF_USERNAME`: 배포를 수행할 서비스 계정의 Username
- `SF_JWT_SECRET_KEY`: 생성한 `server.key` 파일의 전체 내용 (Base64 인코딩 또는 Raw Text)
- `SF_LOGIN_URL`: 운영 환경은 `https://login.salesforce.com`, 샌드박스는 `https://test.salesforce.com`

---

## 2. 증분 배포(Delta Deployment) 전략

많은 팀이 CI/CD 구축 시 실수하는 부분은 Git 저장소의 메타데이터 전체(`force-app/`)를 매 배포마다 올리는 것입니다. 수천 개의 컴포넌트를 매번 검증하면 배포 타임아웃이 발생합니다.

`sfdx-git-delta(sgd)` 플러그인을 사용하면 **베이스 브랜치와 현재 브랜치 간의 Git Diff를 분석하여 변경되거나 추가된 파일만 별도의 폴더에 추출**할 수 있습니다.

### 안티 패턴 vs 베스트 프랙티스 워크플로우 비교

```yaml
# ❌ 안티 패턴: 전체 소스 배포 (소요 시간: 30분 ~ 1시간 이상 소요, 타임아웃 빈발)
- name: Deploy Entire Repository
  run: |
    sf project deploy start \
      --source-dir force-app \
      --target-org TargetOrg \
      --test-level RunLocalTests \
      --dry-run
```

```yaml
#  베스트 프랙티스: sfdx-git-delta를 통한 변경분만 추출 및 검증
- name: Generate Delta Changes
  run: |
    # 이전 커밋(main)과 현재 HEAD 간의 변경 메타데이터 분리
    sgd --to "HEAD" --from "origin/main" --output "changed-sources" --generate-delta

- name: Check-Only Delta Validation
  run: |
    if [ -f "changed-sources/package/package.xml" ]; then
      sf project deploy validate \
        --manifest changed-sources/package/package.xml \
        --target-org TargetOrg \
        --test-level RunLocalTests \
        --wait 30
    else
      echo "No metadata changes found. Skipping validation."
    fi
```

---

## 3. GitHub Actions CI 파이프라인 전체 워크플로우

`main` 브랜치를 향해 Pull Request가 생성되었을 때 실행되는 `.github/workflows/pr-validation.yml` 전체 명세입니다.

{% raw %}
```yaml
name: Salesforce PR Delta Validation

on:
  pull_request:
    types: [opened, synchronize, reopened]
    branches: [main]
    paths:
      - 'force-app/**'

jobs:
  validate-deployment:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout Source Code
        uses: actions/checkout@v4
        with:
          fetch-depth: 0 # Git Diff 분석을 위해 전체 히스토리 필요

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: '20'

      - name: Install Salesforce CLI & Plugins
        run: |
          npm install -g @salesforce/cli
          echo y | sf plugins install sfdx-git-delta
          sf --version

      - name: Authenticate Salesforce Org
        run: |
          echo "${{ secrets.SF_JWT_SECRET_KEY }}" > server.key
          sf org login jwt \
            --client-id ${{ secrets.SF_CONSUMER_KEY }} \
            --jwt-key-file server.key \
            --username ${{ secrets.SF_USERNAME }} \
            --instance-url ${{ secrets.SF_LOGIN_URL }} \
            --alias ci-target \
            --set-default
          rm -f server.key # 보안을 위해 즉시 키 파일 삭제

      - name: Generate Delta Package
        run: |
          mkdir -p delta
          # target 브랜치 최신화 반영
          git fetch origin ${{ github.base_ref }}
          sgd --to "HEAD" --from "origin/${{ github.base_ref }}" --output delta/ --generate-delta

      - name: Validate Changes (Check-Only with Local Tests)
        run: |
          if [ -s "delta/package/package.xml" ]; then
            echo "변경된 메타데이터가 감지되었습니다. 배포 유효성 검증을 시작합니다."
            sf project deploy validate \
              --manifest delta/package/package.xml \
              --target-org ci-target \
              --test-level RunLocalTests \
              --wait 30 \
              --verbose
          else
            echo "배포 대상 메타데이터 변경점이 없습니다."
          fi
```
{% endraw %}

> **`fetch-depth: 0` 필수**: `actions/checkout`의 기본값은 1(Shallow Clone)입니다. Git 히스토리가 없으면 `sgd`가 변경점을 계산하지 못하고 전체를 복사하거나 에러를 냅니다.
{: .prompt-warning }

---

## 4. 운영 배포 및 롤백(Rollback) 전략

Salesforce 배포의 가장 큰 특징은 **Transactional**이라는 점입니다. 배포 과정 중 단 하나의 Apex Test라도 실패하면 전체 작업이 롤백됩니다. 하지만 이미 성공적으로 배포된 후 발견된 기능 결함은 어떻게 처리해야 할까요?

### 1) Git Revert 기반의 롤백
Salesforce는 DB 트랜잭션 롤백과 같은 '원클릭 다운그레이드'를 기본 제공하지 않습니다. 따라서 가장 안전한 방법은 Git의 이전 커밋 상태로 `git revert` 후 파이프라인을 재실행하는 것입니다.

```mermaid
gitGraph
   commit id: "v1.0 (Prod)"
   branch feature
   checkout feature
   commit id: "Add Status Field"
   commit id: "Update Logic"
   checkout main
   merge feature id: "Deploy v1.1"
   commit id: "Bug Detected!"
   commit id: "Revert Deploy v1.1" type: REVERSE
```

### 2) 파괴적 변경(Destructive Changes) 주의점
클래스나 필드를 삭제(`destructiveChanges.xml`)하는 작업이 포함된 경우, 해당 필드가 보고서(Reports), 대시보드(Dashboards), 플로우(Flows)에서 참조되고 있다면 배포가 즉시 실패합니다.

- **안전한 삭제 프로세스 (2-Step 배포)**:
  1. 1단계: 비즈니스 로직 및 화면에서 해당 필드 참조 제거 배포
  2. 2단계: 실제 메타데이터 삭제 커밋 배포

---

## 5. 실무 배포 점검 체크리스트

배포 파이프라인 구성 시 실무자가 반드시 숙지해야 하는 제약 사항과 체크리스트입니다.

| 점검 항목 | 기준 및 한계치 (Limit) | 대응 방안 |
| :--- | :--- | :--- |
| **코드 커버리지** | 운영 배포 시 전체 커버리지 75% 이상 필수 | PR Validation 단계에서 `RunLocalTests`로 사전 차단 |
| **배포 제한 시간** | 단일 배포 트랜잭션 최대 3시간 | `sfdx-git-delta`로 배포 단위를 최소화하여 타임아웃 회피 |
| **배포 대기열 (Queue)** | Org당 동시 검증/배포는 최대 1개 활성 | 동시 PR 생성 시 GitHub Actions의 `concurrency` 옵션 설정 |
| **API Lock 이슈** | 배포 중 백그라운드 작업(Rollup 등)과 충돌 | 운영 피크 시간대를 피해 스케줄링 배포 진행 |

```yaml
# 동시 배포 충돌을 방지하기 위한 워크플로우 설정 예시
concurrency:
  group: salesforce-prod-deploy
  cancel-in-progress: false # 배포 검증은 중단하지 않고 큐에 대기시킴
```

---

## 요약

Salesforce CI/CD 구축의 핵심은 복잡한 프레임워크가 아니라 **신뢰성 있는 인증(JWT)**과 **가벼운 배포 크기(sfdx-git-delta)**의 유지입니다. 수작업 Change Sets를 걷어내고 소스 코드를 바탕으로 배포가 통제될 때, 비로소 개발 팀은 본연의 비즈니스 로직 구현에 집중할 수 있습니다.

<!-- automation-meta: {"track_key": "b", "track": "Track B (커리큘럼 시리즈 - Modern DevOps & Cloud Engineering #1)", "source_url": null, "curriculum_id": "it-devops-01"} -->
