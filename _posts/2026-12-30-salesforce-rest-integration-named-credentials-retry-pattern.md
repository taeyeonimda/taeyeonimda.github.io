---
title: "안전하고 견고한 Salesforce 외부 시스템 연동: Named Credentials, Callout 제한 및 비동기 재시도 아키텍처 - Salesforce 아키텍처 & 통합(Integration) #2"
description: "Salesforce 외부 연동 시 필수로 알아야 할 Named Credentials 설정, DML 후 Callout 순서 충돌 해결법, 120초 타임아웃 대응 및 Platform Event 기반 자동 재시도 아키텍처를 다룹니다."
date: 2026-12-30 13:58:29 +0900
categories: ["Salesforce", "Integration"]
tags: ["integration", "named-credentials", "rest-api", "callout", "platform-events"]
mermaid: true
toc: true
---

ERP, 결제 게이트웨이, 레거시 시스템과 Salesforce를 연동할 때 개발자를 가장 괴롭히는 에러가 있습니다. 샌드박스에서 단건 테스트를 할 때는 정상 동작하던 코드가 운영 환경에 올라가는 순간 터져 나오는 에러입니다.

```text
System.CalloutException: You have uncommitted work pending. Please commit or rollback before calling out.
```

여기에 외부 시스템 장애로 인한 지연(Timeout)이 겹치면 Salesforce의 동시 실행 스레드가 고갈되어 전체 조직(Org)의 사용자 트랜잭션이 마비되는 현상까지 발생합니다. 

단순히 `Http` 객체를 생성해 `send()` 메서드를 호출하는 수준의 코드는 운영 환경의 불확실성을 견뎌내지 못합니다. 이 글에서는 하드코딩 없는 안전한 인증 관리부터 트랜잭션 분리 패턴, 그리고 장애 발생 시 유실 없는 자동 재시도(Retry) 파이프라인 구축까지 실무 중심의 해결책을 정리합니다.

---

## 1. 하드코딩 없는 안전한 인증: Named Credentials 2세대

실무 레거시 코드를 열어보면 Custom Setting이나 Custom Metadata에 API Endpoint, Client ID, Client Secret을 넣어두고 Apex 코드 안에서 매번 헤더에 담아 전송하는 방식을 자주 보게 됩니다. 심지어 Refresh Token 갱신 로직을 Apex로 직접 구현해 예외 처리하느라 수백 줄의 코드를 낭비하기도 합니다.

이 방식은 토큰 갱신 실패 시 락(Lock) 경합을 유발하며, 보안 감사(Security Review)에서도 즉각 취약점으로 지적됩니다. 최신 Salesforce에서는 **External Credentials**와 **Named Credentials**(2세대) 조합을 사용해 인증 책임을 플랫폼 엔진에 전적으로 위임해야 합니다.

```mermaid
flowchart LR
    A["Apex Code<br/>(callout:ERP_Named_Cred)"] --> B["Named Credential<br/>(ERP_Named_Cred)"]
    B --> C["External Credential<br/>(ERP_OAuth_Cred)"]
    C --> D["Principal / Auth Provider<br/>(OAuth 2.0 Client Credentials)"]
    D --> E["외부 시스템 (ERP / Gateway)<br/>자동 토큰 발급 & 통신"]
```

### 2세대 구조의 핵심 장점
1. **Apex 코드의 극단적 단순화**: URL과 토큰 생성 코드가 사라지고, 엔드포인트에 `callout:이름` 형태만 명시하면 플랫폼이 자동으로 `Authorization: Bearer <token>` 헤더를 주입합니다.
2. **권한 분리**: Permission Set 단위로 External Credential Principal에 대한 접근 권한을 매핑하므로, 특정 사용자/프로파일만 안전하게 외부 API를 호출하도록 통제할 수 있습니다.
3. **토큰 라이프사이클 자동화**: 토큰 만료 시 Salesforce 인프라 레벨에서 자동으로 갱신(Refresh) 후 재시도하므로 Apex에서 만료 감지 코드를 작성할 필요가 없습니다.

---

## 2. 'Uncommitted Work Pending'의 실체와 트랜잭션 분리 패턴

