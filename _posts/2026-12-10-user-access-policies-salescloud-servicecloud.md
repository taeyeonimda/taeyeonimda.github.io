---
title: "User Access Policies 심층 분석과 알아두면 유용한 Sales/Service Cloud 핵심 기능 3선"
description: "User Access Policies의 동작 원리부터 Mixed DML 한계 극복, Restriction Rules 및 Status-Based Capacity까지 실무 운영 효율을 극대화하는 알짜 기능을 살펴봅니다."
date: 2026-12-10 14:11:00 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "architecture", "best-practices", "user-access-policies", "sales-cloud", "service-cloud"]
mermaid: true
toc: true
---

신규 입사자가 들어오거나 조직 개편으로 대규모 부서 이동이 발생할 때, 관리자가 수십 명의 사용자 화면을 열고 Permission Set, Group, Package License를 일일이 할당하는 작업은 운영 현장의 고질적인 병목 중 하나입니다.

이를 자동화하겠다고 `User` 오브젝트에 Apex Trigger를 걸어 `PermissionSetAssignment`나 `GroupMember`를 직접 insert하도록 구현했다가, Setup 오브젝트와 Non-Setup 오브젝트를 한 트랜잭션에서 수정할 때 발생하는 `MIXED_DML_OPERATION` 에러를 만나 비동기(`@future`, `Queueable`) 호출을 남발하게 되는 악순환을 흔히 겪습니다.

Salesforce가 Permission Set 중심 보안 모델로 완전히 전환되면서, 이를 선언적으로 해결할 수 있는 **User Access Policies(UAP)**가 정식 릴리스(GA)되었습니다. 이번 글에서는 UAP의 내부 동작 원리와 한계점을 살펴보고, 널리 알려지지 않았지만 실무 적용 시 아키텍처 복잡도를 획기적으로 낮춰주는 Sales Cloud 및 Service Cloud의 유용한 기능들을 함께 정리합니다.

---

## 1. User Access Policies(UAP) 아키텍처 및 동작 원리

User Access Policies는 사용자(User) 레코드의 특정 조건(예: Department = 'Sales', Country = 'KR')이 충족될 때, 별도의 커스텀 코드 없이 플랫폼 레벨에서 접근 권한 요소를 자동으로 **부여(Grant)**하거나 **회수(Revoke)**하는 선언적 엔진입니다.

### 지원하는 할당 대상
- **Permission Set** 및 **Permission Set Group**
- **Public Group** 및 **Queue**
- **Managed Package License**

### 라이프사이클 처리 흐름

```mermaid
flowchart TD
    A["User 레코드 생성 또는 변경 (Create/Update)"] --> B{"UAP 트리거 조건 평가"}
    B -- "조건 불일치" --> C["변경 없음"]
    B -- "조건 일치" --> D["플랫폼 비동기 권한 엔진 구동"]
    D --> E["Grant 항목 부여 (Permission Set, Group 등)"]
    D --> F["Revoke 항목 회수 (기존 권한 제거)"]
    E & F --> G["UserAccessPolicyLog 레코드 자동 생성 (감사 로그)"]
```

UAP는 실시간 트랜잭션 내부에서 동기식으로 무겁게 권한 테이블을 잠그는 대신, 플랫폼 내부 큐를 통해 백그라운드에서 안전하게 `PermissionSetAssignment` 및 `GroupMember` 테이블을 갱신합니다. 이 덕분에 관리자는 별도의 배치(Batch)나 스케줄러 없이도 권한 동기화를 유지할 수 있습니다.

> UAP는 사용자가 업데이트될 때뿐만 아니라, **마이그레이션 모드(Apply to Existing Users)**를 통해 기존 사용자 전체에 대해 일괄 소급 적용(Batch Backfill)하는 기능을 자체 제공합니다.
{: .prompt-info }

---

## 2. 안티 패턴 vs 베스트 프랙티스

### 안티 패턴: User 트리거 기반의 비동기 권한 수동 할당

아래 코드는 UAP 없이 개발팀이 흔히 구축하는 Apex 기반 권한 할당 방식입니다.

```apex
// [Anti-Pattern] User Trigger Handler
public with sharing class UserTriggerHandler {
    public static void assignPermissions(List<User> newUsers, Map<Id, User> oldUserMap) {
        Set<Id> salesUserIds = new Set<Id>();

        for (User u : newUsers) {
            // 부서가 Sales로 변경되었는지 감지
            if (u.Department == 'Sales' && (oldUserMap == null || oldUserMap.get(u.Id).Department != 'Sales')) {
                salesUserIds.add(u.Id);
            }
        }

        if (!salesUserIds.isEmpty()) {
            // MIXED_DML을 피하기 위해 Queueable 호출 남발
            System.enqueueJob(new AssignPermissionQueueable(salesUserIds));
        }
    }
}
```

