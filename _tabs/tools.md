---
title: Tools
icon: fas fa-wrench
order: 4
---

실무 개발 및 문서 작업 중 자주 사용하는 웹 유틸리티 모음입니다. 원하는 도구를 클릭하면 전용 페이지로 이동하며, 모든 데이터는 브라우저 내에서만 안전하게 처리됩니다.

{% assign sorted_tools = site.web_tools | sort: 'order' %}

<div class="tools-list">
  {% for tool in sorted_tools %}
    <a class="tools-list-item" href="{{ tool.url | relative_url }}">
      <div class="tools-list-header">
        <span class="tools-list-title">{{ tool.icon }} {{ tool.title }}</span>
        <span class="tools-list-arrow">열기 ➔</span>
      </div>
      <p class="tools-list-desc">{{ tool.description | escape }}</p>
      {% if tool.tags %}
        <div class="tools-list-tags">
          {% for tag in tool.tags %}
            <span class="tools-tag-badge">#{{ tag }}</span>
          {% endfor %}
        </div>
      {% endif %}
    </a>
  {% endfor %}
</div>
