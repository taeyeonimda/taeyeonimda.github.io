---
title: "LWC 컴포넌트 통신 아키텍처 총정리: Parent-Child, CustomEvent부터 LMS까지"
description: "LWC 개발 시 자주 겪는 컴포넌트 간 데이터 전달 문제, CustomEvent 버블링 범위 설정, LMS 메모리 누수 방지 기법을 실무 코드 위주로 명쾌하게 정리합니다."
date: 2026-12-10 22:02:25 +0900
categories: ["Salesforce", "LWC"]
tags: ["lwc", "lightning-web-components", "lms", "custom-event", "frontend"]
mermaid: true
toc: true
---

복잡한 B2B CRM 화면을 LWC(Lightning Web Components)로 개발하다 보면 컴포넌트 간 상태 동기화 문제가 자주 발생합니다. 견적(Quote) 상세 페이지에서 하위 품목(Line Item) 컴포넌트의 가격이 변경되었을 때, 멀리 떨어진 헤더 요약 컴포넌트나 유틸리티 바의 할산 계산기가 즉시 업데이트되지 않거나, 불필요한 전체 재렌더링으로 화면 렌더링 지연이 발생하는 상황이 대표적입니다.

이러한 문제를 해결하기 위해서는 컴포넌트의 관계와 배치 위치에 맞는 올바른 **통신 아키텍처(Communication Architecture)**를 선택해야 합니다.

## 컴포넌트 통신 방식 선택 기준

LWC에서는 컴포넌트 간 물리적/논리적 위치 관계에 따라 적용할 수 있는 데이터 전달 방식이 명확히 구분됩니다. 무조건적인 메시지 채널 남용이나 깊은 세대 간 데이터 전달(Prop Drilling)은 유지보수성을 저해합니다.

```mermaid
flowchart TD
    Start["컴포넌트 간 통신 필요"] --> CheckRelation{"두 컴포넌트가 계층 구조인가?"}
    
    CheckRelation -- "YES" --> ParentChild{"통신 방향이 어떻게 되는가?"}
    ParentChild -- "부모 -> 자식" --> ApiProp["@api Property 및 Method 활용"]
    ParentChild -- "자식 -> 부모" --> CustomEvt["CustomEvent 발동 (Dispatch)"]
    
    CheckRelation -- "NO (형제/독립 컴포넌트)" --> CheckDOM{"같은 DOM / Flexipage에 존재하는가?"}
    CheckDOM -- "독립된 DOM 트리 또는 유틸리티 바" --> LMS["Lightning Message Service (LMS)"]
    CheckDOM -- "동일 템플릿 내 단순 sibling" --> ParentMediation["부모 컴포넌트 중계 (State Lifting)"]
```

---

## 1. 부모 → 자식 통신: `@api` 프로퍼티와 불변성(Immutability)

부모 컴포넌트에서 자식 컴포넌트로 데이터를 전달할 때는 `@api` 데코레이터를 사용합니다. LWC의 단방향 데이터 흐름(Unidirectional Data Flow) 원칙에 따라 자식 컴포넌트로 전달된 `@api` 프로퍼티는 **읽기 전용(Read-only)** 상태가 됩니다.

> 자식 컴포넌트 내부에서 부모로부터 전달받은 `@api` 객체나 배열의 속성을 직접 수정하려고 하면 `Set property of read-only object` 런타임 에러가 발생하거나 반응형(Reactivity) 추적이 파괴됩니다.
{: .prompt-warning }

### 안티 패턴 vs 베스트 프랙티스

#### ❌ BAD: 자식 컴포넌트에서 `@api` 바인딩 객체 직접 변경
자식 컴포넌트 내부에서 부모가 전달한 객체의 내부 필드를 직접 수정하면 데이터 흐름의 주도권이 깨지고 원인 추적이 어려운 버그가 발생합니다.

```javascript
// childComponent.js (BAD)
import { LightningElement, api } from 'lwc';

export default class ChildComponent extends LightningElement {
    @api recordDetail;

    handleStatusChange(event) {
        // ❌ 경고/에러 발생: @api로 전달된 객체의 프로퍼티를 직접 수정
        this.recordDetail.Status = event.target.value; 
    }
}
```

#### ⭕ GOOD: 얕은/깊은 복사를 통한 로컬 상태 관리 및 변경 이벤트 발동
부모로부터 받은 데이터를 내부 작업용으로 복사하여 사용하거나, 원본 변경이 필요한 경우 이벤트로 부모에게 요청해야 합니다.

