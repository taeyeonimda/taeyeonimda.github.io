---
title: "Record-Triggered Flow vs Apex Trigger: 엔터프라이즈 프로젝트에서의 아키텍처 의사결정 기준 - Salesforce 아키텍처 & 통합 #1"
description: "Salesforce 엔터프라이즈 프로젝트에서 Record-Triggered Flow와 Apex Trigger 중 어떤 것을 선택해야 할까? 실행 순서, 성능 한계, 버전 관리 및 하이브리드 설계 패턴을 실무 관점에서 철저히 비교한다."
date: 2026-12-29 14:57:21 +0900
categories: ["Salesforce", "Architecture"]
tags: ["flow", "apex-trigger", "architecture", "order-of-execution", "salesforce", "enterprise"]
mermaid: true
toc: true
---

엔터프라이즈 규모의 Salesforce 프로젝트를 진행하다 보면 늘 마주하는 논쟁이 있다. "이 비즈니스 로직을 Flow로 구현해야 할까, 아니면 Apex Trigger로 구현해야 할까?" 

초기 구축 단계에서는 빠른 개발 속도와 시각적인 가시성 때문에 Low-Code(Flow)를 전면 도입했다가, 대량 데이터(Data Load) 적재 시 CPU Time Limit 초과나 복잡하게 얽힌 Flow 간의 실행 순서(Order of Execution) 충돌로 인해 프로젝트 막바지에 곤욕을 치르는 경우가 허다하다. 반대로 단순한 필드 값 갱신까지 무조건 Apex Trigger로 작성하여 유지보수 비용을 불필요하게 높이기도 한다.

이번 포스트에서는 Salesforce 세이브 실행 순서(Save Order of Execution)를 바탕으로 두 기술의 정확한 동작 메커니즘을 짚어보고, 실무에서 마주하는 한계점과 가장 합리적인 하이브리드 아키텍처 의사결정 기준을 제시한다.

---

## 1. Salesforce Save Order of Execution 속에서의 실행 타이밍

Flow와 Apex Trigger를 혼용할 때 가장 먼저 이해해야 하는 것은 Salesforce 엔진이 데이터를 저장할 때 거치는 고유의 실행 순서다. 이 순서를 무시하고 아키텍처를 설계하면 무한 루프나 예기치 않은 데이터 유실을 겪게 된다.

```mermaid
graph TD
    A["저장 요청 (UI / API / DML)"] --> B["시스템 검증 및 전역 제약 조건 확인"]
    B --> C["Before-save Record-Triggered Flow"]
    C --> D["Before Triggers (Apex)"]
    D --> E["사용자 정의 유효성 검사 (Validation Rules)"]
    E --> F["데이터베이스에 레코드 임시 저장 (ID 생성 전)"]
    F --> G["After-save Record-Triggered Flow"]
    G --> H["After Triggers (Apex)"]
    H --> I["Assignment Rules & Workflow Rules"]
    I --> J["Process Builder & 영구 DB Commit"]
```

> Before-save 단계에서는 레코드의 ID가 아직 생성되지 않았으므로 `Trigger.new` 내에서 자신의 필드 값만 가볍게 변경(`SObject.put`)할 때 DML 없이 최적의 성능을 낸다. 외부 시스템 연동이나 자식 레코드 제어는 반드시 After-save 단계에서 처리해야 한다.
{: .prompt-tip }

---

## 2. Low-Code(Flow) 만능주의의 함정과 실무적 한계

Salesforce는 지속적으로 Flow의 성능을 개선하고 기능을 확장하고 있지만, 대규모 엔터프라이즈 환경에서 Flow만 고집할 때 발생하는 명확한 한계점들이 존재한다.

### 복잡한 루프(Loop)와 SOQL/DML 제한
Flow 내부에서 반복문(Loop) 안쪽에 Get Records나 Update Records 요소를 배치하는 안티 패턴은 Governor Limits(SOQL 101, DML 151)를 순식간에 소모시킨다. 시각적으로는 코드가 없어 보여 안전해 보이지만, 대량 데이터 처리(Bulkification) 시점에는 Apex보다 가시성이 떨어져 디버깅이 훨씬 까다롭다.

### CPU Time Limit 및 무한 루프 위험
여러 개의 Record-Triggered Flow가 동일한 객체에 걸려 있을 때, 실행 순서를 제어하기 위해 트리거 오더(Trigger Order) 숫자를 지정할 수 있지만 객체가 수십 개로 늘어나면 전역적인 흐름을 파악하기 힘들어진다. 특히 Flow 내부에서 잘못된 조건 분기로 인해 Update Records가 다시 자기 자신을 트리거하는 상황이 발생하면 순식간에 `Maximum CPU time exceeded` 에러를 마주하게 된다.

### Git 버전 관리와 배포(Metadata API)의 난점
Apex 코드는 순수 텍스트(.cls, -meta.xml) 형태이므로 Git을 통한 라인 단위 Diff 비교, 코드 리뷰(Code Review), PR 머지 충돌 해결이 매우 직관적이다. 반면 Flow는 거대한 XML 메타데이터 구조로 저장되기 때문에, 두 개발자가 동시에 동일한 Flow를 수정하고 머지할 때 XML 태그 꼬임 현상으로 인해 배포가 깨지는 일이 빈번하게 발생한다.

---

## 3. 실전 베스트 프랙티스: Flow와 Invocable Apex 하이브리드 아키텍처

