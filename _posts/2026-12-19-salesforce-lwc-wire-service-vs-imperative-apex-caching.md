---
title: "LWC 데이터 바인딩 심층 분석: @wire 서비스 vs Imperative Apex 호출과 refreshApex 캐시 전략"
description: "Lightning Data Service 기반 @wire와 Imperative Apex의 동작 원리를 비교하고, refreshApex 캐시 갱신 실패 원인과 대량 데이터 테이블 최적화 실무 패턴을 정리합니다."
date: 2026-12-19 12:54:05 +0900
categories: ["Salesforce", "LWC"]
tags: ["lwc", "wire-service", "refresh-apex", "lds", "cacheable", "lightning-datatable"]
mermaid: true
toc: true
---

LWC(Lightning Web Components) 프로젝트에서 화면을 개발할 때 가장 흔하게 마주치는 이슈는 **"데이터가 왜 제때 갱신되지 않는가?"**와 **"왜 버튼을 눌렀는데 DML 에러가 발생하는가?"**입니다.

모달 창에서 레코드를 수정하고 저장했는데 부모 화면의 테이블이 갱신되지 않아 F5 새로고침을 유도하거나, 반대로 검색 필터 입력값이 바뀔 때마다 불필요한 SOQL이 반복 호출되어 Governor Limits(SOQL 100회)에 근접하는 현상은 모두 LWC의 데이터 바인딩 메커니즘을 정확히 파악하지 못해 발생합니다.

LWC가 제공하는 Lightning Data Service(LDS) 기반 `@wire` 서비스와 명령형(Imperative) Apex 호출의 내부 동작 차이를 짚어보고, 실무에서 실수하기 쉬운 `refreshApex()` 캐시 무효화 실패 원인과 해결 패턴을 정리합니다.

---

## 1. @wire와 Imperative Apex의 내부 동작 원리

LWC에서 Apex 메서드를 호출하는 방식은 크게 두 가지로 나뉩니다. 두 방식은 단순히 문법의 차이가 아니라 **클라이언트 캐시 레이어(LDS)를 거치는지 여부**에서 근본적인 차이가 있습니다.

```mermaid
flowchart TD
    subgraph Client ["브라우저 (Client)"]
        UI["LWC 컴포넌트"]
        LDS["Lightning Data Service (LDS) 캐시"]
    end

    subgraph Server ["Salesforce 코어 (Server)"]
        Apex["Apex Controller"]
        DB[("Database")]
    end

    UI -- "1. @wire (반응형 파라미터)" --> LDS
    LDS -- "2. 캐시 미스 (Cache Miss)" --> Apex
    Apex --> DB
    DB --> Apex
    Apex -- "3. 결과 반환 & LDS 캐시 적재" --> LDS
    LDS -- "4. 컴포넌트로 데이터 프로비저닝" --> UI

    UI -- "A. Imperative Apex (직접 RPC 호출)" --> Apex
    Apex --> DB
    Apex -- "B. 결과 직접 반환 (LDS 캐시 우회)" --> UI
```

### @wire 서비스: 선언적(Declarative) 반응형 바인딩
`@wire`는 LDS 클라이언트 캐시 엔진과 밀접하게 결합되어 동작합니다.
* **반응형 파라미터(`$param`) 지원**: 바인딩된 변수의 값이 바뀌면 LWC 런타임이 이를 감지하고 자동으로 재평가합니다.
* **불필요한 네트워크 I/O 방지**: 요청한 데이터가 이미 클라이언트 LDS 캐시에 존재하면 서버 Apex를 호출하지 않고 캐시 데이터를 즉시 반환합니다.
* **제약사항**: 반드시 Apex 메서드에 `@AuraEnabled(cacheable=true)` 어노테이션이 선언되어 있어야 합니다.

