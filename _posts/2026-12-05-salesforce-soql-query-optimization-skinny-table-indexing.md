---
title: "대용량 데이터(LDV) 환경에서의 SOQL 쿼리 성능 최적화와 Query Plan 분석 실무 - Salesforce Apex 엔터프라이즈 아키텍처 #3"
description: "수백만 건의 대용량 데이터(LDV) 환경에서 발생하는 Non-Selective SOQL 에러를 해결하기 위한 Query Plan 분석법, 인덱스 임계값 기준, 힙 메모리 최적화 실무 패턴을 정리합니다."
date: 2026-12-05 15:02:35 +0900
categories: ["Salesforce", "SOQL & Data"]
tags: ["soql", "ldv", "query-optimization", "selective-query", "salesforce"]
mermaid: true
toc: true
---

개발이나 QA 샌드박스에서는 문제없이 0.1초 만에 돌던 코드가 수백만 건의 데이터가 누적된 운영(Production) 환경에 배포되자마자 멈추는 상황은 대형 프로젝트에서 흔히 발생합니다. 배치 잡(Batch Apex)이나 트리거에서 아래와 같은 런타임 에러를 마주하게 됩니다.

```text
System.QueryException: Non-selective query against large object type (more than 200,000 rows). 
Consider an indexed filter or contact salesforce.com.
```

단순히 `LIMIT`을 걸거나 WHERE 절에 필터를 추가한다고 해서 해결되지 않습니다. Salesforce는 멀티테넌트(Multi-tenant) 아키텍처 위에서 동작하기 때문에, 오라클 기반의 내부 옵티마이저(Force.com Query Optimizer)가 해당 쿼리가 "선택적(Selective)"인지 계산하고, 기준을 통과하지 못하면 풀 테이블 스캔(Full Table Scan)을 원천 차단하기 때문입니다.

대용량 데이터(LDV, Large Data Volume) 환경에서 SOQL이 인덱스를 타지 못하는 근본 원인과 임계값(Threshold), Developer Console의 Query Plan 툴을 읽는 방법, 그리고 실무에서 즉시 적용 가능한 쿼리 최적화 패턴을 살펴봅니다.

---

## 1. Non-Selective Query 에러의 원리와 인덱스 임계값

세일즈포스 오브젝트의 레코드 수가 **20만 건을 초과**하면 LDV(Large Data Volume) 상태로 간주되며, Force.com Query Optimizer의 'Selective Query 규칙'이 강제 적용됩니다. 

옵티마이저는 WHERE 절의 필터가 테이블 전체 레코드 중 얼마만큼의 비율을 걸러내는지(Filter Cardinality)를 계산하여, 특정 임계값(Threshold)을 만족해야만 해당 필드의 인덱스를 사용합니다.

```mermaid
flowchart TD
    A["SOQL 쿼리 실행 요청"] --> B{"오브젝트 총 레코드 수 확인"}
    B -- "20만 건 미만" --> C["풀 테이블 스캔 또는 기본 인덱스 탐색 허용"]
    B -- "20만 건 이상 (LDV)" --> D{"WHERE 필터가 인덱스 필드인가?"}
    D -- "아니오" --> E["System.QueryException: Non-selective query 발생"]
    D -- "예" --> F{"필터 결과 레코드 수가 임계값 이하인가?"}
    F -- "임계값 초과" --> E
    F -- "임계값 이하 (Selective)" --> G["인덱스 레인지 스캔(Index Scan) 수행 성공"]
```

### 인덱스 선택성 임계값 (Selectivity Threshold)

Salesforce의 인덱스는 **표준 인덱스(Standard Index)**와 **커스텀 인덱스(Custom Index)**로 구분되며, 각각 허용되는 결과 레코드 수의 기준선이 다릅니다.

| 인덱스 구분 | 지원 필드 유형 | 인덱스 적용 임계값 (Threshold) |
| :--- | :--- | :--- |
| **Standard Index** | `Id`, `Name`, `OwnerId`, `CreatedDate`, `SystemModstamp`, `RecordTypeId`, Lookup/Master-Detail | 전체 레코드의 **30% 이하** (최대 100만 건 이하) |
| **Custom Index** | Custom Field 중 `External ID` 또는 `Unique`로 지정된 필드 | 전체 레코드의 **10% 이하** (최대 333,333건 이하) |

