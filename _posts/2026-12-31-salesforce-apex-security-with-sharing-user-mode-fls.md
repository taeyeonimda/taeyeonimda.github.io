---
title: "Apex 보안 취약점 완벽 방어: with sharing, stripInaccessible, 그리고 Database User Mode(WITH USER_MODE) - Salesforce 보안 & 거버넌스 #1"
description: "Salesforce Apex 개발 시 반드시 알아야 할 FLS, CRUD 검증과 with sharing, WITH USER_MODE, stripInaccessible을 활용한 실무 보안 가이드."
date: 2026-12-31 14:01:44 +0900
categories: ["Salesforce", "Security"]
tags: ["security", "with-sharing", "user-mode", "fls", "crud", "apex"]
mermaid: true
toc: true
---

Salesforce에서 커스텀 개발을 진행할 때, 관리자가 프로파일이나 권한셋(Permission Set)을 통해 특정 사용자에게 민감한 필드(예: 급여, 주민등록번호)의 접근 권한을 막아두었음에도 불구하고, LWC나 화면에서 해당 데이터가 그대로 노출되거나 무단으로 수정되는 보안 사고가 발생할 수 있습니다. 

이는 Salesforce의 Apex 엔진이 기본적으로 **System Mode**로 동작하여 사용자의 객체 권한(CRUD)과 필드 보안 수준(FLS)을 우회하기 때문입니다. 보안 감사를 통과하고 견고한 엔터프라이즈 시스템을 구축하기 위해 반드시 적용해야 하는 보안 제어 기법들을 살펴봅니다.

---

## 1. System Mode vs User Mode: 왜 Apex는 권한을 무시하는가?

Salesforce는 기본적으로 플랫폼 성능 최적화와 백그라운드 프로세스(배치, 트리거 등)의 안정적인 실행을 위해 Apex 코드를 **System Mode**로 실행합니다. 즉, 코드를 실행하는 사용자의 권한이 아니라, 코드 자체의 시스템 권한으로 데이터베이스에 접근합니다.

```mermaid
graph TD
    A["사용자 요청 (LWC / Trigger)"] --> B{"Apex 클래스 선언"}
    B -->|"(기본) without sharing"| C["System Mode 실행<br>(CRUD / FLS 무시)"]
    B -->|"with sharing"| D["User Mode (공유 규칙 적용)<br>+ System Mode (FLS/CRUD 무시)"|
    B -->|"WITH USER_MODE / User_Mode DML"| E["완전한 User Mode 실행<br>(공유 규칙 + CRUD + FLS 모두 강제)"]
    
    C --> F["데이터베이스 접근"]
    D --> F
    E --> F
```

> `with sharing`을 선언했다고 해서 사용자의 FLS(Field-Level Security)와 CRUD(Object-Level Permissions)까지 자동으로 검증되는 것은 아닙니다. `with sharing`은 오직 **공유 규칙(Sharing Rules, 레코드 레벨)**만 제어합니다. 필드 및 객체 레벨 보안은 별도의 명시적 처리가 필요합니다.
{: .prompt-warning }

---

## 2. 공유 키워드 3형제: with sharing, without sharing, inherited sharing

클래스를 정의할 때 사용하는 세 가지 키워드는 레코드 가시성(Sharing Rules)의 상속과 적용 범위를 결정합니다. 현업에서 어떤 키워드를 어떻게 조합해야 하는지 패턴을 확인해 보겠습니다.

### 안티 패턴 (Bad Case) vs 베스트 프랙티스 (Good Case)

#### Bad Case: 키워드 누락 및 무분별한 without sharing
```java
// 키워드를 명시하지 않으면 기본적으로 without sharing으로 동작할 위험이 있음
public class AccountController {
    public static List<Account> getAccounts() {
        // 시스템 권한으로 모든 회사의 계정 데이터가 조회됨 (보안 취약점)
        return [SELECT Id, Name, AnnualRevenue FROM Account];
    }
}
```

#### Good Case: 명시적인 키워드 선언과 inherited sharing 활용
```java
// 외부에서 호출되는 진입점(AuraEnabled 등) 클래스
public with sharing class AccountController {
    
    @AuraEnabled(cacheable=true)
    public static List<Account> getAccounts() {
        // 공유 규칙이 강제됨
        return [SELECT Id, Name, AnnualRevenue FROM Account WITH USER_MODE];
    }
}

// 유틸리티 또는 서비스 클래스 (호출하는 부모 클래스의 공유 컨텍스트를 상속받음)
public inherited sharing class AccountService {
    public static void processAccounts(List<Account> accList) {
        // 비즈니스 로직 처리
        update as user accList; // User Mode DML 적용
    }
}
```

---

## 3. 최신 표준: SOQL 'WITH USER_MODE'와 DML 'AccessLevel.USER_MODE'

과거에는 FLS와 CRUD를 검증하기 위해 `Schema.sObjectType.Account.isAccessible()` 같은 장황한 유효성 검사 코드를 일일이 작성해야 했습니다. (Boilerplate 코드 증가 및 성능 저하 원인) 

Salesforce는 이 문제를 해결하기 위해 쿼리와 DML 문에 직접 사용자 모드를 지정할 수 있는 네이티브 구문을 제공합니다.

