---
title: "엔터프라이즈 AI 에이전트 아키텍처: Salesforce Agentforce와 RAG 기반 실무 설계 - AI & Agent Engineering #1"
description: "단순 챗봇을 넘어 자율 추론 엔진(Reasoning Engine), Einstein Trust Layer, Apex Action을 결합한 엔터프라이즈 Agentforce 아키텍처 실무 구축 가이드를 다룹니다."
date: 2027-01-02 13:53:17 +0900
categories: ["IT & Cloud", "AI & Architecture"]
tags: ["agentforce", "ai-agent", "rag", "llm", "enterprise-ai"]
mermaid: true
toc: true
---

고객 지원 센터 인입 건을 줄이기 위해 기존 Einstein Bots(룰 기반)나 단순 OpenAI API 연동 챗봇을 도입했던 기업들이 공통적으로 마주하는 벽이 있습니다. 

사용자가 조금만 문맥을 비틀어 질문해도 "이해하지 못했습니다"를 반복하거나, 외부 LLM과 단순 연동한 탓에 고객의 결제 정보나 주민번호(PII)가 외부 모델 학습 풀로 유출될 위험에 노출되는 문제입니다. 더 심각한 것은 LLM이 그럴듯하게 답변을 생성(Hallucination)했으나, 정작 CRM 시스템 내부에서 주문 취소나 환불 같은 실제 비즈니스 트랜잭션은 단 하나도 처리하지 못해 결국 상담원이 재작업을 해야 한다는 점입니다.

엔터프라이즈 환경에서 필요한 것은 '말을 잘하는 챗봇'이 아니라, **기업 데이터 보안 경계 내에서 의도를 추론하고 비즈니스 액션(Action)까지 안전하게 완결하는 자율형 AI 에이전트**입니다. Salesforce Agentforce(구 Einstein 1 Studio 기반 에이전트)의 아키텍처와 RAG(검색 증강 생성) 패턴을 실무 관점에서 어떻게 설계해야 하는지 구체적으로 살펴보겠습니다.

---

## 1. 단순 챗봇 vs 자율형 AI 에이전트(Agentforce)의 아키텍처 차이

기존 챗봇은 사용자의 입력을 정해진 트리(Tree) 구조나 정규식, Intent 분류 모델에 매핑하는 방식이었습니다. 반면 Agentforce는 대규모 언어 모델을 **추론 엔진(Reasoning Engine)**으로 사용하며, 'Topic'과 'Action'이라는 빌딩 블록을 동적으로 조합해 실행 계획(Plan)을 수립합니다.

```mermaid
flowchart TB
    subgraph Client["고객 채널 (Web / Mobile / Slack)"]
        UserQuery["고객 발화: '어제 주문한 건 배송지 변경해 줘'"]
    end

    subgraph AgentforceCore["Agentforce Reasoning Engine"]
        TopicClassifier["1. Topic 분류 (Order Management Topic)"]
        Planner["2. 추론 및 실행 계획 수립 (ReAct Pattern)"]
        ActionResolver["3. Action 매핑 (Apex / Flow / Prompt)"]
    end

    subgraph TrustLayer["Einstein 1 Trust Layer"]
        DataMasking["데이터 마스킹 (PII 보호)"]
        Grounding["Data Cloud Vector Search (RAG)"]
        ZeroRetention["Zero Retention & Toxicity 감지"]
    end

    subgraph CoreCRM["Enterprise Platform"]
        ApexAction["Apex Action (@InvocableMethod)"]
        FlowEngine["Autolaunched Flow"]
        DB[(Salesforce DB)]
    end

    UserQuery --> TopicClassifier
    TopicClassifier --> Planner
    Planner <--> TrustLayer
    Planner --> ActionResolver
    ActionResolver --> ApexAction
    ActionResolver --> FlowEngine
    ApexAction --> DB
    FlowEngine --> DB
```

### 핵심 구성 요소
- **Topic(주제)**: 에이전트가 담당할 도메인 경계입니다. 예컨대 '주문 관리', '기술 지원', '결제 문의' 등으로 나누며, 에이전트가 어떤 범위 내에서 동작해야 하는지 지침(Instruction)을 정의합니다.
- **Action(액션)**: 추론 엔진이 호출할 수 있는 구체적인 도구(Tool)입니다. Apex 클래스, Flow, Prompt Template 등이 액션으로 등록됩니다.
- **Reasoning Engine(추론 엔진)**: LLM이 사용자의 요구사항을 분석하고, 필요한 데이터가 무엇인지 판단한 뒤 적절한 액션을 호출하고 결과를 받아 최종 답변을 구성하는 **ReAct(Reasoning + Acting)** 루프를 제어합니다.

