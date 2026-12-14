---
title: "Agentforce Coworker를 위한 AI Skill 연계 에이전트 설계 실무 가이드"
description: "Agentforce Coworker의 AI Skill이 가진 Apex/Flow 직접 호출 제약을 극복하고, 전용 에이전트를 도구로 연계해 비즈니스 로직을 안전하게 오케스트레이션하는 실무 설계 가이드와 최적화 팁을 정리합니다."
date: 2026-12-14 21:30:21 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["agentforce", "ai-skills", "coworker", "apex", "agent-script"]
mermaid: true
toc: true
---

Salesforce가 Agentforce Coworker의 **AI Skills** 기능을 정식 출시(GA)하면서 일반 비즈니스 사용자가 자연어로 반복 업무 워크플로우를 직접 정의할 수 있게 되었습니다. 하지만 현업 엔지니어링 관점에서 마주하는 첫 번째 기술적 장벽은 **AI Skill이 Apex, Flow, Prompt Template과 같은 확정적(Deterministic) 로직을 직접 호출할 수 없다**는 점입니다.

Salesforce Developers Blog의 [Design Agents for AI Skills in Coworker](https://developer.salesforce.com/blogs/2026/12/design-agents-for-ai-skills-in-coworker) 아티클에서는 이러한 구조적 갭을 메우기 위해 **특화된 Agentforce Agent를 브릿지(Tool)로 설계하고 AI Skill이 이를 오케스트레이션하도록 위임하는 패턴**을 제시합니다. 

이 글에서는 해당 개념을 바탕으로, 실제 엔터프라이즈 환경에서 비즈니스 로직을 안전하게 캡슐화하고 Coworker의 오케스트레이션 효율을 극대화하는 실무 설계 패턴을 정리합니다.

---

## Coworker와 AI Skill의 오케스트레이션 아키텍처

AI Skill은 자연어로 작성된 일련의 가이드라인(Instructions)에 불과합니다. 따라서 데이터베이스 트랜잭션, 정교한 리스크 스코어링 산출, 외부 API 연동과 같은 정적 로직은 개발자가 구축한 Agentforce Agent에 위임되어야 합니다.

```mermaid
flowchart TB
    subgraph CoworkerLayer ["Coworker 레이어 (Business Interface)"]
        User["비즈니스 사용자"] -->|"자연어 프롬프트 입력"| Coworker["Agentforce Coworker Engine"]
        Coworker -->|"의도 분석 및 실행"| Skill["AI Skill (Skill Builder)"]
    end

    subgraph AgentLayer ["특화 Agent 레이어 (Developer Tools)"]
        Skill -->|"Handoff (Agent 호출)"| AgentA["Renewal Desk Agent"]
        Skill -->|"Handoff (Agent 호출)"| AgentB["Escalation Desk Agent"]
    end

    subgraph CorePlatform ["Salesforce Core Platform"]
        AgentA --> Action1["Apex: Renewal Risk Scorer"]
        AgentA --> Action2["Data Cloud / Data Library"]
        AgentB --> Action3["Apex: Query Escalations"]
        AgentB --> Action4["Flow: Assign Case Owner"]
    end
```

이 구조의 핵심 장점은 **비즈니스 로직과 오케스트레이션의 명확한 관심사 분리(Separation of Concerns)**입니다. CS팀이나 지원팀의 에스컬레이션 처리 규칙(Apex/Flow)이 변경되더라도, 상위 Skill의 자연어 지침을 수정할 필요 없이 백엔드 에이전트 내부 로직만 유지보수하면 됩니다.

---

## 거버넌스 및 배포 모델: 개발자와 비즈니스 사용자의 역할 분담

현업에서는 스킬을 배포하는 방식에 따라 거버넌스 모델을 이원화해야 합니다.

| 구분 | 중앙 집중형 (Published Skill) | 셀프 서비스형 (User-built Skill) |
| :--- | :--- | :--- |
| **작성 주체** | 개발자 또는 시스템 관리자 | 현업 비즈니스 파트너 (CSM, 영업 등) |
| **작성 도구** | Agentforce Studio | Coworker 대화창 또는 Skill Builder |
| **배포 방식** | 전체/팀 단위 배포 (`My Skills` 자동 등록) | 개인 소유 후 필요 시 조직 내 공유 |
| **적합한 유즈케이스** | 전사 표준 컴플라이언스 준수 업무 (예: 분기 리뷰) | 개인 맞춤형 리포트 요약, 개인 작업 루틴 |
| **권한 세트** | `AI Skill Manager` (관리/통제) | `AI Skill User` (생성/실행) |

> 백엔드 Agent와 Apex/Flow는 항상 개발자가 구축하고 배포해야 합니다. 비즈니스 유저는 등록된 Agent를 마치 '레고 블록(Tool)'처럼 조합하여 Skill 지침을 작성합니다.
{: .prompt-info }

---

## 실패하지 않는 Agent 설계 실무 원칙

Coworker가 자연어로 사용자의 의도를 분석하여 적절한 Agent로 작업을 위임(Handoff)할 때, 가장 흔하게 발생하는 문제는 **핸드오프 실패(Bypass)**입니다. Coworker는 Topic 내부의 세부 지침을 보지 않고, **Agent 및 Topic의 Description 메타데이터만 확인**하여 위임 여부를 결정하기 때문입니다.

### 1. Agent Description은 모호함을 배제하고 명시적으로 작성

Agent의 기능이 겹치거나 설명이 추상적이면 의도 분석 엔진이 엉뚱한 에이전트를 호출하거나 호출을 건너뜁니다.

```yaml
# [Bad Case] 모호하고 포괄적인 설명 -> 핸드오프 누락 유발
description: "고객과 관련된 문제를 도와주는 에이전트입니다."

# [Good Case] 대상 객체, 수행 작업, 필수 파라미터가 명시된 설명
description: "Account의 미해결 에스컬레이션 및 고인입 Case를 조회하고, 담당 임원 및 해결 목표일을 지정합니다. 컨텍스트에서 Account가 불분명할 경우 사용자에게 Account 이름을 반드시 되물어 확인합니다."
```

### 2. Invocable Apex 구현 시 빠른 응답 보장 (90초 타임아웃 방어)

Coworker는 90초 이내에 핸드오프 및 응답 프로세스가 끝나지 않으면 타임아웃을 반환합니다. 병렬로 여러 Agent를 호출하는 복합 Skill의 경우 각 액션의 응답 속도가 전체 응답성을 좌우합니다.

다음은 에스컬레이션 케이스를 요약하여 반환하는 실무형 Apex Action 예시입니다. 대량 처리 환경을 염두에 두고 Governor Limits를 엄격히 준수해야 합니다.

```apex
public with sharing class AccountEscalationAction {

    public class Request {
        @InvocableVariable(label='Account ID' description='대상 Account의 18자리 Record ID' required=true)
        public Id accountId;
    }

    public class Response {
        @InvocableVariable(label='Summary' description='에이전트가 조합하기 쉬운 텍스트 요약')
        public String summaryText;
        
        @InvocableVariable(label='Open Escalated Count' description='미해결 에스컬레이션 건수')
        public Integer escalatedCount;
    }

    @InvocableMethod(
        label='Get Account Escalations' 
        description='특정 Account의 미해결 에스컬레이션 케이스 목록을 요약하여 반환합니다.'
    )
    public static List<Response> getEscalations(List<Request> requests) {
        List<Response> responses = new List<Response>();
        
        Set<Id> accountIds = new Set<Id>();
        for (Request req : requests) {
            if (req.accountId != null) {
                accountIds.add(req.accountId);
            }
        }

        if (accountIds.isEmpty()) {
            return responses;
        }

        // SOQL 101 방지: Bulk 패턴 유지 및 필요한 필드만 최소화 조회
        Map<Id, List<Case>> casesByAccount = new Map<Id, List<Case>>();
        for (Case c : [
            SELECT Id, CaseNumber, Subject, Priority, Status, Executive_Owner__c, Target_Resolution_Date__c, AccountId
            FROM Case
            WHERE AccountId IN :accountIds 
              AND IsEscalated = TRUE 
              AND IsClosed = FALSE
            WITH SECURITY_ENFORCED
            LIMIT 50
        ]) {
            if (!casesByAccount.containsKey(c.AccountId)) {
                casesByAccount.put(c.AccountId, new List<Case>());
            }
            casesByAccount.get(c.AccountId).add(c);
        }

        // 에이전트가 단일 브리프 형태로 병합할 수 있도록 텍스트 구조화
        for (Request req : requests) {
            Response res = new Response();
            List<Case> targetCases = casesByAccount.get(req.accountId);

            if (targetCases == null || targetCases.isEmpty()) {
                res.summaryText = '현재 미해결된 에스컬레이션 케이스가 없습니다.';
                res.escalatedCount = 0;
            } else {
                res.escalatedCount = targetCases.size();
                List<String> caseDetails = new List<String>();
                for (Case c : targetCases) {
                    String ownerStatus = String.isBlank(c.Executive_Owner__c) ? '[임원 미배정]' : '[임원 배정 완료]';
                    caseDetails.add('- Case #' + c.CaseNumber + ' (' + c.Priority + '): ' + c.Subject + ' ' + ownerStatus);
                }
                res.summaryText = String.join(caseDetails, '\n');
            }
            responses.add(res);
        }

        return responses;
    }
}
```

> **UI 컴포넌트 반환 시 주의점**  
> 에이전트 액션이 Lightning Web Component(LWC) 기반의 커스텀 카드를 반환하면 Coworker는 해당 카드를 독립된 형태로 렌더링하며 다른 에이전트의 결과와 하나의 브리프로 병합(Merge)하지 못합니다. 여러 에이전트의 데이터를 종합 요약해야 하는 스킬에서는 마크다운 형태의 **구조화된 텍스트(Text)**를 반환하도록 설계하세요.
{: .prompt-warning }

### 3. 데이터 변경(DML) 액션 전 안전망 설정

Flow나 Apex를 통해 레코드 업데이트(예: Case Owner 지정, Stage 변경 등)를 수행할 때는 Agent Script에서 반드시 사용자 확인 절차를 강제해야 합니다.

```yaml
# Agent Script Action 정의 스니펫
actions:
  assign_executive_owner:
    description: "에스컬레이션된 Case에 담당 임원과 해결 목표일을 배정합니다."
    target: "flow:Assign_Case_Executive_Owner"
    require_user_confirmation: true # DML 실행 전 사용자에게 실행 여부를 되묻도록 강제
```

---

## 실전 적용: Executive Sponsor Prep 통합 Skill 구성

다음은 현업 CSM(Customer Success Manager)이 고객사 임원 미팅 전에 브리핑을 받기 위해 호출하는 AI Skill의 실제 지침(Instructions) 구성 예시입니다.

```markdown
## Steps
1. 사용자가 요청한 Account 명을 기반으로 `Renewal_Desk` 에이전트를 호출하여 갱신 리스크 점수를 확인한다.
2. 미팅 준비 또는 에스컬레이션 점검 의도가 확인되면 동일 Account에 대해 `Escalation_Desk` 에이전트를 호출한다.
3. 최종 응답은 `Renewal_Desk`의 리스크 요인 분석을 상단에 요약하고, 그 아래 **에스컬레이션 현황** 섹션을 만들어 `Escalation_Desk` 결과를 표/리스트 형태로 구성한다.
4. 임원 배정이 누락되었거나 목표 해결일이 미입력된 Case가 있다면 반드시 강조하여 사용자에게 알린다.
5. 에이전트가 추가 정보(배정할 임원 이름 등)를 요구하면, 사용자에게 질의한 뒤 해당 에이전트에게 전달한다.
```

이와 같이 Skill을 작성하면 Coworker는 사용자가 "Harborview Bank 미팅 준비 도와줘"라고 입력했을 때, 두 에이전트를 병렬로 호출한 뒤 응답 데이터를 하나의 깔끔한 사전 브리핑 문서로 취합하여 제공합니다.

---

## 현업 도입 시 체크리스트

Agentforce Coworker 연계 에이전트를 프로덕션에 배포하기 전, 아래 항목을 필수적으로 점검해야 합니다.

- [ ] **Agent 단일 책임 원칙(SRP)**: 하나의 에이전트가 너무 많은 도메인을 포괄하고 있지 않은가?
- [ ] **Description 명확성**: Agent 및 Topic Description에 대상 SObject, 트리거 조건, 필요한 파라미터가 명시되어 있는가?
- [ ] **응답 지연 방어**: 외부 API 호출이나 무거운 SOQL로 인해 90초 Handoff Timeout을 초과할 가능성이 없는가?
- [ ] **DML 실행 승인**: 상태를 변경하거나 데이터를 생성/수정하는 액션에 `require_user_confirmation: true`가 설정되어 있는가?
- [ ] **권한 세트 분리**: 비즈니스 생성자(`AI Skill User`)와 시스템 관리자(`AI Skill Manager`) 권한이 적절히 프로비저닝되었는가?
- [ ] **텍스트 기반 출력 표준화**: 통합 브리프 작성이 목적인 에이전트의 출력이 LWC Card 대신 구조화된 Text/JSON 형식을 따르고 있는가?

Agentforce Coworker 환경에서 개발자의 역할은 단순히 프롬프트를 작성하는 것이 아니라, 현업 사용자가 안전하게 조립할 수 있는 **고신뢰도의 결정론적 도구(Deterministic Agent)**를 설계하고 공급하는 아키텍트로 확장되고 있습니다.
