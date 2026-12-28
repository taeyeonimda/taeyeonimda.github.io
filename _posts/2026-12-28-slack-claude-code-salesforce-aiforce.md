---
title: "Slack · Claude Code · Salesforce 연동: MCP와 Pub/Sub API를 활용한 실무 AI 에이전트 구축 가이드"
description: "Slack과 Salesforce, AI를 연결하여 내부 업무 요청부터 담당자 지정, 일정 자동화까지 처리하는 에이전틱 아키텍처 구축법을 Salesforce MCP와 Pub/Sub API 실무 관점에서 해설합니다."
date: 2026-12-28 13:50:26 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "mcp", "pubsub-api", "claude-code", "slack", "ai-agent"]
mermaid: true
toc: true
---

최근 엔터프라이즈 환경에서 AI 도입의 핵심 화두는 단순 질의응답 형태의 챗봇(Chatbot)을 넘어, **시스템과 시스템 사이에서 업무 프로세스를 실질적으로 중계하고 실행하는 AI 에이전트(Agentic Workflow)**의 구현입니다.

Salesforce Developers Blog에 공개된 아티클 [[Slack × Claude Code × Salesforce で作る、AIforce を活用した業務依頼・調整エージェント]](https://developer.salesforce.com/blogs/2026/12/jp-request-coordination-agent-with-slack-claude-code-salesforce)에서는 기업 내 현업 부서(영업, 마케팅, IT 지원 등) 간에 자주 발생하는 **"업무 요청 - 내용 정리 - Salesforce 레코드 생성 - 담당자 할당 - 브리핑 미팅 일정 잡기"**의 전체 파이프라인을 AI 에이전트로 연결한 실무 프로토타입 사례를 소개했습니다.

본 포스트에서는 해당 아티클의 핵심 아키텍처 패턴을 분석하고, 국내 Salesforce 구축 및 운영 프로젝트 관점에서 이 아키텍처를 실제로 구현할 때 필요한 핵심 기술 요소, 확장 예제 코드, 그리고 실무 적용 시 주의해야 할 디테일(Gotchas)을 깊이 있게 다룹니다.

---

## 1. 아키텍처 개요: AI와 인간이 교차하는 양방향 루프

현업 실무에서 부서 간 업무 요청 시 발생하는 가장 큰 병목은 **"요청 내용의 모호함"**과 **"시스템 전환(Slack ↔ Salesforce ↔ Google Calendar)으로 인한 컨텍스트 손실"**입니다.

이 문제를 해결하기 위해 아티클에서는 **Slack(사용자 접점) - Claude Code(AI 판단 엔진) - Salesforce Hosted MCP Server(Salesforce 제어) - Salesforce Pub/Sub API(이벤트 감지)**를 결합한 아키텍처를 제시합니다.

```mermaid
graph TD
    User["요청자 (Slack)"] <-->|Socket Mode / Thread Context| Middleware["Node.js Middleware"]
    Middleware <-->|MCP Protocol| Claude["Claude Code (AI Agent)"]
    Claude -->|Salesforce Hosted MCP| SF["Salesforce CRM (sObject)"]
    
    subgraph Salesforce Domain
        SF -->|Assignee Updated| Flow["Record-Triggered Flow"]
        Flow -->|Publish Event| PE["Platform Event"]
    end
    
    PE -->|Pub/Sub API (gRPC Stream)| Middleware
    Claude -->|Google Calendar API| GCal["Google Calendar"]
    Middleware -->|Slack API Notify| User
```

### 핵심 연동 메커니즘
1. **양방향 제어(Bidirectional Control)**:
   - **AI → Salesforce**: AI 에이전트가 **MCP (Model Context Protocol)**를 사용해 직접 Salesforce의 REST API 클라이언트 코드를 짜지 않고도 레코드를 조회/생성합니다.
   - **Salesforce → AI**: 인간 담당자가 Salesforce UI에서 레코드의 담당자(Owner/Assignee)를 지정하면, **Platform Event + Pub/Sub API**를 통해 실시간으로 미들웨어에 이벤트를 발행하여 다음 작업(Google Calendar 일정 잡기)을 비동기로 재개시킵니다.
2. **컨텍스트 유지 (Session Tracking)**:
   - Slack 스레드 ID(Thread TS)와 Claude Code의 세션 ID를 1:1로 매핑하여 대화의 맥락이 끊이지 않도록 유지합니다.

---

## 2. 핵심 구현 기술 요소 및 실무 코드

### 1) AI → Salesforce: MCP (Model Context Protocol) 도입
기존 방식에서는 Node.js 등 미들웨어에서 Salesforce REST API(JSforce 등) 호출을 위한 보일러플레이트 코드와 OAuth 토큰 관리 로직을 직접 구현해야 했습니다.

Salesforce Hosted MCP Servers를 활용하면 LLM이 Salesforce sObject schema 및 도구(Tools)를 인터페이스 명세에 맞춰 직접 인식하고 실행합니다.

> MCP(Model Context Protocol)는 Anthropic이 제안한 AI 에이전트와 외부 데이터/도구 간 연결 표준입니다. Salesforce Hosted MCP를 사용하면 개별 endpoint에 대한 wrapper 함수 작성 포일러플레이트가 획기적으로 줄어듭니다.
{: .prompt-info }

### 2) Salesforce → AI: Platform Event & Pub/Sub API
인간이 레코드의 담당자를 지정을 완료했을 때 AI 에이전트에게 알림을 보낼 때, 기존의 Polling(주기적 조회) 방식은 API Governor Limit을 낭비하게 됩니다. 따라서 **Pub/Sub API(gRPC 기반 스트리밍)**를 사용하여 이벤트를 수신합니다.

#### Step 1: Salesforce Platform Event 정의 및 Flow 트리거
Salesforce 내에서 `Request_Assigned__e`라는 Platform Event를 정의하고, 레코드 트리거 플로우(Record-Triggered Flow)나 Apex Trigger를 통해 담당자 변경 시 이벤트를 발행합니다.

```java
// Apex Trigger 예시: Task_Request__c 레코드의 담당자가 변경되었을 때 이벤트 발행
trigger TaskRequestTrigger on Task_Request__c (after update) {
    List<Request_Assigned__e> eventList = new List<Request_Assigned__e>();
    
    for (Task_Request__c req : Trigger.new) {
        Task_Request__c oldReq = Trigger.oldMap.get(req.Id);
        
        // 담당자가 미지정 상태에서 지정 상태로 변경된 경우에만 이벤트 생성
        if (oldReq.Assignee__c == null && req.Assignee__c != null) {
            eventList.add(new Request_Assigned__e(
                Request_Id__c = req.Id,
                Assignee_Id__c = req.Assignee__c,
                Slack_Thread_Ts__c = req.Slack_Thread_Ts__c,
                Subject__c = req.Name
            ));
        }
    }
    
    if (!eventList.isEmpty()) {
        // Platform Event 발행 (Governor Limit: EventBus.publish)
        List<Database.SaveResult> results = EventBus.publish(eventList);
        for (Database.SaveResult sr : results) {
            if (!sr.isSuccess()) {
                for (Database.Error err : sr.getErrors()) {
                    System.debug(LoggingLevel.ERROR, 'Platform Event Publish Error: ' + err.getMessage());
                }
            }
        }
    }
}
```

> 200건 단위의 청크(Chunk) 실행 및 멀티테넌트 가버너 리밋(Governor Limit) 특성상 `EventBus.publish` 호출은 리스트에 모아 일괄 실행해야 하며, 실패 건수에 대한 로그 예외 처리가 필수적입니다.
{: .prompt-tip }

#### Step 2: Node.js 미들웨어에서 Pub/Sub API 수신 처리
Node.js 애플리케이션은 gRPC 기반 `@salesforce/pubsub-api-client`를 이용해 이벤트를 구독(Subscribe)하고, 이벤트 도착 시 세션을 복원하여 후속 작업(캘린더 생성 및 Slack 통지)을 트리거합니다.

```javascript
// Node.js: Salesforce Pub/Sub API Subscriber 예시
import PubSubClient from '@salesforce/pubsub-api-client';

async function subscribeToAssignEvents() {
    const client = new PubSubClient({
        authType: 'OAUTH_BEARER',
        accessToken: process.env.SF_ACCESS_TOKEN,
        instanceUrl: process.env.SF_INSTANCE_URL,
        organizationId: process.env.SF_ORG_ID
    });

    await client.connect();

    // Platform Event 구독
    const topicName = '/event/Request_Assigned__e';
    const subscribeStream = await client.subscribe(topicName, { replayPreset: 'LATEST' });

    console.log(`Subscribed to topic: ${topicName}`);

    subscribeStream.on('data', async (event) => {
        const payload = event.payload;
        console.log('Received Assignment Event:', payload);

        const requestId = payload.Request_Id__c.string;
        const slackThreadTs = payload.Slack_Thread_Ts__c.string;
        const assigneeId = payload.Assignee_Id__c.string;

        // 이전에 저장된 Slack 스레드 컨텍스트를 찾아 Claude Code 후속 액션 트리거
        await resumeAgentWorkflow({
            requestId,
            slackThreadTs,
            assigneeId
        });
    });
}

async function resumeAgentWorkflow({ requestId, slackThreadTs, assigneeId }) {
    // 1. Salesforce MCP/API를 통해 담당자 이메일 및 상세 정보 가져오기
    // 2. Claude Code에 프롬프트를 전달하여 Google Calendar API로 미팅 생성
    // 3. Slack 스레드에 최종 안내 메시지 전송
}
```

---

## 3. 실무 프로젝트 도입 시 비교 분석

실무 아키텍처 구성 시 기존 REST API 방식과 MCP + Pub/Sub API 조합의 차이점을 파악하는 것이 중요합니다.

| 구분 | 기존 REST API + Polling 방식 | MCP Server + Pub/Sub API 방식 (본 아티클) |
| :--- | :--- | :--- |
| **Salesforce 데이터 접근** | REST API Endpoint 및 DTO/Wrapper 직렬화 직접 구현 | MCP 표준 프로토콜을 통해 LLM이 직접 Tool 호출 |
| **상태 변경 감지** | Cron Job 기반 주기적 SOQL Polling (API Limit 소진) | gRPC 기반 Pub/Sub API 실시간 이벤트 스트리밍 |
| **개발 공수** | 데이터 변환, 예외 처리, 인증 유지 로직 코드량 큼 | 표준 프로토콜 활용으로 인프라  glue-code 대폭 감소 |
| **실시간성** | Polling 주기(예: 5분)에 따른 지연 발생 | 즉시 이벤트 전달 (초 단위 이내 반영) |
| **실행 주체** | 배치/서버 중심의 일괄 처리 | 사용자-AI 대화 맥락 내 반응형 실행 |

---

## 4. 실무 도입 시 반드시 챙겨야 할 함정(Gotchas)과 보안 팁

### 1. Slack 스레드 세션 저장소의 이중화 (State Management)
해당 데모 아티클에서는 메모리 기반으로 Slack 스레드와 Claude Code 세션을 매핑했지만, **실제 프로덕션 환경에서는 Node.js 서버 재시작 시 세션이 소실**됩니다.
- **해결책**: Redis나 DynamoDB 같은 외부 In-Memory Key-Value 저장소에 `Slack_Thread_TS ↔ Claude_Session_ID ↔ SF_Record_ID` 매핑 정보를 퍼시스턴스하게 유지해야 합니다.

### 2. Platform Event Daily Publishing Limit (Governor Limit)
Salesforce 환경에서 Platform Event 발행 시 조직(Org) 라이선스에 따른 일일 제한(Daily Allocation)이 존재합니다.
- 배치성 업데이트나 대량 데이터 변경이 발생할 때 Trigger 내에서 불필요하게 이벤트가 발행되지 않도록 **변경 조건(IsChanged) 필터링**을 엄격히 적용해야 합니다.

### 3. MCP 실행 권한 및 보안 (Security & Audit Trail)
MCP를 통해 AI가 Salesforce 데이터를 조작할 때, Integration User의 권한 범위(FLS, OWD)가 지나치게 넓으면 권한 남용 위험이 있습니다.
- 최소 권한 원칙(Principle of Least Privilege)에 따라 **에이전트 전용 Permission Set**을 할당하고, 생성/수정되는 sObject 레코드에 `CreatedBy` 정보 외에 `Request_Source__c = 'AI_Agent'`와 같은 감사용(Audit) 필드를 명시하는 것이 운영 관리에 유리합니다.

> Local PC 환경(Claude Code CLI 연동 등)에서 테스트한 코드를 운영 환경에 배포할 때는 서버 사이드(K8s, AWS ECS 등) 상에서 상시 가동되는 Node.js Daemon으로 패키징하고, Pub/Sub API Replay ID 관리 로직을 추가해야 네트워크 끊김 시 이벤트 누락을 방지할 수 있습니다.
{: .prompt-warning }

---

## 5. 핵심 요약 체크리스트

실제 조직 내에 이 아키텍처를 도입하고자 할 때 검토해야 할 5가지 체크리스트입니다.

- [ ] **Slack Socket Mode 구성**: 인바운드 웹훅 URL 노출 없이 보안을 유지하며 메시지 이벤트를 수신할 수 있는가?
- [ ] **Session Store 구축**: Redis 등을 활용하여 서버 장애 시에도 Slack Thread - AI Session 매핑이 유지되는가?
- [ ] **Platform Event 및 Flow 설계**: Salesforce 내 담당자 할당 조건이 명확하며, 이벤트 발행 가버너 리밋을 유념했는가?
- [ ] **Pub/Sub API Stream Replay 처리**: 네트워크 재연결 시 `ReplayID`를 기준으로 미수신 이벤트를 재처리(Replay)할 수 있는 구조인가?
- [ ] **권한 및 감사(Audit) 세팅**: AI 에이전트 전용 Salesforce 프로필/권한 집합(Permission Set)이 최소 권한으로 설정되어 있는가?

Salesforce의 **Hosted MCP Servers**와 **Pub/Sub API**를 결합하면 단순 내부 상담 수준에 머물던 AI를 실제 비즈니스 프로세스를 주도적으로 이끄는 **"에이전틱 워크플로우(Agentic Workflow)"** 단계로 끌어올릴 수 있습니다. 기존에 수동으로 이루어지던 이메일/메신저 확인 및 데이터 입력 반복 작업을 줄이고, 업무 전달 과정을 자동화하는 시스템 아키텍처 구축 시 본 가이드를 적극 참고해 보시기 바랍니다.