```javascript
// childComponent.js (GOOD)
import { LightningElement, api } from 'lwc';

export default class ChildComponent extends LightningElement {
    _recordDetail;
    localRecord;

    @api 
    get recordDetail() {
        return this._recordDetail;
    }
    set recordDetail(value) {
        this._recordDetail = value;
        // ⭕ 읽기 전용 객체를 안전하게 얕은 복사(Shallow Copy)하여 로컬 상태로 분리
        this.localRecord = value ? { ...value } : {};
    }

    handleStatusChange(event) {
        this.localRecord.Status = event.target.value;
        
        // 부모에게 데이터 변경 사실을 알림
        this.dispatchEvent(new CustomEvent('statuschange', {
            detail: { updatedStatus: this.localRecord.Status }
        }));
    }
}
```

### 자식 메서드 직접 호출 (`@api` Method)
단순 데이터 전달을 넘어 자식 컴포넌트 내부의 폼 리셋, 팝업 오픈 등의 동작을 명시적으로 지시할 때는 `@api` 메서드를 활용합니다.

```javascript
// childComponent.js
import { LightningElement, api } from 'lwc';

export default class ChildComponent extends LightningElement {
    @api
    resetForm() {
        const inputFields = this.template.querySelectorAll('lightning-input');
        if (inputFields) {
            inputFields.forEach(field => field.reset());
        }
    }
}
```

---

## 2. 자식 → 부모 통신: `CustomEvent`와 Shadow DOM 경계

자식 컴포넌트가 부모에게 상태 변경을 알릴 때는 표준 `CustomEvent`를 사용합니다. 이때 Web Components의 **Shadow DOM encapsulation** 특성으로 인해 `bubbles`와 `composed` 옵션 조합을 정확히 이해하고 설정해야 합니다.

### CustomEvent 이벤트 버블링 옵션 조합표

| `bubbles` | `composed` | 버블링 범위 및 특징 | 실무 권장 사용처 |
| :--- | :--- | :--- | :--- |
| `false` | `false` | **(기본값)** 이벤트가 생성된 요소의 **직속 부모 HTML**에만 전달됨. Shadow DOM 경계를 넘지 않음. | **가장 권장됨**. 단순 직속 부모-자식 간 이벤트 전달 |
| `true` | `false` | 동일한 Shadow DOM 내부 트리 상위 요소로 캡처되며 올라감. Shadow DOM 경계는 넘지 못함. | 자식 컴포넌트 템플릿 내부의 슬롯(slot) 요소 간 이벤트 전달 |
| `true` | `true` | **Shadow DOM 경계를 뚫고** 최상위 DOM 트리까지 이벤트가 전파됨. | 전역 DOM 레벨의 캡처가 불가피한 특수 유틸리티 컴포넌트 |

> `bubbles: true`와 `composed: true`를 무분별하게 남발하면 Shadow DOM 경계를 넘어 상위의 원치 않는 컴포넌트 캡처 레벨까지 이벤트가 오염(Pollution)될 위험이 있습니다. 특별한 사유가 없다면 기본값(`false`, `false`)을 사용하세요.
{: .prompt-tip }

### 실무 구현 코드 (Good Case)

```javascript
// childLineItem.js
import { LightningElement } from 'lwc';

export default class ChildLineItem extends LightningElement {
    handleRemove() {
        // ⭕ payload는 detail 객체에 담고, 이벤트 명은 소문자로 전달 (kebab-case 전파 규칙 권장)
        const removeEvent = new CustomEvent('itemremove', {
            detail: { itemId: '00k5g000001234AAA' },
            bubbles: false,
            composed: false
        });
        this.dispatchEvent(removeEvent);
    }
}
```

```html
<!-- parentContainer.html -->
<template>
    <!-- ⭕ 하이픈 규칙(kebab-case) 이벤트 핸들러 바인딩: onitemremove -->
    <c-child-line-item onitemremove={handleItemRemove}></c-child-line-item>
</template>
```

```javascript
// parentContainer.js
import { LightningElement } from 'lwc';

export default class ParentContainer extends LightningElement {
    handleItemRemove(event) {
        // event.detail 객체를 통해 전달받은 데이터 추출
        const itemId = event.detail.itemId;
        console.log(`Removed Item ID: ${itemId}`);
    }
}
```

---

## 3. 계층 관계가 없는 독립 컴포넌트: Lightning Message Service (LMS)

동일한 Lightning Page 안에서 전혀 다른 영역에 위치하거나, Utility Bar, Console Tab, Aurora/Visualforce 페이지와 통신해야 하는 경우 **Lightning Message Service (LMS)**가 표준 해법입니다.

LMS는 전역 pub/sub 패턴으로 작동하며, 컴포넌트 파괴 시 **구독 해제(Unsubscribe)**를 명시적으로 처리하지 않으면 메모리 누수(Memory Leak)가 발생하여 이전 탭의 데이터가 남아있거나 중복 이벤트가 실행될 수 있습니다.

### Step 1: Lightning Message Channel 정의 (XML)
`force-app/main/default/messageChannels/` 경로에 XML 파일을 생성합니다.

