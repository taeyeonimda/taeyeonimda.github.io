---
title: "Salesforce Hosted MCP vs REST API: Agent Identity와 Access로 안전한 AI 에이전트 구축하기"
description: "외부 AI 에이전트와 Salesforce 연동 시 Hosted MCP Server와 REST API의 차이점, Agent Identity·Access·Tracing을 통한 보안 강화 전략을 실무 관점에서 비교 분석합니다."
date: 2026-12-26 13:38:36 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "mcp", "ai-agent", "apex", "security"]
mermaid: true
toc: true
---

최근 Claude, ChatGPT, Cursor 등 다양한 AI 클라이언트와 에이전트 프레임워크가 실무 개발 및 비즈니스 현장에 깊숙이 침투하면서, 에이전트가 Salesforce 내부 데이터를 조회하고 비즈니스 로직을 직접 트리거해야 하는 요구가 급증하고 있습니다.

Salesforce 공식 개발자 블로그의 [Safer AI Agents with MCP, Identity, Access, and Tracing](https://developer.salesforce.com/blogs/2026/12/safer-ai-agents-with-mcp-identity-access-and-tracing) 아티클에서는 이러한 요구를 충족하기 위해 **Model Context Protocol (MCP)**을 사용하는 두 가지 경로(자체 구축 Local MCP Server vs Salesforce Hosted MCP Server)와 플랫폼 레벨의 보안 장치인 **Agent Identity, Agent Access, Agent Tracing**을 다루고 있습니다.

외부 AI 에이전트에 Salesforce 접근 권한을 열어줄 때 시스템 엔지니어링 관점에서 무엇을 고려해야 하며, 실제 프로젝트에 가장 적합한 아키텍처는 무엇인지 상세히 살펴봅니다.

---

## 1. 외부 에이전트 연동의 현실적 고민

엔터프라이즈 환경에서 외부 AI 도구를 Salesforce에 연결할 때 가장 빈번하게 저지르는 실수는 **"하나의 통합 사용자(Integration User) 계정 토큰을 에이전트 환경에 공용으로 심어두는 것"**입니다.

```mermaid
flowchart LR
    subgraph BAD["안티 패턴: 단일 통합 사용자 공유"]
        U1["상담원 A"] --> AG1["공용 AI 에이전트"]
        U2["상담원 B"] --> AG1
        AG1 -->|"단일 SysAdmin/통합 계정 토큰"| SF1["Salesforce Core"]
    end
```

이 안티 패턴은 다음과 같은 치명적인 문제를 발생시킵니다:
- **감사 추적(Audit Trail) 불가**: 에이전트가 레코드를 수정하거나 삭제했을 때, 어떤 실제 사용자의 요청으로 실행되었는지 식별할 수 없습니다.
- **권한 격리 실패**: 상담원 A는 볼 수 없어야 하는 VIP 고객 정보나 제한된 Case를 에이전트가 통합 계정 권한으로 가져와 노출하게 됩니다.

따라서 에이전트 연동은 반드시 **OAuth 2.0 PKCE(Proof Key for Code Exchange)** 기반으로 실제 접속자(Named User)의 컨텍스트를 계승해야 하며, 에이전트가 실행할 수 있는 작업의 범위를 물리적으로 제한(Least Privilege)할 수 있어야 합니다.

---

## 2. 두 가지 아키텍처 경로 비교

외부 AI 에이전트(예: Claude Code, 로컬 실행 에이전트)가 Salesforce 비즈니스 로직(예: 케이스 에스컬레이션)을 실행하는 방법은 크게 두 가지로 나뉩니다.

```mermaid
flowchart TD
    subgraph PathA["Path A: 자체 호스팅 Local MCP Server"]
        AgentA["AI Agent (Claude / Custom)"] -->|"MCP Tool Call"| LocalMCP["Local / Custom MCP Server (Node/Python)"]
        LocalMCP -->|"REST API (OAuth PKCE) /actions/custom/apex/..."| SFApex["Salesforce Invocable Action"]
    end

    subgraph PathB["Path B: Salesforce Hosted MCP Server"]
        AgentB["AI Agent (Claude / Custom)"] -->|"MCP Tool Call (Direct Endpoint)"| HostedMCP["Salesforce Hosted MCP Server (API Catalog)"]
        HostedMCP --> SFApex2["Salesforce Invocable Action"]
    end
```

### Path A: Local MCP Server + REST API
개발자가 Python(FastMCP)이나 Node.js로 로컬 또는 자체 인프라(AWS ECS, Lambda 등)에 MCP 서버를 구축하고, MCP 서버가 Salesforce REST API(Standard Query Endpoint 및 Invocable Actions Endpoint)를 호출하는 방식입니다.

- **장점**: 세밀한 전처리/후처리 제어, 타 외부 시스템(SAP, 내부 DB 등)과의 복합 툴 체이닝 용이.
- **단점**: 별도 서버 인프라 운영 및 배포 파이프라인 관리 비용 발생, 인증 토큰 갱신 로직 직접 구현 필요.

### Path B: Salesforce Hosted MCP Server
Salesforce `Setup > Integrations > API Catalog > MCP Servers` 메뉴에서 플랫폼 내부에 MCP 서버를 직접 구성하고 엔드포인트를 노출하는 방식입니다.

- **장점**: 별도의 외부 인프라 서버가 전혀 필요 없음. 표준 SObject 조회 툴(`soqlQuery`)이나 등록된 Invocable Action을 클릭 몇 번으로 MCP Tool로 노출 가능.
- **단점**: Salesforce 인스턴스 릴리스 기능(현재 최신 기능)에 종속되며, 플랫폼 외부 커스텀 미들웨어 로직 개입이 제한적.

---

## 3. 핵심 보안 3요소: Identity, Access, Tracing

원문 아티클에서 소개된 Headless Toolkit 기반의 3가지 핵심 축은 단순한 API 호출을 넘어 엔터프라이즈급 AI 거버넌스를 완성하는 핵심 장치입니다.

### 1) Agent Identity (GA)
에이전트를 일반 API 클라이언트와 분리하여 독립된 식별자로 등록합니다.
- **Personal Agent**: 특정 로그인 사용자의 권한을 기반으로 동작하지만, 일반 유저 세션과 구분됩니다. 에이전트는 사용자가 가진 권한 이상을 가질 수 없습니다.
- **Enterprise Agent**: 조직 전체를 대신해 자율 동작하는 백그라운드 에이전트(로드맵 예정).

### 2) Agent Access (GA)
로그인한 유저의 권한 내에서도 에이전트의 권한을 추가로 **축소(Down-scoping)**합니다.
> Agent Access의 Scope는 사용자의 권한을 절대 확장(Expand)할 수 없으며, 오직 제한(Restrict)하는 용도로만 동작합니다.
{: .prompt-info }

예를 들어 로그인 유저는 Case와 Account에 대해 CRUD 권한을 모두 가지고 있더라도, Agent Access 설정을 통해 에이전트에게는 `Case Read/Edit`, `Account Read`만 부여하고 `Delete` 권한은 원천 차단할 수 있습니다. 에이전트가 예기치 않게 삭제 명령을 생성하더라도 플랫폼 차원에서 즉각 거부됩니다.

### 3) Agent Tracing (Beta)
에이전트가 발생시킨 모든 호출, SOQL 실행, Apex 실행 이력을 별도의 감사 로그로 기록합니다. 문제 발생 시 유저가 UI에서 직접 누른 것인지, 에이전트가 자동 판단하여 호출한 것인지 역추적이 가능합니다.

---

## 4. 실무 코드 구현 예시

케이스를 에스컬레이션하는 비즈니스 요구사항(이미 종료된 Closed 케이스는 에스컬레이션 불가)을 플랫폼 표준에 맞게 구현하는 코드 구조입니다.

### 1) Salesforce Apex Invocable Action
비즈니스 로직과 FLS/Sharing 제어를 보장하기 위해 반드시 `with sharing`과 `AccessLevel.USER_MODE`를 적용합니다.

```java
global with sharing class EscalateCaseAction {

    global class Request {
        @InvocableVariable(required=true label='Case ID')
        global Id caseId;

        @InvocableVariable(required=true label='Escalation Reason')
        global String reason;
    }

    global class Result {
        @InvocableVariable label='Case ID'
        global Id caseId;

        @InvocableVariable label='Is Success'
        global Boolean isSuccess;

        @InvocableVariable label='Message'
        global String message;
    }

    @InvocableMethod(
        label='Escalate Open Case'
        description='오픈 상태인 케이스를 High 우선순위로 변경하고 사유를 기록합니다. (Closed 케이스 불가)'
    )
    global static List<Result> execute(List<Request> requests) {
        List<Result> results = new List<Result>();
        Set<Id> caseIds = new Set<Id>();
        
        for (Request req : requests) {
            if (req.caseId != null) {
                caseIds.add(req.caseId);
            }
        }

        // 로그인 유저의 FLS 및 공유 규칙 강제 적용 (WITH USER_MODE)
        Map<Id, Case> caseMap = new Map<Id, Case>([
            SELECT Id, IsClosed, Priority 
            FROM Case 
            WHERE Id IN :caseIds 
            WITH USER_MODE
        ]);

        List<Case> casesToUpdate = new List<Case>();
        Map<Id, Request> reqByCaseId = new Map<Id, Request>();
        for (Request req : requests) {
            reqByCaseId.put(req.caseId, req);
            Case c = caseMap.get(req.caseId);

            if (c == null) {
                results.add(createResult(req.caseId, false, '케이스를 찾을 수 없거나 접근 권한이 없습니다.'));
            } else if (c.IsClosed) {
                // 비즈니스 규칙: 닫힌 케이스는 에스컬레이션 불가
                results.add(createResult(req.caseId, false, '종료된(Closed) 케이스는 에스컬레이션할 수 없습니다.'));
            } else {
                casesToUpdate.add(new Case(
                    Id = c.Id,
                    Priority = 'High',
                    Escalation_Reason__c = req.reason
                ));
            }
        }

        if (!casesToUpdate.isEmpty()) {
            // 부분 실패 허용 처리 및 USER_MODE DML
            Database.SaveResult[] srList = Database.update(casesToUpdate, false, AccessLevel.USER_MODE);
            for (Integer i = 0; i < srList.size(); i++) {
                Case updatedCase = casesToUpdate[i];
                Database.SaveResult sr = srList[i];
                if (sr.isSuccess()) {
                    results.add(createResult(updatedCase.Id, true, '성공적으로 에스컬레이션되었습니다.'));
                } else {
                    String errorMsg = sr.getErrors()[0].getMessage();
                    results.add(createResult(updatedCase.Id, false, '업데이트 실패: ' + errorMsg));
                }
            }
        }

        return results;
    }

    private static Result createResult(Id caseId, Boolean success, String message) {
        Result res = new Result();
        res.caseId = caseId;
        res.isSuccess = success;
        res.message = message;
        return res;
    }
}
```

### 2) Path A 구성 시: Local MCP Server Tool 정의 (Python 예시)
자체 서버를 띄워야 할 경우, FastMCP 라이브러리를 통해 Invocable Action 엔드포인트를 호출하도록 툴을 래핑합니다.

```python
import os
import httpx
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("SalesforceSupportAgent")

SF_INSTANCE_URL = os.environ.get("SF_INSTANCE_URL")
SF_ACCESS_TOKEN = os.environ.get("SF_ACCESS_TOKEN")

def call_salesforce_api(method: str, endpoint: str, json_data: dict = None):
    url = f"{SF_INSTANCE_URL}/services/data/v68.0{endpoint}"
    headers = {
        "Authorization": f"Bearer {SF_ACCESS_TOKEN}",
        "Content-Type": "application/json"
    }
    with httpx.Client() as client:
        response = client.request(method, url, headers=headers, json=json_data)
        if response.is_error:
            raise RuntimeError(f"Salesforce API 오류: {response.status_code} - {response.text}")
        return response.json()

@mcp.tool()
def escalate_case(case_id: str, reason: str) -> dict:
    """오픈된 Salesforce 케이스의 우선순위를 High로 격상하고 사유를 기록합니다."""
    payload = {
        "inputs": [
            {
                "caseId": case_id,
                "reason": reason
            }
        ]
    }
    result = call_salesforce_api("POST", "/actions/custom/apex/EscalateCaseAction", json_data=payload)
    return result[0]["outputValues"]
```

> Path B(Hosted MCP)를 채택할 경우 위와 같은 파이썬 코드 및 서버 구동 과정이 완전히 생략됩니다. API Catalog에서 `EscalateCaseAction`을 선택해 추가하는 것만으로 MCP 클라이언트에 툴 명세가 자동 노출됩니다.
{: .prompt-tip }

---

## 5. 실무 관점 비교 및 아키텍처 선택 기준

| 비교 항목 | Path A: Local / Custom MCP Server | Path B: Salesforce Hosted MCP Server |
| :--- | :--- | :--- |
| **인프라 호스팅** | 자체 인프라(로컬 머신, AWS, GCP 컨테이너 등) 필수 | **불필요 (Salesforce 완전 관리형)** |
| **인증 연동** | OAuth 토큰 보관 및 갱신(Refresh) 로직 관리 필요 | Salesforce 플랫폼 세션 인프라 직접 활용 |
| **초기 구축 공수** | 높음 (MCP 프로토콜 규격 및 REST 통신 코드 작성) | **매우 낮음 (Setup 메뉴에서 툴 등록 및 활성화)** |
| **추적성 (Tracing)** | 외부 서버 로깅 + Salesforce Event Monitoring 연계 | **Agent Tracing (Beta) 네이티브 통합** |
| **다종 시스템 연동** | Salesforce 외 레거시 DB, 사내 ERP 복합 호출에 유리 | Salesforce 플랫폼 자원 및 External Service 중심 |

---

## 6. 현업 엔지니어가 놓치기 쉬운 실무 함정 (Gotchas)

1. **대량 실행 청크(Chunk)와 Invocable Action의 벌크화(Bulkification)**
   - AI 에이전트가 단일 건만 호출할 것이라 가정하고 Apex Action 내부에서 루프 내 SOQL/DML을 작성하면 안 됩니다.
   - 단일 요청 내 여러 건이 전달되거나 외부 배치 에이전트가 호출할 경우 `SOQL 101`, `DML 151` Governor Limit에 즉시 도달하므로, 위 예시처럼 반드시 컬렉션 단위로 묶어 처리해야 합니다.

2. **AccessLevel.USER_MODE 누락 주의**
   - Invocable Action 클래스에 `with sharing` 키워드를 붙이더라도, 필드 레벨 보안(FLS)은 기본적으로 무시됩니다.
   - 에이전트가 권한이 없는 필드를 임의로 덮어쓰지 못하도록 쿼리에는 `WITH USER_MODE`, DML에는 `AccessLevel.USER_MODE`를 필히 선언하세요.

3. **토큰 탈취 및 로컬 스토리지 위험**
   - Path A(Local MCP) 구축 시 `.env` 파일이나 로컬 디렉터리에 Bearer Token을 하드코딩해 두는 행위는 심각한 보안 감사 지적 대상입니다. PKCE 기반의 인증 수명 주기를 철저히 제어해야 합니다.

---

## 7. 도입 체크리스트

- [ ] **통합 사용자(Integration User) 남용 금지**: 에이전트 연동 시 개별 사용자 위임(Named User via PKCE)을 기본 원칙으로 설정했는가?
- [ ] **Agent Identity 등록**: Headless Toolkit에서 에이전트를 독립 Identity로 등록하여 관리 책임자(Managed By)를 지정했는가?
- [ ] **Agent Access 최소 권한(Least Privilege) 검증**: 에이전트에 불필요한 삭제(Delete)나 전역 조회 권한이 배제되었는가?
- [ ] **Apex 비즈니스 로직 방어**: `WITH USER_MODE` 및 비즈니스 예외(Closed 상태 확인 등)가 Apex 레이어에서 완결성 있게 검증되는가?
- [ ] **운영 모니터링 체계 구축**: Agent Tracing 또는 Setup 감사 추적을 통해 에이전트의 오작동 여부를 실시간으로 모니터링할 준비가 되었는가?

단순히 AI 에이전트에게 REST API 자격을 부여하는 방식을 넘어, Salesforce Hosted MCP와 Agent Identity 체계를 적용하면 인프라 부담을 최소화하면서도 완벽한 엔터프라이즈 보안 거버넌스를 달성할 수 있습니다.