#### 왜 안티 패턴인가?
1. **Queueable Limit 위험**: 사용자 대량 업데이트(Data Loader 작업 등) 시 200건 단위 청크(Chunk)마다 비동기 큐가 등록되어 단일 트랜잭션 큐 제한(50개)을 초과할 수 있습니다.
2. **트랜잭션 일관성 결여**: User 레코드 저장은 성공했으나 비동기 작업에서 실패하면 사용자는 로그인했음에도 메뉴나 필드를 보지 못하는 유령 상태가 발생합니다.
3. **Revoke(회수) 로직 복잡화**: 부서가 다른 곳으로 이동했을 때 기존 권한을 안전하게 제거하는 역추적 로직을 Apex로 짜면 코드가 비정상적으로 거대해집니다.

---

### 베스트 프랙티스: 선언적 UAP 적용 및 예외적 Apex 처리

사용자 속성에 기반한 표준 권한 부여/회수는 **User Access Policies(선언적)**에 완전히 위임하고, Apex는 순수 비즈니스 로직에 집중시킵니다.

#### Setup UI 구성 표준
1. **Setup > User Access Policies** 이동 후 신규 정책 생성.
2. **Criteria**: `User.Department EQUALS 'Sales'` AND `User.IsActive EQUALS True`.
3. **Actions (Grant)**:
   - Permission Set Group: `Sales_Core_Operations`
   - Managed Package License: `Salesforce CPQ`
   - Public Group: `KR_Sales_Rep_Group`
4. **Actions (Revoke)**:
   - Permission Set Group: `Support_Agent_Group` (타 부서 권한 자동 회수)

만약 외부 HR 시스템과의 연동 인터페이스로 인해 부득이하게 Apex에서 할당을 직접 트리거해야 하는 경우에는 비동기 큐를 남발하지 않고 플랫폼 표준 엔드포인트를 활용하거나, Bulk Safe한 전용 Service 레이어를 구축해야 합니다.

```apex
// [Best Practice] 불가피한 비즈니스 조건부 동적 할당 시 Bulk Safe 처리
public without sharing class UserAccessAssignmentService {
    public static void assignPermissionSetGroupBulk(Set<Id> userIds, Id permSetGroupId) {
        if (userIds.isEmpty() || permSetGroupId == null) return;

        // 1. 이미 할당된 사용자를 한 번의 SOQL로 필터링하여 중복 DML 방지
        Set<Id> alreadyAssigned = new Set<Id>();
        for (PermissionSetAssignment psa : [
            SELECT AssigneeId 
            FROM PermissionSetAssignment 
            WHERE PermissionSetGroupId = :permSetGroupId 
              AND AssigneeId IN :userIds
        ]) {
            alreadyAssigned.add(psa.AssigneeId);
        }

        List<PermissionSetAssignment> newAssignments = new List<PermissionSetAssignment>();
        for (Id uId : userIds) {
            if (!alreadyAssigned.contains(uId)) {
                newAssignments.add(new PermissionSetAssignment(
                    AssigneeId = uId,
                    PermissionSetGroupId = permSetGroupId
                ));
            }
        }

        // 2. 부분 실패 허용 처리 및 Governor Limit 방어
        if (!newAssignments.isEmpty()) {
            Database.SaveResult[] results = Database.insert(newAssignments, false);
            // 에러 로깅 핸들링 (중략)
        }
    }
}
```

> **코드 리뷰 포인트**: `PermissionSetAssignment`는 고유 인덱스가 걸려 있어 이미 부여된 레코드를 재삽입하면 에러가 발생합니다. DML 직전에 반드시 기존 할당 여부를 Map/Set으로 격리 검증해야 합니다.
{: .prompt-tip }

---

## 3. 현업에서 유용하게 쓰이는 Sales/Service Cloud 알짜 기능 3선

UAP와 마찬가지로 복잡한 커스텀 개발을 대체할 수 있지만, 현업에서 은근히 간과하는 기능 3가지를 정리합니다.

### 1) Restriction Rules (제한 규칙)
Salesforce의 공유 모델은 기본적으로 **허용(Permissive)** 방식입니다. 즉, OWD가 Private이더라도 Role 계층, Sharing Rules, Apex Sharing 중 하나만 만족하면 레코드가 보입니다.

- **기능 목적**: 특정 사용자군(예: 계약직, 외부 감사관)에 한해 **기존 공유 모델로 열린 권한을 강제로 닫는(Restrictive)** 필터를 적용합니다.
- **활용 대상**: Custom Object, Task, Event, Contract, TimeSheet 등.
- **실무 장점**: 커스텀 뷰나 Apex 트리거를 쓰지 않고도 "외부 계약직은 기밀 체크(`IsConfidential__c = true`)된 레코드를 일절 볼 수 없다"는 식의 컴플라이언스 요건을 쿼리 엔진 레벨에서 강제 차단합니다.

