---
title: "LWC 데이터 바인딩 심층 분석: @wire 서비스 vs Imperative Apex와 refreshApex 캐시 전략"
description: "LDS 기반 @wire의 캐싱 메커니즘과 Imperative Apex 호출 시점의 차이를 분석하고, refreshApex() 미동작 원인과 대용량 데이터 렌더링 최적화 기법을 다룹니다."
date: 2026-12-24 13:54:40 +0900
categories: ["Salesforce", "LWC"]
tags: ["lwc", "wire-service", "refresh-apex", "lds", "cacheable"]
mermaid: true
toc: true
---

## 실무에서 흔히 마주치는 데이터 불일치 이슈

영업 기회(Opportunity) 화면에서 커스텀 LWC 팝업을 띄워 견적(Quote) 금액을 수정한 뒤 저장 버튼을 눌렀는데, 모달이 닫혀도 메인 화면의 집계 테이블에 변경된 수치가 즉시 반영되지 않고 브라우저 전체를 새로고침(F5)해야만 갱신되는 현상은 프로젝트 현장에서 매우 빈번하게 발생합니다.

개발자는 분명 저장 성공 콜백에서 `refreshApex()`를 호출했다고 확신하지만 캐시는 갱신되지 않습니다. 원인은 Lightning Web Components(LWC)가 내부적으로 사용하는 **Lightning Data Service(LDS)의 클라이언트 캐싱 계층 구조**와 **`@wire`의 프로비저닝 메커니즘**을 정확히 이해하지 못한 채 코드를 작성했기 때문입니다.

`@wire`를 사용한 반응형 데이터 바인딩과 Imperative(명시적) Apex 호출의 차이점을 짚고, 실무에서 실수하기 쉬운 `refreshApex` 함정과 대용량 테이블 렌더링 최적화 패턴을 살펴봅니다.

---

## 1. LDS 기반 @wire의 반응형 동작 원리와 캐싱 메커니즘

LWC의 `@wire` 서비스는 Lightning Data Service(LDS) 인프라 위에서 동작합니다. 컴포넌트가 서버와 직접 통신하는 것이 아니라, 브라우저 메모리에 존재하는 LDS 클라이언트 캐시 계층을 중간에 두고 통신합니다.

```mermaid
sequenceDiagram
    autonumber
    actor User as 사용자 / UI
    participant LWC as LWC 컴포넌트
    participant LDS as LDS 클라이언트 캐시
    participant Apex as Apex Controller (Server)
    participant DB as Salesforce Database

    User->>LWC: 화면 진입 또는 파라미터($recordId) 변경
    LWC->>LDS: @wire 요청 (캐시 키 확인)
    alt 캐시 적중 (Cache Hit)
        LDS-->>LWC: 즉시 캐시 데이터 반환 (화면 깜빡임 없음)
    else 캐시 누락 (Cache Miss)
        LDS->>Apex: @AuraEnabled(cacheable=true) 호출
        Apex->>DB: SOQL 실행
        DB-->>Apex: 레코드셋 반환
        Apex-->>LDS: 결과 반환 및 LDS 캐시 적재
        LDS-->>LWC: { data, error } 형태로 프로비저닝
    end
```

### 반응형 변수(Reactive Variable, `$`)의 실무 동작
`@wire` 파라미터 앞에 붙는 `$` 접두사는 해당 프로퍼티를 반응형(Reactive)으로 선언합니다.

```javascript
@api recordId;
@wire(getRelatedContacts, { accountId: '$recordId' })
contacts;
```

1. 컴포넌트 라이프사이클 초기에는 `recordId`가 `undefined`일 수 있습니다. 이 시점에도 `@wire`는 1회 트리거되어 `{ data: undefined, error: undefined }`를 반환합니다.
2. 부모 컴포넌트나 프레임워크 런타임에 의해 `recordId`에 실제 값이 할당되면, 파라미터 변경을 감지한 `@wire`가 자동으로 재실행됩니다.
3. 따라서 `@wire` 함수형/프로퍼티형 수신부 내부에서는 항상 `data`가 `null`이거나 `undefined`인 방어 코드를 선제적으로 작성해야 합니다.

> `@wire` 어댑터에 전달되는 반응형 변수(`$변수명`)가 `undefined`인 경우, LDS는 네트워크 호출을 발생시키지 않고 대기 상태를 유지합니다. 하지만 `null`이나 빈 문자열(`''`)이 전달되면 이는 유효한 값으로 간주되어 서버 호출이 발생하므로 주의해야 합니다.
{: .prompt-info }

---

## 2. @AuraEnabled(cacheable=true)와 refreshApex의 함정

### cacheable=true 환경의 DML 제약
`@wire`로 Apex 메서드를 연결하려면 Apex 선언부에 반드시 `cacheable=true`가 명시되어야 합니다.

