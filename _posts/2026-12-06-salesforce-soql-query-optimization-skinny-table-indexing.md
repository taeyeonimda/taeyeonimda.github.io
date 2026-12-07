---
title: "대용량 데이터(LDV) 환경에서의 SOQL 쿼리 성능 최적화와 Query Plan 분석 실무 - Salesforce Apex 엔터프라이즈 아키텍처 #3"
description: "Salesforce 대용량 데이터(LDV) 환경에서 발생하는 Non-Selective Query 에러를 방지하고, Developer Console Query Plan 도구로 인덱스를 최적화하는 실무 가이드를 제공합니다."
date: 2026-12-06 14:51:23 +0900
categories: ["Salesforce", "SOQL & Data"]
tags: ["soql", "ldv", "query-optimization", "selective-query", "salesforce"]
mermaid: true
toc: true
---

샌드박스에서는 문제없이 0.1초 만에 수행되던 SOQL 쿼리가 프로덕션 배포 후 특정 오브젝트의 레코드가 수십만 건을 넘어서는 순간 갑자기 뻗어버리는 현상을 종종 겪습니다.

```text
System.QueryException: Non-selective query against large object type (more than 200,000 rows). 
Consider an indexed filter or contact salesforce.com.
```

이 에러는 멀티테넌트 환경에서 데이터베이스 엔진(Underlying Oracle RDBMS)이 풀 테이블 스캔(Full Table Scan)을 돌다 리소스를 독점하지 않도록 세일즈포스가 강제로 실행을 차단하면서 발생합니다. 

오브젝트 레코드 수가 100만 건, 1,000만 건 이상으로 늘어나는 대용량 데이터(LDV, Large Data Volume) 환경에서는 SOQL 작성 방식이 시스템 안정성을 좌우합니다. 쿼리 옵티마이저가 인덱스를 타게 만드는 기준(Selectivity Threshold)과 Developer Console의 Query Plan Tool을 활용한 튜닝 기법, 그리고 Heap Size 고갈을 막는 실무 패턴을 살펴보겠습니다.

---

## 1. Non-Selective Query의 원리와 인덱스 임계값 (Index Threshold)

세일즈포스는 공유 멀티테넌트 데이터베이스 위에 커스텀 인덱스 테이블을 별도로 관리하는 독자적인 **Force.com Query Optimizer**를 갖추고 있습니다. 쿼리 조건절(`WHERE`)에 들어간 필드가 인덱싱되어 있다고 해서 무조건 인덱스를 타는 것은 아닙니다. 

옵티마이저가 판단하기에 인덱스를 거쳐 데이터를 가져오는 비용보다 전체 데이터를 훑는 비용이 더 싸다고 계산되면 인덱스를 무시합니다. 이것이 바로 **선택도(Selectivity)** 개념입니다.

```mermaid
flowchart TD
    A["SOQL 쿼리 인입"] --> B{"테이블 레코드 수 200,000건 초과 여부"}
    B -- "아니오" --> C["일반 쿼리 실행 (스캔 허용)"]
    B -- "예 (LDV 환경)" --> D{"WHERE 조건이 인덱스를 타는가?"}
    D -- "아니오" --> E["System.QueryException 발생 (Non-Selective)"]
    D -- "예" --> F{"Selectivity 임계값 만족 여부"}
    F -- "임계값 초과" --> E
    F -- "임계값 이내" --> G["인덱스 레인지 스캔 수행 후 데이터 반환"]
```

### 선택적 쿼리(Selective Query) 판정 공식

세일즈포스 옵티마이저가 쿼리를 'Selective(선택적)'하다고 판단하려면, 필터링 결과 반환되는 예상 행(Row) 수가 아래 임계값 이하이어야 합니다.

| 대상 필드 유형 | 총 레코드 수 100만 건 이하일 때 임계값 | 총 레코드 수 100만 건 초과일 때 임계값 |
| :--- | :--- | :--- |
| **표준 인덱스 (Standard Index)** | 전체 레코드의 **30%** 이하 (최대 100만 건 기준 30만 건) | 고정치 **300,000건** 이하 |
| **커스텀 인덱스 (Custom Index)** | 전체 레코드의 **10%** 이하 (최대 100만 건 기준 10만 건) | 고정치 **100,000건** 이하 |