```xml
<!-- QuoteMessageChannel.messageChannel-meta.xml -->
<?xml version="1.0" encoding="UTF-8"?>
<LightningMessageChannel xmlns="http://soap.sforce.com/2006/04/metadata">
    <masterLabel>QuoteMessageChannel</masterLabel>
    <isExposed>true</isExposed>
    <description>견적서 상태 및 금액 변경 전파용 메시지 채널</description>
    <lightningMessageFields>
        <fieldName>quoteId</fieldName>
        <description>변경 데이터의 Record ID</description>
    </lightningMessageFields>
    <lightningMessageFields>
        <fieldName>actionType</fieldName>
        <description>행위 타입 (REFRESH, CALCULATE)</description>
    </lightningMessageFields>
</LightningMessageChannel>
```

### Step 2: Publisher (발행자) 컴포넌트

```javascript
// quoteEditor.js
import { LightningElement, wire } from 'lwc';
import { publish, MessageContext } from 'lightning/messageService';
import QUOTE_CHANNEL from '@salesforce/messageChannel/QuoteMessageChannel__c';

export default class QuoteEditor extends LightningElement {
    // ⭕ MessageContext를 wire로 주입받아 라이프사이클 관리 이점을 취함
    @wire(MessageContext)
    messageContext;

    handleSaveSuccess() {
        const payload = {
            quoteId: '0Q05g000000XXXXAAA',
            actionType: 'REFRESH'
        };
        // 메시지 발행
        publish(this.messageContext, QUOTE_CHANNEL, payload);
    }
}
```

### Step 3: Subscriber (구독자) 컴포넌트 & 메모리 누수 방지

#### ⭕ GOOD: `disconnectedCallback`을 통한 안전한 메모리 해제

```javascript
// quoteSummaryHeader.js
import { LightningElement, wire } from 'lwc';
import { subscribe, unsubscribe, APPLICATION_SCOPE, MessageContext } from 'lightning/messageService';
import QUOTE_CHANNEL from '@salesforce/messageChannel/QuoteMessageChannel__c';

export default class QuoteSummaryHeader extends LightningElement {
    subscription = null;

    @wire(MessageContext)
    messageContext;

    // 컴포넌트가 DOM에 연결될 때 구독 시작
    connectedCallback() {
        this.subscribeToMessageChannel();
    }

    // 컴포넌트가 DOM에서 제거될 때 반드시 구독 해제 (메모리 누수 방지 핵심)
    disconnectedCallback() {
        this.unsubscribeFromMessageChannel();
    }

    subscribeToMessageChannel() {
        if (!this.subscription) {
            this.subscription = subscribe(
                this.messageContext,
                QUOTE_CHANNEL,
                (message) => this.handleMessage(message),
                { scope: APPLICATION_SCOPE } // 필요 시 앱 전역 스코프 설정
            );
        }
    }

    unsubscribeFromMessageChannel() {
        if (this.subscription) {
            unsubscribe(this.subscription);
            this.subscription = null;
        }
    }

    handleMessage(message) {
        if (message.actionType === 'REFRESH') {
            console.log(`Header refreshed for Quote: ${message.quoteId}`);
            // 로직 실행 (예: Apex Imperative Call로 다시 조회)
        }
    }
}
```

---

## 성능 고려사항 및 실무 아키텍처 체크리스트

| 구별 항목 | `@api` Property/Method | CustomEvent | Lightning Message Service (LMS) |
| :--- | :--- | :--- | :--- |
| **통신 방향** | Top -> Down (부모 -> 자식) | Bottom -> Up (자식 -> 부모) | Any -> Any (N : N 관계) |
| **의존성 결합도** | 강한 결합 (Direct Relation) | 느슨한 결합 (Loose Coupling) | 완전 분리 (Decoupled) |
| **성능 오버헤드** | 없음 (가장 빠름) | 미미함 (DOM 버블링) | 메시지 브로커 경유로 약간 발생 |
| **메모리 관리** | 프레임워크 자동 처리 | 프레임워크 자동 처리 | **개발자가 `unsubscribe()` 직접 관리 필요** |

### 코드 리뷰 체크리스트

1. **`@api` 객체 수정 여부**: 자식 컴포넌트 내부에서 `@api`로 전달받은 객체나 배열을 직접 mutating(수정)하고 있지 않은가?
2. **이벤트 명명 규칙**: CustomEvent 이름 작성 시 대문자나 하이픈 사용 오류 없이 **전부 소문자(lowercase)** 또는 **kebab-case** 가이드를 준수했는가? (`onstatus_change` ❌ -> `onstatuschange` ⭕)
3. **Event Bubbling 남용**: 불필요하게 `composed: true` 및 `bubbles: true`를 함께 사용하여 캡처 범위를 Shadow DOM 외부로 노출시키지 않았는가?
4. **LMS Unsubscribe 누락**: LMS 사용 시 `disconnectedCallback()`에서 `unsubscribe()` 핸들러 처리가 누락되어 탭 이동 시 메모리 누수가 발생하지 않는가?
