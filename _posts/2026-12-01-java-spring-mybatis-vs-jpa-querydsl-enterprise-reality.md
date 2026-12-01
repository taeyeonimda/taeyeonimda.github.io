---
title: "한국 현업 Java 백엔드의 현실과 기술 계보: MyBatis, JPA·QueryDSL, 그리고 전자정부프레임워크"
description: "iBatis와 MyBatis부터 Spring Data JPA, QueryDSL, 전자정부표준프레임워크(eGovFrame)까지 한국 IT 현업 프로젝트 성격별 실제 기술 채택 현황과 코드 차이를 정리합니다."
date: 2026-12-01 17:28:00 +0900
categories: ["Java & Spring", "Backend"]
tags: ["java", "springboot", "mybatis", "jpa", "querydsl", "egovframe"]
mermaid: true
toc: true
---

기술 컨퍼런스나 최신 개발 강의만 접하다 보면 국내 모든 기업이 이미 Java 21, Spring Boot 3, JPA, QueryDSL(혹은 Kotlin + jOOQ) 환경에서 일하고 있는 것처럼 느껴지기 쉽습니다. 하지만 실제 국내 IT 산업 전반—공공기관, 금융권, 제조·유통 대기업 그룹사(SI/SM), 그리고 IT 플랫폼 기업—을 들여다보면 **프로젝트의 성격과 발주 구조에 따라 사용하는 기술 세대가 극명하게 나뉩니다.**

특히 교육 과정(국비지원 아카데미·부트캠프)에서 배운 기억을 떠올릴 때 *"분명 XML에 쿼리를 적는 걸 쓰다가 그다음 세대 기술을 썼던 것 같은데?"* 하고 헷갈리는 경우가 많습니다. 이는 Java 진영의 DB 접근(Persistence) 기술과 프레임워크가 뚜렷한 세대교체를 거쳐왔기 때문입니다.

이 글에서는 **헷갈리기 쉬운 Java 프레임워크·DB 기술의 진화 순서**를 짚어보고, 왜 국내 현업에서는 최신 기술과 예전 기술이 공존할 수밖에 없는지 실제 코드 비교와 함께 현실적인 선택 기준을 정리합니다.

---

## 1. 한눈에 보는 Java 웹 & DB 접근 기술 계보 ("내가 썼던 건 무엇일까?")

국비지원 교육이나 실무 입문 시기에 따라 경험한 기술 조합은 보통 아래 흐름 중 한 구간에 해당합니다.

```mermaid
flowchart LR
    subgraph DB["DB 접근 기술 (SQL Mapper ➔ ORM)"]
        D1["순수 JDBC"] --> D2["iBatis"]
        D2 --> D3["MyBatis (XML SQL 매퍼)"]
        D3 --> D4["Spring Data JPA (Hibernate)"]
        D4 --> D5["JPA + QueryDSL / OpenFeign"]
    end

    subgraph FW["웹 프레임워크 진화"]
        F1["Legacy Spring MVC (XML 설정 + JSP)"] --> F2["전자정부프레임워크 3.x"]
        F2 --> F3["Spring Boot 2.x / 3.x (자동 설정)"]
        F2 --> F4["전자정부프레임워크 4.x (Boot 기반)"]
    end
```

1. **`iBatis` ➔ `MyBatis` 세대**
   - 과거 `iBatis`라는 이름으로 쓰이다가 2010년경 **`MyBatis`**로 이름이 바뀌었습니다.
   - Java 코드와 SQL을 분리하여 `Mapper.xml` 파일 안에 `<select id="..."> SELECT ... FROM ... </select>` 형태로 직접 SQL을 작성하는 **SQL Mapper** 방식입니다.
2. **`MyBatis` 그다음 세대 ➔ `JPA (Spring Data JPA / Hibernate)`**
   - *"MyBatis 말고 그다음 나온 걸 썼다"*면 거의 확실하게 **`Spring Data JPA` (구현체: Hibernate)**입니다.
   - XML에 SQL을 직접 적는 대신 Java 클래스에 `@Entity`를 붙이고, `JpaRepository` 인터페이스를 상속받아 `findByEmailAndStatus(...)`처럼 메서드 이름만으로 쿼리를 자동 생성하는 **ORM(Object-Relational Mapping)** 기술입니다.