### 2) Muting Permission Sets (뮤팅 권한 집합)
Permission Set Group(PSG)을 사용할 때 단 하나의 권한만 예외로 빼기 위해 별도의 프로필이나 개별 권한 집합을 다시 쪼개는 비효율을 방지합니다.

- **동작 원리**: PSG 내부에 속한 특정 권한(예: `Delete Contacts`, `Export Reports`)에 대해 'Mute' 플래그를 설정하면, 상위 권한 집합들이 허용하고 있더라도 해당 그룹 사용자에게는 권한이 무효화됩니다.
- **적용 화면 흐름**:
  
```mermaid
flowchart LR
    PSG["Permission Set Group<br>(영업 공통 그룹)"] --> PS1["Sales Core (Read, Edit, Delete)"]
    PSG --> PS2["Marketing Ops (Export)"]
    PSG --> MPS["Muting Permission Set<br>(Delete 차단)"]
    PSG ==> Final["최종 권한: Read, Edit, Export<br>(Delete 권한 완전 제외)"]
```

### 3) Omni-Channel Status-Based Capacity (Service Cloud)
Service Cloud 옴니채널에서 상담원의 업무 부하를 측정할 때, 기본 설정은 상담원이 Service Console에서 탭(Tab)을 닫았는지 여부(Tab-Based)로 판단합니다.

- **실무 문제점**: 상담원이 퇴근할 때 탭을 끄지 않거나 강제 종료하면 용량이 비지 않아 새 인바운드 인입이 멈추거나, 탭을 실수로 닫아버려 미처리 Case가 남아있는데도 새 티켓이 계속 할당되는 혼란이 발생합니다.
- **해결책**: 상담원 용량 산정 기준을 탭 열림이 아닌 **레코드 상태(Status-Based)**(예: Case Status != 'Closed')로 변경하면, 탭 종료 여부와 무관하게 실제 활성 티켓 건수를 기반으로 공정하게 업무가 배분됩니다.

---

## 4. Governor Limits 및 운영 주의사항(Gotcha)

UAP와 권한 관리 아키텍처를 프로덕션 환경에 배포할 때 반드시 확인해야 할 제약 사항입니다.

| 기능 | 핵심 제한사항 (Governor Limits / Limits) | 실무 예방책 및 주의사항 |
| :--- | :--- | :--- |
| **User Access Policies** | 조직당 활성(Active) 정책 수 최대 20개 | 여러 단일 조건을 잘게 쪼개지 말고, 기준(Criteria) 필터 로직(AND/OR)을 묶어 통합 정책으로 운영 |
| **User Access Policies** | 정책당 최대 20개 작업(Action) 지정 가능 | 단일 Permission Set을 일일이 나열하지 말고, **Permission Set Group**을 만들어 1개 액션으로 묶어 할당 |
| **Restriction Rules** | 커스텀 오브젝트당 최대 2개 규칙 (Enterprise Edition 기준) | 조건 절에 비효율적인 다중 OR 조건을 지양하고, 인덱싱된 필드로 단순하게 설계 |
| **Apex User Sharing** | User 테넌트 Lock 경합 (Row Lock) | User 수정과 Permission 할당이 동시에 몰릴 경우 비동기 큐에서 타임아웃 발생 가능 (순차 배치 권장) |

> **대량 배포(Deployment) 주의사항**  
> User Access Policy는 Metadata API(`UserAccessPolicy` 타입)를 지원합니다. Sandbox에서 생성 후 프로덕션으로 배포할 때 정책 내부에서 참조하는 Permission Set, Public Group 등이 배포 매니페스트(`package.xml`)에 반드시 함께 포함되어 있어야 배포 오류가 발생하지 않습니다.
{: .prompt-warning }

---

## 5. 실무 아키텍처 점검 체크리스트

1. [ ] 신규 사용자 권한 할당을 위해 작성된 Apex Trigger나 `@future` 비동기 메서드가 남아있는가?
2. [ ] 권한 할당 기준이 단순한 User 필드 매핑(부서, 직급, 국가)이라면 UAP로 이관했는가?
3. [ ] Permission Set의 수가 과도하게 늘어나 관리 부담이 발생하지 않도록 Permission Set Group 및 Muting 기법을 도입했는가?
4. [ ] Service Cloud 인입 시 탭 강제 종료로 인한 배분 왜곡을 방지하기 위해 Status-Based Capacity가 고려되었는가?
5. [ ] 대량 데이터(Data Loader) 업데이트 시 UAP가 불필요하게 대량 트리거되지 않도록 정책 활성화 상태를 제어할 수 있는 운영 프로세스가 마련되었는가?
