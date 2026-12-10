---
title: "Salesforce 리포트 & 대시보드 실무 가이드 (1편) - 커스텀 리포트 타입, 조인 리포트, 크로스 필터와 한계점 완벽 분석"
description: "현업 세일즈포스 프로젝트에서 자주 마주치는 커스텀 리포트 타입 설계, 조인 리포트(Joined Report), 크로스 필터의 동작 원리와 대시보드 컴포넌트 제한사항을 실무 관점에서 깊이 있게 정리합니다."
date: 2026-12-07 09:58:43 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "architecture", "best-practices", "reports-dashboards", "data-modeling"]
mermaid: true
toc: true
---

운영 중인 세일즈포스 조직에 데이터가 수십만 건 이상 누적되면 가장 먼저 터져 나오는 현업의 요구사항과 불만은 "조회 속도가 너무 느려서 타임아웃이 난다"거나 "원하는 조건의 데이터(예: 올해 계약이 없는 고객사)가 제대로 추출되지 않는다"는 것입니다.

많은 실무자가 화면에서 마우스 클릭 몇 번으로 리포트를 만들 수 있다 보니 리포팅 엔진의 내부 아키텍처와 한계(Governor Limits)를 간과하곤 합니다. 그 결과 수많은 수식 필드를 남발하고, 무분별하게 조인 리포트를 생성하여 데이터베이스 풀 스캔(Full Scan)을 유발하거나 리포트 런타임 에러를 겪게 됩니다.

이번 포스트에서는 리포트 및 대시보드 Deep Dive 1부로, **커스텀 리포트 타입(Custom Report Type)의 데이터 모델링 원리, 크로스 필터(Cross Filter)의 서브쿼리 메커니즘, 조인 리포트(Joined Report)의 블록 구조 및 대시보드 한계 수량**까지 실무에서 반드시 알아야 할 핵심을 짚어봅니다.

---

## 1. 커스텀 리포트 타입(CRT) 설계와 관계 아키텍처

표준 리포트 타입(Standard Report Type)은 세일즈포스가 기본 제공하는 단순 부모-자식 관계에 한정됩니다. 비즈니스 요구사항에 맞춰 최대 4개 레벨의 객체를 연결하거나 부모가 없는 자식 레코드까지 포괄하려면 **커스텀 리포트 타입(CRT)** 설계가 필수적입니다.

### CRT 객체 관계 설정: "각 레코드에 최소 하나의..." vs "관련 레코드가 있거나 없을 수도..."

CRT를 생성할 때 가장 중요한 결정은 `with` 관계(Inner Join)와 `with or without` 관계(Left Outer Join)의 선택입니다.

```mermaid
flowchart TD
    A["주 객체: Account (고객)"] --> B{"관계 조건 선택"}
    B -->|"각 레코드에 최소 1개 일치 (Inner Join)"| C["Account WITH Contacts\n(연락처가 있는 고객만 조회)"]
    B -->|"관련 레코드가 있거나 없음 (Left Outer Join)"| D["Account WITH or WITHOUT Contacts\n(연락처 유무 무관 모든 고객 조회)"]
    C --> E["결과: 데이터 집합 축소, 인덱스 활용 유리"]
    D --> F["결과: 데이터 집합 비대화, Null 체크 필요"]
```

> **현업 아키텍처 팁**:
> 필요 이상으로 `with or without` 관계를 3단계 이상 중첩하면 옵티마이저가 인덱스를 타지 못하고 대량 데이터 조회 시 2분 타임아웃(`Report run time exceeded limits`)이 발생합니다. 명확히 자식 데이터가 존재하는 건만 볼 목적이라면 반드시 `Inner Join` 관계를 유지하세요.
{: .prompt-warning }

### 레이아웃 관리 시 놓치기 쉬운 함정 (Auto-add Fields)
새로운 커스텀 필드를 오브젝트에 추가했을 때, **커스텀 리포트 타입에는 자동으로 그 필드가 들어가지 않습니다.**
반드시 `Setup > Report Types > 대상 CRT > Edit Layout`으로 이동하여 새로 추가된 필드를 드래그 앤 드롭해야 합니다.

실무에서는 이를 방지하기 위해 필드 생성 시 "Add to custom report types" 체크박스를 확인하지만, 패키지 배포나 메타데이터 API(`sf project deploy`) 배포 시에는 CRT 메타데이터(`ReportType`)가 함께 배포되지 않으면 리포트에서 해당 필드가 누락되는 이슈가 빈번히 발생합니다.

---

## 2. 크로스 필터(Cross Filter)의 내부 동작 메커니즘

크로스 필터는 SQL/SOQL의 `WHERE Id IN (SELECT AccountId FROM Opportunity)` 또는 `WHERE Id NOT IN (...)` 형태의 서브쿼리를 UI 레벨에서 가능하게 해주는 강력한 기능입니다.

