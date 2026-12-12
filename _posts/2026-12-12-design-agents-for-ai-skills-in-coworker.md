---
title: "Agentforce Coworker AI Skill과 전용 에이전트 연동: Apex·Flow 오케스트레이션 아키텍처"
description: "Agentforce Coworker GA에 맞춰 비즈니스 사용자가 정의한 AI Skill에서 기존 Apex 및 Flow 비즈니스 로직을 안전하고 빠르게 호출하는 에이전트 설계 패턴을 정리합니다."
date: 2026-12-12 22:42:37 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["agentforce", "apex", "flow", "ai-skills", "architecture", "coworker"]
mermaid: true
toc: true
---

Salesforce가 Agentforce Coworker의 **AI Skills** 기능을 정식 출시(GA)했습니다. 현업 비즈니스 사용자는 자연어 프롬프트를 통해 반복적인 업무를 Skill Builder에서 손쉽게 스킬 단위로 자동화할 수 있게 되었습니다.

하지만 실무 엔터프라이즈 환경에서 곧바로 벽에 부딪히는 지점이 있습니다. **Coworker의 AI Skill은 Apex 클래스, Flow, Prompt Template을 직접 호출할 수 없습니다.** 복잡한 갱신 위험도 산출(Risk Scoring)이나 이관(Escalation) 케이스 담당자 지정 같은 확정적(Deterministic) 로직은 이미 조직의 Apex와 Flow에 구축되어 있는데, 이를 AI Skill이 바로 실행할 방법이 막혀 있는 것입니다.