```apex
@AuraEnabled(cacheable=true)
public static List<Opportunity> getOpportunities(Id accountId) {
    return [SELECT Id, Name, StageName, Amount FROM Opportunity WHERE AccountId = :accountId];
}
```

`cacheable=true`가 부여된 메서드는 HTTP GET과 유사하게 안전(Safe)하고 멱등(Idempotent)해야 합니다. 이 메서드 내부에서는 `insert`, `update`, `delete` 같은 **DML 작업을 직접 수행할 수 없으며**, 수행 시도 시 런타임 에러(`DML currently not allowed`)가 발생합니다.

### refreshApex()가 동작하지 않는 대표적인 실수

현업 코드 리뷰 시 가장 많이 적발되는 안티 패턴은 `refreshApex`의 인자로 **데이터 프로퍼티(`data`)** 자체를 넘기는 경우입니다.

#### [Bad Case] 프로퍼티 내부 data를 전달한 잘못된 패턴
```javascript
// 안티 패턴: refreshApex에 unwrapped된 data를 전달함
import { LightningElement, wire, api } from 'lwc';
import getOppList from '@salesforce/apex/OpportunityController.getOppList';
import { refreshApex } from '@salesforce/apex';

export default class BadRefreshExample extends LightningElement {
    @api recordId;
    opps;

    // wired 결과를 풀어서 this.opps에 직접 할당
    @wire(getOppList, { accountId: '$recordId' })
    wiredOppList({ data, error }) {
        if (data) {
            this.opps = data;
        }
    }

    handleSuccess() {
        // ERROR: refreshApex는 원본 Wired 객체(Wrapper)를 요구함
        // data 배열을 넘기면 내부 캐시 키를 찾을 수 없어 갱신이 무시됨
        refreshApex(this.opps); 
    }
}
```

#### [Good Case] 원본 프로비저닝 객체를 보존하여 전달하는 실무 표준
```javascript
// 베스트 프랙티스: 원본 WiredResult 전체를 저장하여 전달
import { LightningElement, wire, api } from 'lwc';
import getOppList from '@salesforce/apex/OpportunityController.getOppList';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class GoodRefreshExample extends LightningElement {
    @api recordId;
    opps = [];
    isLoading = false;

    // 1. refreshApex에 넘겨줄 원본 WiredResult 객체 보관용 변수 선언
    wiredOppResult;

    @wire(getOppList, { accountId: '$recordId' })
    wiredOpportunities(result) {
        // 원본 Result(내부적으로 캐시 키 식별자를 포함)를 보관
        this.wiredOppResult = result;
        const { data, error } = result;

        if (data) {
            this.opps = data;
        } else if (error) {
            this.showToast('Error', '데이터 조회 실패', 'error');
            this.opps = [];
        }
    }

    async handleDataChangeComplete() {
        this.isLoading = true;
        try {
            // 2. 반드시 원본 WiredResult를 인자로 전달해야 LDS 캐시가 무효화됨
            await refreshApex(this.wiredOppResult);
            this.showToast('Success', '데이터가 최신으로 갱신되었습니다.', 'success');
        } catch (error) {
            this.showToast('Error', '캐시 갱신 중 오류가 발생했습니다.', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
```

> `refreshApex()`는 단순 함수 호출이 아닌 **Promise를 반환하는 비동기 작업**입니다. 따라서 호출 시 `await`를 붙이거나 `.then()` 체이닝을 구성해야 후속 렌더링 및 UI 로직이 올바른 순서로 보장됩니다.
{: .prompt-warning }

---

## 3. Imperative Apex 호출과 표준 에러 핸들링 패턴

모든 상황에서 `@wire`가 최선은 아닙니다. 다음과 같은 비즈니스 요구사항에서는 명시적(Imperative) Apex 호출을 사용하는 것이 표준입니다.

1. 사용자의 버튼 클릭, 드래그 앤 드롭 등 명시적인 UI 이벤트 시점에만 서버를 호출해야 할 때
2. 서버 호출 직전에 동적으로 가공된 파라미터(복잡한 JSON 등)를 전달해야 할 때
3. 레코드의 생성·수정·삭제(DML) 작업을 트랜잭션으로 처리해야 할 때

### 실무 표준 Imperative Apex 패턴 (async/await + UI 상태 관리)