### 왜 이 에러가 발생하는가?
Salesforce는 **ACID 트랜잭션의 원자성을 보장하기 위해, 트랜잭션 내에서 DML이 단 1건이라도 실행된 상태에서는 HTTP Callout을 차단**합니다. 외부 시스템 호출은 네트워크 지연 등으로 언제든 실패하거나 지연될 수 있습니다. 만약 DML을 먼저 수행하고 Callout을 대기하는 동안 외부 시스템이 응답하지 않으면, 데이터베이스 커밋 락이 길게 유지되어 다른 트랜잭션을 블로킹하기 때문입니다.

### 안티 패턴 (Bad Case)
아래는 주문 레코드를 데이터베이스에 먼저 저장(`insert`)한 뒤 외부 ERP에 주문 생성 API를 쏘는 전형적인 안티 패턴입니다.

```apex
// [BAD CASE] DML 후 Callout을 시도하여 런타임 에러 발생
public class OrderServiceBad {
    public static void processOrder(Order__c ord) {
        // 1. DML 수행 (트랜잭션에 미커밋 데이터 생성)
        insert ord; 

        // 2. 외부 시스템 Callout 시도 -> System.CalloutException 발생!
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:ERP_Endpoint/orders');
        req.setMethod('POST');
        req.setBody(JSON.serialize(ord));

        Http http = new Http();
        HttpResponse res = http.send(req); // 런타임 Crash
    }
}
```

### 베스트 프랙티스 (Good Case): Callout First or Queueable 분리

해결책은 크게 두 가지입니다. 
1. **동기식 순서 변경**: 외부 호출을 먼저 수행하고, 정상 응답을 받은 뒤 Salesforce 내부 DML을 실행합니다.
2. **비동기 큐 분리**: 화면 반응성을 해치지 않고 백그라운드로 안전하게 격리하기 위해 `Queueable`을 활용합니다.

```apex
// [GOOD CASE] Queueable 인터페이스를 통한 DML과 Callout의 물리적 트랜잭션 격리
public class OrderSyncQueueable implements Queueable, Database.AllowsCallouts {
    private Id orderId;

    public OrderSyncQueueable(Id orderId) {
        this.orderId = orderId;
    }

    public void execute(QueueableContext context) {
        // 1. 필요한 데이터 조회 (Read-only)
        Order__c ord = [SELECT Id, OrderNumber__c, Amount__c FROM Order__c WHERE Id = :orderId LIMIT 1];

        // 2. 외부 연동 Callout 먼저 수행 (DML이 없으므로 안전)
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:ERP_Endpoint/orders');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(new Map<String, Object>{
            'sfId' => ord.Id,
            'amount' => ord.Amount__c
        }));

        Http http = new Http();
        HttpResponse res = http.send(req);

        // 3. Callout 완료 후 비로소 DML 수행
        if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            ord.ERP_Sync_Status__c = 'Success';
            ord.ERP_Order_Number__c = res.getBody();
        } else {
            ord.ERP_Sync_Status__c = 'Failed';
        }
        update ord; // Callout 이후 커밋이므로 안전함
    }
}
```

> Trigger 내부에서 외부 연동이 필요한 경우, 트리거 안에서 직접 Callout을 호출하는 것은 불가능합니다. 위와 같이 `System.enqueueJob(new OrderSyncQueueable(recordId))` 형태로 트랜잭션을 완전히 격리시켜 호출해야 합니다.
{: .prompt-tip }

---

## 3. Callout 제한사항과 동시성 고갈(Concurrency) 방어

운영 환경에서 연동 시스템 장애가 발생했을 때 Salesforce 내부까지 함께 다운되는 가장 흔한 원인은 **동시 긴 요청(Concurrent Long-Running Requests) 제한** 초과입니다.

### 실무에서 반드시 기억해야 할 Governor Limits
- **최대 Callout 타임아웃**: 기본값 10초, 코드로 최대 연장 가능한 한도는 **120초** (`req.setTimeout(120000)`).
- **트랜잭션당 최대 Callout 횟수**: 동기/비동기 모두 **100회**.
- **동시 긴 요청 제한**: 5초 이상 지속되는 Callout 요청이 조직 전체에서 **동시에 10개**를 초과하면, 이후 유입되는 모든 트랜잭션이 거부되며 사용자 화면에 시스템 에러가 발생합니다.

