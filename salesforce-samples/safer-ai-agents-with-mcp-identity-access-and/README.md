# 🚀 Agentforce 및 AI 에이전트 연동용 Case 에스컬레이션 Invocable Action

- **원본 블로그 포스트**: `_posts/2026-12-27-safer-ai-agents-with-mcp-identity-access-and.md` (Salesforce Hosted MCP vs REST API: 안전한 AI 에이전트 연동 아키텍처와 보안 거버넌스)
- **예제 유형**: `Apex Invocable Action`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-12-28 17:54:05 +0900`)
- **생성 모델**: `gemini-3.8-flash`

## 📌 예제 개요
포스트 본문에서 다룬 AI 에이전트(Agentforce/Hosted MCP)용 Invocable Action 예제입니다. Case의 상태를 검증(Closed 여부 확인)하고 안전하게 우선순위를 High로 에스컬레이션하는 로직을 제공합니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `ApexClass` | `EscalateCaseAction` | `classes/EscalateCaseAction.cls` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. Salesforce Setup > Process Automation > Flows 또는 Agentforce(Agent Studio) Actions에서 'Escalate Case' Invocable Action을 확인할 수 있습니다.
2. Developer Console 또는 VS Code 'sf apex run'에서 Anonymous Apex를 실행하여 Case 에스컬레이션 로직이 정상 작동하는지 로그(Execution Log)를 확인합니다.

## ⚡ Anonymous Apex 빠른 실행

터미널에서 아래 명령어로 즉시 실행하거나 Developer Console에서 실행할 수 있습니다:

```bash
sf apex run --file scripts/apex/run_demo.apex --target-org "AgentForce My"
```

```apex
List<Case> cases = [SELECT Id, Status, Priority FROM Case WHERE IsClosed = false LIMIT 1];
if (!cases.isEmpty()) {
    EscalateCaseAction.Request req = new EscalateCaseAction.Request();
    req.caseId = cases[0].Id;
    req.reason = 'Agentforce 에이전트 자동 감지: VIP 고객 요청 긴급 에스컬레이션';

    List<EscalateCaseAction.Result> results = EscalateCaseAction.execute(new List<EscalateCaseAction.Request>{req});
    System.debug('에스컬레이션 성공 여부: ' + results[0].isSuccess);
    System.debug('결과 메시지: ' + results[0].message);
} else {
    System.debug('테스트할 오픈 상태의 Case가 없습니다.');
}
```