> 만약 커스텀 오브젝트에 100만 건의 데이터가 있다면, 커스텀 인덱스 필드로 필터링했을 때 결과 레코드가 **10만 건(10%) 이하**로 좁혀져야만 옵티마이저가 인덱스를 탑니다. 10만 1건이 나오는 순간 인덱스를 버리고 풀 스캔을 시도하려다 에러를 발생시킵니다.
{: .prompt-warning }

---

## 2. Developer Console Query Plan 분석법

쿼리가 인덱스를 제대로 타는지 확인하려면 배포 전에 반드시 **Query Plan Tool**로 쿼리 비용(Cost)을 측정해야 합니다.

### Query Plan 활성화 및 실행
1. Developer Console 열기 (`Ctrl + Shift + O` / `Cmd + Shift + O`)
2. 상단 메뉴 `Help` -> `Preferences` 이동
3. `Enable Query Plan` 항목을 **true**로 변경 후 저장
4. 하단 `Query Editor` 탭에 SOQL 입력 후 우측 하단 **[Query Plan]** 버튼 클릭

### 결과 지표 해석하기

Query Plan 창을 띄우면 여러 실행 경로 후보군이 테이블로 노출됩니다.

```text
Query: SELECT Id, Name FROM Contact WHERE Account.Type = 'Customer' AND CreatedDate = THIS_YEAR
```

| Column | 설명 | 확인 기준 |
| :--- | :--- | :--- |
| **Cardinality** | 해당 단계를 거친 후 반환될 예상 레코드 건수 | 적을수록 우수함 |
| **Fields** | 탐색에 사용된 필드 (인덱스 유무 확인) | 인덱스 필드가 잡히는지 확인 |
| **Leading Operation Type** | 실행 방식 (`Index`, `TableScan`, `Other`) | 반드시 **`Index`**여야 안전 |
| **Cost** | 전체 쿼리 비용 계산값 (가장 중요) | **1.0 미만**이어야 프로덕션 통과 가능 |

> **Cost(비용)의 절대 규칙**:
> Query Plan에 잡힌 여러 Operation 중 **가장 낮은 Cost가 1.0 미만**이어야 옵티마이저가 해당 경로를 채택하며 Non-Selective Query 예외를 내지 않습니다. Cost가 1.0을 초과하면 해당 쿼리는 운영 환경에서 언제든 터질 수 있는 시한폭탄입니다.
{: .prompt-danger }

---

## 3. 실무 안티 패턴 vs 인덱스 최적화 패턴

아무리 필드에 External ID를 걸고 인덱스를 생성해 두었어도, SOQL 작성 방식에 따라 옵티마이저가 인덱스를 무시(Index suppression)합니다.

### 1) 부정 연산자(`!=`, `NOT IN`, `EXCLUDES`) 사용

부정 연산자는 인덱스 트리를 탐색할 수 없어 강제로 TableScan을 유발합니다.

```apex
// [BAD] 부정 연산자로 인해 인덱스가 작동하지 않음 (Cost > 1.0)
List<Opportunity> oppList = [
    SELECT Id, StageName 
    FROM Opportunity 
    WHERE StageName != 'Closed Lost' 
      AND CreatedDate = LAST_N_DAYS:30
];

// [GOOD] 긍정형(IN) 집합으로 변경하여 Index Scan 유도
Set<String> activeStages = new Set<String>{
    'Prospecting', 'Qualification', 'Needs Analysis', 
    'Value Proposition', 'Id. Decision Makers', 'Negotiation/Review'
};
List<Opportunity> oppList = [
    SELECT Id, StageName 
    FROM Opportunity 
    WHERE StageName IN :activeStages 
      AND CreatedDate = LAST_N_DAYS:30
];
```

### 2) NULL 비교 (`= null`, `!= null`)

Salesforce 커스텀 인덱스는 기본적으로 `NULL` 값을 인덱스 엔트리에 저장하지 않습니다(B-Tree 인덱스 절약 목적). 따라서 `WHERE Custom_Field__c = null` 또는 `!= null`은 인덱스를 타지 못합니다.

> 꼭 NULL 체크가 필요하다면 Salesforce Support에 케이스를 올려 **Custom Index with Nulls** 설정을 요청하거나, 기본값(예: `'N/A'`, `'NONE'`)을 채워 넣는 데이터 정규화 방식을 적용해야 합니다.
{: .prompt-tip }

### 3) 와일드카드 전방 배치 (`LIKE '%Keyword'`)

문자열 검색 시 앞에 와일드카드(`%`)가 붙으면 인덱스 사전순 정렬을 이용할 수 없습니다.