> **기본 지원 표준 인덱스 필드**  
> `Id`, `Name`, `OwnerId`, `CreatedDate`, `SystemModstamp`, `RecordTypeId`, 외래키 관계 필드(`Lookup`, `Master-Detail`)는 플랫폼 차원에서 기본적으로 인덱싱됩니다. 반면 수식 필드(Formula)나 롱 텍스트(Long Text Area)는 기본 상태에서 인덱싱되지 않습니다.
{: .prompt-info }

---

## 2. Developer Console Query Plan 도구로 실행 비용 분석하기

쿼리가 인덱스를 타는지 감으로 때려맞추는 것은 위험합니다. Developer Console에 숨겨진 **Query Plan Tool**을 켜면 실제 RDBMS 레이어에서 계산된 실행 비용을 수치로 확인할 수 있습니다.

### Query Plan Tool 활성화 방법
1. **Developer Console** 실행
2. 상단 메뉴 `Help` -> `Preferences` 클릭
3. `Enable Query Plan` 항목을 **true**로 변경 후 저장
4. 하단 **Query Editor** 탭에 접근하면 우측 하단에 **[Query Plan]** 버튼이 생성됨

### Query Plan 지표 해석법

```text
--------------------------------------------------------------------------------------------------
| Card | Operator | Object | Cardinality | Fields | Lead Sort | Cost | Notes                    |
--------------------------------------------------------------------------------------------------
| 1    | Index    | Lead   | 1,250       | Email  |           | 0.12 | En route to TableScan... |
| 2    | TableScan| Lead   | 1,500,000   |        |           | 2.85 |                          |
--------------------------------------------------------------------------------------------------
```

- **Cardinality (기수성)**: 쿼리 조건에 부합할 것으로 추정되는 결과 레코드 수입니다.
- **Operator**: 데이터를 탐색한 방식입니다. `Index`(인덱스 탐색), `TableScan`(풀 스캔) 등이 표시됩니다.
- **Cost (비용)**: 쿼리 옵티마이저가 평가한 상대적 실행 비용입니다.
  - **가장 낮은 Cost 라인의 값이 1.0 미만**이어야 인덱스를 정상적으로 타며 안전합니다.
  - **Cost가 1.0을 초과**하면 해당 쿼리는 Non-Selective 상태이며, 데이터가 누적되었을 때 프로덕션에서 예외가 발생할 가능성이 높습니다.

---

## 3. 인덱스를 무력화하는 안티 패턴과 해결책

현업에서 흔히 범하는 실수는 인덱스가 걸려 있는 필드를 조건절에 넣고도 문법적 요인으로 인해 인덱스 스캔을 무력화하는 경우입니다.

### 1) 부정 연산자 및 부분 일치 와일드카드

```sql
-- [Bad] 부정 연산자(!=, NOT IN)와 접두사 와일드카드(%text)는 인덱스를 타지 못함
SELECT Id, Name 
FROM Contact 
WHERE Status__c != 'Terminated' 
  AND Email LIKE '%@gmail.com'
```

- `!=`, `NOT LIKE`, `EXCLUDES` 같은 부정 조건은 B-Tree 계열 인덱스에서 전체 인덱스 리프를 훑어야 하므로 옵티마이저가 TableScan을 선택합니다.
- `LIKE '%abc'` 처럼 와일드카드가 앞에 오는 경우도 인덱스를 탈 수 없습니다. (`LIKE 'abc%'` 형태의 Prefix 매칭만 인덱스를 탑니다.)

```sql
-- [Good] 긍정 조건(IN, =)으로 치환하고 Prefix 와일드카드 사용
SELECT Id, Name 
FROM Contact 
WHERE Status__c IN ('Active', 'Pending', 'Suspended') 
  AND Email LIKE 'target_domain%'
```

### 2) NULL 비교 연산

