# 🚀 Salesforce AI 개발자 문서(llms.txt & Markdown) 컨텍스트 생성기

- **원본 블로그 포스트**: `_posts/2026-11-30-bring-salesforce-developer-docs-into-your-ai-tools.md` (Salesforce 개발자 문서의 AI 혁신: llms.txt와 마크다운으로 AI 코딩 효율 극대화하기)
- **예제 유형**: `LWC + Apex Controller`
- **배포 상태**: `AgentForce My` Org 배포 완료 (`2026-11-30 15:44:11 +0900`)
- **생성 모델**: `gemini-3.6-flash`

## 📌 예제 개요
Salesforce 공식 개발자 문서의 llms.txt 및 .md(마크다운) URL 변환 규칙을 활용하여 AI 도구(Cursor, Claude 등)에 전달할 낭비 없는 컨텍스트 프롬프트를 자동 구성하는 실습 컴포넌트입니다. Org의 실시간 데이터(Account)와 마크다운 문서 링크를 결합하여 개발 생산성을 높이는 프롬프트를 체험할 수 있습니다.

## 📦 생성 및 배포된 메타데이터
| 종류 (Type) | 메타데이터 이름 (API Name) | 경로 |
| :--- | :--- | :--- |
| `ApexClass` | `BlogBringDeveloDocsCtrl` | `classes/BlogBringDeveloDocsCtrl.cls` |
| `ApexClass` | `BlogBringDeveloDocsTest` | `classes/BlogBringDeveloDocsTest.cls` |
| `LightningComponentBundle` | `blogBringDeveloDocsDemo` | `lwc/blogBringDeveloDocsDemo` |

## 🧪 `AgentForce My` Org에서 확인 및 테스트하는 방법
1. 1. Lightning App Builder에서 원하는 App 또는 Home 페이지에 'Blog: SF Docs AI Markdown & llms.txt Helper' LWC 컴포넌트를 추가하고 저장합니다.
2. 2. 첫 번째 탭 '1. URL & llms.txt Links'에서 개발자 문서 HTML URL을 입력하면 자동으로 토큰 절감형 .md URL로 스위칭되는 로직과 주요 Salesforce llms.txt 색인 목록을 확인합니다.
3. 3. 두 번째 탭 '2. Cursor / AI Prompt Generator'로 이동하여 원하는 프롬프트 주제(예: Apex Security)를 입력합니다.
4. 4. 'Create Sample Accounts' 버튼을 눌러 테스트 데이터를 생성한 후 'Generate AI Context Prompt' 버튼을 누릅니다.
5. 5. 생성된 마크다운 프롬프트를 복사하여 Cursor IDE나 Claude 프롬프트 입력창에 붙여넣어 사용하는 워크플로우를 테스트합니다.

## ⚡ Anonymous Apex 빠른 실행

터미널에서 아래 명령어로 즉시 실행하거나 Developer Console에서 실행할 수 있습니다:

```bash
sf apex run --file scripts/apex/run_demo.apex --target-org "AgentForce My"
```

```apex
String mdUrl = BlogBringDeveloDocsCtrl.convertToMarkdownUrl('https://developer.salesforce.com/docs/platform/lwc/guide/wire-using.html');
System.debug('=== Converted MD URL ===
' + mdUrl);

String prompt = BlogBringDeveloDocsCtrl.generateAiPromptContext(mdUrl, 'LWC Wire Best Practices');
System.debug('=== Generated AI Prompt Context ===
' + prompt);
```