### 타임아웃 설정 전략
외부 시스템이 지연된다고 해서 무작정 타임아웃을 120초로 길게 늘리는 것은 최악의 안티 패턴입니다. 스레드가 120초 동안 물려 있으면 순식간에 조직 전체의 가용 커넥션 풀이 고갈됩니다.

```apex
HttpRequest req = new HttpRequest();
req.setEndpoint('callout:Payment_Gateway/charge');
req.setMethod('POST');

// 결제/주문 시스템 등 빠른 응답이 보장되어야 하는 API는 
// 타임아웃을 10~15초 내외로 타이트하게 제한하고 Fail-Fast로 빠져나와 재시도 큐로 넘겨야 합니다.
req.setTimeout(15000); 
```

> 5초 이상 걸리는 대규모 배치 Callout이나 보고서성 API 호출은 사용자 인터랙션(동기 Apex)에서 절대 호출하지 마세요. 반드시 `Queueable`이나 `Batch Apex`로 오프로딩해야 서비스 마비를 피할 수 있습니다.
{: .prompt-warning }

---

## 4. Platform Event 기반의 장애 복구 및 재시도(Retry) 아키텍처

네트워크 순단이나 일시적인 외부 시스템 503 오류가 발생할 때마다 사용자 화면에 에러를 뱉거나 데이터를 유실해서는 안 됩니다. 실패한 요청을 안전하게 저장하고 지수 백오프(Exponential Backoff) 형태로 다시 시도할 수 있는 이벤트 기반 아키텍처(Event-Driven Architecture)를 구축해야 합니다.

### 장애 복구 아키텍처 흐름

```mermaid
sequenceDiagram
    autonumber
    actor User as 사용자 / 배치
    participant SF as Apex Service
    participant PE as Platform Event (Retry Bus)
    participant Sub as Event Trigger Sub
    participant ERP as 외부 ERP 시스템

    User->>SF: 데이터 처리 및 Callout 요청
    SF->>ERP: HTTP Callout 전송
    ERP--xSF: 503 Service Unavailable / Timeout
    Note over SF: DML 롤백 방지 및 재시도 이벤트 발행
    SF->>PE: Integration_Retry__e 이벤트 발행 (Payload, RetryCount=1)
    PE->>Sub: 트리거 자동 비동기 기동 (별도 트랜잭션)
    Note over Sub: 즉시 재시도 또는 대기 후 Callout
    Sub->>ERP: HTTP Callout 재시도
    ERP-->>Sub: 200 OK (성공 처리)
```

### 1단계: Retry용 Platform Event 정의
Salesforce Setup에서 `Integration_Retry__e` Platform Event를 생성하고 다음 필드를 추가합니다.
- `Payload__c` (Long Text Area 131,072) : 요청 본문 JSON
- `Target_Endpoint__c` (Text 255) : 대상 Named Credential 엔드포인트
- `Retry_Count__c` (Number 2, 0) : 현재 시도 횟수
- `Record_Id__c` (Text 18) : 원본 레코드 ID

### 2단계: 실패 시 Event 발행 및 재시도 Consumer 구현

```apex
// [재시도 Consumer Trigger] Integration_Retry__e 구독
trigger IntegrationRetryTrigger on Integration_Retry__e (after insert) {
    List<Integration_Retry__e> retriesToExecute = new List<Integration_Retry__e>();

    for (Integration_Retry__e event : Trigger.new) {
        // 최대 재시도 횟수 제한 (예: 3회)
        if (event.Retry_Count__c <= 3) {
            retriesToExecute.add(event);
        } else {
            // 3회 이상 실패 시 관리자 알림 또는 Dead Letter Queue(Custom Object)에 저장
            IntegrationErrorLogger.logDeadLetter(event);
        }
    }

    if (!retriesToExecute.isEmpty()) {
        // 비동기 Queueable로 위임하여 Callout 수행
        System.enqueueJob(new RetryDispatcherQueueable(retriesToExecute));
    }
}
```