이 갭을 해결하는 실무 아키텍처는 **Apex와 Flow를 감싸는 '전문 하위 에이전트(Specialized Agent)'를 도구(Tool)로 배치하고, 상위 Coworker AI Skill이 이를 오케스트레이션(Handoff)하도록 설계하는 것**입니다. [Salesforce Developers Blog: Design Agents for AI Skills in Coworker](https://developer.salesforce.com/blogs/2026/12/design-agents-for-ai-skills-in-coworker)의 핵심 내용을 바탕으로, 현업 프로젝트에서 곧바로 적용 가능한 에이전트 설계 패턴과 실무 주의점을 정리합니다.

---

## 1. 아키텍처 개요: 역할 분리와 핸드오프 메커니즘

AI Skill과 전문 에이전트의 역할 경계를 명확히 분리해야 유지보수성과 재사용성을 확보할 수 있습니다.

- **AI Skill (오케스트레이션 계층)**: 현업 사용자나 개발자가 Skill Builder에서 생성. 여러 도구를 어떤 순서로 호출하고 사용자에게 어떤 포맷으로 브리핑할지 '절차(Steps)'만 정의합니다.
- **Agentforce 하위 에이전트 (실행 계층)**: 개발자가 구축. 단일 도메인(예: 갱신 리스크 분석, 케이스 에스컬레이션)의 확정적 로직(Apex, Flow)을 Agent Script 기반 Action으로 캡슐화합니다.

```mermaid
flowchart TD
    User["영업/CSM 담당자"] -->|"미팅 준비 프롬프트 입력"| Coworker["Agentforce Coworker"]
    Coworker -->|"Skill 실행"| Skill["AI Skill (Renewal Risk Review)"]
    
    subgraph Agents ["하위 전문 에이전트 (Tools)"]
        Skill -->|"병렬 호출 1"| AgentA["Renewal Desk 에이전트"]
        Skill -->|"병렬 호출 2"| AgentB["Escalation Desk 에이전트"]
    end
    
    AgentA -->|"Invocable Action"| ApexA["RenewalScoringService.cls (Apex)"]
    AgentB -->|"Flow Action"| FlowB["Assign_Executive_Owner (Flow)"]
    
    AgentA -->|"분석 텍스트 리턴"| Skill
    AgentB -->|"케이스 현황 리턴"| Skill
    Skill -->|"종합 브리프 생성 (90초 이내)"| Coworker
    Coworker --> User
```

### 소유권 및 권한 관리 매트릭스

현업 배포 시 표준 스킬은 IT 조직이 배포하고, 개인화된 브리핑 포맷이 필요한 사용자는 해당 스킬을 복사(Clone)하여 수정할 수 있도록 권한을 분리합니다.

| 구분 | 표준 스킬 배포 (IT/Admin 주도) | 사용자 맞춤형 스킬 (현업 주도) |
| :--- | :--- | :--- |
| **작성 주체** | 개발자 또는 시스템 관리자 | 비즈니스 현업 사용자 (CSM, Sales Rep) |
| **배포 방식** | 조직 전체 공개 및 `My Skills` 자동 배포 | 개인 `My Skills`에 저장 후 팀 내 공유 |
| **핵심 자산** | 전문 에이전트, Flow/Apex, 공통 스킬 | 복사한 스킬의 프롬프트 및 출력 서식 |
| **필요 권한 세트** | `AI Skill Manager` | `AI Skill User` |

---

## 2. 하위 에이전트 연동용 Apex 작성 패턴

에이전트가 호출할 Apex 클래스는 `@InvocableMethod`를 사용합니다. 이때 Coworker가 여러 에이전트를 오케스트레이션하고 응답을 취합할 수 있도록 **입출력 데이터 타입을 간결하고 명확한 텍스트 중심(Markdown 포함)**으로 설계해야 합니다.

### 안티 패턴 vs 실무 권장 패턴

#### Bad Case: 객체 그래프 전체 반환 및 불명확한 메타데이터
복잡한 SObject나 맞춤형 Lightning 컴포넌트 타입을 리턴하면 Coworker가 다른 에이전트의 결과와 텍스트를 자연스럽게 결합하지 못하고 인터랙티브 카드로 따로 분리해 버립니다.

```java
// BAD: Coworker가 텍스트 브리프로 요약하기 어렵고 에이전트 설명이 부실함
public with sharing class BadRenewalScoreService {
    @InvocableMethod(label='Get Score')
    public static List<Account> getScores(List<Id> accountIds) {
        // 전체 계정 SObject를 그대로 반환 -> LLM 토큰 낭비 및 요약 병목
        return [SELECT Id, Name, (SELECT Id, Amount FROM Opportunities) FROM Account WHERE Id IN :accountIds];
    }
}
```

#### Good Case: LLM 친화적 DTO 및 명확한 Description 제공
입출력 필드에 명확한 설명을 부여하고, 핵심 요약 텍스트와 세부 점수를 DTO 형태로 정제하여 반환합니다.

```java
public with sharing class RenewalScoringService {

    public class Request {
        @InvocableVariable(label='Account Name or ID' description='Salesforce Account record Id or exact Account Name' required=true)
        public String accountIdentifier;
    }

    public class Response {
        @InvocableVariable(label='Risk Score' description='Calculated renewal risk score from 0 to 100')
        public Integer riskScore;

        @InvocableVariable(label='Risk Category' description='Risk tier: Low, Medium, High, Critical')
        public String riskCategory;

        @InvocableVariable(label='Executive Summary' description='Markdown-formatted summary of key churn risk drivers')
        public String executiveSummary;
    }

    @InvocableMethod(
        label='Calculate Renewal Risk Score' 
        description='Evaluates open opportunities, usage metrics, and support history to calculate churn risk.'
    )
    public static List<Response> calculateRisk(List<Request> requests) {
        List<Response> responses = new List<Response>();

        // Invocable 벌크 인입 대비
        Set<String> identifiers = new Set<String>();
        for (Request req : requests) {
            if (String.isNotBlank(req.accountIdentifier)) {
                identifiers.add(req.accountIdentifier.trim());
            }
        }

        // 비즈니스 로직 및 SOQL 쿼리 실행
        Map<String, Account> accountMap = queryAccounts(identifiers);

        for (Request req : requests) {
            Response res = new Response();
            Account acc = accountMap.get(req.accountIdentifier);

            if (acc == null) {
                res.riskScore = -1;
                res.riskCategory = 'UNKNOWN';
                res.executiveSummary = '일치하는 고객사를 찾을 수 없습니다: ' + req.accountIdentifier;
            } else {
                // 비즈니스 룰 기반 위험도 산출 로직
                res.riskScore = 85;
                res.riskCategory = 'High';
                res.executiveSummary = String.format(
                    "- **고객사**: {0}\n- **위험 지수**: {1} (High)\n- **원인 분석**: 최근 90일간 미해결 P1 에스컬레이션 2건 및 ARR 갱신 계약 체결 지연",
                    new List<Object>{ acc.Name, res.riskScore }
                );
            }
            responses.add(res);
        }

        return responses;
    }

    private static Map<String, Account> queryAccounts(Set<String> identifiers) {
        Map<String, Account> results = new Map<String, Account>();
        for (Account acc : [
            SELECT Id, Name 
            FROM Account 
            WHERE Id IN :identifiers OR Name IN :identifiers 
            WITH USER_MODE 
            LIMIT 100
        ]) {
            results.put(acc.Id, acc);
            results.put(acc.Name, acc);
        }
        return results;
    }
}
```

---

## 3. Skill Builder 오케스트레이션 지침(Instructions) 작성법

에이전트를 생성한 뒤, Coworker Skill Builder의 `Tools` 탭에 해당 하위 에이전트들을 추가합니다. 지침(Instructions)의 `## Steps` 섹션에서는 **도구로 등록된 에이전트 API 명칭을 백틱(`)으로 정확히 지정**해야 Coworker가 의도를 파악하고 핸드오프를 수행합니다.

### Skill Builder Instructions 예시

```markdown
## Role
You are an Executive Briefing Assistant for Customer Success Managers preparing for executive sponsor reviews.

## Tools Available
- `Renewal_Desk`: Evaluates renewal risk score and contract issues for a given account.
- `Escalation_Desk`: Retrieves open P1/Escalated cases and identifies missing executive owners.

## Steps
1. Identify the target account name from the user's prompt.
2. In parallel, execute the following actions:
   a. Call `Renewal_Desk` with the account name.
   b. Call `Escalation_Desk` with the account name.
3. Consolidate the findings into a single structured executive brief:
   - **Executive Summary**: Put the Renewal Risk Score and primary drivers at the very top.
   - **Critical Escalations Table**: List open escalated cases. Highlight any case lacking an executive owner or target resolution date.
4. If either agent prompts for missing information (e.g., specific case ID or owner assignment), immediately ask the user and route their response back to that specific agent.
```

> Coworker는 에이전트 내부의 Topic Instructions까지 미리 읽지 않습니다. **상위 에이전트의 `Description`과 각 Topic의 `Description`만을 보고 핸드오프 여부를 결정**하므로, 에이전트 설명란에 수행 가능한 작업과 필요한 파라미터를 정확하게 기재해야 합니다.
{: .prompt-warning }

---

## 4. 실무 도입 시 핵심 고려사항 및 한계점

Agentforce 하위 에이전트 아키텍처를 프로덕션에 적용할 때 반드시 검토해야 하는 제약 사항입니다.

| 점검 항목 | 영향도 및 제약 조건 | 실무 권장 대응 전략 |
| :--- | :--- | :--- |
| **타임아웃 (90초)** | Coworker는 90초 이내에 핸드오프 및 응답 취합을 완료하지 못하면 타임아웃 오류를 반환합니다. | Apex `@InvocableMethod` 내부 SOQL 튜닝, 외부 API 동기 호출 최소화, 비동기 큐잉 대신 가벼운 계산 위주로 설계 |
| **Governor Limits** | 병렬 에이전트 호출 시 단일 트랜잭션 한도(SOQL 101, CPU Time)가 누적될 수 있습니다. | 하위 Action의 SOQL에 `WITH USER_MODE`를 적용하고 반복 쿼리를 전면 제거하여 단일 트랜잭션 부하를 억제 |
| **데이터 변경 안정성** | 레코드 업데이트 및 소유자 변경이 LLM 판단만으로 자동 커밋되면 데이터 왜곡 위험이 발생합니다. | Agent Script의 Action 정의에서 `require_user_confirmation: True` 속성을 설정해 사용자 승인 후 DML 수행 |
| **UI 렌더링 호환성** | 에이전트가 리턴하는 Lightning 커스텀 컴포넌트 카드는 Skill의 텍스트 종합 브리프에 병합되지 않습니다. | 여러 에이전트 결과를 결합해야 하는 스킬의 경우 DTO 반환 타입을 순수 텍스트(Markdown Table/List)로 통일 |

> 레코드를 수정하거나 이관하는 파괴적 액션(Destructive Actions)은 Agent Script 설정에서 반드시 `require_user_confirmation: True`를 선언하세요. 사용자가 최종 컨펌 버튼을 누르기 전까지 트랜잭션이 커밋되지 않도록 안전장치를 두어야 합니다.
{: .prompt-danger }

---

## 5. 엔지니어링 체크리스트

프로덕션 배포 전 다음 항목을 확인하여 런타임 오류 및 의도하지 않은 우회(Bypass)를 방지하세요.

- [ ] **도구 네이밍 일치**: Skill Builder의 Steps에 기재된 에이전트 이름이 `Tools`에 등록된 Agent API Name과 정확히 일치하는가?
- [ ] **Agent Description 정밀도**: 에이전트의 `description` 속성에 대상 레코드 유형, 필요 인자(Account Name 등), 처리 범위가 모호함 없이 서술되어 있는가?
- [ ] **응답 데이터 포맷**: 종합 브리핑에 쓰이는 Apex/Flow 응답이 컴포넌트 객체가 아닌 정제된 Markdown/텍스트 형태인가?
- [ ] **실행 시간 프로파일링**: 2개 이상의 에이전트가 호출되는 E2E 시나리오에서 전체 처리 시간이 60초 이내로 유지되는가?
- [ ] **권한 세트 할당**: 스킬 작성/실행 현업 사용자에게 `AI Skill User` 권한 세트가 정확히 부여되어 있는가?