---

## 2. Einstein Trust Layer: 데이터 보안과 제로 리텐션(Zero Retention)

엔터프라이즈에서 퍼블릭 LLM을 쓸 때 가장 치명적인 문제는 컴플라이언스 위반입니다. Agentforce 아키텍처의 중심에는 **Einstein Trust Layer**가 위치하며, 프롬프트가 LLM으로 전송되기 전과 후에 필수 보안 필터링을 수행합니다.

1. **데이터 마스킹(Data Masking)**: 프롬프트에 포함된 계좌번호, 이메일, 전화번호 등 개인 식별 정보(PII)를 실시간으로 가명화(Tokenization)합니다.
2. **컨텍스트 그라운딩(Context Grounding)**: Data Cloud의 벡터 검색(Vector Database)을 거쳐 정형/비정형 CRM 데이터를 안전하게 인출하여 프롬프트에 주입(RAG)합니다.
3. **Zero Retention 협약**: 모델 제공자(OpenAI, Anthropic 등)와 엔터프라이즈 계약을 통해, 전송된 데이터가 LLM 공급자의 서버에 영구 저장되거나 모델 재학습에 일절 사용되지 않음을 보장합니다.
4. **유해성 점검(Toxicity Detection) 및 Hallucination 감사 로그**: 생성된 결과물의 유해도 점수를 매기고, 어떤 CRM 데이터를 기반으로 추론했는지 Audit Trail을 남깁니다.

> Trust Layer를 통과하더라도 Apex Action에서 SOQL을 직접 호출할 때 `WITH USER_MODE`를 생략하면 해당 사용자의 FLS(Field Level Security) 및 공유 규칙(Sharing Rules)이 무시될 수 있습니다. AI Action 코드베이스에는 반드시 엄격한 권한 제어가 수반되어야 합니다.
{: .prompt-warning }

---

## 3. 에이전트용 Action 설계: Bad vs Good 실무 코드 대조

추론 엔진이 트리거하는 Action은 LLM에게 파라미터를 입력받고 결과를 돌려주는 API 인터페이스 역할을 합니다. 실무에서 가장 흔히 발생하는 안티 패턴은 **입출력 명세를 모호하게 작성하거나, LLM의 요청에 무제한 DML을 열어두는 구조**입니다.

### 안티 패턴: 모호한 파라미터와 트랜잭션 위험을 방치한 Apex

```java
// BAD: LLM이 파라미터 용도를 파악하기 어렵고, DML 예외 처리가 전무함
public with sharing class BadOrderAction {
    
    @InvocableMethod(label='Update Order' description='주문을 수정합니다.')
    public static List<String> execute(List<String> inputData) {
        // [안티 패턴 1] 단일 String 리스트로 받아 JSON 파싱 시도 (LLM 환각 시 파싱 에러 발생)
        // [안티 패턴 2] 인자 설명(Description)이 없어 LLM이 어떤 값을 넣어야 할지 모름
        String orderId = inputData[0];
        
        Order ord = [SELECT Id, Status FROM Order WHERE Id = :orderId LIMIT 1];
        ord.Status = 'Cancelled';
        
        // [안티 패턴 3] Governor Limits 및 트랜잭션 롤백 대책 부재
        update ord; 
        
        return new List<String>{'Success'};
    }
}
```

### 베스트 프랙티스: 엄격한 타입 정의와 Self-Describing 스키마

에이전트 추론 엔진은 메서드와 필드의 `description` 메타데이터를 프롬프트로 소비하여 파라미터를 매핑합니다. 따라서 **세부적인 주석과 유효성 검증, 안전한 리턴 타입**이 필수적입니다.

