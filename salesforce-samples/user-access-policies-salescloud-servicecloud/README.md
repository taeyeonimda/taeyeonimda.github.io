# 🚀 Permission Set Group Bulk Safe 할당 서비스 (UserAccessAssignmentService)

- **원본 블로그 포스트**: `_posts/2026-12-10-user-access-policies-salescloud-servicecloud.md` (User Access Policies 심층 분석과 알아두면 유용한 Sales/Service Cloud 핵심 기능 3선)
- **예제 유형**: `Apex Classes + Test`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-12-11 15:06:41 +0900`)
- **생성 모델**: `gemini-3.8-flash`

## 📌 예제 개요
User Access Policies(UAP) 선언적 처리 외에 비즈니스 요구로 인해 Apex에서 권한을 동적으로 부여해야 할 때, PermissionSetAssignment의 중복 인덱스 오류를 사전에 필터링하고 부분 실패(Database.insert with allOrNone=false)를 허용하는 Bulk Safe 서비스 클래스 예제입니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `ApexClass` | `UserAccessAssignmentService` | `classes/UserAccessAssignmentService.cls` |
| `ApexClass` | `UserAccessAssignmentServiceTest` | `classes/UserAccessAssignmentServiceTest.cls` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. VS Code 터미널 또는 Salesforce CLI에서 배포된 클래스를 확인합니다: sf project deploy start -o 'AgentForce My'
2. Developer Console을 열고 'Debug' > 'Open Execute Anonymous Window'를 선택합니다.
3. 아래 anonymous_apex 스크립트를 입력한 뒤 'Execute' 버튼을 누릅니다.
4. 로그 패널에서 PermissionSetAssignment 레코드 삽입 여부 및 중복 필터링 동작을 확인합니다.

## ⚡ Anonymous Apex 빠른 실행

터미널에서 아래 명령어로 즉시 실행하거나 Developer Console에서 실행할 수 있습니다:

```bash
sf apex run --file scripts/apex/run_demo.apex --target-org "AgentForce My"
```

```apex
List<PermissionSetGroup> psgList = [SELECT Id, DeveloperName FROM PermissionSetGroup WHERE Status = 'Updated' LIMIT 1];
if (!psgList.isEmpty()) {
    Set<Id> targetUserIds = new Set<Id>{ UserInfo.getUserId() };
    UserAccessAssignmentService.assignPermissionSetGroupBulk(targetUserIds, psgList[0].Id);
    System.debug('UserAccessAssignmentService execution completed for PSG: ' + psgList[0].DeveloperName);
} else {
    System.debug('No active PermissionSetGroup found in Org. Create one in Setup to test execution.');
}
```

