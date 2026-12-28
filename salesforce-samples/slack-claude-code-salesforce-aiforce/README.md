# 🚀 Slack Claude Code 연동을 위한 Task Request Trigger 및 Platform Event

- **원본 블로그 포스트**: `_posts/2026-12-28-slack-claude-code-salesforce-aiforce.md` (Slack · Claude Code · Salesforce 연동: MCP와 Pub/Sub API를 활용한 실무 AI 에이전트 구축 가이드)
- **예제 유형**: `Apex Trigger + Custom Object + Platform Event`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-12-28 17:32:09 +0900`)
- **생성 모델**: `gemini-3.6-flash`

## 📌 예제 개요
Task_Request__c 레코드의 담당자가 새로 지정될 때 Request_Assigned__e Platform Event를 발행하여 외부 AI 에이전트(Slack/Claude Code)에 이벤트를 실시간 전달하는 백엔드 구현 예제입니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `CustomField` | `Request_Assigned__e.Assignee_Id__c` | `objects/Request_Assigned__e.object` |
| `CustomField` | `Request_Assigned__e.Request_Id__c` | `objects/Request_Assigned__e.object` |
| `CustomField` | `Request_Assigned__e.Slack_Thread_Ts__c` | `objects/Request_Assigned__e.object` |
| `CustomField` | `Request_Assigned__e.Subject__c` | `objects/Request_Assigned__e.object` |
| `CustomField` | `Task_Request__c.Assignee__c` | `objects/Task_Request__c.object` |
| `CustomField` | `Task_Request__c.Slack_Thread_Ts__c` | `objects/Task_Request__c.object` |
| `ApexTrigger` | `TaskRequestTrigger` | `triggers/TaskRequestTrigger.trigger` |
| `CustomObject` | `Request_Assigned__e` | `objects/Request_Assigned__e.object` |
| `CustomObject` | `Task_Request__c` | `objects/Task_Request__c.object` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. Developer Console의 Open Execute Anonymous Window를 엽니다.
2. 제공된 Anonymous Apex 코드를 실행하여 Task_Request__c 레코드를 생성 후 Assignee__c 필드를 업데이트합니다.
3. 로그 확인을 통해 Platform Event(Request_Assigned__e)가 정상 발행되는지 확인합니다.

## ⚡ Anonymous Apex 빠른 실행

터미널에서 아래 명령어로 즉시 실행하거나 Developer Console에서 실행할 수 있습니다:

```bash
sf apex run --file scripts/apex/run_demo.apex --target-org "AgentForce My"
```

```apex
Task_Request__c req = new Task_Request__c(Name = '테스트 요청 사항', Slack_Thread_Ts__c = '1710000000.000100');
insert req;

req.Assignee__c = UserInfo.getUserId();
update req;
System.debug('Task Request Assignee Updated: ' + req.Id);
```