```java
/**
 * @description 에이전트가 고객의 주문 배송지를 변경할 때 호출하는 Invocable Action
 */
public with sharing class OrderAddressUpdateAction {

    // 1. LLM이 이해하기 쉬운 명확한 Wrapper 클래스 정의
    public class Request {
        @InvocableVariable(
            label='Order Record ID' 
            description='18자리 Salesforce Order Record ID (예: 801xxxxxxxxxxxxAAA)' 
            required=true
        )
        public Id orderId;

        @InvocableVariable(
            label='New Shipping Street' 
            description='고객이 요청한 새로운 도로명/지번 주소' 
            required=true
        )
        public String newStreet;

        @InvocableVariable(
            label='New Postal Code' 
            description='5자리 우편번호' 
            required=false
        )
        public String postalCode;
    }

    public class Response {
        @InvocableVariable(label='Is Success')
        public Boolean isSuccess;

        @InvocableVariable(label='Message')
        public String message;

        @InvocableVariable(label='Updated Order Number')
        public String orderNumber;
    }

    @InvocableMethod(
        label='Update Order Shipping Address' 
        description='주문의 배송지 주소를 변경합니다. 주문 상태가 Activated(활성) 이전인 Draft 상태에서만 변경이 허용됩니다.'
    )
    public static List<Response> execute(List<Request> requests) {
        List<Response> responses = new List<Response>();

        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        // Governor Limits 대비: Invocable은 항상 Bulk 요청(List) 구조로 수신됨
        Set<Id> orderIds = new Set<Id>();
        for (Request req : requests) {
            if (req.orderId != null) {
                orderIds.add(req.orderId);
            }
        }

        // USER_MODE 적용을 통한 FLS 및 Sharing Rules 보장
        Map<Id, Order> orderMap = new Map<Id, Order>([
            SELECT Id, OrderNumber, Status, ShippingStreet, ShippingPostalCode
            FROM Order
            WHERE Id IN :orderIds
            WITH USER_MODE
        ]);

        Savepoint sp = Database.setSavepoint();

        try {
            List<Order> ordersToUpdate = new List<Order>();

            for (Request req : requests) {
                Response res = new Response();
                Order targetOrder = orderMap.get(req.orderId);

                // 비즈니스 밸리데이션: 이미 배송 중이거나 완료된 주문 변경 차단
                if (targetOrder == null) {
                    res.isSuccess = false;
                    res.message = '해당 주문을 찾을 수 없습니다.';
                } else if (targetOrder.Status == 'Activated' || targetOrder.Status == 'Shipped') {
                    res.isSuccess = false;
                    res.message = '이미 배송 준비 중이거나 출고된 주문은 에이전트가 주소를 변경할 수 없습니다. 상담원 연결이 필요합니다.';
                    res.orderNumber = targetOrder.OrderNumber;
                } else {
                    targetOrder.ShippingStreet = req.newStreet;
                    if (String.isNotBlank(req.postalCode)) {
                        targetOrder.ShippingPostalCode = req.postalCode;
                    }
                    ordersToUpdate.add(targetOrder);

                    res.isSuccess = true;
                    res.message = '배송지 주소가 성공적으로 변경되었습니다.';
                    res.orderNumber = targetOrder.OrderNumber;
                }
                responses.add(res);
            }

            if (!ordersToUpdate.isEmpty()) {
                Database.update(ordersToUpdate, AccessLevel.USER_MODE);
            }

        } catch (Exception ex) {
            Database.rollback(sp);
            // 에러 발생 시에도 빈 응답을 던지지 않고 LLM이 상황을 파악할 수 있는 에러 응답 반환
            responses.clear();
            for (Request req : requests) {
                Response errRes = new Response();
                errRes.isSuccess = false;
                errRes.message = '시스템 오류로 주소 변경에 실패했습니다: ' + ex.getMessage();
                responses.add(errRes);
            }
        }

        return responses;
    }
}
```

### 코드 주요 포인트
1. **`@InvocableVariable`의 `description` 상세화**: Reasoning Engine은 이 설명을 읽고 고객 발화 중 어떤 토큰을 `newStreet`에 매핑할지 결정합니다. 설명이 부실하면 파라미터 누락이 빈번해집니다.
2. **명시적 거부(Graceful Degradation)**: `targetOrder.Status == 'Shipped'` 조건처럼, 처리할 수 없는 비즈니스 조건에 직면했을 때 예외를 터뜨리지 않고 `res.isSuccess = false`와 함께 사유를 LLM에게 반환합니다. 이를 통해 LLM은 "배송이 시작되어 직접 변경이 어렵습니다. 전담 상담원에게 전달해 드릴까요?"라는 자연스러운 대안을 제시하게 됩니다.
3. **`AccessLevel.USER_MODE` 강제**: AI 에이전트가 로그인한 Context 사용자의 CRUD/FLS 권한을 위반하지 않도록 방어합니다.