### Imperative Apex: 명령형 직접 호출
버튼 클릭, 모달 확인 등 **특정 사용자 액션 시점에만 데이터를 조회하거나 트랜잭션을 실행**해야 할 때 사용합니다.
* Promise 기반(`async/await`)으로 동작하며 LDS 캐시를 거치지 않고 서버로 직접 RPC(Remote Procedure Call)를 보냅니다.
* `@AuraEnabled`에 `cacheable=true`가 붙지 않은 일반 메서드를 호출할 수 있으므로, DML(Insert, Update, Delete) 작업이 포함된 로직을 실행할 수 있습니다.

---

## 2. @wire와 refreshApex의 치명적인 함정

실무에서 가장 빈번하게 발생하는 버그 중 하나는 "데이터를 수정했는데 화면에 반영되지 않는 현상"입니다. 대부분 `refreshApex()`의 참조 객체를 잘못 전달하여 발생합니다.

### 흔한 실수: 프로비저닝된 래퍼(Wrapper)가 아닌 data를 넘기는 경우

`refreshApex()` 함수는 Apex 메서드가 반환한 순수 데이터(`data`)가 아니라, **`@wire` 서비스가 프로비저닝한 전체 컨텍스트 객체**를 인자로 받아야 캐시를 무효화하고 서버를 다시 찌를 수 있습니다.

```javascript
// ❌ BAD CASE: 갱신이 전혀 동작하지 않는 안티 패턴
import { LightningElement, wire } from 'lwc';
import getAccountList from '@salesforce/apex/AccountController.getAccountList';
import { refreshApex } from '@salesforce/apex';

export default class AccountBadExample extends LightningElement {
    accountData;

    @wire(getAccountList)
    wiredAccounts({ error, data }) {
        if (data) {
            // 순수 데이터만 추출하여 할당
            this.accountData = data;
        }
    }

    async handleRefresh() {
        // ERROR: refreshApex에 data 배열을 넘기면 LDS는 내부 설정(Config) 키를 찾지 못해 아무 일도 하지 않음
        await refreshApex(this.accountData); 
    }
}
```

```javascript
// ⭕ GOOD CASE: 프로비저닝 객체 전체를 보관하여 갱신하는 실무 표준
import { LightningElement, wire } from 'lwc';
import getAccountList from '@salesforce/apex/AccountController.getAccountList';
import { refreshApex } from '@salesforce/apex';

export default class AccountGoodExample extends LightningElement {
    accountList = [];
    wiredAccountResult; // @wire의 반환 객체 전체를 보관할 변수 선언

    @wire(getAccountList)
    wiredAccounts(result) {
        this.wiredAccountResult = result; // 원본 프로비저닝 결과 참조 저장
        const { data, error } = result;

        if (data) {
            this.accountList = data;
        } else if (error) {
            console.error('계정 목록 로드 실패:', error);
        }
    }

    async handleSaveSuccess() {
        try {
            // 원본 참조 객체를 넘겨 캐시 무효화 및 서버 재조회 수행
            await refreshApex(this.wiredAccountResult);
        } catch (error) {
            console.error('캐시 리프레시 중 에러 발생:', error);
        }
    }
}
```

> `refreshApex()`는 반드시 `@wire`에 매핑된 메서드 결과값 전체(`wiredAccountResult`)를 파라미터로 넘겨야 합니다. 구조 분해 할당(`{ data, error }`)으로 추출한 하위 변수를 넘기면 캐시 갱신이 동작하지 않습니다.
{: .prompt-danger }

### cacheable=true 환경에서의 DML 불가 제약사항
`@AuraEnabled(cacheable=true)`로 선언된 Apex 메서드 내부에서는 어떠한 DML 작업도 허용되지 않습니다.

```java
// ❌ 컴파일은 통과하지만 런타임에 System.AsyncException / DmlException 발생
@AuraEnabled(cacheable=true)
public static void updateAccountStatus(Id accountId, String newStatus) {
    // 런타임 에러: DML currently not allowed
    update new Account(Id = accountId, Status__c = newStatus); 
}
```