### 크로스 필터 vs 수식 필드 / 롤업 요약

현업에서 흔히 하는 실수 중 하나는 "기회가 없는 계정"을 찾기 위해 계정(Account)에 롤업 서브쿼리 요약 필드나 Apex 트리거를 만들어 카운트가 0인 것을 필터링하는 것입니다. 이는 불필요한 메타데이터 낭비이자 트리거 부하를 초래합니다.

```mermaid
sequenceDiagram
    autonumber
    actor User as 현업 사용자
    participant Engine as Report Engine (SOQL Optimizer)
    participant DB as Force.com Multi-Tenant DB

    User->>Engine: 리포트 실행 (Accounts with Opportunities)
    Note over Engine: 크로스 필터 파싱:<br/>Accounts WITHOUT Opportunities (Stage = Closed Won)
    Engine->>DB: SELECT Id, Name FROM Account WHERE Id NOT IN (SELECT AccountId FROM Opportunity WHERE IsWon = TRUE)
    DB-->>Engine: 인덱스(AccountId) 기반 필터링된 레코드 반환
    Engine-->>User: 최적화된 결과 렌더링
```

### 크로스 필터 사용 시의 제한사항
- 리포트당 **최대 3개**의 크로스 필터만 적용 가능합니다.
- 각 크로스 필터는 **최대 5개**의 하위 필터(Sub-filter)를 가질 수 있습니다.
- 크로스 필터 대상 오브젝트는 주 오브젝트와 직간접적인 관계(Lookup 또는 Master-Detail)가 맺어져 있어야 합니다.

---

## 3. 조인 리포트(Joined Report)의 실무 활용과 한계

조인 리포트는 서로 다른 리포트 타입(예: 리포트 타입 A: Accounts with Contacts, 리포트 타입 B: Accounts with Cases)의 데이터를 단일 뷰에서 **공통 블록(Common Field, 보통 Account ID)**을 기준으로 묶어서 보여주는 고급 분석 기능입니다.

### 조인 리포트 아키텍처

```mermaid
classDiagram
    class Common_Field {
        <<Common Anchor>>
        Account Name / Account ID
    }
    class Block_1 {
        <<Sales Data>>
        Opportunities
        - Amount
        - Stage
    }
    class Block_2 {
        <<Support Data>>
        Cases
        - Case Number
        - Status
    }
    class Block_3 {
        <<Activity Data>>
        Tasks & Events
        - Subject
        - Due Date
    }

    Common_Field <|-- Block_1
    Common_Field <|-- Block_2
    Common_Field <|-- Block_3
```

### 조인 리포트의 핵심 제약사항
1. **최대 블록 개수**: 최대 **5개**의 블록까지만 추가할 수 있습니다.
2. **행 제한**: 각 블록은 최대 **2,000건**의 데이터까지만 반환합니다.
3. **크로스 필터 지원 불가**: 조인 리포트 내부에서는 크로스 필터를 적용할 수 없습니다.
4. **버킷 필드 및 조건부 서식 제한**: 일부 수식 계산(Cross-Block Formula)은 지원하지만 표준 리포트 대비 시각화 옵션이 제한적입니다.

---

## 4. 실전 비교: 대량 데이터 조회 시의 안티 패턴 vs 모범 사례

비즈니스 시나리오: *"작년에 생성되었으나 영업 기회(Opportunity)가 한 번도 등록되지 않은 엔터프라이즈 고객 목록을 추출하라."*

### Anti-Pattern: 성능 저하와 런타임 에러를 부르는 방식

초보 관리자나 개발자는 아래와 같이 전체 아웃터 조인(Outer Join) CRT를 만들어 빈 값을 필터링하려고 합니다.

```text
[Bad Architecture]
1. CRT 생성: Accounts with or without Opportunities
2. 리포트 필터:
   - Account Type = 'Enterprise'
   - Opportunity ID equals "" (빈 값 체크)
   - CreatedDate = LAST_YEAR
```

- **문제점 분석**:
  - `with or without` 구조는 수백만 건의 데이터를 풀 아우터 조인 형태로 메모리에 적재합니다.
  - `Opportunity ID equals ""` 필터는 인덱스를 전혀 타지 못하는 Non-Deterministic 조건으로 작동하여 Full Table Scan을 발생시킵니다.
  - 데이터 규모가 50만 건 이상인 조직에서는 즉각 101/타임아웃 에러를 발생시키며 리포트가 중단됩니다.

### Best Practice: 크로스 필터와 표준 인덱스를 활용한 최적화

동일한 요구사항을 플랫폼 네이티브 인덱스 최적화 방식으로 구현합니다.

