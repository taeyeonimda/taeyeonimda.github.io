# 🚀 LWC @wire 캐싱 및 refreshApex / Imperative Apex 실습 예제

- **원본 블로그 포스트**: `_posts/2026-12-24-salesforce-lwc-wire-service-vs-imperative-apex-caching.md` (LWC 데이터 바인딩 심층 분석: @wire 서비스 vs Imperative Apex와 refreshApex 캐시 전략)
- **예제 유형**: `LWC + Apex Controller`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-12-24 16:23:55 +0900`)
- **생성 모델**: `gemini-3.6-flash`

## 📌 예제 개요
LWC 데이터 바인딩 시 @wire 어댑터 결과(WiredResult)를 보존하여 refreshApex를 올바르게 호출하는 패턴과 Imperative Apex를 통한 안전한 DML 처리 및 에러 파싱 패턴을 시연합니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `ApexClass` | `OpportunityController` | `classes/OpportunityController.cls` |
| `ApexClass` | `OpportunityService` | `classes/OpportunityService.cls` |
| `LightningComponentBundle` | `goodRefreshExample` | `lwc/goodRefreshExample` |
| `LightningComponentBundle` | `imperativeActionHandler` | `lwc/imperativeActionHandler` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. AgentForce My Org에 로그인하여 앱 런처에서 Opportunity 레코드 페이지 또는 Lightning App Page에 'goodRefreshExample' 및 'imperativeActionHandler' 컴포넌트를 배치합니다.
2. GoodRefreshExample: Apex 캐시 데이터가 렌더링된 후 'Refresh Apex Data' 버튼을 눌러 WiredResult 원본 객체를 기반으로 refreshApex가 에러 없이 성공적으로 수행되는지 토스트 메시지로 확인합니다.
3. ImperativeActionHandler: 버튼을 클릭하여 Apex 백엔드 메서드(updateStageStatus)가 Imperative로 실행되고 DML 성공 토스트 및 custom event가 디스패치되는지 확인합니다.

## ⚡ Anonymous Apex 빠른 실행

터미널에서 아래 명령어로 즉시 실행하거나 Developer Console에서 실행할 수 있습니다:

```bash
sf apex run --file scripts/apex/run_demo.apex --target-org "AgentForce My"
```

```apex
// Developer Console에서 OpportunityController 및 OpportunityService 검증
List<Opportunity> oppList = OpportunityController.getOppList(null);
System.debug('Wired Opp List Count: ' + oppList.size());

if (!oppList.isEmpty()) {
    Opportunity updatedOpp = OpportunityService.updateStageStatus(oppList[0].Id, 'Prospecting');
    System.debug('Updated Opp Stage: ' + updatedOpp.StageName);
}
```

