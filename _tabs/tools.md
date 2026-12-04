---
title: Tools
icon: fas fa-wrench
order: 4
---

실무 개발 및 문서 작업 중 자주 사용하는 웹 유틸리티 모음입니다. 입력한 데이터는 서버로 전송되지 않으며 브라우저 내에서만 안전하게 처리됩니다.

---

<style>
  .tool-card {
    background: var(--card-bg, rgba(128, 128, 128, 0.06));
    border: 1px solid var(--main-border-color, rgba(128, 128, 128, 0.25));
    border-radius: 10px;
    padding: 1.25rem;
    margin-top: 1rem;
    margin-bottom: 2rem;
  }
  .tool-label-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 0.5rem;
    font-weight: 600;
    font-size: 0.95rem;
  }
  .tool-char-count {
    font-size: 0.82rem;
    font-weight: 400;
    opacity: 0.75;
  }
  .tool-textarea {
    width: 100%;
    min-height: 160px;
    padding: 0.75rem;
    border-radius: 8px;
    border: 1px solid var(--main-border-color, rgba(128, 128, 128, 0.35));
    background: var(--main-bg, transparent);
    color: var(--text-color, inherit);
    font-family: inherit;
    font-size: 0.92rem;
    line-height: 1.55;
    resize: vertical;
  }
  .tool-textarea:focus {
    outline: none;
    border-color: var(--link-color, #4dabf7);
  }
  .tool-controls {
    display: flex;
    flex-wrap: wrap;
    gap: 0.6rem;
    align-items: center;
    margin: 1rem 0;
  }
  .tool-btn {
    padding: 0.45rem 1rem;
    border-radius: 6px;
    border: 1px solid var(--main-border-color, rgba(128, 128, 128, 0.35));
    background: var(--button-bg, transparent);
    color: var(--text-color, inherit);
    font-size: 0.9rem;
    font-weight: 500;
    cursor: pointer;
    transition: opacity 0.15s ease;
  }
  .tool-btn:hover {
    opacity: 0.85;
  }
  .tool-btn-primary {
    background: #2b6cb0;
    border-color: #2b6cb0;
    color: #ffffff;
  }
  .tool-checkbox-label {
    display: inline-flex;
    align-items: center;
    gap: 0.4rem;
    font-size: 0.88rem;
    margin-left: auto;
    cursor: pointer;
    user-select: none;
  }
  .tool-toast {
    font-size: 0.85rem;
    color: #38a169;
    font-weight: 600;
    margin-left: 0.4rem;
    display: none;
  }
  .tool-textarea-mono {
    font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
    font-size: 0.88rem;
  }
  .tool-options-bar {
    display: flex;
    flex-wrap: wrap;
    gap: 0.9rem;
    align-items: center;
    padding: 0.65rem 0.85rem;
    margin-bottom: 0.9rem;
    border-radius: 8px;
    background: var(--main-bg, rgba(128, 128, 128, 0.05));
    border: 1px solid var(--main-border-color, rgba(128, 128, 128, 0.2));
    font-size: 0.86rem;
  }
  .tool-option-item {
    display: inline-flex;
    align-items: center;
    gap: 0.35rem;
    cursor: pointer;
    user-select: none;
  }
  .tool-select {
    padding: 0.25rem 0.5rem;
    border-radius: 6px;
    border: 1px solid var(--main-border-color, rgba(128, 128, 128, 0.35));
    background: var(--card-bg, transparent);
    color: var(--text-color, inherit);
    font-size: 0.85rem;
  }
</style>

### 🧩 SQL / SOQL `IN (...)` 절 변환기

엑셀이나 메모장의 ID·코드 목록을 붙여넣으면 `WHERE Id IN (...)` 쿼리에 바로 넣을 수 있도록 작은따옴표(`'...'`)와 쉼표(`,`)로 일괄 변환합니다.

<div class="tool-card">
  <div class="tool-label-row">
    <span>원본 목록 입력 (줄바꿈 구분)</span>
    <span id="inInputCount" class="tool-char-count">0건</span>
  </div>
  <textarea
    id="inInputTextarea"
    class="tool-textarea tool-textarea-mono"
    placeholder="엑셀에서 복사한 ID나 코드 목록을 한 줄에 하나씩 붙여넣으세요."
  >00OTJ00000t9d5v2AA
00OTJ00000t9d5w2AA
00OTJ00000t9d5x2AA</textarea>

  <div class="tool-controls">
    <button type="button" class="tool-btn tool-btn-primary" id="btnConvertInClause">
      ✨ IN 절 변환
    </button>
    <button type="button" class="tool-btn" id="btnCopyInResult">
      📋 결과 복사
    </button>
    <button type="button" class="tool-btn" id="btnClearInAll">
      🗑️ 초기화
    </button>
    <span id="inCopyToast" class="tool-toast">복사되었습니다!</span>
  </div>

  <div class="tool-options-bar">
    <label class="tool-option-item">
      <span>따옴표:</span>
      <select id="selInQuote" class="tool-select">
        <option value="'" selected>작은따옴표 ('...')</option>
        <option value='"'>큰따옴표 ("...")</option>
        <option value="">없음 (숫자 등)</option>
      </select>
    </label>

    <label class="tool-option-item">
      <input type="checkbox" id="chkInNewline" checked>
      <span>항목별 줄바꿈</span>
    </label>

    <label class="tool-option-item">
      <input type="checkbox" id="chkInUnique" checked>
      <span>중복 제거</span>
    </label>

    <label class="tool-option-item">
      <input type="checkbox" id="chkInParens">
      <span>괄호 ( ) 감싸기</span>
    </label>
  </div>

  <div class="tool-label-row">
    <span>변환 결과</span>
    <span id="inOutputCount" class="tool-char-count">0건</span>
  </div>
  <textarea
    id="inResultTextarea"
    class="tool-textarea tool-textarea-mono"
    readonly
    placeholder="'00OTJ00000t9d5v2AA',&#10;'00OTJ00000t9d5w2AA'"
  ></textarea>
</div>

<script>
  (function () {
    const inputEl = document.getElementById('inInputTextarea');
    const outputEl = document.getElementById('inResultTextarea');
    const inputCountEl = document.getElementById('inInputCount');
    const outputCountEl = document.getElementById('inOutputCount');
    const quoteEl = document.getElementById('selInQuote');
    const newlineEl = document.getElementById('chkInNewline');
    const uniqueEl = document.getElementById('chkInUnique');
    const parensEl = document.getElementById('chkInParens');
    const copyToastEl = document.getElementById('inCopyToast');

    function formatInClause() {
      const rawLines = (inputEl.value || '')
        .split(/\r?\n/)
        .map(function (line) {
          return line.trim();
        })
        .filter(function (line) {
          return line !== '';
        });

      let items = rawLines;
      let removedDupCount = 0;

      if (uniqueEl.checked) {
        const seen = new Set();
        items = rawLines.filter(function (item) {
          if (seen.has(item)) {
            removedDupCount += 1;
            return false;
          }
          seen.add(item);
          return true;
        });
      }

      const quote = quoteEl.value;
      const formatted = items.map(function (item) {
        if (!quote) return item;
        const escaped = quote === "'" ? item.replace(/'/g, "\\'") : item.replace(/"/g, '\\"');
        return quote + escaped + quote;
      });

      const separator = newlineEl.checked ? ',\n' : ', ';
      let result = formatted.join(separator);

      if (parensEl.checked && result) {
        result = newlineEl.checked ? '(\n' + result + '\n)' : '(' + result + ')';
      }

      outputEl.value = result;
      inputCountEl.textContent = rawLines.length.toLocaleString() + '건';
      outputCountEl.textContent =
        items.length.toLocaleString() +
        '건' +
        (removedDupCount > 0 ? ' (중복 ' + removedDupCount.toLocaleString() + '건 제거)' : '');
    }

    document.getElementById('btnConvertInClause').addEventListener('click', formatInClause);
    inputEl.addEventListener('input', formatInClause);
    quoteEl.addEventListener('change', formatInClause);
    newlineEl.addEventListener('change', formatInClause);
    uniqueEl.addEventListener('change', formatInClause);
    parensEl.addEventListener('change', formatInClause);

    document.getElementById('btnClearInAll').addEventListener('click', function () {
      inputEl.value = '';
      outputEl.value = '';
      inputCountEl.textContent = '0건';
      outputCountEl.textContent = '0건';
      inputEl.focus();
    });

    document.getElementById('btnCopyInResult').addEventListener('click', function () {
      if (!outputEl.value) return;
      navigator.clipboard.writeText(outputEl.value).then(function () {
        copyToastEl.style.display = 'inline';
        setTimeout(function () {
          copyToastEl.style.display = 'none';
        }, 1800);
      });
    });

    formatInClause();
  })();
</script>

---

### 🧹 HTML 태그 및 엔티티 제거기

HTML 태그(`<b>`, `<span>`, `<div>` 등)와 특수 엔티티(`&nbsp;`, `&lt;`, `&gt;`, `&quot;` 등)가 섞인 문자열에서 순수 텍스트만 깔끔하게 추출합니다.

<div class="tool-card">
  <div class="tool-label-row">
    <span>원본 HTML 입력</span>
    <span id="inputCount" class="tool-char-count">0자</span>
  </div>
  <textarea
    id="myTextarea"
    class="tool-textarea"
    placeholder="여기에 HTML 태그가 포함된 텍스트를 붙여넣으세요."
  >여기에 &lt;b&gt;HTML&lt;/b&gt; 태그가 &lt;span style="color: red;"&gt;포함된&lt;/span&gt; 텍스트를 입력하세요.</textarea>

  <div class="tool-controls">
    <button type="button" class="tool-btn tool-btn-primary" id="btnStripHtml">
      ✨ HTML 태그 제거
    </button>
    <button type="button" class="tool-btn" id="btnCopyResult">
      📋 결과 복사
    </button>
    <button type="button" class="tool-btn" id="btnClearAll">
      🗑️ 초기화
    </button>
    <span id="copyToast" class="tool-toast">복사되었습니다!</span>

    <label class="tool-checkbox-label">
      <input type="checkbox" id="chkKeepLineBreaks" checked>
      <span>줄바꿈 태그 유지</span>
    </label>
  </div>

  <div class="tool-label-row">
    <span>태그 제거 결과</span>
    <span id="outputCount" class="tool-char-count">0자</span>
  </div>
  <textarea
    id="resultTextarea"
    class="tool-textarea"
    readonly
    placeholder="태그가 제거된 순수 텍스트가 여기에 표시됩니다."
  ></textarea>
</div>

<script>
  (function () {
    const inputEl = document.getElementById('myTextarea');
    const outputEl = document.getElementById('resultTextarea');
    const inputCountEl = document.getElementById('inputCount');
    const outputCountEl = document.getElementById('outputCount');
    const keepLineBreaksEl = document.getElementById('chkKeepLineBreaks');
    const copyToastEl = document.getElementById('copyToast');

    const entityMap = {
      '&gt;': '>',
      '&lt;': '<',
      '&amp;': '&',
      '&quot;': '"',
      '&apos;': "'",
      '&#39;': "'",
      '&nbsp;': ' '
    };

    function removeHtmlTags(html, keepBreaks) {
      let text = html || '';

      if (keepBreaks) {
        text = text
          .replace(/<\s*br\s*\/?>/gi, '\n')
          .replace(/<\/\s*(p|div|li|tr|h[1-6])\s*>/gi, '\n');
      }

      text = text.replace(/<[^>]*>/g, '');

      for (const entity in entityMap) {
        const regex = new RegExp(entity, 'gi');
        text = text.replace(regex, entityMap[entity]);
      }

      text = text.replace(/&#(\d+);/g, function (_, dec) {
        return String.fromCharCode(Number(dec));
      });

      return text.trim();
    }

    function processTextarea() {
      const htmlContent = inputEl.value;
      const cleanText = removeHtmlTags(htmlContent, keepLineBreaksEl.checked);
      outputEl.value = cleanText;
      inputCountEl.textContent = htmlContent.length.toLocaleString() + '자';
      outputCountEl.textContent = cleanText.length.toLocaleString() + '자';
    }

    document.getElementById('btnStripHtml').addEventListener('click', processTextarea);
    inputEl.addEventListener('input', processTextarea);
    keepLineBreaksEl.addEventListener('change', processTextarea);

    document.getElementById('btnClearAll').addEventListener('click', function () {
      inputEl.value = '';
      outputEl.value = '';
      inputCountEl.textContent = '0자';
      outputCountEl.textContent = '0자';
      inputEl.focus();
    });

    document.getElementById('btnCopyResult').addEventListener('click', function () {
      if (!outputEl.value) return;
      navigator.clipboard.writeText(outputEl.value).then(function () {
        copyToastEl.style.display = 'inline';
        setTimeout(function () {
          copyToastEl.style.display = 'none';
        }, 1800);
      });
    });

    processTextarea();
  })();
</script>