---

## 4. RAG 및 Prompt Template 최적화: 환각(Hallucination) 억제

Agentforce 내 Prompt Builder에서 CRM 데이터를 참조할 때는 무조건 많은 필드를 밀어 넣는 것이 능사가 아닙니다. 컨텍스트 윈도우가 오염되면 LLM은 엉뚱한 필드 값을 정답으로 착각합니다.

### 그라운딩(Grounding) 설계 원칙
- **필드 최소화**: `Contact` 객체를 참조할 때 고객의 단순 문의 대응이라면 이름, 고객 등급, 최근 구매 내역 요약 필드만 주입하고 민감 데이터나 불필요한 시스템 감사 필드는 제외합니다.
- **Data Cloud Search Index 활용**: 비정형 지식(Knowledge Base PDF 등)은 Data Cloud의 Hybrid Search(키워드 BM25 + 벡터 시맨틱 검색)를 통해 상위 청크 3~5개만 발췌하여 프롬프트의 Context 영역에 주입합니다.

```markdown
<!-- Prompt Template 실무 작성 예시 -->
You are a professional customer support agent for Enterprise Co.
Answer the customer's question based strictly on the provided Grounding Context below.

[Context]
Customer Name: {!$Input:Contact.Name}
Tier: {!$Input:Contact.Customer_Tier__c}
Recent Knowledge Articles: {!$Grounding:Knowledge_Chunk_Vector}

[Instructions]
1. If the answer cannot be found directly in [Context], state clearly: "해당 정보는 확인되지 않습니다. 상담원에게 문의해 주세요."
2. Do NOT invent policies, numbers, or dates not explicitly stated in [Context].
3. Maintain an empathetic, professional business tone (한국어 존칭 존중).
```

---

## 5. 실무 거버넌스 및 운영 체크리스트

AI 에이전트는 기존 Apex 트리거보다 런타임 예측 가능성이 떨어집니다. 따라서 배포 전 다음 거버넌스 한계치와 모니터링 체계를 확보해야 합니다.

| 영역 | 점검 항목 | 실무 권장 기준 |
| :--- | :--- | :--- |
| **Governor Limits** | Apex Action 실행 시간 | 외부 HTTP Callout 포함 시 타임아웃 10초 이내 엄수 (Agent 세션 타임아웃 방지) |
| **API Limits** | LLM 토큰 소모량 | 프롬프트 당 최대 4,000 토큰 이내로 Grounding 데이터 슬라이싱 |
| **Fallback** | Action 실패 시 라우팅 | 2회 연속 액션 실패 또는 의도 파악 불가 시 Omni-Channel 상담원 자동 이관 |
| **Security** | 권한 분리 | Agent 실행 유저는 전용 Integration User Profile(최소 권한) 부여 |

> **실무 팁 (Prompt Evaluation)**  
> 에이전트를 프로덕션에 배포하기 전에 최소 100건의 과거 실제 상담 인입 케이스(골든 데이터셋)를 구축하세요. Salesforce Einstein Studio의 평가(Evaluation) 툴 또는 커스텀 Apex 테스트 러너를 통해 **지시 준수율(Instruction Following Rate)**과 **Action 정확도(Tool Call Accuracy)**가 95% 이상 나오는지 회귀 테스트를 거쳐야 배포 후 발생하는 트랜잭션 오류를 막을 수 있습니다.
{: .prompt-tip }

---

## 6. 요약

Agentforce를 필두로 한 차세대 CRM AI 아키텍처는 프롬프트 엔지니어링만을 의미하지 않습니다.

1. **Reasoning Engine**을 이해하고, 모호한 자연어를 정형화된 비즈니스 트랜잭션으로 변환하는 **명확한 Invocable Action 인터페이스**를 구축해야 합니다.
2. **Einstein Trust Layer**와 **USER_MODE** 데이터베이스 접근을 통해 엔터프라이즈 보안 및 컴플라이언스를 보장해야 합니다.
3. RAG 파이프라인에서 컨텍스트 노이즈를 제거하고, 명시적 실패 처리(Graceful Degradation)를 구현해야 신뢰할 수 있는 에이전트 시스템이 완성됩니다.

<!-- automation-meta: {"track_key": "b", "track": "Track B (커리큘럼 시리즈 - AI & Agent Engineering #1)", "source_url": null, "curriculum_id": "it-ai-01"} -->