### SOQL에서의 USER_MODE 적용

```java
public with sharing class ContactSelector {
    public static List<Contact> getContactsByAccount(Id accountId) {
        try {
            // WITH USER_MODE를 추가하면 FLS 위반 시 QueryException 발생
            return [
                SELECT Id, FirstName, LastName, Email, Phone 
                FROM Contact 
                WHERE AccountId = :accountId 
                WITH USER_MODE
            ];
        } catch (QueryException e) {
            // 예외 로깅 및 사용자 정의 에러 처리
            throw new AuraHandledException('데이터에 접근할 권한이 없습니다: ' + e.getMessage());
        }
    }
}
```

### DML에서의 USER_MODE 적용

DML 연산 시 `as user` 키워드나 `AccessLevel.USER_MODE`를 지정하면, 쓰기 권한이 없는 필드나 객체에 접근할 때 예외(`DmlException`)가 발생합니다.

```java
public with sharing class AccountService {
    public static void updateAccountRevenue(Id accId, Decimal newRevenue) {
        Account acc = new Account(Id = accId, AnnualRevenue = newRevenue);
        
        try {
            // Database 메서드에 AccessLevel.USER_MODE 전달
            Database.SaveResult result = Database.update(acc, AccessLevel.USER_MODE);
            
            // 또는 키워드 활용 가능: update as user acc;
        } catch (DmlException e) {
            // FLS(수정 권한 없음) 또는 CRUD(업데이트 권한 없음) 위반 시 캐치됨
            System.debug(LoggingLevel.ERROR, 'DML 보안 예외 발생: ' + e.getMessage());
            throw new AuraHandledException('계정 정보를 수정할 권한이 없습니다.');
        }
    }
}
```

> 기존 코드를 일괄 전환할 때는 `WITH USER_MODE` 적용 시점에 예상치 못한 `QueryException`이 발생할 수 있으므로, 단위 테스트(Unit Test)를 통해 프로파일별 권한 검증을 철저히 수행해야 합니다.
{: .prompt-tip }

---

## 4. SOQL Injection 방어: 바인드 변수와 escapeSingleQuotes

동적 SOQL(Dynamic SOQL)을 작성할 때 사용자 입력을 검증 없이 문자열로 조합하면 SOQL Injection 취약점에 노출됩니다.

### 안티 패턴 (Bad Case)
```java
public with sharing class SearchController {
    public static List<Account> searchAccounts(String searchKey) {
        // 취약점: searchKey에 "' OR Name != '" 같은 악의적 문자열이 들어가면 전체 데이터 노출
        String query = 'SELECT Id, Name FROM Account WHERE Name LIKE \'%' + searchKey + '%\'';
        return Database.query(query);
    }
}
```

### 베스트 프랙티스 (Good Case)
```java
public with sharing class SearchController {
    public static List<Account> searchAccounts(String searchKey) {
        // 1. 바인드 변수 활용 (가장 안전한 방법)
        // 동적 SOQL 내부에서도 콜론(:)을 통한 바인드 변수 사용 가능
        String sanitizedKey = '%' + searchKey + '%';
        return [SELECT Id, Name FROM Account WHERE Name LIKE :sanitizedKey WITH USER_MODE];
        
        /* 
         * 부득이하게 String 결합을 써야 하는 경우(예: 동적 필드명 지정 등):
         * String safeKey = String.escapeSingleQuotes(searchKey);
         * String query = 'SELECT Id, Name FROM Account WHERE Name LIKE \'%' + safeKey + '%\'';
         * return Database.query(query);
         */
    }
}
```

---

## 5. 실무 체크리스트 및 요약

프로젝트 코드 리뷰 시 아래 항목들을 반드시 점검하세요.

| 점검 항목 | 권장 기준 | 비고 |
| :--- | :--- | :--- |
| **클래스 공유 선언** | UI나 외부 API와 연동되는 컨트롤러는 `with sharing` 필수 | 서비스/유틸리티는 `inherited sharing` 권장 |
| **SOQL 보안** | 모든 SOQL 쿼리에 `WITH USER_MODE` 적용 검토 | 레거시 코드는 `stripInaccessible` 활용 검토 |
| **DML 보안** | `insert/update/delete as user` 또는 `AccessLevel.USER_MODE` 사용 | 시스템 레벨 백그라운드 처리가 아닌 경우 필수 |
| **동적 쿼리(Dynamic SOQL)** | 사용자 입력값은 바인드 변수(`:variable`) 또는 `String.escapeSingleQuotes()` 처리 | SOQL Injection 원천 차단 |

> 복잡한 기존 프로젝트를 한 번에 `WITH USER_MODE`로 전환하기 어렵다면, 조회된 데이터를 처리하기 전 `Security.stripInaccessible(AccessLevel.READ_WRITE, recordList)`를 사용하여 접근 불가능한 필드를 필터링하는 방식을 과도기적으로 적용할 수 있습니다.
{: .prompt-info }

<!-- automation-meta: {"track_key": "b", "track": "Track B (커리큘럼 시리즈 - Salesforce 보안 & 거버넌스 #1)", "source_url": null, "curriculum_id": "sf-sec-01"} -->