3. **`JPA`의 단점을 보완하는 짝꿍 ➔ `QueryDSL`**
   - JPA만 쓰면 단순 CRUD는 편하지만 검색 조건이 5~6개씩 동적으로 바뀌는 복잡한 조회 쿼리를 짜기가 매우 까다롭습니다. 이를 해결하기 위해 Java 코드로 타입 안전(Type-Safe)하게 동적 쿼리를 조립하는 **`QueryDSL`**을 JPA 옆에 세트로 붙여서 사용합니다.

> 최근 3~4년 사이 부트캠프나 학원 과정에서는 초반 1~2주 동안 구조 이해를 위해 `JDBC`나 `MyBatis`를 짧게 거친 뒤, 메인 프로젝트에서 `Spring Boot + Spring Data JPA (+ QueryDSL)`로 넘어가는 구성을 가장 많이 채택하고 있습니다.
{: .prompt-info }

---

## 2. 한국 IT 현업의 리얼리티: 왜 모든 회사가 JPA와 최신 Boot를 쓰지 않을까?

온라인 커뮤니티에서는 JPA와 QueryDSL이 당연한 표준처럼 언급되지만, **국내 전체 개발 현장의 과반수(공공·금융·대기업 기간계·SI)**에서는 여전히 **MyBatis**와 **전자정부표준프레임워크(eGovFrame)**가 핵심 주력으로 돌아가고 있습니다. 이는 단순한 기술 지체가 아니라 프로젝트 특성에서 기인한 합리적인 이유가 있습니다.

### (1) 공공사업의 절대 기준: 전자정부표준프레임워크 (eGovFrame)
대한민국 공공기관·지자체·공기업 정보화 사업에서는 특정 벤더 종속을 막고 유지보수 표준을 통일하기 위해 **전자정부표준프레임워크** 적용이 사실상 의무입니다.
- **현장의 주류 (`eGovFrame 3.x`)**: 오랜 기간 구축된 기존 행정·공공 시스템 대부분이 Spring MVC(XML 설정), Maven, MyBatis, JSP(또는 WebSquare·Nexacro 같은 상용 UI 툴), Java 8 조합 위에서 운영되고 있습니다.
- **최신 변화 (`eGovFrame 4.x`)**: 최근 버전인 4.x부터는 내부 엔진이 **Spring Boot 2.7 / 3.x 및 Java 17 기반**으로 대폭 현대화되었습니다. 하지만 기존 3.x 기반 사업의 고도화·유지보수 물량이 워낙 방대해 두 세대가 현장에서 길게 공존하고 있습니다.

### (2) 복잡한 통계·정산 SQL과 DBA 중심 거버넌스
금융권 차세대, ERP/물류/제조 기간계 시스템에서는 테이블 10개 이상을 조인하거나 수백 줄에 달하는 `WITH` 절(CTE), 윈도우 함수(`OVER PARTITION BY`), 오라클 힌트(`/*+ INDEX(...) */`)를 정밀하게 제어해야 하는 일이 일상입니다.
- 이런 환경에 억지로 JPA를 도입하면 자동 생성된 쿼리의 실행 계획(Execution Plan)을 직관적으로 통제하기 어렵고, 전담 DBA의 사전 SQL 검수 프로세스를 통과하기도 까다롭습니다.
- 따라서 **SQL 원문을 그대로 보면서 튜닝할 수 있는 `MyBatis`**가 오히려 생산성과 안정성 면에서 유리합니다.

### (3) 원본 QueryDSL의 유지보수 정체 이슈
신규 서비스 기업들이 즐겨 쓰던 **원본 QueryDSL 오픈소스 프로젝트가 최근 수년간 업데이트 정체**를 겪으면서, Spring Boot 3(`jakarta.*` 네임스페이스 전환) 도입 시 설정이 복잡해지는 진통이 있었습니다.
- 이 때문에 최신 자체 서비스 기업(네카라쿠배·유니콘 등)조차도 원본 QueryDSL 대신 커뮤니티가 포크해 관리하는 **`OpenFeign QueryDSL`**로 의존성을 교체하거나, **`jOOQ`**, **`Kotlin JDSL`** 등으로 눈을 돌리는 과도기를 겪고 있습니다. 반면 보수적인 엔터프라이즈 현장에서는 검증된 **MyBatis**나 **JPA 표준(JPQL/Native Query) + MyBatis 혼용** 방식을 더 신뢰하는 경향이 뚜렷합니다.