LDS 캐시는 응답을 브라우저에 임의로 저장하고 재사용할 수 있어야 하므로, 데이터 상태를 영구 변경하는 DML 로직은 HTTP GET 성격의 `cacheable=true`에 포함될 수 없습니다. 데이터 수정은 반드시 `cacheable=true`가 없는 메서드를 선언하고 Imperative 방식으로 호출해야 합니다.

---

## 3. Imperative Apex + async/await 표준 호출 패턴

사용자 이벤트에 의해 트리거되는 트랜잭션, 혹은 LDS 캐시를 건너뛰고 매번 최신 데이터를 조회해야 하는 동적 조회에서는 Imperative Apex를 사용합니다.

실무에서는 콜백 지옥을 유발하는 `.then().catch()` 체이닝 대신 가독성과 디버깅이 용이한 `async/await` 패턴을 표준으로 채택합니다.

```javascript
import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import processOrder from '@salesforce/apex/OrderService.processOrder';

export default class OrderProcessor extends LightningElement {
    @api recordId;
    isLoading = false;

    async handleOrderApproval() {
        this.isLoading = true;

        try {
            // 1. Apex 명령형 호출
            const result = await processOrder({ orderId: this.recordId });

            // 2. 비즈니스 성공 처리
            this.showToast('성공', '주문 승인이 완료되었습니다.', 'success');
            this.dispatchEvent(new CustomEvent('ordersuccess', { detail: result }));

        } catch (error) {
            // 3. 에러 파싱 및 토스트 노출
            const message = this.extractErrorMessage(error);
            this.showToast('오류 발생', message, 'error');
            console.error('Order processing failed:', JSON.stringify(error));

        } finally {
            // 4. 로더 해제는 무조건 finally에서 수행
            this.isLoading = false;
        }
    }

    // Apex 에러 메시지 추출 표준 헬퍼
    extractErrorMessage(error) {
        if (error?.body?.message) {
            return error.body.message;
        } else if (Array.isArray(error?.body) && error.body.length > 0) {
            return error.body[0].message;
        } else if (error?.message) {
            return error.message;
        }
        return '알 수 없는 시스템 에러가 발생했습니다.';
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
```

> Imperative 호출 시 `isLoading`과 같은 상태 플래그 해제는 반드시 `finally` 블록에 배치해야 합니다. 네트워크 장애나 유효성 검증 실패 시 로딩 스피너가 무한히 도는 화면 락(UI Lock) 현상을 방지할 수 있습니다.
{: .prompt-tip }

---

## 4. lightning-datatable 대량 데이터 렌더링 최적화

데이터 건수가 수백~수천 건에 달할 때, 모든 데이터를 단일 배열에 담아 `lightning-datatable`의 `data` 속성에 바인딩하면 브라우저의 DOM 노드 급증으로 인해 스크롤 버벅임과 메모리 누수가 발생합니다.

대량 데이터를 다룰 때는 한 번에 모든 레코드를 DOM에 올리지 않고, **무한 스크롤(Infinite Loading)** 또는 **가상 스크롤 기법**을 적용해야 합니다.

```html
<!-- accountTable.html -->
<template>
    <div class="table-container" style="height: 400px;">
        <lightning-datatable
            key-field="Id"
            data={displayedData}
            columns={columns}
            enable-infinite-loading
            onloadmore={handleLoadMore}
            hide-checkbox-column>
        </lightning-datatable>
    </div>
</template>
```

