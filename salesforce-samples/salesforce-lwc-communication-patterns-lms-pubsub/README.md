# 🚀 LWC 컴포넌트 통신 아키텍처 (Parent-Child, CustomEvent, LMS)

- **원본 블로그 포스트**: `_posts/2026-12-10-salesforce-lwc-communication-patterns-lms-pubsub.md` (LWC 컴포넌트 통신 아키텍처 총정리: Parent-Child, CustomEvent부터 LMS까지)
- **예제 유형**: `LWC + Lightning Message Channel`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-12-11 15:12:28 +0900`)
- **생성 모델**: `gemini-3.6-flash`

## 📌 예제 개요
LWC 컴포넌트 간 통신 패턴(CustomEvent 및 Lightning Message Service) 예제입니다. quoteEditor HTML 템플릿 내 이벤트 핸들러 바인딩 표기법 오류(onclick="handleSaveSuccess" -> onclick={handleSaveSuccess})를 교정하여 정상 배포되도록 수정했습니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `LightningMessageChannel` | `QuoteMessageChannel` | `messageChannels/QuoteMessageChannel.messageChannel` |
| `LightningComponentBundle` | `childComponent` | `lwc/childComponent` |
| `LightningComponentBundle` | `childLineItem` | `lwc/childLineItem` |
| `LightningComponentBundle` | `parentContainer` | `lwc/parentContainer` |
| `LightningComponentBundle` | `quoteEditor` | `lwc/quoteEditor` |
| `LightningComponentBundle` | `quoteSummaryHeader` | `lwc/quoteSummaryHeader` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. 1. Salesforce AgentForce My Org에 접속 후 App Launcher에서 'Blog: Quote Editor' 또는 'Blog: Parent Container' 컴포넌트가 배치된 앱 페이지/홈 페이지로 이동하거나 Lightning App Builder로 추가합니다.
2. 2. 'Quote Editor (LMS Publisher)'의 'Send LMS Message (REFRESH)' 버튼을 클릭합니다.
3. 3. 동일 페이지에 위치한 'Quote Summary Header (LMS Subscriber)' 컴포넌트의 메시지가 수신되어 상태가 업데이트되는지 확인합니다.
4. 4. 'Parent Container' 화면에서 자식 컴포넌트의 'Remove Item' 버튼을 클릭하여 CustomEvent 수신 동작을 확인합니다.