```apex
// [비동기 재시도 처리기]
public class RetryDispatcherQueueable implements Queueable, Database.AllowsCallouts {
    private List<Integration_Retry__e> events;

    public RetryDispatcherQueueable(List<Integration_Retry__e> events) {
        this.events = events;
    }

    public void execute(QueueableContext context) {
        List<Integration_Retry__e> nextRetries = new List<Integration_Retry__e>();

        for (Integration_Retry__e ev : events) {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(ev.Target_Endpoint__c);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json');
            req.setBody(ev.Payload__c);
            req.setTimeout(20000);

            try {
                Http http = new Http();
                HttpResponse res = http.send(req);

                if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
                    // 성공 시 후속 비즈니스 로직 처리
                    OrderService.markSynced(ev.Record_Id__c);
                } else {
                    // 서버 오류(5xx 등) 시 횟수를 증가시켜 다음 재시도 이벤트 발행
                    nextRetries.add(new Integration_Retry__e(
                        Payload__c = ev.Payload__c,
                        Target_Endpoint__c = ev.Target_Endpoint__c,
                        Retry_Count__c = ev.Retry_Count__c + 1,
                        Record_Id__c = ev.Record_Id__c
                    ));
                }
            } catch (Exception e) {
                // 타임아웃 및 네트워크 순단 예외 발생 시 재시도 목록에 추가
                nextRetries.add(new Integration_Retry__e(
                    Payload__c = ev.Payload__c,
                    Target_Endpoint__c = ev.Target_Endpoint__c,
                    Retry_Count__c = ev.Retry_Count__c + 1,
                    Record_Id__c = ev.Record_Id__c
                ));
            }
        }

        // 실패 건들에 대해 지연 재발행
        if (!nextRetries.isEmpty()) {
            EventBus.publish(nextRetries);
        }
    }
}
```

Platform Event를 활용하면 메인 비즈니스 트랜잭션이 실패하거나 롤백되는 상황에서도 `EventBus.publish()`의 발행 옵션에 따라 안전하게 실패 이벤트를 브로커에 남길 수 있습니다. 이는 외부 시스템의 일시적 장애가 전체 Salesforce 비즈니스 프로세스를 중단시키지 않도록 보호하는 핵심적인 격리벽 역할을 합니다.

---

## 5. 실무 연동 아키텍처 체크리스트

실제 운영 프로젝트에 API 연동 코드를 배포하기 전, 코드 리뷰 단계에서 다음 항목을 반드시 점검하세요.

| 점검 영역 | 점검 세부 항목 | 위험도 |
| :--- | :--- | :--- |
| **인증 관리** | Endpoint와 토큰 발급 로직이 하드코딩되지 않고 `Named Credential`을 사용했는가? | 높음 (보안) |
| **트랜잭션 순서** | 단일 트랜잭션 내에서 `DML` 호출이 `Http.send()`보다 먼저 실행되는 코드가 없는가? | 치명적 (에러 발생) |
| **타임아웃 방어** | 불필요하게 120초 전체를 잡지 않고 API 특성에 맞게 타임아웃(10~20초)을 설정했는가? | 높음 (동시성 고갈) |
| **재시도 한계 설정** | 재시도 시 무한 루프에 빠지지 않도록 Max Retry Count(예: 3회) 한계가 명시되었는가? | 치명적 (Limit 고갈) |
| **벌크 처리 검증** | 트리거 내에서 반복문(`for`) 안에서 Callout을 호출하는 코드가 원천 차단되었는가? | 치명적 (Governor Limit) |

---

## 마치며

Salesforce 통합(Integration) 개발은 단순히 외부 API의 200 OK를 받아내는 데 그치지 않습니다. 외부 시스템이 언제든 느려지거나 다운될 수 있다는 전제하에, 멀티테넌트 리소스 제한을 침범하지 않고 안전하게 실패를 격리·복구하는 구조를 짜는 것이 핵심입니다.

Named Credentials를 통해 인증 및 토큰 라이프사이클 책임을 플랫폼에 넘기고, Queueable과 Platform Event를 조합해 트랜잭션 분리와 자동 재시도 파이프라인을 구축해 두면 예기치 않은 시스템 장애 앞에서도 흔들리지 않는 견고한 아키텍처를 완성할 수 있습니다.

<!-- automation-meta: {"track_key": "b", "track": "Track B (커리큘럼 시리즈 - Salesforce 아키텍처 & 통합(Integration) #2)", "source_url": null, "curriculum_id": "sf-arch-02"} -->