---

## 3. 실전 코드 비교: 같은 동적 검색 조건을 어떻게 다르게 짤까?

실무에서 가장 흔한 **"부서명과 최소 급여 조건이 있을 때만 필터링하여 임직원 목록을 조회하는 동적 쿼리"**를 통해 두 진영의 코드 감각 차이를 비교해 보겠습니다.

### 방식 A: 공공·SI·대기업 기간계 표준 — `MyBatis` (Mapper Interface + XML)

Java 인터페이스는 깔끔하게 선언만 두고, 실제 동적 조건 분기(`<if>`)와 SQL은 XML에서 직관적으로 관리합니다.

```java
// EmployeeMapper.java
@Mapper
public interface EmployeeMapper {
    List<EmployeeDto> selectEmployeeList(EmployeeSearchCond cond);
}
```

```xml
<!-- EmployeeMapper.xml -->
<select id="selectEmployeeList"
        parameterType="com.example.hr.dto.EmployeeSearchCond"
        resultType="com.example.hr.dto.EmployeeDto">
    SELECT
        e.emp_id        AS empId,
        e.emp_name      AS empName,
        d.dept_name     AS deptName,
        e.salary        AS salary
    FROM tb_employee e
    INNER JOIN tb_department d ON e.dept_id = d.dept_id
    <where>
        e.use_yn = 'Y'
        <if test="deptName != null and deptName != ''">
            AND d.dept_name = #{deptName}
        </if>
        <if test="minSalary != null">
            AND e.salary &gt;= #{minSalary}
        </if>
    </where>
    ORDER BY e.salary DESC
</select>
```

> **MyBatis 실무 주의점 (보안 감리 단골 항목)**: 파라미터 바인딩 시 `#{deptName}`은 `PreparedStatement`(`?`)로 치환되어 안전하지만, `${deptName}`처럼 달러 기호를 쓰면 문자열이 그대로 결합되어 **SQL Injection 보안 취약점** 판정을 받습니다. 동적 정렬 컬럼 등 불가피한 경우에만 화이트리스트 검증 후 제한적으로 사용해야 합니다.
{: .prompt-warning }

---

### 방식 B: 모던 서비스·플랫폼 기업 표준 — `Spring Boot + JPA + QueryDSL`

XML 파일 없이 순수 Java 코드(`Q-Class`)만으로 쿼리를 조립하므로, 컬럼명 오타나 타입 불일치를 **컴파일 시점에 즉시 잡아내는 것**이 최대 강점입니다.

```java
// EmployeeQueryRepository.java
@Repository
@RequiredArgsConstructor
public class EmployeeQueryRepository {

    private final JPAQueryFactory queryFactory;

    public List<EmployeeDto> searchEmployees(EmployeeSearchCond cond) {
        QEmployee employee = QEmployee.employee;
        QDepartment department = QDepartment.department;

        return queryFactory
            .select(Projections.constructor(
                EmployeeDto.class,
                employee.id,
                employee.empName,
                department.deptName,
                employee.salary
            ))
            .from(employee)
            .join(employee.department, department)
            .where(
                 employee.useYn.eq("Y"),
                 deptNameEq(cond.getDeptName()),   // null 반환 시 조건 자동 무시
                 minSalaryGoe(cond.getMinSalary())
            )
            .orderBy(employee.salary.desc())
            .fetch();
    }

    private BooleanExpression deptNameEq(String deptName) {
        return StringUtils.hasText(deptName) ? QDepartment.department.deptName.eq(deptName) : null;
    }

    private BooleanExpression minSalaryGoe(Long minSalary) {
        return minSalary != null ? QEmployee.employee.salary.goe(minSalary) : null;
    }
}
```