```text
[Best Practice Architecture]
1. 리포트 타입: 표준 "Accounts" 리포트 사용 (조인 없는 단일 객체)
2. 표준 필터 (Standard Filters):
   - CreatedDate = LAST_YEAR (Standard Date Indexed Field)
   - Type = 'Enterprise' (PickList 인덱스 활용)
3. 크로스 필터 추가 (Cross Filter):
   - "Accounts without Opportunities"
```

- **개선 효과 분석**:
  - `Accounts` 단일 테이블만 스캔하므로 1차 데이터셋이 극적으로 축소됩니다.
  - 서브쿼리 레벨에서 `AccountId NOT IN (SELECT AccountId FROM Opportunity)` 형태로 DB 엔진 최적화(Semi-Join/Anti-Join)가 이루어집니다.
  - 타임아웃 없이 수백만 건의 엔터프라이즈 환경에서도 수 초 내에 렌더링됩니다.

---

## 5. 대시보드(Dashboard) 연계 및 컴포넌트 한계

리포트를 작성하는 궁극적인 목적은 대시보드 시각화인 경우가 많습니다. 대시보드 설계 시 다음 한계 수량을 설계 단계에서부터 숙지해야 재작업을 방지할 수 있습니다.

| 항목 | 제한 사항 (Limit) | 실무 가이드 및 주의사항 |
| :--- | :--- | :--- |
| **대시보드당 컴포넌트 수** | **최대 20개** | 한 대시보드에 20개를 모두 채우면 브라우저 렌더링 및 동시 SOQL 쿼리 부하가 심각해지므로 8~12개 권장 |
| **동적 대시보드 (Dynamic Dashboards)** | Enterprise: **최대 5개**<br/>Unlimited: **최대 10개** | "Run as logged-in user" 설정. 개수 제한이 매우 엄격하므로 전사 공용 뷰에만 선별 적용 |
| **대시보드 필터 (Filters)** | 대시보드당 **최대 3개** | 필터 옵션(값)은 각 필터당 최대 50개까지 지정 가능 |
| **조인 리포트 컴포넌트** | 차트가 포함된 조인 리포트만 대시보드 컴포넌트로 추가 가능 | 테이블 형태의 단순 나열은 대시보드에 직접 배치 불가 |

> **대시보드 컴포넌트 배치 팁**:
> Spring '20 릴리스 이후 대시보드 그리드가 12열에서 다중 밀도 그리드로 확장되었으나, 단일 대시보드 내에 포함할 수 있는 컴포넌트의 절대 개수는 **여전히 20개**로 제한됩니다. 20개 이상의 지표를 보여줘야 한다면 탭 구조를 지원하는 CRM Analytics(구 Tableau CRM)를 검토하거나 목적별로 대시보드를 분할해야 합니다.
{: .prompt-info }

---

## 6. 운영 실무자를 위한 리포트 점검 체크리스트

대규모 운영 프로젝트에서 리포트를 배포하거나 현업에 제공하기 전, 다음 항목을 반드시 점검하세요.

- [ ] **선별성(Selectivity) 필터 확인**: 날짜 범위, 레코드 타입, 상태 등 시스템 표준 인덱스가 적용된 필드로 1차 필터링을 걸었는가?
- [ ] **와일드카드 남발 금지**: 필터 연산자에서 `contains`(포함)를 피하고 `equals`(일치) 또는 `starts with`(시작 문자)를 사용했는가? (`contains`는 인덱스를 타지 않음)
- [ ] **불필요한 열 제거**: 리포트 빌더의 세부 데이터(Detail Rows)에 사용하지 않는 텍스트 필드나 롱 텍스트 필드가 포함되어 메모리를 낭비하고 있지 않은가?
- [ ] **CRT 종속성 확인**: Custom Report Type에 종속된 필드가 추후 삭제되거나 필드 레벨 보안(FLS)이 변경되었을 때 리포트 런타임 에러가 발생하지 않도록 관리 절차가 수립되었는가?

---

## 다음 편 예고

이번 1편에서는 커스텀 리포트 타입의 기초 구조, 크로스 필터 및 조인 리포트의 아키텍처와 대시보드 수량 제한을 다루었습니다.

이어지는 **[Special Deep Dive 제 2편]**에서는 고급 실무 테크닉을 다룹니다:
- **요약 수식(Summary Formulas)**과 **부모 레벨 요약 수식(ParentGroupVal, PrevGroupVal)**을 활용한 MoM/YoY 성장률 분석
- 대시보드 성능을 극대화하는 **비동기 리포팅 API(Analytics REST API)** 연동
- 대규모 데이터(LDV) 환경에서 리포트 쿼리 타임아웃을 원천 차단하는 스키마 인덱싱 전략