그렇다면 현업에서는 어떤 전략을 취해야 할까? 가장 권장되는 실무 패턴은 **"비즈니스 프로세스의 라우팅과 단순 필드 맵핑은 Flow로 처리하고, 복잡한 비즈니스 계산, 대량 컬렉션 가공, 외부 API Callout은 Invocable Apex로 위임"**하는 하이브리드 구조다.

### 안티 패턴 (Bad Case)
* 모든 필드 유효성 검사, 복잡한 문자열 파싱, 외부 시스템 REST 호출을 오직 Flow 내의 여러 Decision 요소와 Custom Action으로만 구현하려는 경우. 가독성이 깨지고 에러 핸들링이 불가능에 가까워진다.

### 베스트 프랙티스 (Good Case: Invocable Apex 결합)
대량의 계정(Account) 일괄 상태 변경 시, 관련 연락처(Contact)들을 안전한 청크 단위로 가공하고 외부 시스템과 통신하는 Invocable Apex 구조를 살펴보자.

```java
public class AccountBatchProcessor {

    public class AccountRequest {
        @InvocableVariable(required=true label='Account ID')
        public Id accountId;
        
        @InvocableVariable(label='Target Status')
        public String targetStatus;
    }

    @InvocableMethod(label='Process Accounts in Bulk' description='Flow에서 전달받은 계정 리스트를 안전하게 일괄 처리합니다.')
    public static void processAccounts(List<AccountRequest> requests) {
        if (requests == null || requests.isEmpty()) return;

        Set<Id> accountIds = new Set<Id>();
        Map<Id, String> statusMap = new Map<Id, String>();

        for (For-Loop 최적화: 대량 데이터 수집)
        for (AccountRequest req : requests) {
            accountIds.add(req.accountId);
            statusMap.put(req.accountId, req.targetStatus);
        }

        List<Account> accountsToUpdate = [
            SELECT Id, Status__c, Description 
            FROM Account 
            WHERE Id IN :accountIds
        ];

        for (Account acc : accountsToUpdate) {
            String newStatus = statusMap.get(acc.Id);
            if (newStatus != null) {
                acc.Status__c = newStatus;
                acc.Description = 'Updated via Invocable Apex at ' + System.now();
            }
        }

        try {
            update accountsToUpdate;
        } catch (DmlException e) {
            // 실무 표준 에러 로깅 처리 (Custom Object 또는 Platform Event 활용)
            System.debug(LoggingLevel.ERROR, 'DML Failed: ' + e.getMessage());
            throw new AuraHandledException('계정 일괄 처리 중 오류가 발생했습니다: ' + e.getMessage());
        }
    }
}
```

> Flow 내부에서 대량의 데이터를 핸들링해야 할 때는 개별 루프 안의 DML/SOQL을 절대 피하고, 위 코드처럼 `@InvocableMethod`를 통해 리스트(List) 단위로 일괄 처리(Bulkification) 구조를 구현해야 Governor Limits를 방어할 수 있다.
{: .prompt-warning }

---

## 4. 실무 아키텍처 의사결정 매트릭스 (Decision Matrix)

프로젝트 요구사항에 따라 어떤 도구를 선택해야 할지 명확한 기준을 세워두면 팀 내 기술 부채를 크게 줄일 수 있다.

| 평가 기준 | Record-Triggered Flow | Apex Trigger | 하이브리드 (Flow + Invocable Apex) |
| :--- | :--- | :--- | :--- |
| **적합한 비즈니스 로직** | 단순 필드 값 할당, 알림 생성, 마스터-디테일 연계 필드 갱신 | 복잡한 트리거 프레임워크 구조가 필요한 대형 프로젝트 | 저수준 라우팅은 Flow, 고도화된 연산 및 외부 연동은 Apex |
| **개발/수정 속도** | 매우 빠름 (Low-Code 친화적) | 보통 (코드 작성 및 단위 테스트 필수) | 빠름 (비즈니스 흐름 조율이 용이함) |
| **대량 데이터(Bulk) 처리** | 주의 필요 (루프 내 DML 유의) | 우수 (철저한 벌크화 패턴 적용 용이) | 우수 (Apex 단에서 리스트 일괄 제어) |
| **버전 관리 및 Git 머지** | 취약 (XML 충돌 빈번) | 우수 (라인 단위 텍스트 비교 가능) | 균형 잡힘 (플로우와 클래스 영역 분리) |
| **단위 테스트(Unit Test)** | 테스트 제약 및 디버깅 한계 존재 | 우수 (Test Class로 90% 이상 커버리지 보장) | 우수 (Apex 영역에 대한 철저한 검증 가능) |

---

## 5. 핵심 요약 체크리스트

프로젝트 아키텍처 리뷰 시 아래 항목들을 점검하자.

1. **단순함 우선**: 간단한 필드 값 변경이나 레코드 생성은 가독성이 좋은 `Before-save Flow`를 적극 활용하고 있다.
2. **대량 처리 검증**: Flow 내부에 SOQL 쿼리나 DML 문이 반복문(Loop) 내부에 포함되어 있지 않음을 확인했다.
3. **복잡성 분리**: 외부 API 호출이나 복잡한 컬렉션 연산이 포함된 로직은 `Invocable Apex`로 분리하여 단위 테스트(Test Class) 커버리지를 확보했다.
4. **배포 안정성**: Git을 이용한 메타데이터 배포 시 Flow XML 충돌을 예방하기 위해 담당 영역을 명확히 나누어 관리하고 있다.

<!-- automation-meta: {"track_key": "b", "track": "Track B (커리큘럼 시리즈 - Salesforce 아키텍처 & 통합(Integration) #1)", "source_url": null, "curriculum_id": "sf-arch-01"} -->
