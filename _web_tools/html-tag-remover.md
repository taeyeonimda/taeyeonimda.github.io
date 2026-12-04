---
title: "HTML 태그 및 엔티티 제거기"
icon: "🧹"
description: "HTML 태그(<b>, <span>, <div> 등)와 특수 엔티티(&nbsp;, &lt;, &gt;, &quot; 등)가 섞인 문자열에서 순수 텍스트만 깔끔하게 추출합니다."
tags: ["HTML", "Text", "Cleanup"]
order: 2
---

<a class="tool-back-link" href="{{ '/tools/' | relative_url }}">← Tools 목록으로 돌아가기</a>

HTML 태그(`<b>`, `<span>`, `<div>` 등)와 특수 엔티티(`&nbsp;`, `&lt;`, `&gt;`, `&quot;` 등)가 섞인 문자열에서 순수 텍스트만 깔끔하게 추출합니다. 입력한 데이터는 서버로 전송되지 않으며 브라우저 내에서만 처리됩니다.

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