```javascript
// accountTable.js
import { LightningElement, track } from 'lwc';
import getAccountsPaged from '@salesforce/apex/AccountController.getAccountsPaged';

const PAGE_SIZE = 50;

export default class AccountTable extends LightningElement {
    @track displayedData = [];
    columns = [
        { label: '계정명', fieldName: 'Name', type: 'text' },
        { label: '산업군', fieldName: 'Industry', type: 'text' },
        { label: '연간매출', fieldName: 'AnnualRevenue', type: 'currency' }
    ];

    offset = 0;
    hasMoreData = true;

    connectedCallback() {
        this.loadRecords(true);
    }

    async loadRecords(isInitial = false) {
        if (!this.hasMoreData && !isInitial) return;

        try {
            const newRecords = await getAccountsPaged({ 
                limitSize: PAGE_SIZE, 
                offsetSize: this.offset 
            });

            if (newRecords.length < PAGE_SIZE) {
                this.hasMoreData = false; // 더 이상 조회할 데이터가 없음
            }

            // 불변성(Immutability)을 유지하며 배열 복사 병합
            this.displayedData = [...this.displayedData, ...newRecords];
            this.offset += newRecords.length;

        } catch (error) {
            console.error('데이터 페이징 조회 에러:', error);
        }
    }

    async handleLoadMore(event) {
        const { target } = event;
        target.isLoading = true;

        if (this.hasMoreData) {
            await this.loadRecords();
        } else {
            target.enableInfiniteLoading = false; // 데이터가 끝났을 때 스크롤 이벤트 비활성화
        }
        target.isLoading = false;
    }
}
```

```java
// AccountController.cls
public with sharing class AccountController {
    @AuraEnabled
    public static List<Account> getAccountsPaged(Integer limitSize, Integer offsetSize) {
        // SOQL Offset Limit(최대 2,000건)을 고려하여 인덱싱 필드 기준 정렬 필수
        return [
            SELECT Id, Name, Industry, AnnualRevenue 
            FROM Account 
            WITH USER_MODE
            ORDER BY Id ASC 
            LIMIT :limitSize 
            OFFSET :offsetSize
        ];
    }
}
```

> SOQL `OFFSET`은 최대 2,000건까지만 지원됩니다. 2,000건을 초과하는 대용량 데이터를 처리해야 하는 경우, `OFFSET` 대신 직전 레코드의 정렬 기준 필드(예: `WHERE Id > :lastSeenId`)를 조건절로 사용하는 **커서 기반 페이징(Keyset Pagination)** 방식을 채택해야 합니다.
{: .prompt-warning }

---

## 5. 실무 선택 가이드 & 체크리스트

| 비교 항목 | `@wire` 서비스 | Imperative Apex 호출 |
| :--- | :--- | :--- |
| **주 사용 용도** | 화면 진입 시 초기 데이터 바인딩, 폼 조회 | 버튼 클릭, 모달 확인, 동적 트랜잭션 처리 |
| **Apex 캐시 설정** | `@AuraEnabled(cacheable=true)` 필수 | 무관 (`cacheable=false` 권장) |
| **DML 허용 여부** | 절대 불가 (DML Exception 발생) | 허용 (트랜잭션 실행 가능) |
| **데이터 리프레시** | `refreshApex(wiredResult)` 사용 | 메서드 재실행 (`await fetch()`) |
| **반응형 매개변수** | `$variable` 지원 (자동 트리거) | 지원하지 않음 (명시적 파라미터 전달) |

### 배포 전 코드 리뷰 체크리스트
1. [ ] `@AuraEnabled(cacheable=true)` 메서드 내부에서 레코드 생성/수정/삭제(DML) 로직을 호출하고 있지 않은가?
2. [ ] `refreshApex()` 파라미터로 순수 데이터(`data`)가 아닌 `@wire` 프로비저닝 결과 객체 전체를 전달하고 있는가?
3. [ ] Imperative Apex 호출 시 `try ~ catch ~ finally` 블록을 구성하여 로딩 인디케이터가 멈추지 않는 현상을 예방했는가?
4. [ ] Apex 쿼리에서 `WITH USER_MODE` 또는 `Security.stripInaccessible`을 적용하여 FLS(필드 레벨 보안)를 준수했는가?
5. [ ] `lightning-datatable` 사용 시 200건 이상의 데이터를 한 번에 바인딩하지 않고 무한 스크롤 또는 페이징을 적용했는가?
