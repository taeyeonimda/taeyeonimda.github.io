---
title: "SQL / SOQL IN (...) 절 변환기"
icon: "🧩"
description: "엑셀이나 메모장의 ID·코드 목록을 복사해 붙여넣으면 WHERE Id IN (...) 쿼리에 바로 넣을 수 있도록 작은따옴표('...')와 쉼표(,)로 일괄 변환합니다."
tags: ["SQL", "SOQL", "Excel", "Salesforce"]
order: 1
---

<a class="tool-back-link" href="{{ '/tools/' | relative_url }}">← Tools 목록으로 돌아가기</a>

엑셀이나 메모장의 ID·코드 목록을 붙여넣으면 `WHERE Id IN (...)` 쿼리에 바로 넣을 수 있도록 작은따옴표(`'...'`)와 쉼표(`,`)로 일괄 변환합니다. 입력한 데이터는 서버로 전송되지 않으며 브라우저 내에서만 처리됩니다.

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