> **JPA 실무 주의점 (`N+1` 쿼리 폭탄)**: 연관 관계(`@ManyToOne`, `@OneToMany`)가 걸린 엔티티를 조회할 때 일반 `join`만 걸고 하위 객체를 탐색하면 목록 100건 조회 시 추가 쿼리가 100번 더 나가는 **N+1 문제**가 발생합니다. 단건/목록 패치 전략(`fetchJoin()`, `@BatchSize`)이나 위 예제처럼 처음부터 필요한 컬럼만 DTO로 직접 뽑아오는 프로젝션(Projection) 설계가 필수입니다.
{: .prompt-tip }

---

## 4. 프로젝트 환경별 기술 스택 의사결정 표

어느 한쪽이 무조건 우월한 것이 아니라, **도메인과 조직 구성에 맞는 적정 기술(Right Tool for the Job)**을 고르는 것이 핵심입니다.

| 비교 기준 | `eGovFrame` / `Spring + MyBatis` 추천 환경 | `Spring Boot + JPA (+ QueryDSL)` 추천 환경 |
| :--- | :--- | :--- |
| **주요 산업군** | 공공·관공서, 금융권 기간계, 제조·물류 ERP/SI | B2C/B2B SaaS, 이커머스·핀테크 플랫폼, 스타트업 |
| **쿼리 특성** | 복잡한 다중 조인, 통계·집계·정산 배치 중심 | 도메인 엔티티 상태 변경 및 표준화된 CRUD 중심 |
| **DB 변경 및 튜닝** | 전담 DBA의 SQL 검수 및 DB 벤더 고유 함수 적극 활용 | 애플리케이션 중심 설계, 빠른 스키마 진화 및 테스트 |
| **컴파일 안정성** | 낮음 (XML SQL 오타는 런타임 실행 시점에 발견됨) | **높음** (컬럼/타입 변경 시 빌드 단계에서 즉시 감지) |
| **인력 수급 난이도** | SQL에 익숙한 시니어·프리랜서 투입이 매우 용이함 | 모던 백엔드 생태계에 익숙한 인력 확보에 유리함 |

---

## 5. 가장 실용적인 현업 타협안: "JPA + MyBatis 하이브리드"

실제 엔터프라이즈 신규 구축 프로젝트에서는 두 기술 중 하나만 고집하다가 생산성이 떨어지는 일을 막기 위해 **하나의 Spring Boot 프로젝트 안에서 JPA와 MyBatis를 함께 묶어 쓰는 하이브리드 아키텍처**도 매우 활발히 쓰입니다.

- **일반 단건 등록·수정·상태 변경 및 단순 목록 조회 (80%)**: `Spring Data JPA`로 보일러플레이트 SQL 없이 빠르게 구현
- **수십 줄짜리 대시보드 통계·원장 대사·대량 벌크 쿼리 (20%)**: 억지로 QueryDSL로 비틀지 않고 `MyBatis` Mapper로 깔끔하게 분리 실행 (동일 `DataSource` 및 `@Transactional` 공유 가능)

---

## 요약 체크리스트

1. [ ] **기술 계보 구분**: XML에 직접 SQL을 적었다면 **MyBatis**, `@Entity`와 `JpaRepository`로 SQL 없이 다뤘다면 **JPA**, Java 코드로 `queryFactory.selectFrom(...)`을 조립했다면 **QueryDSL**이다.
2. [ ] **공공·금융·대기업 SI 대비**: 여전히 현업의 큰 축을 담당하는 **MyBatis 동적 SQL 최적화**와 **전자정부프레임워크 3.x / 4.x 차이점**을 이해하고 있는가?
3. [ ] **모던 Spring Boot 3 대비**: JPA의 영속성 컨텍스트 동작 원리(`N+1` 방지, 변경 감지)와 원본 QueryDSL 정체에 따른 `OpenFeign QueryDSL` 전환 흐름을 파악하고 있는가?
4. [ ] **실용주의 설계**: 유행하는 기술을 맹목적으로 도입하기보다 팀의 SQL 복잡도와 유지보수 인력 구성을 고려해 단일 스택 또는 **JPA + MyBatis 혼용 구조**를 유연하게 선택할 수 있는가?