세일즈포스의 커스텀 인덱스는 기본적으로 `NULL` 값을 인덱스 엔트리에 저장하지 않습니다. 따라서 `Custom_Field__c = null` 또는 `Custom_Field__c != null` 조건은 커스텀 인덱스가 있어도 인덱스 스캔이 불가능합니다.

> **해결책**:
> 1. 해당 필드를 `External ID`로 지정하면 Salesforce가 NULL 값도 인덱싱하도록 내부 설정을 변경할 수 있습니다.
> 2. 비즈니스 로직상 기본값을 부여하여(`Default Value = 'None'` 등) 명시적 문자열 값으로 비교하도록 데이터 모델을 보정합니다.
{: .prompt-tip }

### 3) 수식 필드(Formula Field) 필터링

수식 필드 내부에서 다른 관련 오브젝트를 참조하거나(Cross-object formula), 동적 날짜 함수(`TODAY()`, `NOW()`)를 사용하면 Deterministic(확정적)이지 않기 때문에 절대 인덱싱될 수 없습니다.

```sql
-- [Bad] Cross-Object Formula 필드를 직접 필터링
SELECT Id FROM Invoice__c WHERE Account_Region_Formula__c = 'KR'
```

- **해결책**:
  - 상위 오브젝트 필드를 직접 참조: `WHERE Account__r.Region__c = 'KR'` (표준 룩업 필드의 인덱스 활용)
  - 레코드 저장 시점에 복사해 두는 트리거/플로우를 사용하여 일반 텍스트 필드로 평탄화(Denormalization) 후 해당 필드에 인덱스를 부여합니다.

---

## 4. 안티 패턴 vs 베스트 프랙티스 실무 코드 대조

대용량 `Order__c` 오브젝트(레코드 수 약 200만 건)에서 특정 조건의 데이터를 집계하고 처리하는 배치(Batch) 또는 비즈니스 서비스 로직을 비교해 봅니다.

### [Bad Case] 인덱스를 무력화하고 힙 메모리를 고갈시키는 패턴

```java
public class BadOrderProcessor {
    public static void processUnpaidOrders() {
        // 문제점 1: != 연산자로 인해 Status__c 인덱스 무력화
        // 문제점 2: 인덱싱되지 않는 CreatedDate_Formula__c 사용
        // 문제점 3: 전체 결과를 단일 List로 적재 -> 5만 건 초과 또는 Heap Size(6MB) 터짐
        List<Order__c> orders = [
            SELECT Id, Amount__c, CustomerEmail__c 
            FROM Order__c 
            WHERE Status__c != 'Completed' 
              AND CreatedDate_Formula__c = TODAY
        ];

        Map<String, Decimal> totalByEmail = new Map<String, Decimal>();
        for (Order__c ord : orders) {
            Decimal current = totalByEmail.containsKey(ord.CustomerEmail__c) 
                              ? totalByEmail.get(ord.CustomerEmail__c) : 0;
            totalByEmail.put(ord.CustomerEmail__c, current + ord.Amount__c);
        }
    }
}
```

- `orders` 변수에 조건에 부합하는 수만 건의 레코드가 한꺼번에 SObject 인스턴스로 올라오면서 트랜잭션 동기 한도인 **6MB Heap Size Limit**을 즉각 초과합니다.
- `!=` 조건과 `Formula` 필터가 결합되어 Query Plan의 Cost가 2.0을 훌쩍 넘겨 `QueryException`을 유발합니다.

### [Good Case] 선택적 필터링과 SOQL For Loop 청크 패턴

