---
title: "Salesforce Data 360 Code Extension: Python과 LLM Gateway 결합을 통한 대용량 데이터 전처리 및 분석 자동화"
description: "Data 360 Code Extension에서 Salesforce LLM Gateway를 직접 호출하여 파이썬 정제 로직과 생성형 AI 요약/감정 분석을 결합하는 최직관적 실무 패턴을 다룹니다."
date: 2026-12-08 18:51:49 +0900
categories: ["Salesforce", "Tech Insights"]
tags: ["salesforce", "data cloud", "data 360", "llm gateway", "python", "spark"]
mermaid: true
toc: true
---

Salesforce Data 360(구 Data Cloud) 환경에서 고객 문의(Case), 상담 내역, 텍스트 로그 등 거대한 텍스트 데이터를 처리할 때 자주 마주치는 난제가 있습니다. 단순한 정규식이나 규칙(Rule) 기반 로직만으로는 문맥과 감정을 파악하기 어렵고, 그렇다고 모든 원시(Raw) 데이터를 그대로 생성형 AI(LLM)에 밀어 넣기에는 **토큰 비용, PII(개인정보) 유출 위험, 중복 호출 문제**가 발생합니다.

Salesforce Developers Blog에 공개된 아티클 [Code Extensions: Call Generative Models from Scripts and Functions](https://developer.salesforce.com/blogs/2026/12/code-extensions-call-generative-models-from-scripts-and-functions)에서는 이러한 문제를 해결하기 위해 **Data 360 Code Extension(Python/Spark) 내에서 Salesforce LLM Gateway를 직접 호출하는 방식**을 발표했습니다.

규칙에 강한 Python과 문맥 판단에 강한 LLM을 하나의 파이프라인으로 결합하는 실무 아키텍처와 엔터프라이즈 코드 구현 패턴을 정리합니다.

---

## 1. 왜 Python과 LLM을 함께 써야 하는가?

단순히 특정 필드 하나를 LLM 프롬프트에 넣고 결과를 받는 것은 굳이 Code Extension을 쓰지 않아도 에이전트나 표준 AI 기능으로 가능합니다. 하지만 엔터프라이즈 데이터 파이프라인에서는 **LLM 호출 앞뒤로 실행되는 데이터 가공 로직**이 성능과 비용을 좌우합니다.

### 기존 방식의 한계 vs Code Extension + LLM 결합 구조

| 구분 | 단순 LLM 호출 방식 | Code Extension + LLM Gateway 결합 방식 |
| :--- | :--- | :--- |
| **전처리 (Data Cleaning)** | HTML 태그, 불필요한 공백 등이 그대로 프롬프트에 포함됨 | PySpark 정규식으로 HTML 제거, PII 마스킹 처리 후 전달 |
| **비용 효율성** | 동일/유사 문장에 대해 매번 API 호출 (토큰 낭비) | 중복 텍스트(`dropDuplicates`) 사전 제거 후 1회만 호출 |
| **데이터 범위** | 텍스트 길이에 대한 제약 관리가 어려움 | 최소/최대 자릿수 컷오프로 일정한 프롬프트 크기 유지 |
| **보안 및 규준** | 이메일, 전화번호 등 개인정보가 외부 LLM에 노출될 위험 | 파이썬 로직에서 사전 마스킹(`[EMAIL]`, `[PHONE]`) 후 호출 |
| **실행 위치** | 외부 시스템으로 데이터를 내보낸 뒤 처리 | Data 360 내부에서 데이터 이동 없이 Spark 배치로 실행 |

---

## 2. 전체 데이터 처리 흐름 (Data Flow)

Data 360 Code Extension Script는 데이터 레이크 객체(DLO) 또는 데이터 모델 객체(DMO)를 읽어와 분산 환경(Spark)에서 전처리를 수행한 뒤, 필요한 행에 대해서만 Salesforce LLM Gateway를 통해 생성형 모델을 호출합니다.

```mermaid
flowchart TD
    A["1. DLO 데이터 읽기 (Support_Case__dll)"] --> B["2. PySpark 전처리 (clean_text)"]
    B --> C["- HTML 태그 제거\n- PII 마스킹 (이메일, 연락처)\n- 최소 자릿수 미달 건 필터링"]
    C --> D["3. 중복 데이터 제거 (dropDuplicates)"]
    D --> E["4. Salesforce LLM Gateway 호출\n(llm_gateway_generate_text_col)"]
    E --> F["- 1문장 요약 생성\n- 감정 상태 파악 (Positive/Neutral/Negative)"]
    F --> G["5. 결과 및 에러 상태 저장\n(llm_status__c, llm_error__c)"]
    G --> H["6. 최종 타깃 DMO/DLO 쓰기"]
```

> Data 360 내에서 파이썬 로직이 데이터 바로 옆에서(Data-adjacent) 실행되므로, 외부 서비스로 데이터를 아웃바운드 내보내지 않고 보안 환경 내에서 처리가 완료됩니다.
{: .prompt-info }

---

## 3. 실무 예제 코드: 고객 지원 Case 데이터 자동 요약 및 감정 분석

다음은 수만 건의 고객 문의(`Support_Case__dll`) 텍스트에서 HTML과 개인정보를 정제한 뒤, 유익한 데이터만 골라 LLM Gateway(`sfdc_ai__DefaultGPT4Omni`)를 통해 요약 및 감정 라벨을 추출하는 실전 배치 스크립트입니다.

```python
from pyspark.sql.functions import col, length, regexp_replace, substring, trim
from datacustomcode.client import Client, llm_gateway_generate_text_col
from datacustomcode.io.writer.base import WriteMode

# 1. 환경 설정 및 상수 정의
MODEL_ID = "sfdc_ai__DefaultGPT4Omni"  # Salesforce Org에 설정된 LLM 모델 ID
MIN_CHARS = 30                        # 의미 있는 분석을 위한 최소 텍스트 길이
MAX_CHARS = 2000                      # 프롬프트 토큰 오버플로우 방지용 최대 길이

def clean_text(df):
    """
    원시 Case description 텍스트를 LLM에 전달하기 안전하고 깨끗한 형태로 정제
    """
    text = col("description__c")
    
    # HTML 태그 제거
    text = regexp_replace(text, r"<[^>]+>", " ")
    
    # 이메일 주소 마스킹 (PII 보호)
    text = regexp_replace(text, r"[\w.+-]+@[\w-]+\.[\w.]+", "[EMAIL]")
    
    # 전화번호 마스킹 (PII 보호)
    text = regexp_replace(text, r"\+?\d[\d\s().-]{8,}\d", "[PHONE]")
    
    # 연속된 공백 하나로 축소 및 앞뒤 공백 제거
    text = trim(regexp_replace(text, r"\s+", " "))
    
    return df.withColumn("clean_description__c", substring(text, 1, MAX_CHARS))

def main():
    client = Client()
    
    # Step 1: DLO에서 분석 대상 데이터 추출
    cases_df = client.read_dlo("Support_Case__dll").select(
        "case_id__c", "description__c"
    )
    
    # Step 2: 파이썬/Spark 규칙 기반 1차 데이터 정제
    prepared_df = (
        clean_text(cases_df)
        .filter(length("clean_description__c") >= MIN_CHARS)
        .dropDuplicates(["clean_description__c"])  # 동일한 문의 내용은 모델 1회만 호출
        .drop("description__c")
    )
    
    # Step 3: 정제된 텍스트를 대상으로 LLM Gateway 헬퍼 호출
    # llm_gateway_generate_text_col은 행 단위 Struct 형태의 칼럼을 반환함
    # 반환 구조: {status, response, error_code, error_message}
    summary_col = llm_gateway_generate_text_col(
        "Summarize this support case in one short sentence: {text}",
        {"text": col("clean_description__c")},
        model_id=MODEL_ID,
    )
    
    sentiment_col = llm_gateway_generate_text_col(
        "Reply with one word (Positive, Neutral, or Negative) for the customer's tone in this case: {text}",
        {"text": col("clean_description__c")},
        model_id=MODEL_ID,
    )
    
    # Step 4: LLM 결과 추출 및 오류 추적용 메타데이터 칼럼 추가
    enriched_df = (
        prepared_df
        .withColumn("summary_result", summary_col)
        .withColumn("sentiment_result", sentiment_col)
        .withColumn("case_summary__c", col("summary_result")["response"])
        .withColumn("case_sentiment__c", col("sentiment_result")["response"])
        .withColumn("llm_status__c", col("summary_result")["status"])
        .withColumn("llm_error__c", col("summary_result")["error_message"])
        .drop("summary_result", "sentiment_result")
    )
    
    # Step 5: 처리 결과를 타깃 DMO/DLO에 병합(Upsert) 쓰기
    client.write_dmo(
        enriched_df, 
        "Support_Case_Enriched__dmo", 
        write_mode=WriteMode.UPSERT
    )

if __name__ == "__main__":
    main()
```

---

## 4. 실무 구현 시 놓치기 쉬운 핵심 포인트 (Gotchas)

### 1) 구조화된 결과 타입 (`Struct` 응답 처리)
`llm_gateway_generate_text_col` 함수는 단순 문자열이 아닌 **Struct 형태의 데이터 구조**를 반환합니다.

* `status`: 실행 성공 여부 (`SUCCESS`, `ERROR` 등)
* `response`: LLM이 생성한 텍스트 결과물
* `error_code`: 실패 시 API 에러 코드
* `error_message`: 에러 세부 메시지

배치 실행 도중 특정 행(Row)에서 API 에러가 발생해도 파이프라인 전체가 즉시 중단되지 않습니다. 실패한 행은 `llm_status__c`에 에러 상태가 기록되므로, 상단 코드처럼 에러 메타데이터를 타깃 객체에 함께 저장해 두는 것이 재시도(Retry) 로직 구축에 유리합니다.

> LLM 호출 결과를 타깃 DMO에 반영할 때는 반드시 `llm_status__c` 칼럼을 함께 기록하여, 추후 에러가 발생한 건만 필터링해서 재처리할 수 있는 운영 구조를 만드세요.
{: .prompt-warning }

### 2) 비용 절감을 위한 중복 제거(`dropDuplicates`) 패턴
고객 지원 데이터나 로그 데이터는 매크로 답변이나 동일한 형태의 자동 생성 텍스트가 다수 포함되어 있습니다. LLM Gateway 호출 전 Spark의 `dropDuplicates(["clean_description__c"])`를 거치면, **동일한 텍스트에 대한 불필요한 LLM API 토큰 소비를 70% 이상 절감**할 수 있습니다.

### 3) Code Extension Function 형태 활용 (Search Index Chunking)
Code Extension은 배치 작업을 위한 **Script** 외에도, 플랫폼 특정 기능에 연결되는 **Function** 형태로도 동작합니다. 대표적인 활용처가 **Vector Search Index Chunking**입니다.

기존에는 문서 검색 인덱스를 만들 때 단순히 500자 단위로 텍스트를 기계적으로 잘랐다면, Code Extension Function을 통해 "의미 단위로 문단을 분할하는 LLM 모델"을 연결하여 RAG(검색 증강 생성) 성능을 획기적으로 개선할 수 있습니다.

---

## 5. 실무 도입 체크리스트

프로덕션 데이터 파이프라인에 본 패턴을 적용하기 전에 검토해야 할 4가지 항목입니다.

- [ ] **Org 내 LLM Gateway 모델 구성 확인**: `sfdc_ai__DefaultGPT4Omni` 등 활성화된 Model ID가 준비되어 있는가?
- [ ] **PII 마스킹 정규식 검증**: 이메일, 전화번호, 주민번호 등 도메인 특화 개인정보 필터링 규칙이 구현되었는가?
- [ ] **토큰 한도 및 가드레일 설정**: `substring()` 함수를 통해 프롬프트로 전달되는 최대 자릿수를 제한하고 있는가?
- [ ] **예외 처리 및 모니터링**: LLM 호출 에러 발생 시 추적할 메타데이터 칼럼(`llm_status__c`, `llm_error__c`)이 타깃 DMO 스키마에 정의되어 있는가?

---

## 마무리

Data 360의 Code Extension과 Salesforce LLM Gateway의 결합은 파이썬이 잘하는 **규칙 기반의 고속 데이터 정제/필터링**과 LLM이 잘하는 **정성적 맥락 파악 및 요약**을 아주 깔끔하게 조화시킨 기능입니다.

대용량 텍스트 데이터를 정제 없이 LLM에 넘겨 높은 토큰 비용과 에러로 고생하고 있다면, 파이프라인 전단에 PySpark 전처리 로직을 배치하고 LLM Gateway 호출을 표준 헬퍼 함수로 묶는 본 아키텍처 패턴을 적극적으로 적용해 보시길 권장합니다.