```apex
// [BAD] Leading Wildcard: 인덱스를 탈 수 없어 TableScan 발생
List<Account> accs = [SELECT Id FROM Account WHERE Custom_Code__c LIKE '%2026'];

// [GOOD] Trailing Wildcard: 접두사 일치 검색으로 인덱스 레인지 스캔 가능
List<Account> accs = [SELECT Id FROM Account WHERE Custom_Code__c LIKE '2026%'];
```

---

## 4. 대용량 조회 시 Apex Heap Size 한계 극복 (SOQL For Loop)

SOQL 자체를 Selective하게 튜닝했더라도, 수만 건의 데이터를 동기 트랜잭션(Limit: 6MB) 또는 비동기 트랜잭션(Limit: 12MB)에서 리스트 변수로 한 번에 담으면 즉시 `System.LimitException: Apex heap size too large`가 발생합니다.

### 안티 패턴: 단일 List로 전체 레코드 적재

```apex
// [BAD] 5만 건의 레코드가 한 번에 힙 메모리에 올라가 즉각 Heap Size 한계 도달
List<Account> massiveAccounts = [
    SELECT Id, Name, Description, (SELECT Id, LastName FROM Contacts) 
    FROM Account 
    WHERE IsActive__c = true
];

for (Account acc : massiveAccounts) {
    // 비즈니스 로직 처리
}
```

### 베스트 프랙티스: Chunk 단위 SOQL For Loop

SOQL For Loop를 배열 단위(`List<SObject> chunk`)로 작성하면 내부적으로 레코드를 200건 단위의 청크로 쪼개어 가져오며, 각 루프 반복이 끝날 때 이전 200건의 스코프가 해제되어 힙 메모리를 극도로 절약할 수 있습니다.

```apex
// [GOOD] 200건 청크 단위로 힙 메모리를 해제하며 안전하게 순회
for (List<Account> accChunk : [
    SELECT Id, Name, (SELECT Id, LastName FROM Contacts) 
    FROM Account 
    WHERE IsActive__c = true
]) {
    List<Contact> contactsToUpdate = new List<Contact>();
    
    for (Account acc : accChunk) {
        for (Contact con : acc.Contacts) {
            con.Description = 'Verified ' + acc.Name;
            contactsToUpdate.add(con);
        }
    }
    
    // 청크 내부에서 필요 작업 후 DML 수행 (단, 트랜잭션당 DML 총량 주의)
    if (!contactsToUpdate.isEmpty()) {
        update contactsToUpdate;
    }
}
```

> `for (Account acc : [SELECT ...])` 형태의 단건 SOQL For Loop는 내부적으로 힙을 절약하지만 루프 안에서 복잡한 집계나 자식 관계 쿼리를 다룰 때 제어가 까다롭습니다. 실무에서는 청크 단위(`for (List<Account> accChunk : [SELECT ...])`) 구조를 사용하는 것이 성능 제어와 벌크 DML 처리에 훨씬 유리합니다.
{: .prompt-info }

---

## 5. SOQL 성능 최적화 체크리스트

프로덕션 배포 전, 대용량 오브젝트를 조회하는 SOQL이 포함되어 있다면 아래 항목을 반드시 점검하세요.

| 검토 항목 | 통과 기준 및 조치 방법 | 상태 |
| :--- | :--- | :---: |
| **Query Plan Cost** | Developer Console에서 대상 쿼리의 최저 Cost가 **1.0 미만**인가? | [ ] |
| **Leading Operation** | 결과의 Leading Operation Type이 `TableScan`이 아닌 **`Index`**인가? | [ ] |
| **부정 연산자 제거** | `!=`, `NOT IN`, `EXCLUDES` 대신 긍정 연산자(`=`, `IN`)를 사용했는가? | [ ] |
| **와일드카드 위치** | `LIKE '%abc'`와 같이 앞에 `%`가 들어가지 않았는가? (접두 검색 `abc%` 사용) | [ ] |
| **수식 필드 필터 배제** | WHERE 절에 비결정적(Non-deterministic) Formula Field를 필터로 사용하지 않았는가? | [ ] |
| **Heap Size 방어** | 대량 결과 반환 시 `List<SObject>` 직접 할당 대신 **SOQL For Loop**를 적용했는가? | [ ] |

대용량 데이터 환경에서의 SOQL 최적화는 단순히 코드를 깔끔하게 만드는 문제를 넘어 시스템 중단을 막는 필수 설계 요소입니다. 배포 전 데이터 볼륨이 충분히 인입된 Full Sandbox 환경에서 Query Plan을 검증하는 습관을 들이는 것이 좋습니다.