```java
public class GoodOrderProcessor {
    public static void processUnpaidOrders() {
        // 개선 1: 긍정 조건(IN) 리스트로 변경하여 Status__c 커스텀 인덱스 활성화
        Set<String> targetStatuses = new Set<String>{'Draft', 'Pending', 'Failed'};
        
        // 개선 2: Deterministic한 표준 Datetime 필드(CreatedDate) 범위 조건으로 변경
        Datetime startOfDay = Datetime.newInstance(Date.today(), Time.newInstance(0, 0, 0, 0));
        Datetime endOfDay = Datetime.newInstance(Date.today(), Time.newInstance(23, 59, 59, 999));

        Map<String, Decimal> totalByEmail = new Map<String, Decimal>();

        // 개선 3: SOQL For Loop (200건 청크 단위 이터레이션)
        // 힙 메모리에 대량 레코드를 한 번에 올리지 않고 가비지 컬렉터가 즉각 회수 가능
        for (List<Order__c> orderChunk : [
            SELECT Id, Amount__c, CustomerEmail__c 
            FROM Order__c 
            WHERE Status__c IN :targetStatuses 
              AND CreatedDate >= :startOfDay 
              AND CreatedDate <= :endOfDay
        ]) {
            for (Order__c ord : orderChunk) {
                if (String.isBlank(ord.CustomerEmail__c)) {
                    continue;
                }
                Decimal current = totalByEmail.containsKey(ord.CustomerEmail__c) 
                                  ? totalByEmail.get(ord.CustomerEmail__c) : 0;
                totalByEmail.put(ord.CustomerEmail__c, current + (ord.Amount__c != null ? ord.Amount__c : 0));
            }
        }
    }
}
```

- `SOQL For Loop`에 `List<SObject>` 파라미터(청크 모드)를 사용하면 플랫폼 내부적으로 200건 단위로 청크를 나누어 메모리에 올립니다.
- 루프가 한 번 돌 때마다 이전 200건의 인스턴스 참조를 해제하여 대량의 데이터를 순회할 때도 Heap 점유율을 극소화할 수 있습니다.

> `for (Order__c ord : [SELECT ...])` 형태의 1건 단위 루프보다 `for (List<Order__c> chunk : [SELECT ...])` 형태의 200건 리스트 루프가 내부 SOQL 커서 제어 및 DML 리스트 연계 처리 시 훨씬 효율적입니다.
{: .prompt-tip }

---

## 5. LDV 최적화 및 거버너 리밋(Governor Limits) 체크리스트

대용량 오브젝트를 다루는 코드를 리뷰할 때는 다음 표와 체크리스트를 기준으로 사전 점검을 수행해야 합니다.

| 항목 | 한도 및 임계 기준 | 실무 영향 및 대응 방안 |
| :--- | :--- | :--- |
| **Total SOQL Queries** | 동기 100회 / 비동기 200회 | For Loop 내부 쿼리 원천 차단 (맵 및 Set 벌크 바인딩) |
| **Total SOQL Rows Retrieved** | 트랜잭션당 최대 50,000건 | 집계 로직은 SOQL Aggregate 함수나 Batch Apex 분할 처리 |
| **Heap Size Limit** | 동기 6MB / 비동기 12MB | 대량 레코드 가공 시 SOQL For Loop 리스트 청크 방식 채택 |
| **Selective Index Limit** | 100만 건 기준 10% / 10만 건 | 복합 필터(`AND`) 중 최소 1개 이상이 임계값 이하를 만족해야 함 |

### 배포 전 필수 점검 체크리스트
- [ ] Developer Console의 Query Plan Tool에서 메인 SOQL의 **Cost 값이 1.0 미만**인지 확인했는가?
- [ ] `WHERE` 조건절에서 부정 연산자(`!=`, `NOT IN`) 대신 긍정 연산자(`=`, `IN`)를 사용했는가?
- [ ] `LIKE` 검색 시 선두 와일드카드(`'%search'`)를 배제하고 접두사(`'search%'`) 형태로 처리했는가?
- [ ] 텍스트 검색 성능이 극도로 중요한 경우 커스텀 인덱스 생성(Salesforce Support 요청) 또는 `External ID` 부여를 검토했는가?
- [ ] 단일 트랜잭션에서 조회되는 데이터가 5만 건을 초과할 가능성이 있는 경우, 일반 서비스 로직 대신 `Database.Batchable` 인터페이스로 격리했는가?
- [ ] 대량 데이터를 순회할 때 단순 `[SELECT ...]` 단일 리스트 적재 대신 `for (List<SObject> chunk : [SOQL])` 구문을 사용해 힙 메모리를 보호했는가?
