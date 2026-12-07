# 🚀 대용량 데이터(LDV) 환경 SOQL 청크 최적화 실습 (GoodOrderProcessor)

- **원본 블로그 포스트**: `_posts/2026-12-06-salesforce-soql-query-optimization-skinny-table-indexing.md` (대용량 데이터(LDV) 환경에서의 SOQL 쿼리 성능 최적화와 Query Plan 분석 실무 - Salesforce Apex 엔터프라이즈 아키텍처 #3)
- **예제 유형**: `Apex Classes + Test`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-12-07 09:56:34 +0900`)
- **생성 모델**: `gemini-3.8-flash`

## 📌 예제 개요
대용량 데이터 환경에서 Non-Selective Query 및 Heap Size(6MB) 고갈을 방지하기 위해 긍정 연산자(IN), 인덱싱된 표준 CreatedDate 범위 필터, 그리고 SOQL For Loop 200건 청크 패턴을 적용한 엔터프라이즈 최적화 Apex 예제입니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `ApexClass` | `GoodOrderProcessor` | `classes/GoodOrderProcessor.cls` |
| `ApexClass` | `GoodOrderProcessorTest` | `classes/GoodOrderProcessorTest.cls` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. Developer Console을 실행합니다 (Gear 아이콘 -> Developer Console).
2. 상단 메뉴에서 'Debug' -> 'Open Execute Anonymous Window'를 엽니다.
3. 아래 anonymous_apex 코드를 붙여넣고 'Execute'를 클릭합니다.
4. 로그 뷰어에서 'Debug Only' 체크박스를 선택하여 정상 실행 여부와 청크 집계 결과를 확인합니다.

## ⚡ Anonymous Apex 빠른 실행

터미널에서 아래 명령어로 즉시 실행하거나 Developer Console에서 실행할 수 있습니다:

```bash
sf apex run --file scripts/apex/run_demo.apex --target-org "AgentForce My"
```

```apex
GoodOrderProcessor.processUnpaidOrders();
System.debug('LDV SOQL 청크 최적화 프로세서 실행 완료');
```