```javascript
import { LightningElement, api } from 'lwc';
import updateStageStatus from '@salesforce/apex/OpportunityService.updateStageStatus';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class ImperativeActionHandler extends LightningElement {
    @api recordId;
    isLoading = false;

    // async/await를 활용한 선형적이고 깔끔한 비동기 제어
    async handleStagePromotion(event) {
        const targetStage = event.target.dataset.stage;
        this.isLoading = true;

        try {
            // Imperative 호출은 cacheable=true가 없는 Apex 메서드도 자유롭게 호출 가능
            const result = await updateStageStatus({
                opportunityId: this.recordId,
                newStage: targetStage
            });

            this.showToast('성공', `${result.Name} 레코드가 변경되었습니다.`, 'success');
            
            // 후속 이벤트 디스패치 (예: 부모 컴포넌트에 통보)
            this.dispatchEvent(new CustomEvent('recordsaved', { detail: { recordId: this.recordId } }));

        } catch (error) {
            // 실무형 에러 파싱: Apex Custom Exception 또는 Platform Validation 분기
            const errorMessage = this.reduceErrors(error);
            this.showToast('오류 발생', errorMessage, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Apex 에러 객체(FetchResponse 또는 배열 형태)에서 메시지를 안전하게 추출하는 유틸
    reduceErrors(error) {
        if (!error) return '알 수 없는 오류가 발생했습니다.';
        if (typeof error === 'string') return error;
        if (error.body && typeof error.body.message === 'string') return error.body.message;
        if (error.body && Array.isArray(error.body)) return error.body.map(e => e.message).join(', ');
        return error.message || JSON.stringify(error);
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
```

---

## 4. 대량 데이터 테이블(lightning-datatable) 렌더링 최적화

수백~수천 건의 데이터를 `lightning-datatable`에 한 번에 바인딩하면 브라우저 메인 스레드가 블로킹되어 스크롤 버벅임(Jank)과 메모리 누수가 발생합니다. 실무에서는 다음과 같은 최적화 원칙을 적용합니다.

### 1) Flattening(평탄화) 전처리
SOQL 관계 쿼리 필드(예: `Contact.Account.Name`)는 JavaScript 객체 경로가 중첩되어 datatable의 `fieldName`과 1:1 매핑되지 않습니다. 렌더링 루프 내부가 아닌 **데이터 수신 즉시 1차원 평탄화(Flatten)**를 끝내야 V8 엔진의 최적화가 유지됩니다.

### 2) 무한 스크롤(Infinite Loading) 적용
전체 데이터를 메모리에 올리지 않고, 사용자가 테이블 하단에 도달할 때마다 Apex 오프셋(또는 Keyset 페이징)을 통해 점진적으로 데이터를 병합합니다.

```javascript
// datatable 대용량 최적화 핵심 패턴
handleLoadMore(event) {
    const { target } = event;
    target.isLoading = true;

    fetchMoreData({ lastId: this.lastRecordId, limitSize: 50 })
        .then(newRecords => {
            if (newRecords.length === 0) {
                target.enableInfiniteLoading = false; // 더 이상 데이터 없음
            } else {
                // 불변성(Immutability)을 유지하며 새 데이터 병합
                this.tableData = [...this.tableData, ...this.flattenData(newRecords)];
                this.lastRecordId = newRecords[newRecords.length - 1].Id;
            }
        })
        .catch(err => {
            this.showToast('Error', '추가 데이터 로드 실패', 'error');
        })
        .finally(() => {
            target.isLoading = false;
        });
}
```

---

## 5. 데이터 접근 방식 비교 및 실무 가이드

상황별 데이터 접근 방식 선택 기준과 제한사항을 정리합니다.

| 비교 항목 | `@wire` (Apex / LDS) | Imperative Apex |
| :--- | :--- | :--- |
| **호출 시점** | 컴포넌트 라이프사이클 및 반응형 파라미터 변경 시 자동 | 이벤트 핸들러(버튼 클릭, 타이머 등)에서 명시적 실행 |
| **Apex 제약** | `@AuraEnabled(cacheable=true)` 필수 (DML 불가) | `@AuraEnabled` 선언 (DML 작업 가능) |
| **클라이언트 캐싱** | LDS 캐시 계층을 통한 자동 캐싱 | 기본 캐싱 없음 (호출 시마다 서버 통신) |
| **데이터 갱신 수단** | `refreshApex()` 활용 | 메서드 재호출 |
| **주요 사용 사례** | 폼 조회, 상세 화면, 반응형 필터 목록 | 트랜잭션 DML, 검색 버튼 기반 조회, 배치성 액션 |

---

## 실무 체크리스트

1. **`refreshApex`의 매개변수 확인**: `.data` 프로퍼티가 아닌 `@wire`의 반환 결과(Result 객체 자체)를 전달했는가?
2. **반응형 변수 접두사 검증**: 동적 파라미터에 `$`가 누락되어 초기값 `undefined` 상태로 고정되지 않았는가?
3. **불필요한 캐시 우회 방지**: 단순 조회 화면에서 무분별하게 Imperative Apex를 호출하여 서버 부하를 유발하고 있지 않은가?
4. **비동기 예외 처리**: `async/await` 패턴 사용 시 `try ~ catch ~ finally` 블록을 구성하고, `finally`에서 로딩 스피너(`isLoading = false`)를 반드시 해제하는가?
5. **Datatable 필드 평탄화**: 관계 필드(Lookup/Master-Detail)를 루프 내부가 아닌 데이터 수신 시점에 가공하여 렌더링 성능을 확보했는가?
