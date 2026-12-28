---
title: "Salesforce Hosted MCP vs REST API: 안전한 AI 에이전트 연동 아키텍처와 보안 거버넌스"
description: "Model Context Protocol(MCP)과 Salesforce 연동 방식을 전격 비교하고, Agent Identity, Agent Access, Agent Tracing을 활용한 엔터프라이즈 AI 보안 아키텍처를 살펴봅니다."
date: 2026-12-27 13:22:47 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "mcp", "ai-agents", "api", "security", "governance"]
mermaid: true
toc: true
---

사내 업무 환경에 Claude, ChatGPT 또는 자체 LLM 기반 AI 에이전트를 도입할 때 가장 먼저 마주하는 과제는 **Salesforce 데이터 및 비즈니스 로직과의 안전한 연결**입니다. 최근 AI 업계의 표준 인터페이스로 자리 잡은 Model Context Protocol(MCP)을 엔터프라이즈 환경에 적용할 때, 개발팀은 두 가지 선택지 앞에 서게 됩니다.

1. 자체 서버에 로컬 MCP 서버를 띄우고 Salesforce REST API를 호출하게 만들 것인가?
2. Salesforce가 새롭게 제공하는 **Salesforce Hosted MCP Server**를 활용할 것인가?

Salesforce 공식 블로그 아티클 [Safer AI Agents with MCP, Identity, Access, and Tracing](https://developer.salesforce.com/blogs/2026/12/safer-ai-agents-with-mcp-identity-access-and-tracing)에서는 지원 상담원의 Case 에스컬레이션 유스케이스를 바탕으로 이 두 방식을 정면 비교했습니다.

단순 API 중계를 넘어, 에이전트의 권한을 통제하는 **Agent Identity**, 최소 권한을 강제하는 **Agent Access**, 그리고 감사 추적을 위한 **Agent Tracing**이 실무에서 어떻게 작동하는지 상세히 분석해 봅니다.

---

## 1. 아키텍처 비교: Path A(자체 호스팅) vs Path B(Salesforce Hosted)

두 방식 모두 로그인한 상담원(사용자)의 컨텍스트로 실행되는 **OAuth 2.0 PKCE(Proof Key for Code Exchange)** 기반 인증을 전제로 합니다. 단일 Integration User로 모든 사용자의 요청을 일괄 처리하는 안티 패턴을 피하고, 사용자별 공유 규칙(Sharing Rule)과 FLS(Field-Level Security)를 온전히 적용하기 위함입니다.

```mermaid
flowchart TD
    subgraph "Path A: 자체 호스팅 MCP"
        A1["AI 클라이언트 (Claude 등)"] -->|"MCP 프로토콜"| A2["자체 호스팅 MCP 서버 (Python/Node)"]
        A2 -->|"REST API / Invocable Action"| A3["Salesforce Core (Platform)"]
    end

    subgraph "Path B: Salesforce Hosted MCP"
        B1["AI 클라이언트 (Claude 등)"] -->|"MCP 프로토콜 (Direct)"| B2["Salesforce Hosted MCP Server"]
        B2 -->|"내부 플랫폼 엔진"| B3["Salesforce Core (Platform)"]
    end
```

### Path A: 자체 MCP 서버 + REST API
* **구조**: 별도의 인프라(AWS ECS, 온프레미스 컨테이너 등)에 Python이나 Node.js 기반의 MCP 서버를 개발 및 배포합니다.
* **통신**: LLM 클라이언트 $\rightarrow$ 자체 MCP 서버 $\rightarrow$ Salesforce REST API (`/services/data/vXX.X/query`, `/actions/custom/apex/...`).
* **부담**: 자체 서버 인프라 관리 비용, 토큰 라이프사이클 처리, 네트워크 홉(Hop) 추가에 따른 레이턴시 발생.

### Path B: Salesforce Hosted MCP Server
* **구조**: Salesforce Setup 내 `Integrations > API Catalog > MCP Servers`에서 마우스 클릭 몇 번으로 MCP 엔드포인트를 프로비저닝합니다.
* **통신**: LLM 클라이언트 $\rightarrow$ Salesforce 내장 MCP Server $\rightarrow$ 플랫폼 내부 실행.
* **장점**: 중간 중계 서버가 전혀 필요 없으며, Apex Invocable Action과 표준 SOQL Tool을 클릭 기반으로 Tool 카탈로그에 바인딩할 수 있습니다.

---

## 2. 비즈니스 로직 캡슐화: Invocable Action과 USER_MODE

AI 에이전트가 Salesforce에 접근할 때 단순 SOQL과 레코드 업데이트(DML)를 LLM에게 직접 맡기면 치명적인 문제가 발생할 수 있습니다. 예를 들어 "이미 종료된 Case(IsClosed = true)는 에스컬레이션할 수 없다"는 핵심 비즈니스 룰을 프롬프트 엔지니어링에만 의존하면, 환각(Hallucination)으로 인해 데이터 정합성이 깨집니다.

따라서 비즈니스 룰은 반드시 **Apex Invocable Action** 내부에 강제해야 합니다.

### 안전한 Apex 에스컬레이션 액션 구현

```apex
global with sharing class EscalateCaseAction {

    global class Request {
        @InvocableVariable(label='Case ID' required=true)
        global Id caseId;

        @InvocableVariable(label='Escalation Reason' required=true)
        global String reason;
    }

    global class Result {
        @InvocableVariable(label='Case ID')
        global Id caseId;

        @InvocableVariable(label='Success')
        global Boolean isSuccess;

        @InvocableVariable(label='Message')
        global String message;
    }

    @InvocableMethod(
        label='Escalate Case'
        description='오픈 상태인 Case의 우선순위를 High로 변경하고 사유를 기록합니다. (종료된 건 불가)'
    )
    global static List<Result> execute(List<Request> requests) {
        List<Result> results = new List<Result>();
        Set<Id> caseIds = new Set<Id>();

        for (Request req : requests) {
            if (req.caseId != null) {
                caseIds.add(req.caseId);
            }
        }

        // 1. 보안 컨텍스트 보장: WITH USER_MODE를 사용하여 로그인 사용자의 FLS 및 공유 규칙 강제
        Map<Id, Case> caseMap = new Map<Id, Case>([
            SELECT Id, Status, Priority, IsClosed, Escalation_Reason__c 
            FROM Case 
            WHERE Id IN :caseIds 
            WITH USER_MODE
        ]);

        List<Case> casesToUpdate = new List<Case>();
        Map<Id, Request> reqByCaseId = new Map<Id, Request>();
        for (Request req : requests) {
            reqByCaseId.put(req.caseId, req);
        }

        for (Id cId : caseMap.keySet()) {
            Case targetCase = caseMap.get(cId);
            Request req = reqByCaseId.get(cId);

            // 2. 비즈니스 룰 검증: 종료된 티켓은 변경 금지
            if (targetCase.IsClosed) {
                Result r = new Result();
                r.caseId = cId;
                r.isSuccess = false;
                r.message = '이미 종료된 Case는 에스컬레이션할 수 없습니다.';
                results.add(r);
            } else {
                targetCase.Priority = 'High';
                targetCase.Escalation_Reason__c = req.reason;
                casesToUpdate.add(targetCase);
            }
        }

        // 3. DML 실행: USER_MODE 권한으로 안전하게 업데이트
        if (!casesToUpdate.isEmpty()) {
            Database.SaveResult[] srList = Database.update(casesToUpdate, false, AccessLevel.USER_MODE);
            for (Integer i = 0; i < srList.length; i++) {
                Result r = new Result();
                r.caseId = casesToUpdate[i].Id;
                if (srList[i].isSuccess()) {
                    r.isSuccess = true;
                    r.message = '정상적으로 에스컬레이션되었습니다.';
                } else {
                    r.isSuccess = false;
                    r.message = srList[i].getErrors()[0].getMessage();
                }
                results.add(r);
            }
        }

        return results;
    }
}
```

> **Apex 실무 핵심 포인트**  
> SOQL 쿼리 뒤의 `WITH USER_MODE`와 `Database.update(..., AccessLevel.USER_MODE)`는 AI 에이전트 연동 시 필수적입니다. Apex 클래스가 `with sharing`으로 선언되어 있더라도 필드 레벨 보안(FLS) 위반을 원천 차단하려면 실행 컨텍스트를 명시적으로 `USER_MODE`로 지정해야 합니다.
{: .prompt-tip }

---

## 3. Path A의 구현: 자체 MCP 서버 연동 (Python 예시)

자체 서버 환경에서 위 Apex 액션을 도구(Tool)로 등록해 호출하는 FastMCP 기반 구현 예제입니다.

```python
import os
import httpx
from mcp.server.fastmcp import FastMCP, ToolError

mcp = FastMCP("SalesforceSupportLocalServer")

SF_INSTANCE_URL = os.environ.get("SF_INSTANCE_URL")
SF_TOKEN = os.environ.get("SF_ACCESS_TOKEN")

def call_salesforce_api(method: str, path: str, **kwargs) -> dict:
    headers = {
        "Authorization": f"Bearer {SF_TOKEN}",
        "Content-Type": "application/json"
    }
    url = f"{SF_INSTANCE_URL}/services/data/v68.0{path}"
    
    with httpx.Client(timeout=10.0) as client:
        resp = client.request(method, url, headers=headers, **kwargs)
        if resp.is_error:
            # Salesforce 에러 페이로드를 AI 에이전트에게 그대로 반환하여 Re-act 루프 유도
            raise ToolError(f"Salesforce API Error: {resp.text}")
        return resp.json()

@mcp.tool()
def escalate_case(case_id: str, reason: str) -> dict:
    """오픈 상태인 Salesforce Case의 우선순위를 High로 변경하고 사유를 남깁니다."""
    payload = {
        "inputs": [
            {
                "caseId": case_id,
                "reason": reason
            }
        ]
    }
    
    # Invocable Action 표준 REST 엔드포인트 호출
    result = call_salesforce_api(
        "POST", 
        "/actions/custom/apex/EscalateCaseAction", 
        json=payload
    )
    return result[0]
```

이 방식은 기존 마이크로서비스 인프라에 에이전트를 유연하게 통합할 수 있지만, 토큰 갱신 로직, 세션 만료 예외 처리, 엔드포인트 모니터링을 엔지니어가 직접 관리해야 합니다.

---

## 4. 보안 거버넌스의 3대 축: Identity, Access, Tracing

Salesforce가 Headless Toolkit과 함께 도입한 3가지 신규 기능은 AI 에이전트 운영의 취약점을 보완합니다.

```mermaid
graph LR
    User["실제 사용자 (Sofia)"] -->|"OAuth 대행"| AgentId["1. Agent Identity (Personal)"]
    AgentId -->|"범위 축소 (Can only restrict)"| Access["2. Agent Access (Scopes)"]
    Access -->|"API / Tool 실행 감사"| Tracing["3. Agent Tracing (Logs)"]
    Tracing --> Platform["Salesforce Platform Data"]
```

### 1. Agent Identity (정식 출시, GA)
에이전트가 어떤 사용자의 권한을 대행하는지 명확히 분리합니다.
* **Personal Agent**: 로그인한 단일 사용자의 세션을 승계합니다. 사용자의 권한 범위를 절대 초과할 수 없습니다.
* **Managed By**: 에이전트의 오작동 시 책임 소재를 명시하기 위해 관리 책임자(User)를 지정합니다.

### 2. Agent Access (정식 출시, GA)
기존 프로필/권한 세트 구조 위에 **AI 전용 Scope 필터**를 얹는 개념입니다.
* 사용자가 시스템 관리자(System Administrator) 권한을 가지고 있더라도, 해당 사용자 이름으로 실행되는 에이전트는 `Case Read/Edit`, `Account Read`만 가능하도록 차단할 수 있습니다.
* **원칙: 오직 권한을 '축소(Restrict)'할 수만 있으며, 결코 권한을 확장(Expand)할 수 없습니다.** 에이전트의 임의적 레코드 삭제(`DELETE`) 사고를 원천 방지합니다.

### 3. Agent Tracing (Beta)
LLM이 어떤 SOQL을 날렸고, 어떤 Invocable Action을 실행했는지에 대한 전 과정을 캡처합니다.
* 사용자가 직접 UI에서 실행한 트랜잭션과 에이전트가 자동 수행한 트랜잭션을 세션 레벨에서 분리하여 감사(Audit) 로그로 보관합니다.

> **보안 설계 주의점**  
> 여러 사용자가 공유하는 'Integration User' 계정 하나로 MCP 서버를 운영하면, AI 에이전트는 타 부서나 타 직무 사용자의 데이터까지 마구잡이로 조회할 수 있게 됩니다. 엔터프라이즈 환경에서는 반드시 **Personal Agent + OAuth PKCE** 구조를 유지해야 합니다.
{: .prompt-danger }

---

## 5. 실무 선택 가이드 및 체크리스트

| 비교 항목 | Path A: 자체 MCP 서버 + REST | Path B: Salesforce Hosted MCP |
| :--- | :--- | :--- |
| **인프라 비용** | 서버 호스팅(AWS, GCP 등) 비용 발생 | **추가 인프라 비용 없음** (Salesforce 내장) |
| **도구 등록 방식** | 코드 작성 (`@mcp.tool()`), 배포 파이프라인 필요 | **Setup UI에서 클릭으로 Apex/SOQL 바인딩** |
| **인증 관리** | 토큰 릴레이, PKCE 검증 로직 자체 구현 | **Salesforce OAuth 인프라 직접 활용** |
| **Governor Limits** | REST API 일일 호출 제한(Callout Limit) 소모 | 동일하게 API/플랫폼 호출 제한 소모 |
| **확장성** | 온프레미스 DB 등 외부 레거시 시스템 결합 용이 | Salesforce 내부 데이터/로직 처리에 최적화 |

### 프로덕션 적용 전 체크리스트

- [ ] **USER_MODE 사용 여부**: 모든 Action 코드에서 `WITH USER_MODE` 및 `AccessLevel.USER_MODE`를 적용했는가?
- [ ] **Agent Access 스코프 점검**: Case 수정 에이전트에게 불필요한 Delete 권한이 차단되어 있는가?
- [ ] **대량 트래픽 대비**: 에이전트의 재시도(Retry) 루프가 발생해 일일 API Request Limit을 소진하지 않도록 클라이언트 측에 Max Turn 제한을 두었는가?
- [ ] **Apex Bulkify 고려**: 단일 레코드 처리가 아닌, 한 번에 여러 건의 Case를 에스컬레이션할 때 `List<Request>`를 일괄 처리하는 구조로 설계되었는가?

---

## 6. 요약

Salesforce Hosted MCP Server는 AI 에이전트와 엔터프라이즈 데이터를 연결할 때 발생하는 **중간 인프라 구축의 비효율성**을 제거해 줍니다. 

외부 서버 구축 및 유지보수 부담을 최소화하고 플랫폼 거버넌스를 강하게 쥐고 가야 하는 프로젝트라면 **Path B(Hosted MCP)**가 합리적인 선택입니다. 반면 레거시 프록시나 외부 특화 파이프라인과의 결합이 필수적인 환경이라면 **Path A(자체 MCP)**를 선택하되, **Agent Identity**와 **Agent Access**를 결합하여 최소 권한 원칙을 강제해야 합니다.

실무 현장의 AI 도입은 모델의 성능보다 **보안 통제력과 아키텍처의 단순성**에서 성패가 갈립니다.
