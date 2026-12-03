---
title: "Salesforce Data 360 코드 확장에서 생성형 AI 모델 호출하기 (Python & LLM Gateway)"
description: "Data 360 코드 확장(Code Extension) 스크립트와 함수에서 Salesforce LLM 게이트웨이를 통해 생성형 AI 모델을 직접 호출하고 데이터 정제와 판단을 결합하는 실무 가이드"
date: 2026-12-04 08:48:48 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "data360", "generativeai", "python", "pyspark", "llm"]
mermaid: true
toc: true
---

Salesforce [Code Extensions: Call Generative Models from Scripts and Functions](https://developer.salesforce.com/blogs/2026/12/code-extensions-call-generative-models-from-scripts-and-functions) 아티클에서는 Data 360 환경 내에서 Python을 활용해 데이터를 정제하고, Salesforce 관리형 LLM 게이트웨이를 통해 생성형 AI 모델을 직접 호출하는 기능을 소개하고 있습니다.

정형화된 데이터 정제 규칙(Rules)과 유연한 판단력이 필요한 AI(Judgment)를 하나의 파이프라인에서 어떻게 결합하고 운영할 수 있는지 실무 관점에서 살펴봅니다.

---

## 1. 왜 코드 확장(Code Extension)과 생성형 AI를 결합해야 하는가?

엔터프라이즈 환경에서 고객 상담 데이터나 로그를 다룰 때, 순수 규칙 기반 처리와 AI 모델 단독 처리는 각각 명확한 한계를 지닙니다.

- **규칙(Rules)의 강점**: HTML 태그 제거, 개인정보(이메일, 전화번호) 마스킹, 중복 제거, 대소문자 정규화 등 결정론적(Deterministic) 작업에 최적화되어 있습니다.
- **AI(Judgment)의 강점**: 고객 불만 요약, 감성 분석(Sentiment Analysis), 검색 인덱스 청킹 최적화 등 비정형 텍스트의 맥락 파악에 뛰어납니다.

실무 프로젝트에서는 이 둘을 유기적으로 엮어야 합니다. 모델에 불필요한 노이즈(HTML, 중복 텍스트)를 보내지 않고 정제된 데이터만 입력함으로써 **API 비용을 절감**하고 **프롬프트 품질(Garbage In, Garbage Out 방지)**을 극대화할 수 있습니다.

```mermaid
graph TD
    A["Raw DLO / DMO (고객 상담 데이터)"] --> B["Python & Spark (정제 및 마스킹)"]
    B --> C{"중복 제거 및 최소 글자 수 필터링"}
    C -->|불필요한 행 스킵| D["비용 절감 및 토큰 최적화"]
    C -->|정제된 고유 텍스트| E["Salesforce LLM Gateway (sfdc_ai__DefaultGPT4Omni)"]
    E --> F["AI 판단 결과 (요약 및 감성 분석)"]
    F --> G["Enriched DLO / DMO (분석 준비 완료)"]
```

---

## 2. 두 가지 실행 방식: 스크립트(Scripts)와 함수(Functions)

Data 360 코드 확장은 용도에 따라 두 가지 형태로 제공되며, 두 방식 모두 Salesforce LLM 게이트웨이 호출을 지원합니다.

1. **코드 확장 스크립트 (Code Extension Script)**
   - 대규모 일괄(Batch) 데이터 변환에 사용됩니다.
   - 데이터 레이크 객체(DLO)나 데이터 모델 객체(DMO)를 읽어 Spark 기반으로 대량 변환 후 결과를 다시 DLO/DMO에 적재합니다.
2. **코드 확장 함수 (Code Extension Function)**
   - 플랫폼 기능(예: 검색 인덱스 청킹 등)에 커스텀 로직을 플러그인 형태로 밀어 넣을 때 사용됩니다.

---

## 3. 실무 예제: 고객 상담 케이스 정제 및 AI 분석 파이프라인

수천 건의 상담 케이스(`description__c`)가 포함된 대용량 DLO 데이터를 받아, 정규식으로 마스킹을 거친 뒤 LLM을 통해 한 줄 요약과 감성 레이블을 추출하는 파이프라인 구현 예시입니다.

```python
from pyspark.sql.functions import col, length, regexp_replace, substring, trim
from datacustomcode.client import Client, llm_gateway_generate_text_col
from datacustomcode.io.writer.base import WriteMode

MODEL_ID = "sfdc_ai__DefaultGPT4Omni"  # 조직에 구성된 AI 모델 ID
MIN_CHARS = 30   # 모델 호출 가치가 없는 짧은 텍스트 필터링
MAX_CHARS = 2000 # 프롬프트 크기 제한 유지

def clean_text(df):
    """원시 텍스트를 정제하고 프롬프트에 안전한 문자열로 변환"""
    text = col("description__c")
    text = regexp_replace(text, r"<[^>]+>", " ")  # HTML 태그 제거
    text = regexp_replace(text, r"[\w.+-]+@[\w-]+\.[\w.]+", "[EMAIL]")  # 이메일 마스킹
    text = regexp_replace(text, r"\+?\d[\d\s().-]{8,}\d", "[PHONE]")   # 전화번호 마스킹
    text = trim(regexp_replace(text, r"\s+", " "))  # 공백 정규화
    return df.withColumn("clean_description__c", substring(text, 1, MAX_CHARS))

def main():
    client = Client()
    cases = client.read_dlo("Support_Case__dll").select(
        "case_id__c", "description__c"
    )

    # 1단계: Python / Spark를 이용한 규칙 기반 정제 및 필터링
    prepared = (
        clean_text(cases)
        .filter(length("clean_description__c") >= MIN_CHARS)
        .dropDuplicates(["clean_description__c"])  # 동일 텍스트 중복 제거로 모델 호출 최소화
        .drop("description__c")
    )

    # 2단계: LLM 게이트웨이를 통한 AI 모델 호출 (구조체 반환)
    summary = llm_gateway_generate_text_col(
        "Summarize this support case in one short sentence: {text}",
        {"text": col("clean_description__c")},
        model_id=MODEL_ID,
    )
    
    sentiment = llm_gateway_generate_text_col(
        "Reply with one word, Positive, Neutral, or Negative, "
        "for the customer's tone in this case: {text}",
        {"text": col("clean_description__c")},
        model_id=MODEL_ID,
    )

    # 3단계: 결과 분해 및 에러 핸들링 컬럼 구성
    enriched = (
        prepared.withColumn("summary_result", summary)
        .withColumn("sentiment_result", sentiment)
        .withColumn("case_summary__c", col("summary_result")["response"])
        .withColumn("case_sentiment__c", col("sentiment_result")["response"])
        .withColumn("llm_status__c", col("summary_result")["status"])
        .withColumn("llm_error__c", col("summary_result")["error_message"])
        .drop("summary_result", "sentiment_result")
    )

    # 결과물 DLO 저장
    client.write_dlo(
        "Enriched_Support_Case__dlm",
        enriched,
        mode=WriteMode.UPSERT,
        primary_keys=["case_id__c"]
    )

if __name__ == "__main__":
    main()
```

> 각 LLM 호출 결과는 `status`, `response`, `error_code`, `error_message`를 포함하는 구조체(Struct) 형태 반환되므로, 개별 행 단위 에러 처리가 용이합니다.
{: .prompt-tip }

---

## 4. 실무 도입 시 주의사항 및 체크리스트

대규모 데이터 환경과 AI API를 연동할 때는 아래 요소들을 반드시 사전에 검토해야 합니다.

| 구분 | 주요 고려사항 | 대응 방안 |
| :--- | :--- | :--- |
| **비용 및 토큰 관리** | 무분별한 대량 호출로 인한 LLM API 비용 폭증 | 정제 단계에서 중복 제거(`.dropDuplicates`) 및 최소 길이 필터링 선행 |
| **에러 핸들링** | 특정 행의 LLM 응답 실패 시 전체 잡(Job) 중단 여부 | 구조체 내부의 `status` 및 `error_message`를 별도 컬럼으로 분리하여 실패 건 추적 및 재처리 구현 |
| **보안 및 규정 준수** | 민감 정보(PII) 유출 위험 | LLM 프롬프트 전달 전, 파이썬 정규식을 통한 선제적 마스킹 필수 적용 |
| **성능 최적화** | 분산 환경(Spark)에서의 병목 현상 | 적절한 파티셔닝 전략 수립 및 불필요한 컬럼 조기 드롭 |

### 실무 체크리스트
- [ ] 모델에 입력되기 전 HTML 태그 및 연락처 정보가 완전히 제거/마스킹 되었는가?
- [ ] 동일한 텍스트에 대한 중복 모델 호출을 방지하는 로직이 포함되었는가?
- [ ] API 호출 실패(Rate Limit 또는 Timeout 등) 시 데이터를 유실하지 않고 에러 상태를 기록하는가?
- [ ] 조직(Org)에 허용된 올바른 모델 ID(`sfdc_ai__...`)가 설정되었는가?

---

## 5. 요약

Salesforce Data 360 코드 확장에서 제공하는 생성형 모델 호출 기능은, **규칙 기반의 안정적인 전처리**와 **AI 기반의 유연한 판단력**을 단일 파이프라인에서 완벽하게 결합할 수 있는 실용적인 아키텍처를 제공합니다. 외부 시스템으로 데이터를 반출할 필요 없이 플랫폼 내부에서 안전하게 실행되므로, 보안성과 개발 생산성 측면에서 엔터프라이즈향 AI 도입의 강력한 대안이 될 것입니다.
