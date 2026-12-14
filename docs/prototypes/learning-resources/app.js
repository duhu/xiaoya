"use strict";

(() => {
  // =========================================================================
  // 1. 矢量图标库（100% 单色内联 SVG，零原生 Emoji）
  // =========================================================================
  const ICONS = {
    folderLibrary:
      '<svg class="icon icon-14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>',
    book:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z"/><path d="M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/></svg>',
    pdf:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/><line x1="8" y1="13" x2="16" y2="13"/><line x1="8" y1="17" x2="13" y2="17"/></svg>',
    imageSet:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/></svg>',
    media:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/></svg>',
    folder:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>',
    calendar:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="18" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/></svg>',
    inbox:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><polyline points="22 12 16 12 14 15 10 15 8 12 2 12"/><path d="M5.45 5.11L2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z"/></svg>',
    grid:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/></svg>',
    list:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><line x1="8" y1="6" x2="21" y2="6"/><line x1="8" y1="12" x2="21" y2="12"/><line x1="8" y1="18" x2="21" y2="18"/><line x1="3" y1="6" x2="3.01" y2="6"/><line x1="3" y1="12" x2="3.01" y2="12"/><line x1="3" y1="18" x2="3.01" y2="18"/></svg>',
    search:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>',
    sliders:
      '<svg class="icon icon-14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><line x1="4" y1="21" x2="4" y2="14"/><line x1="4" y1="10" x2="4" y2="3"/><line x1="12" y1="21" x2="12" y2="12"/><line x1="12" y1="8" x2="12" y2="3"/><line x1="20" y1="21" x2="20" y2="16"/><line x1="20" y1="12" x2="20" y2="3"/><line x1="1" y1="14" x2="7" y2="14"/><line x1="9" y1="8" x2="15" y2="8"/><line x1="17" y1="16" x2="23" y2="16"/></svg>',
    close:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/></svg>',
    bookmark:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z"/></svg>',
    play:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="currentColor"><polygon points="6 4 20 12 6 20 6 4"/></svg>',
    pause:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>',
    back:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>',
    next:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>',
    check:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>',
    lock:
      '<svg class="icon icon-16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>',
    alert:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/></svg>',
    pen:
      '<svg class="icon icon-14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20h9"/><path d="M16.5 3.5a2.121 2.121 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z"/></svg>',
    spark:
      '<svg class="icon icon-15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2"/></svg>',
    eye:
      '<svg class="icon icon-14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/></svg>',
    refresh:
      '<svg class="icon icon-14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>',
  };

  // =========================================================================
  // 2. 应用状态与工具函数
  // =========================================================================
  let state = LearningResourcesData.createInitialState();
  let toastTimer = null;

  const topbarEl = document.getElementById("shell-topbar");
  const bodyEl = document.getElementById("shell-body");
  const overlayEl = document.getElementById("overlay-layer");
  const toastEl = document.getElementById("toast-host");

  function esc(value) {
    return String(value ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function formatSeconds(sec) {
    const s = Math.max(0, Math.floor(sec || 0));
    const m = Math.floor(s / 60);
    const r = s % 60;
    return String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0");
  }

  function getResource(id) {
    return state.resources.find((r) => r.id === id) || null;
  }

  function getWillowsBook() {
    return getResource("book-willows-1");
  }

  function getCurrentPdfRevision(book) {
    const base = (book && book.pdfRevision) || 1;
    return state.demo.simulatePdfRevisionMismatch ? base + 1 : base;
  }

  function isFullPreviewAllowed(resource) {
    return Boolean(state.demo.allowFullPreview && resource && resource.allowFullPreview);
  }

  function getTypeMeta(type) {
    switch (type) {
      case "book":
        return { label: "精读伴读书", icon: ICONS.book };
      case "pdf":
        return { label: "PDF 课本", icon: ICONS.pdf };
      case "image_set":
        return { label: "图片集", icon: ICONS.imageSet };
      case "media":
        return { label: "独立音视频", icon: ICONS.media };
      default:
        return { label: "学习资料", icon: ICONS.folder };
    }
  }

  function getPendingReviews() {
    const list = [];
    for (const r of state.resources) {
      if (r.resourceType === "book" && r.readingMode === "paper_guided") {
        for (const log of r.logs || []) {
          if (log.reviewStatus === "pending_review") {
            list.push({ book: r, log });
          }
        }
      }
    }
    return list;
  }

  function getPendingScheduleCount() {
    return state.schedules.filter((s) => s.status === "pending").length;
  }

  function getTotalTodoCount() {
    return getPendingScheduleCount() + getPendingReviews().length;
  }

  function showToast(message) {
    state.toast = message;
    renderToast();
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      state.toast = null;
      renderToast();
    }, 3200);
  }

  function renderToast() {
    toastEl.innerHTML = state.toast
      ? `<div class="toast-pill">${esc(state.toast)}</div>`
      : "";
  }

  function getFilteredResources() {
    const f = state.sidebarFilter;
    const q = state.searchQuery.trim().toLowerCase();
    return state.resources.filter((r) => {
      if (f.kind === "type" && r.resourceType !== f.value) return false;
      if (f.kind === "subject" && r.subject !== f.value) return false;
      if (f.kind === "folder" && r.folder !== f.value) return false;
      if (q) {
        const hay = [
          r.title,
          r.author,
          r.subject,
          r.folder,
          r.summary,
          r.editionLabel,
          ...(r.lessons || []).map((l) => l.name),
        ]
          .join(" ")
          .toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }

  // =========================================================================
  // 3. 顶栏渲染（XiaoyaOverlayShell 三段式）
  // =========================================================================
  function renderTopbar() {
    const todoCount = getTotalTodoCount();
    const demoIndicator =
      !state.demo.allowFullPreview || state.demo.simulatePdfRevisionMismatch
        ? '<span class="status-dot is-amber" aria-hidden="true"></span>'
        : "";

    topbarEl.innerHTML = `
      <div class="topbar-left">
        <span class="brand-badge" aria-hidden="true">${ICONS.folderLibrary}</span>
        <span class="brand-title">学习资料</span>
        <span class="brand-subtitle">独立 OS 应用 · Phase 3 原型</span>
      </div>

      <nav class="segmented-control" aria-label="主视图切换">
        <button type="button" class="segment-btn ${state.activeTab === "library" ? "is-active" : ""}" data-action="switch-tab" data-tab="library">
          ${ICONS.folder}
          <span>学习资料库</span>
        </button>
        <button type="button" class="segment-btn ${state.activeTab === "today" ? "is-active" : ""}" data-action="switch-tab" data-tab="today">
          ${ICONS.calendar}
          <span>今日伴读</span>
          ${todoCount > 0 ? `<span class="segment-count">${todoCount}</span>` : ""}
        </button>
      </nav>

      <div class="topbar-right">
        <button type="button" class="btn-glass ${state.showDictationDrawer ? "is-active" : ""}" data-action="toggle-dictation">
          ${ICONS.pen}
          <span>默写词本 (${state.dictationWordIds.length})</span>
        </button>
        <button type="button" class="btn-glass ${state.showDemoPopover ? "is-active" : ""}" data-action="toggle-demo">
          ${ICONS.sliders}
          <span>演示控制</span>
          ${demoIndicator}
        </button>
        <button type="button" class="btn-icon" data-action="close-shell" aria-label="关闭学习资料窗口" title="关闭（Esc）">
          ${ICONS.close}
        </button>
      </div>
    `;
  }

  // =========================================================================
  // 4. Tab 1：macOS Finder 风格「学习资料库」
  // =========================================================================
  function renderFinderSidebar() {
    const f = state.sidebarFilter;
    const isAct = (kind, value) => f.kind === kind && f.value === value && !state.selectedResourceId;
    const todoCount = getTotalTodoCount();
    const countType = (t) => state.resources.filter((r) => r.resourceType === t).length;
    const countSubject = (s) => state.resources.filter((r) => r.subject === s).length;
    const countFolder = (folder) => state.resources.filter((r) => r.folder === folder).length;

    const subjectHtml = LearningResourcesData.SUBJECT_FOLDERS.map((group) => {
      const subItems = group.folders
        .map((folderPath) => {
          const leaf = folderPath.split(" / ")[1] || folderPath;
          return `
            <button type="button" class="sidebar-item is-nested ${isAct("folder", folderPath) ? "is-active" : ""}" data-action="sidebar-filter" data-kind="folder" data-value="${esc(folderPath)}">
              <span class="sidebar-item-left">
                ${ICONS.folder}
                <span class="sidebar-item-label">${esc(leaf)}</span>
              </span>
              <span class="sidebar-badge">${countFolder(folderPath)}</span>
            </button>
          `;
        })
        .join("");

      return `
        <button type="button" class="sidebar-item ${isAct("subject", group.subject) ? "is-active" : ""}" data-action="sidebar-filter" data-kind="subject" data-value="${esc(group.subject)}">
          <span class="sidebar-item-left">
            ${ICONS.folder}
            <span class="sidebar-item-label">${esc(group.subject)}</span>
          </span>
          <span class="sidebar-badge">${countSubject(group.subject)}</span>
        </button>
        ${subItems}
      `;
    }).join("");

    return `
      <aside class="finder-sidebar" aria-label="资料导航侧栏">
        <div>
          <div class="sidebar-group-title">快捷智能视图</div>
          <div class="sidebar-list">
            <button type="button" class="sidebar-item ${isAct("smart", "todo") ? "is-active" : ""}" data-action="sidebar-filter" data-kind="smart" data-value="todo">
              <span class="sidebar-item-left">
                ${ICONS.inbox}
                <span class="sidebar-item-label">今日待办与补答</span>
              </span>
              <span class="sidebar-badge ${todoCount > 0 ? "is-amber" : ""}">${todoCount}</span>
            </button>
            <button type="button" class="sidebar-item ${isAct("all", "all") ? "is-active" : ""}" data-action="sidebar-filter" data-kind="all" data-value="all">
              <span class="sidebar-item-left">
                ${ICONS.folderLibrary}
                <span class="sidebar-item-label">全部资料</span>
              </span>
              <span class="sidebar-badge">${state.resources.length}</span>
            </button>
          </div>
        </div>

        <div>
          <div class="sidebar-group-title">按资料类型</div>
          <div class="sidebar-list">
            <button type="button" class="sidebar-item ${isAct("type", "book") ? "is-active" : ""}" data-action="sidebar-filter" data-kind="type" data-value="book">
              <span class="sidebar-item-left">${ICONS.book}<span class="sidebar-item-label">精读伴读书</span></span>
              <span class="sidebar-badge">${countType("book")}</span>
            </button>
            <button type="button" class="sidebar-item ${isAct("type", "pdf") ? "is-active" : ""}" data-action="sidebar-filter" data-kind="type" data-value="pdf">
              <span class="sidebar-item-left">${ICONS.pdf}<span class="sidebar-item-label">PDF 课本</span></span>
              <span class="sidebar-badge">${countType("pdf")}</span>
            </button>
            <button type="button" class="sidebar-item ${isAct("type", "image_set") ? "is-active" : ""}" data-action="sidebar-filter" data-kind="type" data-value="image_set">
              <span class="sidebar-item-left">${ICONS.imageSet}<span class="sidebar-item-label">图片集</span></span>
              <span class="sidebar-badge">${countType("image_set")}</span>
            </button>
            <button type="button" class="sidebar-item ${isAct("type", "media") ? "is-active" : ""}" data-action="sidebar-filter" data-kind="type" data-value="media">
              <span class="sidebar-item-left">${ICONS.media}<span class="sidebar-item-label">音视频合集</span></span>
              <span class="sidebar-badge">${countType("media")}</span>
            </button>
          </div>
        </div>

        <div>
          <div class="sidebar-group-title">按学科 / 文件夹</div>
          <div class="sidebar-list">
            ${subjectHtml}
          </div>
        </div>
      </aside>
    `;
  }

  function renderBreadcrumbs() {
    const selected = state.selectedResourceId ? getResource(state.selectedResourceId) : null;
    const f = state.sidebarFilter;

    if (selected) {
      const folderParts = (selected.folder || selected.subject || "").split(" / ");
      return `
        <nav class="breadcrumbs" aria-label="路径导航">
          <button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="all" data-value="all">全部资料</button>
          <span class="crumb-sep">/</span>
          <button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="subject" data-value="${esc(selected.subject)}">${esc(selected.subject)}</button>
          ${
            folderParts[1]
              ? `<span class="crumb-sep">/</span><button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="folder" data-value="${esc(selected.folder)}">${esc(folderParts[1])}</button>`
              : ""
          }
          <span class="crumb-sep">/</span>
          <span class="crumb-current">${esc(selected.title)}</span>
        </nav>
      `;
    }

    if (f.kind === "smart" && f.value === "todo") {
      return `<nav class="breadcrumbs"><span class="crumb-current">今日待办与补答</span></nav>`;
    }
    if (f.kind === "type") {
      return `
        <nav class="breadcrumbs">
          <button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="all" data-value="all">全部资料</button>
          <span class="crumb-sep">/</span>
          <span class="crumb-current">${esc(getTypeMeta(f.value).label)}</span>
        </nav>
      `;
    }
    if (f.kind === "subject") {
      return `
        <nav class="breadcrumbs">
          <button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="all" data-value="all">全部资料</button>
          <span class="crumb-sep">/</span>
          <span class="crumb-current">${esc(f.value)}</span>
        </nav>
      `;
    }
    if (f.kind === "folder") {
      const parts = f.value.split(" / ");
      return `
        <nav class="breadcrumbs">
          <button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="all" data-value="all">全部资料</button>
          <span class="crumb-sep">/</span>
          <button type="button" class="crumb-btn" data-action="sidebar-filter" data-kind="subject" data-value="${esc(parts[0])}">${esc(parts[0])}</button>
          <span class="crumb-sep">/</span>
          <span class="crumb-current">${esc(parts[1] || f.value)}</span>
        </nav>
      `;
    }
    return `<nav class="breadcrumbs"><span class="crumb-current">全部学习资料</span></nav>`;
  }

  function getResourceProgressSummary(r) {
    if (r.resourceType === "book" && r.readingMode === "paper_guided") {
      const total = r.bodyPageEnd - r.bodyPageStart + 1;
      const covered = ReadingRules.coveredPages(r.logs).size;
      const pct = Math.round((covered / total) * 100);
      const bm = ReadingRules.getActiveBookmark(r.logs);
      return {
        pct,
        leftText: `已覆盖 ${covered} / ${total} 页`,
        rightText: bm ? `停读第 ${bm.page} 页` : `重读 ${ReadingRules.totalRepeatCount(r.logs)} 页次`,
      };
    }
    if (r.resourceType === "book" && r.readingMode === "chapter") {
      const done = (r.chapters || []).filter((c) => c.status === "completed").length;
      const total = (r.chapters || []).length || 1;
      return {
        pct: Math.round((done / total) * 100),
        leftText: `v1 章节进度 ${done} / ${total} 课`,
        rightText: "章节排期共存",
      };
    }
    if (r.resourceType === "pdf") {
      return {
        pct: 100,
        leftText: `共 ${(r.pages || []).length} 页电子课本`,
        rightText: isFullPreviewAllowed(r) ? "支持电脑翻阅" : "仅纸书查看",
      };
    }
    if (r.resourceType === "image_set") {
      return {
        pct: 100,
        leftText: `共 ${(r.items || []).length} 张梳理图`,
        rightText: isFullPreviewAllowed(r) ? "支持缩放浏览" : "翻阅已锁定",
      };
    }
    return {
      pct: 100,
      leftText: `共 ${(r.tracks || []).length} 段伴听音频`,
      rightText: "支持倍速与文稿",
    };
  }

  function renderFinderResultsHtml() {
    if (state.sidebarFilter.kind === "smart" && state.sidebarFilter.value === "todo") {
      return renderSmartTodoView();
    }

    const items = getFilteredResources();
    if (!items.length) {
      return `<div class="empty-state">当前筛选或搜索词下没有匹配的学习资料，试试切换侧栏分类或清空搜索关键词。</div>`;
    }

    if (state.viewMode === "list") {
      const rows = items
        .map((r) => {
          const meta = getTypeMeta(r.resourceType);
          const prog = getResourceProgressSummary(r);
          const modeLabel =
            r.resourceType === "book"
              ? r.readingMode === "paper_guided"
                ? '<span class="tag-pill is-accent">纸书伴读</span>'
                : '<span class="tag-pill">章节阅读 v1</span>'
              : `<span class="tag-pill">${esc(meta.label)}</span>`;
          const previewLabel =
            r.resourceType === "media"
              ? '<span class="tag-pill">直接播放</span>'
              : isFullPreviewAllowed(r)
              ? '<span class="tag-pill">可电脑翻阅</span>'
              : '<span class="tag-pill is-amber">翻阅已关闭</span>';

          return `
            <button type="button" class="resource-list-row" data-action="open-resource" data-id="${esc(r.id)}">
              <span class="card-title-group">
                <span class="card-icon-badge ${r.readingMode === "paper_guided" ? "is-accent" : ""}">${meta.icon}</span>
                <span>
                  <span style="display:block;font-weight:600;color:var(--ink)">${esc(r.title)}</span>
                  <span style="display:block;font-size:13.5px;color:var(--tertiary-ink)">${esc(r.author)}</span>
                </span>
              </span>
              <span>${modeLabel}</span>
              <span class="resource-list-col-hide"><span class="tag-pill">${esc(r.folder)}</span></span>
              <span>${esc(prog.leftText)}</span>
              <span>${previewLabel}</span>
            </button>
          `;
        })
        .join("");

      return `
        <div class="section-header-row">
          <h2 class="section-title">资料列表</h2>
          <span class="section-meta">共 ${items.length} 项资料</span>
        </div>
        <div class="resource-list">
          <div class="resource-list-header">
            <span>资料名称</span>
            <span>类型 / 模式</span>
            <span class="resource-list-col-hide">学科 / 文件夹</span>
            <span>覆盖与内容</span>
            <span>翻阅权限</span>
          </div>
          ${rows}
        </div>
      `;
    }

    const cards = items
      .map((r) => {
        const meta = getTypeMeta(r.resourceType);
        const prog = getResourceProgressSummary(r);
        const isPaperBook = r.resourceType === "book" && r.readingMode === "paper_guided";
        const previewTag =
          r.resourceType === "media"
            ? ""
            : isFullPreviewAllowed(r)
            ? `<span class="tag-pill">${ICONS.eye}<span>可电脑翻阅</span></span>`
            : `<span class="tag-pill is-amber">${ICONS.lock}<span>仅纸书/按题回看</span></span>`;

        return `
          <button type="button" class="resource-card ${isPaperBook ? "is-featured" : ""}" data-action="open-resource" data-id="${esc(r.id)}">
            <div class="card-top-row">
              <div class="card-title-group">
                <span class="card-icon-badge ${isPaperBook ? "is-accent" : ""}">${meta.icon}</span>
                <div>
                  <h3 class="card-title">${esc(r.title)}</h3>
                  <p class="card-subtitle">${esc(r.author)} · ${esc(r.gradeTerm)}</p>
                </div>
              </div>
            </div>

            <div class="pill-row">
              <span class="tag-pill">${esc(r.folder)}</span>
              ${
                r.resourceType === "book"
                  ? r.readingMode === "paper_guided"
                    ? '<span class="tag-pill is-accent">纸书伴读 v2</span>'
                    : '<span class="tag-pill">章节阅读 v1</span>'
                  : `<span class="tag-pill">${esc(meta.label)}</span>`
              }
              ${previewTag}
            </div>

            <p class="card-summary">${esc(r.summary)}</p>

            <div class="card-footer-line">
              <div class="card-progress-meta">
                <span>${esc(prog.leftText)}</span>
                <span>${esc(prog.rightText)}</span>
              </div>
              ${
                r.resourceType === "book"
                  ? `<div class="progress-track"><div class="progress-fill" style="width:${prog.pct}%"></div></div>`
                  : ""
              }
            </div>
          </button>
        `;
      })
      .join("");

    return `
      <div class="section-header-row">
        <h2 class="section-title">资料浏览</h2>
        <span class="section-meta">共 ${items.length} 项资料 · 点击进入查看或伴读</span>
      </div>
      <div class="resource-grid">${cards}</div>
    `;
  }

  function renderSmartTodoView() {
    const pendingSchedules = state.schedules.filter((s) => s.status === "pending");
    const pendingReviews = getPendingReviews();
    const book = getWillowsBook();
    const bookmark = ReadingRules.getActiveBookmark(book.logs);

    let primaryUsed = false;

    const scheduleCards = pendingSchedules.length
      ? pendingSchedules
          .map((s) => {
            const btnClass = !primaryUsed ? "btn-primary is-compact" : "btn-secondary is-accent-outline is-compact";
            primaryUsed = true;
            return `
              <div class="schedule-card ${btnClass.includes("btn-primary") ? "is-recommended" : ""}">
                <div class="pill-row">
                  <span class="tag-pill is-accent">${esc(s.taskSource)}</span>
                  <span class="tag-pill">${esc(s.mode)} · 纸书 ${esc(s.targetPageRange)}</span>
                  <span class="tag-pill">预计 ${s.estimatedMinutes} 分钟</span>
                </div>
                <div>
                  <h3 class="card-title">${esc(book.title)} · ${esc(s.title)}</h3>
                  <p class="card-subtitle">完成后手动确认实读页与回顾交卷，每日幂等发放果园 +4 能量 / +1 星与书鲸卡 001。</p>
                </div>
                <div class="schedule-card-footer">
                  <span class="section-meta">待完成</span>
                  <button type="button" class="${btnClass}" data-action="start-schedule" data-schedule-id="${esc(s.id)}">
                    ${ICONS.play}
                    <span>开始伴读</span>
                  </button>
                </div>
              </div>
            `;
          })
          .join("")
      : `<div class="calm-notice is-accent">${ICONS.check}<span>今日排期的纸书伴读任务已全部完成。你仍可随时进入书本详情进行自由阅读。</span></div>`;

    const reviewRows = pendingReviews.length
      ? pendingReviews
          .map(({ book: b, log }) => {
            const btnClass = !primaryUsed ? "btn-primary is-compact" : "btn-secondary is-accent-outline is-compact";
            primaryUsed = true;
            return `
              <div class="log-row">
                <div class="log-main">
                  <div class="log-title">
                    <span class="status-dot is-amber"></span>
                    <span>${esc(b.title)} · ${esc(log.title)}</span>
                    <span class="tag-pill is-amber">待补答（${log.totalQuestions} 题 · ${log.snapshot.w.length} 词）</span>
                  </div>
                  <div class="log-meta">实读纸书 ${esc(ReadingRules.pg(log.pages))} · 记录于 ${esc(log.createdAt)} · 快照版本 PDF v${log.pdfRevision} · 补答不增加阅读次数</div>
                </div>
                <button type="button" class="${btnClass}" data-action="open-pending-review" data-book-id="${esc(b.id)}" data-log-id="${esc(log.id)}">
                  <span>继续补答</span>
                </button>
              </div>
            `;
          })
          .join("")
      : `<div class="section-meta">目前没有待补答的巩固回顾记录。</div>`;

    return `
      <div class="detail-container">
        ${
          bookmark
            ? `
          <div class="bookmark-banner">
            <div class="bookmark-banner-main">
              <span class="status-dot is-amber" style="margin-top:7px"></span>
              <div>
                <div class="bookmark-banner-title">上次停读：${esc(book.title)} · 第 ${bookmark.page} 页${bookmark.note ? " · " + esc(bookmark.note) : ""}</div>
                <div class="bookmark-banner-sub">半页停读不计入整页覆盖；在结束阅读时勾选第 ${bookmark.page} 页整页后自动消除。</div>
              </div>
            </div>
            <button type="button" class="btn-secondary is-compact" data-action="open-resource" data-id="${esc(book.id)}">查看书本</button>
          </div>
        `
            : ""
        }

        <div>
          <div class="section-header-row">
            <h2 class="section-title">今日作业塔伴读排期</h2>
            <span class="section-meta">待完成 ${pendingSchedules.length} 项</span>
          </div>
          <div class="schedule-grid">${scheduleCards}</div>
        </div>

        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">待补答巩固回顾</h2>
            <span class="section-meta">沿用实读时冻结的不可变题词快照</span>
          </div>
          ${reviewRows}
        </div>
      </div>
    `;
  }

  // =========================================================================
  // 5. 四类资料详情页（book paper_guided / book chapter v1 / pdf / image_set / media）
  // =========================================================================
  function renderResourceDetail(resource) {
    if (resource.resourceType === "book" && resource.readingMode === "paper_guided") {
      return renderPaperGuidedBookDetail(resource);
    }
    if (resource.resourceType === "book" && resource.readingMode === "chapter") {
      return renderChapterV1BookDetail(resource);
    }
    if (resource.resourceType === "pdf") {
      return renderPdfResourceViewer(resource);
    }
    if (resource.resourceType === "image_set") {
      return renderImageSetViewer(resource);
    }
    return renderMediaPlayerViewer(resource);
  }

  function renderPaperGuidedBookDetail(book) {
    const covered = ReadingRules.coveredPages(book.logs);
    const totalBody = book.bodyPageEnd - book.bodyPageStart + 1;
    const pct = Math.round((covered.size / totalBody) * 100);
    const repeatTotal = ReadingRules.totalRepeatCount(book.logs);
    const bookmark = ReadingRules.getActiveBookmark(book.logs);
    const pendingLogs = book.logs.filter((l) => l.reviewStatus === "pending_review");
    const nextSchedule = state.schedules.find(
      (s) => s.bookId === book.id && s.status === "pending"
    );

    const miniPages = ReadingRules.span(book.bodyPageStart, book.bodyPageEnd)
      .map((p) => {
        const isCov = covered.has(p);
        const isBm = bookmark && bookmark.page === p;
        const cls = isBm ? "is-bookmark" : isCov ? "is-covered" : "";
        return `<span class="mini-page-chip ${cls}" title="纸书第 ${p} 页${isCov ? "（已覆盖）" : isBm ? "（半页停读）" : "（未覆盖）"}">${p}</span>`;
      })
      .join("");

    const lessonsHtml = book.lessons
      .map((lesson) => {
        const partsHtml = lesson.parts
          .map((part) => {
            const isBodyPart = part.a >= book.bodyPageStart;
            const partPages = isBodyPart ? ReadingRules.span(part.a, part.b) : [];
            const uncovered = partPages.filter((p) => !covered.has(p));
            const statusTag = !isBodyPart
              ? '<span class="tag-pill">导读不计正文</span>'
              : uncovered.length === 0
              ? '<span class="tag-pill is-accent">已全覆盖</span>'
              : `<span class="tag-pill is-amber">未覆盖 ${esc(ReadingRules.ranges(uncovered))} 页</span>`;

            return `
              <div class="part-row">
                <span class="tag-pill">${esc(part.type)}</span>
                <span class="part-pages">${esc(ReadingRules.range(part.a, part.b))} 页</span>
                <span class="part-time">${esc(part.time)}</span>
                <span class="part-hint">${esc(part.hint)}</span>
                <span>${statusTag}</span>
              </div>
            `;
          })
          .join("");

        return `
          <div class="lesson-block">
            <div class="lesson-header">
              <div>
                <div class="lesson-title">第 ${lesson.num} 讲 · ${esc(lesson.name)}</div>
                <div class="lesson-file-meta">伴读视频：${esc(lesson.media)} · 时长 ${esc(lesson.duration)} · 共 ${lesson.parts.length} 个页段</div>
              </div>
              <button type="button" class="btn-secondary is-compact" data-action="start-lesson-free" data-book-id="${esc(book.id)}" data-lesson-id="${esc(lesson.id)}">
                ${ICONS.play}
                <span>按本讲自由伴读</span>
              </button>
            </div>
            <div class="parts-list">${partsHtml}</div>
          </div>
        `;
      })
      .join("");

    const logsHtml = book.logs.length
      ? [...book.logs]
          .reverse()
          .map((log) => {
            const isPending = log.reviewStatus === "pending_review";
            const statusPill = isPending
              ? `<span class="tag-pill is-amber">待补答（${log.totalQuestions} 题）</span>`
              : log.totalQuestions > 0
              ? `<span class="tag-pill is-accent">已完成 · 答对 ${log.correctCount}/${log.totalQuestions}</span>`
              : '<span class="tag-pill is-accent">已完成（零题手动确认）</span>';

            return `
              <div class="log-row">
                <div class="log-main">
                  <div class="log-title">
                    <span>${esc(log.title)}</span>
                    <span class="tag-pill">${esc(log.mode)}</span>
                    ${statusPill}
                    ${log.scheduleId ? '<span class="tag-pill">关联今日排期</span>' : '<span class="tag-pill">自由阅读</span>'}
                  </div>
                  <div class="log-meta">
                    实读纸书 ${esc(ReadingRules.pg(log.pages))}（新增 ${log.newCount} 页 · 重读 ${log.repeat} 页次）· ${esc(log.createdAt)} · 快照基于 PDF v${log.pdfRevision}
                    ${log.bookmarkPage ? ` · 记停读第 ${log.bookmarkPage} 页` : ""}
                  </div>
                </div>
                <button type="button" class="btn-secondary is-compact ${isPending ? "is-accent-outline" : ""}" data-action="open-pending-review" data-book-id="${esc(book.id)}" data-log-id="${esc(log.id)}">
                  <span>${isPending ? "继续补答" : "回看快照"}</span>
                </button>
              </div>
            `;
          })
          .join("")
      : '<div class="section-meta">还没有实读记录。</div>';

    return `
      <div class="detail-container">
        ${
          bookmark
            ? `
          <div class="bookmark-banner">
            <div class="bookmark-banner-main">
              <span class="status-dot is-amber" style="margin-top:7px"></span>
              <div>
                <div class="bookmark-banner-title">上次停读：第 ${bookmark.page} 页${bookmark.note ? " · " + esc(bookmark.note) : ""}</div>
                <div class="bookmark-banner-sub">半页停读仅作续读提示，不计入整页覆盖；确认读完第 ${bookmark.page} 页整页后自动消除。</div>
              </div>
            </div>
          </div>
        `
            : ""
        }

        <div class="detail-hero">
          <div class="detail-hero-info">
            <div class="pill-row" style="margin-bottom:8px">
              <span class="tag-pill is-accent">纸书伴读 v2</span>
              <span class="tag-pill">${esc(book.folder)}</span>
              <span class="tag-pill">正文第 ${book.bodyPageStart}–${book.bodyPageEnd} 页</span>
              <span class="tag-pill">当前原书 PDF v${getCurrentPdfRevision(book)}</span>
              ${
                isFullPreviewAllowed(book)
                  ? '<span class="tag-pill">允许电脑翻阅原书</span>'
                  : '<span class="tag-pill is-amber">电脑整本翻阅已关闭</span>'
              }
            </div>
            <h1 class="detail-title">${esc(book.title)}</h1>
            <p class="detail-meta">${esc(book.author)} · ${esc(book.editionLabel)}</p>
            <div class="detail-actions">
              ${
                nextSchedule
                  ? `<button type="button" class="btn-primary" data-action="start-schedule" data-schedule-id="${esc(nextSchedule.id)}">
                      ${ICONS.play}
                      <span>开始伴读（关联今日排期）</span>
                    </button>`
                  : `<button type="button" class="btn-primary" data-action="start-lesson-free" data-book-id="${esc(book.id)}" data-lesson-id="lesson-1">
                      ${ICONS.play}
                      <span>开始自由伴读</span>
                    </button>`
              }
              <button type="button" class="btn-secondary" data-action="start-lesson-free" data-book-id="${esc(book.id)}" data-lesson-id="lesson-1">
                <span>自由阅读（无排期不发奖）</span>
              </button>
              <button type="button" class="btn-secondary" data-action="open-book-pdf-drawer" data-page="${bookmark ? bookmark.page : book.bodyPageStart}">
                ${ICONS.pdf}
                <span>电脑翻看原书 PDF</span>
              </button>
            </div>
          </div>
        </div>

        <div class="ledger-strip">
          <div class="ledger-cell">
            <span class="ledger-label">累计整页覆盖（并集）</span>
            <span class="ledger-value is-accent">${covered.size} / ${totalBody} 页</span>
            <span class="ledger-sub">${esc(ReadingRules.pg([...covered]))}</span>
          </div>
          <div class="ledger-cell">
            <span class="ledger-label">累计重读页次</span>
            <span class="ledger-value">${repeatTotal} 页次</span>
            <span class="ledger-sub">各次实读之和减覆盖页</span>
          </div>
          <div class="ledger-cell">
            <span class="ledger-label">独立实读记录</span>
            <span class="ledger-value">${book.logs.length} 次</span>
            <span class="ledger-sub">待补答 ${pendingLogs.length} 条</span>
          </div>
          <div class="ledger-cell">
            <span class="ledger-label">当前半页停读书签</span>
            <span class="ledger-value">${bookmark ? "第 " + bookmark.page + " 页" : "无"}</span>
            <span class="ledger-sub">${bookmark ? "整页读完后自动消除" : "暂无未完半页"}</span>
          </div>
        </div>

        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">全册正文覆盖进度（${pct}%）</h2>
            <div class="legend-row">
              <span class="legend-item"><span class="legend-swatch is-covered"></span>已覆盖整页</span>
              <span class="legend-item"><span class="legend-swatch is-bookmark"></span>半页停读书签</span>
              <span class="legend-item"><span class="legend-swatch"></span>尚未覆盖（缺口）</span>
            </div>
          </div>
          <div class="progress-track">
            <div class="progress-fill" style="width:${pct}%"></div>
          </div>
          <div class="mini-coverage-grid">${miniPages}</div>
        </div>

        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">伴读讲次与多页段拆解</h2>
            <span class="section-meta">老师建议仅作预选，最终以孩子手动确认的实读整页为准</span>
          </div>
          ${lessonsHtml}
        </div>

        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">实读记录与回顾快照</h2>
            <span class="section-meta">点击「继续补答」沿用原冻结快照，不增加阅读次数</span>
          </div>
          ${logsHtml}
        </div>
      </div>
    `;
  }

  function renderChapterV1BookDetail(book) {
    const nextPending = book.chapters.find((c) => c.status === "pending") || book.chapters[0];
    const rows = book.chapters
      .map((ch) => {
        const pill =
          ch.status === "completed"
            ? `<span class="tag-pill is-accent">${esc(ch.scoreText)}</span>`
            : ch.status === "pending"
            ? `<span class="tag-pill is-amber">${esc(ch.scoreText)}</span>`
            : `<span class="tag-pill">${esc(ch.scoreText)}</span>`;
        return `
          <div class="log-row">
            <div class="log-main">
              <div class="log-title">
                <span>${esc(ch.title)}</span>
                ${pill}
                <span class="tag-pill">音频 ${esc(ch.duration)}</span>
              </div>
              <div class="log-meta">${esc(ch.excerpt)}</div>
            </div>
            <button type="button" class="btn-secondary is-compact" data-action="demo-v1-chapter" data-title="${esc(ch.title)}">
              <span>${ch.status === "completed" ? "回看本课" : "进入本课"}</span>
            </button>
          </div>
        `;
      })
      .join("");

    return `
      <div class="detail-container">
        <div class="detail-hero">
          <div class="detail-hero-info">
            <div class="pill-row" style="margin-bottom:8px">
              <span class="tag-pill">章节阅读 v1</span>
              <span class="tag-pill">${esc(book.folder)}</span>
              <span class="tag-pill">reading_mode = chapter</span>
            </div>
            <h1 class="detail-title">${esc(book.title)}</h1>
            <p class="detail-meta">${esc(book.author)} · ${esc(book.editionLabel)}</p>
            <div class="detail-actions">
              <button type="button" class="btn-primary" data-action="demo-v1-chapter" data-title="${esc(nextPending.title)}">
                ${ICONS.play}
                <span>继续 v1 章节阅读（${esc(nextPending.title)}）</span>
              </button>
            </div>
          </div>
        </div>

        <div class="calm-notice">
          ${ICONS.alert}
          <span>共存验证：本书 <code class="inline-code">reading_mode</code> 为 <code class="inline-code">chapter</code>，与「纸书伴读（<code class="inline-code">paper_guided</code>）」在同一学习资料库中共存，完整沿用现有 v1 章节排期与答题契约，零数据迁移破坏。</span>
        </div>

        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">章节目录（v1 结构）</h2>
            <span class="section-meta">共 ${book.chapters.length} 课</span>
          </div>
          ${rows}
        </div>
      </div>
    `;
  }

  function renderPdfResourceViewer(resource) {
    if (!isFullPreviewAllowed(resource)) {
      return `
        <div class="locked-card">
          <span class="locked-icon-wrap">${ICONS.lock}</span>
          <h2 class="locked-title">电脑整本翻阅权限已关闭</h2>
          <p class="locked-desc">家长当前已关闭《${esc(resource.title)}》的电脑直接翻阅权限。如需演示内置 PDF 阅读器，可点击右上角「演示控制」重新开启。</p>
          <div class="detail-actions" style="margin-top:8px">
            <button type="button" class="btn-primary is-compact" data-action="toggle-demo">打开演示控制</button>
            <button type="button" class="btn-secondary is-compact" data-action="back-to-finder">返回资料库</button>
          </div>
        </div>
      `;
    }

    const pages = resource.pages || [];
    const idx = Math.min(Math.max(0, state.pdfViewer.pageIndex), pages.length - 1);
    const page = pages[idx];
    const zoom = state.pdfViewer.zoom;

    const thumbs = pages
      .map(
        (p, i) => `
        <button type="button" class="pdf-thumb-btn ${i === idx ? "is-active" : ""}" data-action="pdf-go" data-index="${i}">
          <span class="pdf-thumb-no">第 ${p.pageNo} 页</span>
          <span class="pdf-thumb-label">${esc(p.label)}</span>
        </button>
      `
      )
      .join("");

    return `
      <div class="viewer-shell">
        <div class="viewer-topbar">
          <div>
            <div style="font-size:17px;font-weight:650;color:var(--ink)">${esc(resource.title)}</div>
            <div style="font-size:13.5px;color:var(--secondary-ink)">${esc(resource.editionLabel)} · 已开启电脑直接翻阅</div>
          </div>
          <div class="viewer-controls">
            <button type="button" class="btn-secondary is-compact" data-action="pdf-prev" ${idx === 0 ? "disabled" : ""}>${ICONS.back}<span>上一页</span></button>
            <span class="section-meta">第</span>
            <input type="number" class="page-jump-input" min="1" max="${pages.length}" value="${idx + 1}" data-action="pdf-jump-input" aria-label="跳转页码">
            <span class="section-meta">/ ${pages.length} 页</span>
            <button type="button" class="btn-secondary is-compact" data-action="pdf-next" ${idx === pages.length - 1 ? "disabled" : ""}><span>下一页</span>${ICONS.next}</button>
            <span class="crumb-sep">|</span>
            <button type="button" class="btn-secondary is-compact" data-action="pdf-zoom" data-delta="-25" ${zoom <= 75 ? "disabled" : ""}>缩小</button>
            <span class="section-meta" style="min-width:46px;text-align:center">${zoom}%</span>
            <button type="button" class="btn-secondary is-compact" data-action="pdf-zoom" data-delta="25" ${zoom >= 150 ? "disabled" : ""}>放大</button>
          </div>
        </div>

        <div class="pdf-workspace">
          <div class="pdf-thumb-rail" aria-label="PDF 页面缩略导航">${thumbs}</div>
          <div class="pdf-canvas-stage">
            <article class="pdf-paper-sheet zoom-${zoom}">
              <div class="pdf-sheet-meta">
                <span>${esc(page.unit)}</span>
                <span>第 ${page.pageNo} 页 / 共 ${pages.length} 页</span>
              </div>
              <h2 class="pdf-sheet-heading">${esc(page.heading)}</h2>
              ${page.body.map((para) => `<p class="pdf-sheet-paragraph">${esc(para)}</p>`).join("")}
              <div class="pdf-sheet-note">${esc(page.note)}</div>
            </article>
          </div>
        </div>
      </div>
    `;
  }

  function renderImageSetViewer(resource) {
    if (!isFullPreviewAllowed(resource)) {
      return `
        <div class="locked-card">
          <span class="locked-icon-wrap">${ICONS.lock}</span>
          <h2 class="locked-title">图片集电脑浏览已关闭</h2>
          <p class="locked-desc">当前演示开关已将 allowFullPreview 设为关闭。开启「允许电脑翻阅原文件」后可立即恢复浏览《${esc(resource.title)}》。</p>
          <div class="detail-actions" style="margin-top:8px">
            <button type="button" class="btn-primary is-compact" data-action="toggle-demo">打开演示控制</button>
            <button type="button" class="btn-secondary is-compact" data-action="back-to-finder">返回资料库</button>
          </div>
        </div>
      `;
    }

    const items = resource.items || [];
    const idx = Math.min(Math.max(0, state.imageViewer.itemIndex), items.length - 1);
    const item = items[idx];
    const zoom = state.imageViewer.zoom;

    const thumbs = items
      .map(
        (it, i) => `
        <button type="button" class="image-thumb-btn ${i === idx ? "is-active" : ""}" data-action="img-go" data-index="${i}">
          <div style="font-size:13px;color:var(--tertiary-ink)">图 ${i + 1} / ${items.length}</div>
          <div style="font-size:14.5px;font-weight:600;color:var(--ink);margin-top:2px">${esc(it.title)}</div>
        </button>
      `
      )
      .join("");

    return `
      <div class="viewer-shell">
        <div class="viewer-topbar">
          <div>
            <div style="font-size:17px;font-weight:650;color:var(--ink)">${esc(resource.title)}</div>
            <div style="font-size:13.5px;color:var(--secondary-ink)">${esc(item.title)} · ${esc(item.subtitle)}</div>
          </div>
          <div class="viewer-controls">
            <button type="button" class="btn-secondary is-compact" data-action="img-prev" ${idx === 0 ? "disabled" : ""}>${ICONS.back}<span>上一张</span></button>
            <span class="section-meta">${idx + 1} / ${items.length}</span>
            <button type="button" class="btn-secondary is-compact" data-action="img-next" ${idx === items.length - 1 ? "disabled" : ""}><span>下一张</span>${ICONS.next}</button>
            <span class="crumb-sep">|</span>
            <button type="button" class="btn-secondary is-compact" data-action="img-zoom" data-delta="-25" ${zoom <= 75 ? "disabled" : ""}>缩小</button>
            <span class="section-meta" style="min-width:46px;text-align:center">${zoom}%</span>
            <button type="button" class="btn-secondary is-compact" data-action="img-zoom" data-delta="25" ${zoom >= 125 ? "disabled" : ""}>放大</button>
          </div>
        </div>

        <div class="image-stage">
          <div class="mindmap-board zoom-${zoom}">
            <div class="mindmap-center">
              <div class="mindmap-center-title">${esc(item.nodes.center)}</div>
              <div class="mindmap-center-sub">${esc(item.nodes.centerSub)}</div>
            </div>
            <div class="mindmap-branches">
              ${item.nodes.branches
                .map(
                  (b) => `
                <div class="mindmap-branch-card">
                  <div class="mindmap-branch-title">${esc(b.title)}</div>
                  <div class="mindmap-branch-detail">${esc(b.detail)}</div>
                </div>
              `
                )
                .join("")}
            </div>
          </div>
          <div class="calm-notice" style="max-width:720px;width:100%">
            <span>图解说明：${esc(item.caption)}</span>
          </div>
        </div>

        <div class="image-thumb-strip" aria-label="图片缩略条">${thumbs}</div>
      </div>
    `;
  }

  function renderMediaPlayerViewer(resource) {
    const tracks = resource.tracks || [];
    const idx = Math.min(Math.max(0, state.mediaPlayer.trackIndex), tracks.length - 1);
    const track = tracks[idx];
    const cur = Math.min(state.mediaPlayer.currentSeconds, track.durationSeconds);
    const speeds = [0.8, 1.0, 1.25, 1.5];

    const ratio = track.durationSeconds ? cur / track.durationSeconds : 0;
    const activeLineIdx = Math.min(
      track.lines.length - 1,
      Math.floor(ratio * track.lines.length)
    );

    const playlistHtml = tracks
      .map(
        (t, i) => `
        <button type="button" class="playlist-item ${i === idx ? "is-active" : ""}" data-action="media-select-track" data-index="${i}">
          <span class="playlist-item-title">${esc(t.title)}</span>
          <span class="playlist-item-meta">${esc(t.speaker)} · ${esc(t.duration)}</span>
        </button>
      `
      )
      .join("");

    return `
      <div class="detail-container">
        <div class="media-layout">
          <div class="player-card">
            <div class="player-stage-visual">
              <div class="player-stage-kicker">
                <span>${esc(resource.folder)} · 独立音视频资料</span>
                <span>${state.mediaPlayer.playing ? "正在播放" : "已暂停"} · ${state.mediaPlayer.speed}x</span>
              </div>
              <h2 class="player-stage-title">${esc(track.title)}</h2>
              <p class="player-stage-sub">${esc(track.speaker)} · 总时长 ${esc(track.duration)}</p>
            </div>

            <div class="seek-row">
              <span class="time-label" data-live-media-time>${formatSeconds(cur)}</span>
              <input type="range" class="seek-slider" min="0" max="${track.durationSeconds}" value="${Math.floor(cur)}" data-action="media-seek" data-live-media-slider aria-label="音频播放进度">
              <span class="time-label">${esc(track.duration)}</span>
            </div>

            <div class="player-controls-row">
              <div class="viewer-controls">
                <button type="button" class="btn-secondary is-compact" data-action="media-prev" ${idx === 0 ? "disabled" : ""}>上一首</button>
                <button type="button" class="btn-primary is-compact" data-action="media-toggle-play">
                  ${state.mediaPlayer.playing ? ICONS.pause : ICONS.play}
                  <span>${state.mediaPlayer.playing ? "暂停播放" : "开始播放"}</span>
                </button>
                <button type="button" class="btn-secondary is-compact" data-action="media-next" ${idx === tracks.length - 1 ? "disabled" : ""}>下一首</button>
              </div>
              <div class="speed-group" aria-label="倍速切换">
                ${speeds
                  .map(
                    (sp) =>
                      `<button type="button" class="speed-btn ${state.mediaPlayer.speed === sp ? "is-active" : ""}" data-action="media-speed" data-speed="${sp}">${sp}x</button>`
                  )
                  .join("")}
              </div>
            </div>

            <div class="transcript-list">
              <div class="field-label">跟读文稿（随进度高亮）</div>
              ${track.lines
                .map(
                  (line, i) =>
                    `<div class="transcript-line ${i === activeLineIdx ? "is-current" : ""}">${esc(line)}</div>`
                )
                .join("")}
            </div>
          </div>

          <div class="playlist-card">
            <div class="panel-header" style="margin-bottom:6px">
              <h3 class="panel-title">播放列表（${tracks.length}）</h3>
            </div>
            ${playlistHtml}
          </div>
        </div>
      </div>
    `;
  }

  function renderLibraryTab() {
    const selected = state.selectedResourceId ? getResource(state.selectedResourceId) : null;
    const showSearchAndToggle = !selected && state.sidebarFilter.kind !== "smart";

    bodyEl.innerHTML = `
      <div class="finder-layout">
        ${renderFinderSidebar()}
        <section class="finder-main" aria-label="学习资料主内容区">
          <div class="finder-toolbar">
            ${renderBreadcrumbs()}
            <div class="toolbar-controls">
              ${
                selected
                  ? `<button type="button" class="btn-secondary is-compact" data-action="back-to-finder">${ICONS.back}<span>返回资料库</span></button>`
                  : ""
              }
              ${
                showSearchAndToggle
                  ? `
                <div class="search-box">
                  <span class="search-icon">${ICONS.search}</span>
                  <input type="search" class="search-input" id="finder-search-input" placeholder="搜索书名、学科或文件夹" value="${esc(state.searchQuery)}" aria-label="搜索学习资料">
                </div>
                <div class="view-toggle" role="group" aria-label="切换网格或列表视图">
                  <button type="button" class="view-toggle-btn ${state.viewMode === "grid" ? "is-active" : ""}" data-action="set-view-mode" data-mode="grid" title="网格视图" aria-label="网格视图">${ICONS.grid}</button>
                  <button type="button" class="view-toggle-btn ${state.viewMode === "list" ? "is-active" : ""}" data-action="set-view-mode" data-mode="list" title="列表视图" aria-label="列表视图">${ICONS.list}</button>
                </div>
              `
                  : ""
              }
            </div>
          </div>
          <div class="finder-content" id="finder-results-container">
            ${selected ? renderResourceDetail(selected) : renderFinderResultsHtml()}
          </div>
        </section>
      </div>
    `;
  }

  // =========================================================================
  // 6. Tab 2：「今日伴读」总览 与 「纸书伴读两步手动闭环舞台」
  // =========================================================================
  function renderTodayTab() {
    if (state.stage) {
      const { bodyHtml, footerHtml } = renderCompanionStage();
      bodyEl.innerHTML = `
        <div class="stage-viewport">
          <div class="stage-scroll">
            <div class="today-container">${bodyHtml}</div>
          </div>
          ${footerHtml ? `<div class="stage-dock"><div class="stage-dock-inner">${footerHtml}</div></div>` : ""}
        </div>
      `;
      return;
    }

    const book = getWillowsBook();
    const covered = ReadingRules.coveredPages(book.logs);
    const totalBody = book.bodyPageEnd - book.bodyPageStart + 1;
    const bookmark = ReadingRules.getActiveBookmark(book.logs);
    const pendingReviews = getPendingReviews();
    let primaryUsed = false;

    const scheduleCards = state.schedules
      .map((s) => {
        const isDone = s.status === "completed";
        const usePrimary = !isDone && !primaryUsed;
        if (usePrimary) primaryUsed = true;

        return `
          <div class="schedule-card ${usePrimary ? "is-recommended" : ""}">
            <div class="pill-row">
              <span class="tag-pill ${isDone ? "is-accent" : ""}">${isDone ? "已完成今日排期" : esc(s.taskSource)}</span>
              <span class="tag-pill">${esc(s.mode)} · 纸书 ${esc(s.targetPageRange)}</span>
              <span class="tag-pill">约 ${s.estimatedMinutes} 分钟</span>
            </div>
            <div>
              <h3 class="card-title">${esc(book.title)} · ${esc(s.title)}</h3>
              <p class="card-subtitle">先读纸书与伴读视频，再点「结束阅读」勾选实读整页并完成巩固回顾。</p>
            </div>
            <div class="schedule-card-footer">
              <span class="section-meta">${
                isDone
                  ? "已完成 · 可再次进入重读"
                  : state.dailyReward.issued
                  ? "今日激励已领取（同日仅发 1 次）"
                  : "可领：果园 +4 能量 / +1 星 · 书鲸卡 001"
              }</span>
              <button type="button" class="${usePrimary ? "btn-primary is-compact" : "btn-secondary is-compact"}" data-action="start-schedule" data-schedule-id="${esc(s.id)}">
                ${ICONS.play}
                <span>${isDone ? "再次伴读" : "开始伴读"}</span>
              </button>
            </div>
          </div>
        `;
      })
      .join("");

    const pendingRows = pendingReviews.length
      ? pendingReviews
          .map(({ book: b, log }) => {
            const usePrimary = !primaryUsed;
            if (usePrimary) primaryUsed = true;
            return `
              <div class="log-row">
                <div class="log-main">
                  <div class="log-title">
                    <span class="status-dot is-amber"></span>
                    <span>${esc(b.title)} · ${esc(log.title)}</span>
                    <span class="tag-pill is-amber">待补答 · ${log.totalQuestions} 题 / ${log.snapshot.w.length} 词</span>
                  </div>
                  <div class="log-meta">实读纸书 ${esc(ReadingRules.pg(log.pages))} · 记录于 ${esc(log.createdAt)} · 补答沿用原冻结快照，不增加阅读次数</div>
                </div>
                <button type="button" class="${usePrimary ? "btn-primary is-compact" : "btn-secondary is-accent-outline is-compact"}" data-action="open-pending-review" data-book-id="${esc(b.id)}" data-log-id="${esc(log.id)}">
                  <span>继续补答</span>
                </button>
              </div>
            `;
          })
          .join("")
      : '<div class="section-meta">所有实读记录都已完成巩固回顾。</div>';

    bodyEl.innerHTML = `
      <div class="today-scroll">
        <div class="today-container">
          <div class="detail-hero">
            <div class="detail-hero-info">
              <h1 class="detail-title">今日纸书伴读计划</h1>
              <p class="detail-meta">作业塔同步排期 · 全手动两步确认（① 实读整页确认 → ② 巩固回顾交卷）</p>
            </div>
            <div class="detail-actions">
              <button type="button" class="btn-secondary" data-action="start-lesson-free" data-book-id="${esc(book.id)}" data-lesson-id="lesson-1">
                <span>自由阅读（无排期不发奖）</span>
              </button>
              <button type="button" class="btn-secondary" data-action="jump-to-book-detail" data-id="${esc(book.id)}">
                <span>查看《柳林风声》详情</span>
              </button>
            </div>
          </div>

          ${
            bookmark
              ? `
            <div class="bookmark-banner">
              <div class="bookmark-banner-main">
                <span class="status-dot is-amber" style="margin-top:7px"></span>
                <div>
                  <div class="bookmark-banner-title">上次停读：${esc(book.title)} · 第 ${bookmark.page} 页${bookmark.note ? " · " + esc(bookmark.note) : ""}</div>
                  <div class="bookmark-banner-sub">进入伴读后将在舞台顶部持续提醒，直到确认读完第 ${bookmark.page} 页整页后自动消除。</div>
                </div>
              </div>
            </div>
          `
              : ""
          }

          <div class="ledger-strip">
            <div class="ledger-cell">
              <span class="ledger-label">今日激励状态（每日幂等 1 次）</span>
              <span class="ledger-value ${state.dailyReward.issued ? "is-accent" : ""}">${state.dailyReward.issued ? "已发放" : "待完成排期"}</span>
              <span class="ledger-sub">${state.dailyReward.issued ? "果园 +4 能量 / +1 星 · 书鲸卡 001" : "果园 +4 能量 / +1 星 + 书鲸卡 001"}</span>
            </div>
            <div class="ledger-cell">
              <span class="ledger-label">《柳林风声》覆盖页</span>
              <span class="ledger-value is-accent">${covered.size} / ${totalBody} 页</span>
              <span class="ledger-sub">${esc(ReadingRules.pg([...covered]))}</span>
            </div>
            <div class="ledger-cell">
              <span class="ledger-label">累计重读页次</span>
              <span class="ledger-value">${ReadingRules.totalRepeatCount(book.logs)} 页次</span>
              <span class="ledger-sub">自由读与排期读均独立记录</span>
            </div>
            <div class="ledger-cell">
              <span class="ledger-label">待补答回顾</span>
              <span class="ledger-value">${pendingReviews.length} 条</span>
              <span class="ledger-sub">已加入默写词本 ${state.dictationWordIds.length} 词</span>
            </div>
          </div>

          <div>
            <div class="section-header-row">
              <h2 class="section-title">今日伴读任务（来自作业塔排期）</h2>
              <span class="section-meta">同一讲可拆多天或多段排期</span>
            </div>
            <div class="schedule-grid">${scheduleCards}</div>
          </div>

          <div class="surface-panel">
            <div class="panel-header">
              <h2 class="panel-title">待补答的巩固回顾</h2>
              <span class="section-meta">点击「稍后补答」的记录将保留在此</span>
            </div>
            ${pendingRows}
          </div>
        </div>
      </div>
    `;
  }

  // -------------------------------------------------------------------------
  // 伴读舞台主路由：Phase A (reading) → Phase B (confirm) → Phase C (review)
  // -------------------------------------------------------------------------
  function renderCompanionStage() {
    const st = state.stage;
    const book = getResource(st.bookId);
    const lesson = book.lessons.find((l) => l.id === st.lessonId) || book.lessons[0];
    const bookmark = ReadingRules.getActiveBookmark(book.logs);
    const schedule = st.scheduleId ? state.schedules.find((s) => s.id === st.scheduleId) : null;

    const headerHtml = `
      <div class="stage-header-bar">
        <div class="stage-header-left">
          <button type="button" class="btn-secondary is-compact" data-action="exit-stage">
            ${ICONS.back}
            <span>返回今日伴读</span>
          </button>
          <div>
            <div style="font-size:18px;font-weight:700;color:var(--ink)">${esc(book.title)} · 第 ${lesson.num} 讲：${esc(lesson.name)}</div>
            <div class="pill-row" style="margin-top:4px">
              ${
                schedule
                  ? `<span class="tag-pill is-accent">今日排期 · 建议 ${esc(schedule.targetPageRange)}（完成后可结算奖励）</span>`
                  : '<span class="tag-pill">自由阅读 · 独立记覆盖，不发放排期奖励</span>'
              }
              <span class="tag-pill">PDF 当前版本 v${getCurrentPdfRevision(book)}</span>
            </div>
          </div>
        </div>

        <div class="stage-steps" aria-label="两步手动确认进度">
          <span class="step-pill ${st.phase === "reading" ? "is-current" : "is-done"}">伴读纸书</span>
          <span class="crumb-sep">/</span>
          <span class="step-pill ${st.phase === "confirm" ? "is-current" : st.phase === "review" ? "is-done" : ""}">步骤 1 · 确认实读页</span>
          <span class="crumb-sep">/</span>
          <span class="step-pill ${st.phase === "review" ? "is-current" : ""}">步骤 2 · 巩固回顾交卷</span>
        </div>
      </div>
    `;

    const bookmarkBanner =
      bookmark && st.phase !== "review"
        ? `
      <div class="bookmark-banner">
        <div class="bookmark-banner-main">
          <span class="status-dot is-amber" style="margin-top:7px"></span>
          <div>
            <div class="bookmark-banner-title">上次停读：第 ${bookmark.page} 页${bookmark.note ? " · " + esc(bookmark.note) : ""}</div>
            <div class="bookmark-banner-sub">从纸书第 ${bookmark.page} 页接着读；在步骤 1 勾选确认第 ${bookmark.page} 页整页后，本条书签将自动消除。</div>
          </div>
        </div>
      </div>
    `
        : "";

    if (st.phase === "reading") {
      const phase = renderStagePhaseReading(book, lesson, st);
      return { bodyHtml: headerHtml + bookmarkBanner + phase.bodyHtml, footerHtml: phase.footerHtml };
    }
    if (st.phase === "confirm") {
      const phase = renderStagePhaseConfirm(book, lesson, st);
      return { bodyHtml: headerHtml + bookmarkBanner + phase.bodyHtml, footerHtml: phase.footerHtml };
    }
    const phase = renderStagePhaseReview(book, st);
    return { bodyHtml: headerHtml + phase.bodyHtml, footerHtml: phase.footerHtml };
  }

  // Phase A：纸书伴读舞台（伴读音视频 + 可点击页段 + 可选电脑原书 PDF 抽屉）
  function renderStagePhaseReading(book, lesson, st) {
    const activePart = lesson.parts.find((p) => p.id === st.activePartId) || lesson.parts[0];
    const speeds = [0.8, 1.0, 1.25, 1.5];

    const partsHtml = lesson.parts
      .map((part) => {
        const isAct = activePart && part.id === activePart.id;
        return `
          <button type="button" class="stage-part-btn ${isAct ? "is-active" : ""}" data-action="stage-jump-part" data-part-id="${esc(part.id)}">
            <div class="stage-part-top">
              <div class="pill-row">
                <span class="tag-pill ${isAct ? "is-accent" : ""}">${esc(part.type)}</span>
                <span style="font-weight:650;color:var(--ink)">纸书 ${esc(ReadingRules.range(part.a, part.b))} 页</span>
              </div>
              <span class="part-time">${esc(part.time)}</span>
            </div>
            <div class="part-hint">${esc(part.hint)}</div>
          </button>
        `;
      })
      .join("");

    const bodyHtml = `
      <div class="stage-reading-grid">
        <div class="player-card">
          <div class="player-stage-visual">
            <div class="player-stage-kicker">
              <span>伴读讲解视频 · ${esc(lesson.media)}</span>
              <span>${st.playing ? "正在播放" : "已暂停"} · ${st.playbackSpeed}x</span>
            </div>
            <h2 class="player-stage-title">${esc(activePart.type)} · 纸书第 ${esc(ReadingRules.range(activePart.a, activePart.b))} 页</h2>
            <p class="player-stage-sub">老师提示：${esc(activePart.hint)}</p>
          </div>

          <div class="seek-row">
            <span class="time-label" data-live-player-time>${formatSeconds(st.playerSeconds)}</span>
            <input type="range" class="seek-slider" min="0" max="${lesson.durationSeconds}" value="${Math.floor(st.playerSeconds)}" data-action="stage-seek" data-live-player-slider aria-label="伴读视频进度">
            <span class="time-label">${esc(lesson.duration)}</span>
          </div>

          <div class="player-controls-row">
            <div class="viewer-controls">
              <button type="button" class="btn-secondary is-accent-outline is-compact" data-action="stage-toggle-play">
                ${st.playing ? ICONS.pause : ICONS.play}
                <span>${st.playing ? "暂停讲解" : "播放讲解"}</span>
              </button>
              <button type="button" class="btn-secondary is-compact" data-action="open-book-pdf-drawer" data-page="${Math.max(book.bodyPageStart, activePart.a)}">
                ${ICONS.pdf}
                <span>电脑翻看原书 PDF</span>
              </button>
            </div>
            <div class="speed-group">
              ${speeds
                .map(
                  (sp) =>
                    `<button type="button" class="speed-btn ${st.playbackSpeed === sp ? "is-active" : ""}" data-action="stage-speed" data-speed="${sp}">${sp}x</button>`
                )
                .join("")}
            </div>
          </div>

          <div class="calm-notice">
            ${ICONS.alert}
            <span>专注读纸书：观看伴读视频或音频<strong>不会</strong>自动标记阅读完成，也不会折算阅读进度。读完纸书后，请点击下方「结束阅读」手动勾选本次实际读完的整页。</span>
          </div>
        </div>

        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">第 ${lesson.num} 讲页段导航</h2>
            <span class="section-meta">点击跳转对应讲解时间点</span>
          </div>
          <div class="parts-list">${partsHtml}</div>
        </div>
      </div>
    `;
    const footerHtml = `
      <div class="stage-footer-bar">
        <div class="pill-row">
          <span class="tag-pill">本次伴读计时 <span data-live-elapsed>${formatSeconds(st.elapsedSeconds)}</span></span>
          <span class="tag-pill">${st.usedVideo ? "已使用伴读讲解" : "暂未播放视频（纯纸书也可记录）"}</span>
        </div>
        <button type="button" class="btn-primary" data-action="stage-to-confirm">
          ${ICONS.check}
          <span>结束阅读</span>
        </button>
      </div>
    `;
    return { bodyHtml, footerHtml };
  }

  // Phase B：步骤 1 实读确认（6–30 整页网格 + 实时覆盖/新增/重读统计 + 半页书签）
  function renderStagePhaseConfirm(book, lesson, st) {
    const schedule = st.scheduleId ? state.schedules.find((s) => s.id === st.scheduleId) : null;
    const recommendedSet = new Set(
      schedule ? schedule.targetPages : ReadingRules.span(11, 12)
    );
    const selectedSet = new Set(st.selectedPages);
    const coveredSet = ReadingRules.coveredPages(book.logs);
    const activeBookmark = ReadingRules.getActiveBookmark(book.logs);
    const stats = ReadingRules.selectionStats(st.selectedPages, book.logs);

    // 实时试算：用于原型验证预测题防剧透效果（不修改任何历史）
    const previewPick = ReadingRules.pickContent(book, lesson, selectedSet, st.mode, {
      historicalCovered: coveredSet,
    });

    const modes = ["带读", "自读", "预读", "自由阅读"];
    const pageButtons = ReadingRules.span(book.bodyPageStart, book.bodyPageEnd)
      .map((p) => {
        const isSel = selectedSet.has(p);
        const isRec = recommendedSet.has(p);
        const isPrev = coveredSet.has(p);
        const isBm = activeBookmark && activeBookmark.page === p;
        const subText = isSel
          ? isPrev
            ? "重读"
            : "新增"
          : isBm
          ? "停读"
          : isPrev
          ? "已读"
          : isRec
          ? "建议"
          : "";

        return `
          <button type="button" class="page-cell-btn ${isSel ? "is-selected" : ""} ${isRec ? "is-recommended" : ""} ${isPrev ? "is-covered-before" : ""}" data-action="toggle-page" data-page="${p}" aria-pressed="${isSel}">
            ${isBm ? '<span class="page-cell-dot is-bookmark" title="上次半页停读位置"></span>' : ""}
            <span>${p}</span>
            ${subText ? `<span class="page-cell-sub">${subText}</span>` : ""}
          </button>
        `;
      })
      .join("");

    const bookmarkWillClear = activeBookmark && selectedSet.has(activeBookmark.page);
    const bmNum = parseInt(st.bookmarkPageInput, 10);
    const bmOverlapWarning =
      Number.isInteger(bmNum) && selectedSet.has(bmNum)
        ? `第 ${bmNum} 页已勾选为本次读完的整页，确认后不会再保留该页的半页停读书签。`
        : "";

    const spoilerHint = previewPick.meta.spoilerBlockedIds.length
      ? `防剧透已生效：历史累计最大覆盖已达第 ${stats.historicalMax} 页，第 12 页预测题不再重复出题。`
      : previewPick.q.some((q) => q.until != null)
      ? `将包含第 ${previewPick.meta.endPage} 页防剧透预测题（当前历史最大覆盖为第 ${stats.historicalMax} 页，未读过后文）。`
      : "";

    const bodyHtml = `
      <div class="surface-panel">
        <div class="panel-header">
          <div>
            <h2 class="panel-title">步骤 1 · 勾选本次实际读完的纸书整页（第 ${book.bodyPageStart}–${book.bodyPageEnd} 页）</h2>
            <div class="section-meta">支持跨章、跳读与重读；读到半页先不勾选整页，请在下方填写可选半页停读书签。</div>
          </div>
          <div class="mode-pills-row" aria-label="本次阅读方式">
            ${modes
              .map(
                (m) =>
                  `<button type="button" class="choice-pill ${st.mode === m ? "is-active" : ""}" data-action="stage-set-mode" data-mode="${m}">${m}</button>`
              )
              .join("")}
          </div>
        </div>

        <div class="pill-row" style="margin-bottom:6px">
          <span class="section-meta">快速演示选页：</span>
          <button type="button" class="btn-secondary is-compact" data-action="preset-pages" data-pages="11,12">本段建议 11–12 页</button>
          <button type="button" class="btn-secondary is-compact" data-action="preset-pages" data-pages="6,7,11,12">跳读 6–7、11–12 页</button>
          <button type="button" class="btn-secondary is-compact" data-action="preset-pages" data-pages="12,13,14">自读 12–14 页</button>
          <button type="button" class="btn-secondary is-compact" data-action="preset-pages" data-pages="8">单选第 8 页（演示零题）</button>
          <button type="button" class="btn-secondary is-compact" data-action="preset-pages" data-pages="">清空</button>
        </div>

        <div class="page-selector-grid" role="group" aria-label="纸书整页选择网格">
          ${pageButtons}
        </div>

        <div class="ledger-strip" style="margin-top:12px">
          <div class="ledger-cell">
            <span class="ledger-label">本次实读</span>
            <span class="ledger-value is-accent">${stats.selectedCount} 页</span>
            <span class="ledger-sub">${esc(ReadingRules.pg(stats.actual))}</span>
          </div>
          <div class="ledger-cell">
            <span class="ledger-label">新增覆盖</span>
            <span class="ledger-value">${stats.newCoverageCount} 页</span>
            <span class="ledger-sub">${stats.newPages.length ? esc(ReadingRules.ranges(stats.newPages)) + " 页" : "无新增页"}</span>
          </div>
          <div class="ledger-cell">
            <span class="ledger-label">本次重读</span>
            <span class="ledger-value">${stats.repeatCount} 页次</span>
            <span class="ledger-sub">${stats.repeatPages.length ? esc(ReadingRules.ranges(stats.repeatPages)) + " 页" : "无重读页"}</span>
          </div>
          <div class="ledger-cell">
            <span class="ledger-label">预计冻结回顾内容</span>
            <span class="ledger-value">${previewPick.q.length} 题 · ${previewPick.w.length} 词</span>
            <span class="ledger-sub">${previewPick.q.length === 0 ? "零题仍进回顾手动完成" : "按实读整页严格抽选"}</span>
          </div>
        </div>

        ${
          bookmarkWillClear
            ? `<div class="calm-notice is-accent" style="margin-top:12px">${ICONS.check}<span>你已勾选第 ${activeBookmark.page} 页整页，确认实读后将自动消除「上次停读：第 ${activeBookmark.page} 页」书签。</span></div>`
            : ""
        }
        ${
          spoilerHint
            ? `<div class="calm-notice" style="margin-top:10px">${ICONS.alert}<span>${esc(spoilerHint)}</span></div>`
            : ""
        }
      </div>

      <div class="surface-panel">
        <div class="panel-header" style="margin-bottom:6px">
          <h3 class="panel-title">可选 · 记录本次半页停读书签</h3>
          <span class="section-meta">半页不计入整页覆盖与重读，仅用于下次打开时顶部续读提示</span>
        </div>
        <div class="bookmark-form-row">
          <div class="field-group">
            <label class="field-label" for="bookmark-page-input">停读页码（可选）</label>
            <input type="number" id="bookmark-page-input" class="text-input" min="${book.bodyPageStart}" max="${book.bodyPageEnd}" placeholder="如 15" value="${esc(st.bookmarkPageInput)}">
          </div>
          <div class="field-group">
            <label class="field-label" for="bookmark-note-input">停读位置短备注（可选）</label>
            <input type="text" id="bookmark-note-input" class="text-input" placeholder="例如：读到「于是」那一段" value="${esc(st.bookmarkNoteInput)}">
          </div>
        </div>
        ${bmOverlapWarning ? `<div class="section-meta" style="margin-top:8px;color:var(--status-amber)">${esc(bmOverlapWarning)}</div>` : ""}
      </div>
    `;
    const footerHtml = `
      <div class="stage-footer-bar">
        <button type="button" class="btn-secondary" data-action="stage-back-reading">
          ${ICONS.back}
          <span>返回继续伴读</span>
        </button>
        <button type="button" class="btn-primary" data-action="stage-confirm-log" ${stats.selectedCount === 0 ? "disabled" : ""}>
          ${ICONS.check}
          <span>确认实读，进入回顾</span>
        </button>
      </div>
    `;
    return { bodyHtml, footerHtml };
  }

  // Phase C：步骤 2 巩固回顾与全手动交卷（冻结快照 + 回看 PDF 原页 / 409 降级 + 稍后补答 + 奖励结算）
  function renderStagePhaseReview(book, st) {
    const record = book.logs.find((l) => l.id === st.activeLogId);
    if (!record) {
      return { bodyHtml: `<div class="empty-state">未找到对应的实读记录快照。</div>`, footerHtml: "" };
    }

    const isDone = record.reviewStatus === "completed";
    const snapshot = record.snapshot;
    const answers = isDone ? record.answers : st.draftAnswers;
    const currentPdfRev = getCurrentPdfRevision(book);
    const isPdfMismatch = currentPdfRev !== record.pdfRevision;
    const schedule = record.scheduleId
      ? state.schedules.find((s) => s.id === record.scheduleId)
      : null;

    const letters = ["A", "B", "C", "D"];

    const questionsHtml = snapshot.q.length
      ? snapshot.q
          .map((q, qIndex) => {
            const picked = answers[q.id];
            const isOpenSource = st.openSourceQuestionId === q.id;
            const printedPagesLabel = ReadingRules.range(q.a, q.b);
            const primaryPageInfo = book.pdfPages[q.a];
            const primaryPdfNo =
              (q.sourcePages && q.sourcePages[0] && q.sourcePages[0].pdf) ||
              (primaryPageInfo ? primaryPageInfo.pdfPage : q.a + 6);

            let sourceBoxHtml = "";
            if (isOpenSource) {
              if (isPdfMismatch) {
                sourceBoxHtml = `
                  <div class="source-preview-box is-409">
                    <div class="pill-row">
                      <span class="status-dot is-coral"></span>
                      <span class="degrade-code">HTTP 409 · READING_PDF_REVISION_MISMATCH</span>
                    </div>
                    <div style="font-size:15.5px;font-weight:650;color:var(--ink)">
                      原 PDF 已更新（当前 v${currentPdfRev}，本条回顾快照基于 v${record.pdfRevision}），请对照纸书第 ${esc(printedPagesLabel)} 页。
                    </div>
                    <div style="font-size:14px;color:var(--secondary-ink)">
                      为防止新版 PDF 页码偏移造成误导，系统严格拒绝猜测新页码，但完整保留本题题干、原文引文与解析：
                    </div>
                    <div class="intact-preserve-box">
                      <div><strong>保留题干：</strong>${esc(q.prompt)}</div>
                      <div><strong>保留原文引文：</strong>${esc(q.excerpt)}</div>
                      ${isDone ? `<div><strong>保留解析：</strong>${esc(q.reason)}</div>` : ""}
                    </div>
                  </div>
                `;
              } else {
                sourceBoxHtml = `
                  <div class="source-preview-box">
                    <div class="pill-row" style="justify-content:space-between">
                      <span class="tag-pill is-accent">原页回看 · 纸书第 ${esc(printedPagesLabel)} 页（对应 PDF 第 ${primaryPdfNo} 页 · v${record.pdfRevision}）</span>
                      <button type="button" class="btn-secondary is-compact" data-action="toggle-source-preview" data-qid="${esc(q.id)}">收起原页</button>
                    </div>
                    ${
                      primaryPageInfo
                        ? `
                      <div style="font-weight:650;color:var(--ink);font-size:16px">${esc(primaryPageInfo.chapter)} · ${esc(primaryPageInfo.heading)}</div>
                      ${primaryPageInfo.paragraphs.map((p) => `<div style="font-size:15px;color:var(--secondary-ink);line-height:1.75">${esc(p)}</div>`).join("")}
                      <div class="pdf-sheet-highlight">${esc(primaryPageInfo.highlight)}</div>
                    `
                        : `<div style="font-size:15px;color:var(--secondary-ink)">${esc(q.excerpt)}</div>`
                    }
                  </div>
                `;
              }
            }

            const optionsHtml = q.options
              .map((opt, optIdx) => {
                let cls = "";
                if (isDone) {
                  if (optIdx === q.key) cls = "is-correct";
                  else if (optIdx === picked && optIdx !== q.key) cls = "is-wrong";
                } else if (picked === optIdx) {
                  cls = "is-selected";
                }
                return `
                  <button type="button" class="option-btn ${cls}" data-action="select-answer" data-qid="${esc(q.id)}" data-opt="${optIdx}" ${isDone ? "disabled" : ""}>
                    <span class="option-letter">${letters[optIdx] || optIdx + 1}</span>
                    <span>${esc(opt)}</span>
                  </button>
                `;
              })
              .join("");

            return `
              <div class="question-card">
                <div class="question-header">
                  <div class="pill-row">
                    <span class="tag-pill">第 ${qIndex + 1} 题</span>
                    <span class="tag-pill">纸书第 ${esc(printedPagesLabel)} 页</span>
                    ${q.until != null ? '<span class="tag-pill is-accent">防剧透预测题</span>' : ""}
                    <span class="tag-pill">${esc(q.source)}</span>
                  </div>
                  <button type="button" class="btn-secondary is-compact" data-action="toggle-source-preview" data-qid="${esc(q.id)}">
                    ${ICONS.pdf}
                    <span>${isOpenSource ? "收起 PDF 原页" : "回看 PDF 原页"}</span>
                  </button>
                </div>

                <h3 class="question-prompt">${esc(q.prompt)}</h3>
                ${sourceBoxHtml}
                <div class="option-list">${optionsHtml}</div>

                ${
                  isDone
                    ? `
                  <div class="explanation-box">
                    <strong>${picked === q.key ? "回答正确" : "再对照一下"}：</strong>${esc(q.reason)}
                  </div>
                `
                    : ""
                }
              </div>
            `;
          })
          .join("")
      : `
        <div class="surface-panel">
          <h3 class="panel-title">本次实读页段暂无配套回顾题</h3>
          <p class="card-summary" style="margin-top:8px">
            纸书 ${esc(ReadingRules.pg(record.pages))} 当前没有需要作答的选择题。请对照纸书批注轻声复述一两句，再点击下方「确认完成」完成本次手动闭环。
          </p>
        </div>
      `;

    const wordsHtml = snapshot.w.length
      ? `
        <div class="surface-panel">
          <div class="panel-header">
            <h2 class="panel-title">本段核心字词（可一键加入默写词本）</h2>
            <span class="section-meta">点击可一键收入默写词本</span>
          </div>
          <div class="words-grid">
            ${snapshot.w
              .map((w) => {
                const inDict = state.dictationWordIds.includes(w.id);
                return `
                  <div class="word-card">
                    <div class="word-card-top">
                      <div>
                        <div class="word-hanzi">${esc(w.text)}</div>
                        <div class="word-pinyin">${esc(w.py)} · 纸书第 ${w.a} 页</div>
                      </div>
                      <button type="button" class="btn-secondary is-compact ${inDict ? "is-accent-outline" : ""}" data-action="toggle-dictation-word" data-wid="${esc(w.id)}">
                        ${inDict ? ICONS.check : ICONS.pen}
                        <span>${inDict ? "已在默写词本" : "加入默写词本"}</span>
                      </button>
                    </div>
                    <p class="word-desc">${esc(w.desc)}</p>
                  </div>
                `;
              })
              .join("")}
          </div>
        </div>
      `
      : "";

    let settlementHtml = "";
    if (!isDone) {
      if (schedule) {
        settlementHtml = `
          <div class="surface-panel">
            <label class="checkbox-row">
              <input type="checkbox" id="mark-schedule-checkbox" ${st.markScheduleDone ? "checked" : ""}>
              <div>
                <div style="font-size:15.5px;font-weight:650;color:var(--ink)">同时标记今日排期已完成（${esc(schedule.title)}）</div>
                <div style="font-size:14px;color:var(--secondary-ink);margin-top:2px">
                  ${
                    state.dailyReward.issued
                      ? "今日排期激励已领取（每日幂等 1 次，本次提交不会重复发奖）。"
                      : "勾选并在下方确认交卷后，将同步勾掉作业塔待办，并发放今日幂等激励：果园 +4 能量 / +1 星 + 书鲸卡 001。"
                  }
                </div>
              </div>
            </label>
          </div>
        `;
      } else {
        settlementHtml = `
          <div class="calm-notice">
            ${ICONS.alert}
            <span>自由阅读仅记覆盖：本次实读独立计入全册覆盖页与重读页次，不关联今日排期，不发放排期激励。</span>
          </div>
        `;
      }
    } else {
      const rewardBanner = record.rewardResult
        ? `
          <div class="reward-banner">
            <div>
              <div class="reward-title">${
                record.rewardResult.newlyIssued
                  ? "今日伴读激励已到账 · 果园 +4 能量 / +1 星 + 书鲸卡 001"
                  : "今日伴读已完成（当日激励已于此前发放，幂等保护不重复发奖）"
              }</div>
              <div class="reward-sub">
                ${
                  record.rewardResult.newlyIssued
                    ? "作业塔对应排期已自动打勾 · 激励流水号 " + esc(record.rewardResult.txId)
                    : "本次覆盖页、重读页次与答题解析均已归档保存。"
                }
              </div>
            </div>
            <span class="tag-pill is-accent">${ICONS.spark}<span>${esc(state.dailyReward.whaleCardName)}</span></span>
          </div>
        `
        : record.scheduleId
        ? `<div class="calm-notice is-accent">${ICONS.check}<span>本次回顾已交卷归档。你未勾选结束今日排期，稍后可继续分段阅读再完成排期。</span></div>`
        : `<div class="calm-notice is-accent">${ICONS.check}<span>自由阅读回顾已完成：覆盖页与重读页次已保存（自由阅读不发放排期奖励）。</span></div>`;

      settlementHtml = rewardBanner;
    }

    const bodyHtml = `
      <div class="calm-notice ${st.isMakeupMode ? "is-accent" : ""}">
        ${ICONS.check}
        <span>
          <strong>实读记录已冻结保存</strong>（${esc(ReadingRules.pg(record.pages))} · 新增 ${record.newCount} 页 · 重读 ${record.repeat} 页次 · 快照基于 PDF v${record.pdfRevision}）
          ${st.isMakeupMode ? " · 当前为「稍后补答」恢复视图，沿用原冻结快照，不增加阅读次数。" : ""}
        </span>
      </div>

      ${
        snapshot.hint
          ? `<div class="bookmark-banner" style="margin-bottom:0">
              <div class="bookmark-banner-main">
                <span class="status-dot is-amber" style="margin-top:7px"></span>
                <div>
                  <div class="bookmark-banner-title">纸书批注小提醒</div>
                  <div class="bookmark-banner-sub">${esc(snapshot.hint)}</div>
                </div>
              </div>
            </div>`
          : ""
      }

      ${questionsHtml}
      ${wordsHtml}
      ${settlementHtml}

      ${st.validationMessage ? `<div class="inline-error">${esc(st.validationMessage)}</div>` : ""}
    `;
    const footerHtml = `
      <div class="stage-footer-bar">
        ${
          !isDone
            ? `
          <button type="button" class="btn-secondary" data-action="stage-defer-review">
            <span>稍后补答（保留冻结快照）</span>
          </button>
          <button type="button" class="btn-primary" data-action="stage-submit-review">
            ${ICONS.check}
            <span>${snapshot.q.length > 0 ? "确认完成并交卷" : "确认完成"}</span>
          </button>
        `
            : `
          <div class="pill-row">
            <span class="tag-pill is-accent">回顾已完成</span>
            ${
              record.totalQuestions > 0
                ? `<span class="tag-pill">本次答对 ${record.correctCount} / ${record.totalQuestions} 题</span>`
                : '<span class="tag-pill">零题手动确认完成</span>'
            }
          </div>
          <div class="detail-actions">
            <button type="button" class="btn-secondary" data-action="jump-to-book-detail" data-id="${esc(book.id)}">查看书本覆盖进度</button>
            <button type="button" class="btn-primary" data-action="exit-stage">返回今日伴读</button>
          </div>
        `
        }
      </div>
    `;
    return { bodyHtml, footerHtml };
  }

  // =========================================================================
  // 7. 悬浮层渲染：演示控制 Popover / 默写词本抽屉 / 电脑翻看原书 PDF 抽屉
  // =========================================================================
  function renderOverlays() {
    if (state.showDemoPopover) {
      overlayEl.innerHTML = `
        <div class="popover-backdrop" data-action="close-overlays-backdrop">
          <div class="demo-popover" role="dialog" aria-label="原型演示控制">
            <div class="panel-header" style="margin-bottom:0">
              <h3 class="panel-title">演示控制开关</h3>
              <button type="button" class="btn-icon" data-action="close-overlays" aria-label="关闭演示控制">${ICONS.close}</button>
            </div>

            <div class="toggle-row">
              <div>
                <div style="font-size:15px;font-weight:600;color:var(--ink)">允许电脑翻阅原文件 (allowFullPreview)</div>
                <div style="font-size:13.5px;color:var(--secondary-ink)">关闭后，PDF 课本、图片集与伴读原书抽屉均显示清晰锁定提示。</div>
              </div>
              <button type="button" class="switch-btn ${state.demo.allowFullPreview ? "is-on" : ""}" data-action="toggle-allow-preview" role="switch" aria-checked="${state.demo.allowFullPreview}" aria-label="切换允许电脑翻阅原文件">
                <span class="switch-thumb"></span>
              </button>
            </div>

            <div class="toggle-row">
              <div>
                <div style="font-size:15px;font-weight:600;color:var(--ink)">模拟 PDF 已换版（触发 409 降级）</div>
                <div style="font-size:13.5px;color:var(--secondary-ink)">开启后当前 PDF 升为 v2；历史 v1 快照点击「回看 PDF 原页」将返回 409 READING_PDF_REVISION_MISMATCH。</div>
              </div>
              <button type="button" class="switch-btn ${state.demo.simulatePdfRevisionMismatch ? "is-on" : ""}" data-action="toggle-pdf-409" role="switch" aria-checked="${state.demo.simulatePdfRevisionMismatch}" aria-label="切换模拟 PDF 已换版">
                <span class="switch-thumb"></span>
              </button>
            </div>

            <div style="display:flex;justify-content:space-between;align-items:center;padding-top:4px">
              <span class="section-meta">刷新或重置可还原初始样本</span>
              <button type="button" class="btn-secondary is-compact" data-action="reset-demo">
                ${ICONS.refresh}
                <span>重置演示状态</span>
              </button>
            </div>
          </div>
        </div>
      `;
      return;
    }

    if (state.showDictationDrawer) {
      const book = getWillowsBook();
      const collected = book.words.filter((w) => state.dictationWordIds.includes(w.id));
      const rows = collected.length
        ? collected
            .map(
              (w) => `
            <div class="word-card">
              <div class="word-card-top">
                <div>
                  <div class="word-hanzi">${esc(w.text)}</div>
                  <div class="word-pinyin">${esc(w.py)} · 《柳林风声》第 ${w.a} 页</div>
                </div>
                <button type="button" class="btn-secondary is-compact" data-action="toggle-dictation-word" data-wid="${esc(w.id)}">移出</button>
              </div>
              <p class="word-desc">${esc(w.desc)}</p>
            </div>
          `
            )
            .join("")
        : '<div class="empty-state">默写词本暂空，可在「巩固回顾」中点击字词卡片的「加入默写词本」。</div>';

      overlayEl.innerHTML = `
        <div class="popover-backdrop" data-action="close-overlays-backdrop">
          <aside class="side-drawer" role="dialog" aria-label="默写词本">
            <div class="drawer-header">
              <div>
                <div style="font-size:18px;font-weight:700;color:var(--ink)">默写词本（${collected.length} 词）</div>
                <div style="font-size:13.5px;color:var(--secondary-ink)">来自纸书伴读回顾的重点词汇，后续可直接推送到小芽语文默写</div>
              </div>
              <button type="button" class="btn-icon" data-action="close-overlays" aria-label="关闭默写词本">${ICONS.close}</button>
            </div>
            <div class="drawer-body">${rows}</div>
          </aside>
        </div>
      `;
      return;
    }

    if (state.bookPdfDrawer && state.bookPdfDrawer.open) {
      const book = getWillowsBook();
      const pageNo = state.bookPdfDrawer.page;
      const info = book.pdfPages[pageNo];
      const allowed = isFullPreviewAllowed(book);

      overlayEl.innerHTML = `
        <div class="popover-backdrop" data-action="close-overlays-backdrop">
          <aside class="side-drawer is-wide" role="dialog" aria-label="电脑翻看原书 PDF">
            <div class="drawer-header">
              <div>
                <div style="font-size:18px;font-weight:700;color:var(--ink)">电脑翻看原书 PDF · ${esc(book.title)}</div>
                <div style="font-size:13.5px;color:var(--secondary-ink)">当前版本 v${getCurrentPdfRevision(book)} · 请以翻阅纸书为主，电脑原书仅作辅助对照</div>
              </div>
              <button type="button" class="btn-icon" data-action="close-overlays" aria-label="关闭原书 PDF 抽屉">${ICONS.close}</button>
            </div>
            <div class="drawer-body">
              ${
                !allowed
                  ? `
                <div class="locked-card" style="margin:24px auto">
                  <span class="locked-icon-wrap">${ICONS.lock}</span>
                  <h3 class="locked-title">原书整本翻阅已关闭</h3>
                  <p class="locked-desc">家长已关闭《${esc(book.title)}》的电脑整本翻阅权限。请直接阅读纸书；完成巩固回顾时仍可使用「回看 PDF 原页」。</p>
                  <button type="button" class="btn-secondary is-compact" data-action="toggle-demo">打开演示控制</button>
                </div>
              `
                  : `
                <div class="calm-notice">
                  ${ICONS.alert}
                  <span>护眼提醒：建议把纸书摊开在书桌前主读，电脑原书仅在找不到段落或核对生字时辅助翻看。</span>
                </div>
                <div class="viewer-controls" style="justify-content:space-between">
                  <button type="button" class="btn-secondary is-compact" data-action="book-pdf-step" data-delta="-1" ${pageNo <= book.bodyPageStart ? "disabled" : ""}>${ICONS.back}<span>上一页</span></button>
                  <span class="tag-pill is-accent">纸书第 ${pageNo} 页 · 对应 PDF 第 ${info ? info.pdfPage : pageNo + 6} 页</span>
                  <button type="button" class="btn-secondary is-compact" data-action="book-pdf-step" data-delta="1" ${pageNo >= book.bodyPageEnd ? "disabled" : ""}><span>下一页</span>${ICONS.next}</button>
                </div>
                <article class="pdf-paper-sheet zoom-100" style="max-width:100%">
                  <div class="pdf-sheet-meta">
                    <span>${esc(info ? info.chapter : book.title)}</span>
                    <span>纸书第 ${pageNo} 页 / PDF 第 ${info ? info.pdfPage : pageNo + 6} 页</span>
                  </div>
                  <h3 class="pdf-sheet-heading">${esc(info ? info.heading : "第 " + pageNo + " 页")}</h3>
                  ${
                    info
                      ? info.paragraphs.map((p) => `<p class="pdf-sheet-paragraph">${esc(p)}</p>`).join("")
                      : '<p class="pdf-sheet-paragraph">本页纸书示例原文。</p>'
                  }
                </article>
              `
              }
            </div>
          </aside>
        </div>
      `;
      return;
    }

    overlayEl.innerHTML = "";
  }

  function renderAll() {
    renderTopbar();
    if (state.activeTab === "library") {
      renderLibraryTab();
    } else {
      renderTodayTab();
    }
    renderOverlays();
    renderToast();
  }

  // =========================================================================
  // 8. 业务流程控制器（进入伴读、步骤 1 冻结快照、步骤 2 交卷与幂等发奖）
  // =========================================================================
  function startCompanionStage({ bookId, lessonId, scheduleId, mode, initialPartId, initialPages }) {
    const book = getResource(bookId);
    const lesson = book.lessons.find((l) => l.id === lessonId) || book.lessons[0];
    const part =
      lesson.parts.find((p) => p.id === initialPartId) ||
      lesson.parts.find((p) => p.type === mode) ||
      lesson.parts[0];

    state.activeTab = "today";
    state.stage = {
      bookId: book.id,
      lessonId: lesson.id,
      scheduleId: scheduleId || null,
      phase: "reading",
      mode: mode || (scheduleId ? "带读" : "自由阅读"),
      activePartId: part.id,
      playing: false,
      playerSeconds: part.timeOffsetSeconds || 0,
      playbackSpeed: 1.0,
      usedVideo: false,
      elapsedSeconds: 36,
      selectedPages: initialPages ? [...initialPages] : ReadingRules.span(Math.max(book.bodyPageStart, part.a), Math.max(book.bodyPageStart, part.b)),
      bookmarkPageInput: "",
      bookmarkNoteInput: "",
      activeLogId: null,
      isMakeupMode: false,
      draftAnswers: {},
      markScheduleDone: Boolean(scheduleId),
      openSourceQuestionId: null,
      validationMessage: "",
    };
    state.bookPdfDrawer = null;
    renderAll();
  }

  function openPendingOrCompletedReview(bookId, logId) {
    const book = getResource(bookId);
    const record = book.logs.find((l) => l.id === logId);
    if (!record) return;

    state.activeTab = "today";
    state.stage = {
      bookId: book.id,
      lessonId: record.lessonId || book.lessons[0].id,
      scheduleId: record.scheduleId || null,
      phase: "review",
      mode: record.mode,
      activePartId: book.lessons[0].parts[0].id,
      playing: false,
      playerSeconds: 0,
      playbackSpeed: 1.0,
      usedVideo: record.usedVideo,
      elapsedSeconds: record.durationSeconds,
      selectedPages: [...record.pages],
      bookmarkPageInput: "",
      bookmarkNoteInput: "",
      activeLogId: record.id,
      isMakeupMode: record.reviewStatus === "pending_review",
      draftAnswers: { ...record.answers },
      markScheduleDone: Boolean(record.scheduleId),
      openSourceQuestionId: null,
      validationMessage: "",
    };
    renderAll();
  }

  function confirmStep1Log() {
    const st = state.stage;
    if (!st || !st.selectedPages.length) return;
    const book = getResource(st.bookId);
    const lesson = book.lessons.find((l) => l.id === st.lessonId) || book.lessons[0];

    const bmParsed = parseInt(st.bookmarkPageInput, 10);
    const validBm =
      Number.isInteger(bmParsed) &&
      bmParsed >= book.bodyPageStart &&
      bmParsed <= book.bodyPageEnd
        ? bmParsed
        : null;

    const prevBookmark = ReadingRules.getActiveBookmark(book.logs);
    const record = ReadingRules.createRecord(book, lesson, st.selectedPages, st.mode, {
      scheduleId: st.scheduleId,
      usedVideo: st.usedVideo,
      durationSeconds: st.elapsedSeconds,
      bookmarkPage: validBm,
      bookmarkNote: st.bookmarkNoteInput,
      pdfRevision: getCurrentPdfRevision(book),
      createdAt: "刚刚",
    });

    book.logs.push(record);
    const nextBookmark = ReadingRules.getActiveBookmark(book.logs);

    st.phase = "review";
    st.activeLogId = record.id;
    st.isMakeupMode = false;
    st.draftAnswers = {};
    st.openSourceQuestionId = null;
    st.validationMessage = "";
    st.playing = false;

    if (prevBookmark && !nextBookmark) {
      showToast(`已确认实读，并自动消除第 ${prevBookmark.page} 页半页停读书签`);
    } else {
      showToast(`已保存本次实读（${record.pages.length} 页），题词快照已冻结`);
    }
    renderAll();
  }

  function submitStep2Review() {
    const st = state.stage;
    const book = getResource(st.bookId);
    const record = book.logs.find((l) => l.id === st.activeLogId);
    if (!record) return;

    const evalRes = ReadingRules.evaluateReview(record, st.draftAnswers);
    if (!evalRes.allAnswered) {
      st.validationMessage =
        "还有未选择的题目，请先完成全部作答；如果暂时不想作答，请点击左下角「稍后补答」。";
      renderAll();
      return;
    }

    st.validationMessage = "";
    record.reviewStatus = "completed";
    record.answers = evalRes.normalizedAnswers;
    record.correctCount = evalRes.correctCount;
    record.reviewedAt = "刚刚";

    if (record.scheduleId && st.markScheduleDone) {
      record.completedSchedule = true;
      const schedule = state.schedules.find((s) => s.id === record.scheduleId);
      if (schedule) {
        schedule.status = "completed";
        schedule.completedLogId = record.id;
      }

      if (!state.dailyReward.issued) {
        const txId = "rw-" + String(Date.now()).slice(-6);
        state.dailyReward.issued = true;
        state.dailyReward.txId = txId;
        state.dailyReward.issuedAt = "刚刚";
        state.dailyReward.scheduleTitle = schedule ? schedule.title : record.title;
        record.rewardResult = {
          newlyIssued: true,
          txId,
        };
        showToast("交卷完成！已发放今日激励：果园 +4 能量 / +1 星 + 书鲸卡 001");
      } else {
        record.rewardResult = {
          newlyIssued: false,
          txId: state.dailyReward.txId,
        };
        showToast("交卷完成！今日排期已打勾（当日激励已发放，不重复领取）");
      }
    } else {
      showToast(
        record.scheduleId
          ? "本次巩固回顾已归档（未勾选结束今日排期）"
          : "自由阅读巩固回顾已完成，覆盖与重读数据已保存"
      );
    }

    renderAll();
  }

  // =========================================================================
  // 9. 事件委托（零内联 onclick / on*，全量 addEventListener）
  // =========================================================================
  document.addEventListener("click", (event) => {
    const target = event.target.closest("[data-action]");
    if (!target) return;

    const action = target.dataset.action;

    switch (action) {
      case "switch-tab": {
        state.activeTab = target.dataset.tab;
        state.showDemoPopover = false;
        renderAll();
        break;
      }
      case "toggle-demo": {
        state.showDictationDrawer = false;
        state.bookPdfDrawer = null;
        state.showDemoPopover = !state.showDemoPopover;
        renderAll();
        break;
      }
      case "toggle-dictation": {
        state.showDemoPopover = false;
        state.bookPdfDrawer = null;
        state.showDictationDrawer = !state.showDictationDrawer;
        renderAll();
        break;
      }
      case "close-overlays": {
        state.showDemoPopover = false;
        state.showDictationDrawer = false;
        state.bookPdfDrawer = null;
        renderAll();
        break;
      }
      case "close-overlays-backdrop": {
        if (event.target === target) {
          state.showDemoPopover = false;
          state.showDictationDrawer = false;
          state.bookPdfDrawer = null;
          renderAll();
        }
        break;
      }
      case "close-shell": {
        showToast("这是独立交互原型；在正式 macOS 客户端中将收起「学习资料」窗口返回桌面");
        break;
      }
      case "toggle-allow-preview": {
        state.demo.allowFullPreview = !state.demo.allowFullPreview;
        showToast(
          state.demo.allowFullPreview
            ? "已开启：允许电脑翻阅原文件 (allowFullPreview = true)"
            : "已关闭：电脑整本翻阅权限已锁定 (allowFullPreview = false)"
        );
        renderAll();
        break;
      }
      case "toggle-pdf-409": {
        state.demo.simulatePdfRevisionMismatch = !state.demo.simulatePdfRevisionMismatch;
        showToast(
          state.demo.simulatePdfRevisionMismatch
            ? "已模拟 PDF 换版（v2）：历史 v1 快照回看原页将触发 409 降级"
            : "已恢复 PDF 版本一致（v1）：可正常回看原页"
        );
        renderAll();
        break;
      }
      case "reset-demo": {
        state = LearningResourcesData.createInitialState();
        showToast("已还原初始演示数据与状态");
        renderAll();
        break;
      }
      case "sidebar-filter": {
        state.sidebarFilter = { kind: target.dataset.kind, value: target.dataset.value };
        state.selectedResourceId = null;
        state.activeTab = "library";
        renderAll();
        break;
      }
      case "set-view-mode": {
        state.viewMode = target.dataset.mode;
        renderAll();
        break;
      }
      case "open-resource": {
        state.selectedResourceId = target.dataset.id;
        state.pdfViewer = { pageIndex: 0, zoom: 100 };
        state.imageViewer = { itemIndex: 0, zoom: 100 };
        state.mediaPlayer.playing = false;
        renderAll();
        break;
      }
      case "back-to-finder": {
        state.selectedResourceId = null;
        state.mediaPlayer.playing = false;
        renderAll();
        break;
      }
      case "jump-to-book-detail": {
        state.stage = null;
        state.activeTab = "library";
        state.selectedResourceId = target.dataset.id;
        renderAll();
        break;
      }
      case "demo-v1-chapter": {
        showToast(`v1 章节阅读共存演示：《小古文精读》${target.dataset.title} 继续沿用现有章节接口`);
        break;
      }
      // PDF 阅读器控制
      case "pdf-prev": {
        state.pdfViewer.pageIndex = Math.max(0, state.pdfViewer.pageIndex - 1);
        renderAll();
        break;
      }
      case "pdf-next": {
        const res = getResource(state.selectedResourceId);
        const max = (res && res.pages ? res.pages.length : 1) - 1;
        state.pdfViewer.pageIndex = Math.min(max, state.pdfViewer.pageIndex + 1);
        renderAll();
        break;
      }
      case "pdf-go": {
        state.pdfViewer.pageIndex = Number(target.dataset.index) || 0;
        renderAll();
        break;
      }
      case "pdf-zoom": {
        const delta = Number(target.dataset.delta) || 0;
        state.pdfViewer.zoom = Math.min(150, Math.max(75, state.pdfViewer.zoom + delta));
        renderAll();
        break;
      }
      // 图片集控制
      case "img-prev": {
        state.imageViewer.itemIndex = Math.max(0, state.imageViewer.itemIndex - 1);
        renderAll();
        break;
      }
      case "img-next": {
        const res = getResource(state.selectedResourceId);
        const max = (res && res.items ? res.items.length : 1) - 1;
        state.imageViewer.itemIndex = Math.min(max, state.imageViewer.itemIndex + 1);
        renderAll();
        break;
      }
      case "img-go": {
        state.imageViewer.itemIndex = Number(target.dataset.index) || 0;
        renderAll();
        break;
      }
      case "img-zoom": {
        const delta = Number(target.dataset.delta) || 0;
        state.imageViewer.zoom = Math.min(125, Math.max(75, state.imageViewer.zoom + delta));
        renderAll();
        break;
      }
      // 独立音视频控制
      case "media-toggle-play": {
        state.mediaPlayer.playing = !state.mediaPlayer.playing;
        renderAll();
        break;
      }
      case "media-select-track": {
        state.mediaPlayer.trackIndex = Number(target.dataset.index) || 0;
        state.mediaPlayer.currentSeconds = 0;
        state.mediaPlayer.playing = true;
        renderAll();
        break;
      }
      case "media-prev": {
        state.mediaPlayer.trackIndex = Math.max(0, state.mediaPlayer.trackIndex - 1);
        state.mediaPlayer.currentSeconds = 0;
        renderAll();
        break;
      }
      case "media-next": {
        const res = getResource(state.selectedResourceId);
        const max = (res && res.tracks ? res.tracks.length : 1) - 1;
        state.mediaPlayer.trackIndex = Math.min(max, state.mediaPlayer.trackIndex + 1);
        state.mediaPlayer.currentSeconds = 0;
        renderAll();
        break;
      }
      case "media-speed": {
        state.mediaPlayer.speed = Number(target.dataset.speed) || 1.0;
        renderAll();
        break;
      }
      // 原书 PDF 侧滑抽屉
      case "open-book-pdf-drawer": {
        state.showDemoPopover = false;
        state.showDictationDrawer = false;
        state.bookPdfDrawer = {
          open: true,
          page: Number(target.dataset.page) || 6,
        };
        renderAll();
        break;
      }
      case "book-pdf-step": {
        const book = getWillowsBook();
        const delta = Number(target.dataset.delta) || 0;
        const next = Math.min(
          book.bodyPageEnd,
          Math.max(book.bodyPageStart, state.bookPdfDrawer.page + delta)
        );
        state.bookPdfDrawer.page = next;
        renderAll();
        break;
      }
      // 伴读舞台流程
      case "start-schedule": {
        const sched = state.schedules.find((s) => s.id === target.dataset.scheduleId);
        if (!sched) return;
        startCompanionStage({
          bookId: sched.bookId,
          lessonId: sched.lessonId,
          scheduleId: sched.id,
          mode: sched.mode,
          initialPartId: sched.targetPartIds[0],
          initialPages: sched.targetPages,
        });
        break;
      }
      case "start-lesson-free": {
        const bookId = target.dataset.bookId;
        const lessonId = target.dataset.lessonId;
        const book = getResource(bookId);
        const lesson = book.lessons.find((l) => l.id === lessonId) || book.lessons[0];
        const firstBodyPart =
          lesson.parts.find((p) => p.a >= book.bodyPageStart) || lesson.parts[0];
        startCompanionStage({
          bookId,
          lessonId: lesson.id,
          scheduleId: null,
          mode: "自由阅读",
          initialPartId: firstBodyPart.id,
          initialPages: ReadingRules.span(
            Math.max(book.bodyPageStart, firstBodyPart.a),
            Math.max(book.bodyPageStart, firstBodyPart.b)
          ),
        });
        break;
      }
      case "open-pending-review": {
        openPendingOrCompletedReview(target.dataset.bookId, target.dataset.logId);
        break;
      }
      case "exit-stage": {
        state.stage = null;
        renderAll();
        break;
      }
      case "stage-jump-part": {
        const st = state.stage;
        if (!st) return;
        const book = getResource(st.bookId);
        const lesson = book.lessons.find((l) => l.id === st.lessonId) || book.lessons[0];
        const part = lesson.parts.find((p) => p.id === target.dataset.partId);
        if (!part) return;
        st.activePartId = part.id;
        st.playerSeconds = part.timeOffsetSeconds || 0;
        st.usedVideo = true;
        renderAll();
        break;
      }
      case "stage-toggle-play": {
        if (!state.stage) return;
        state.stage.playing = !state.stage.playing;
        if (state.stage.playing) state.stage.usedVideo = true;
        renderAll();
        break;
      }
      case "stage-speed": {
        if (!state.stage) return;
        state.stage.playbackSpeed = Number(target.dataset.speed) || 1.0;
        renderAll();
        break;
      }
      case "stage-to-confirm": {
        if (!state.stage) return;
        state.stage.playing = false;
        state.stage.phase = "confirm";
        renderAll();
        break;
      }
      case "stage-back-reading": {
        if (!state.stage) return;
        state.stage.phase = "reading";
        renderAll();
        break;
      }
      case "stage-set-mode": {
        if (!state.stage) return;
        state.stage.mode = target.dataset.mode;
        renderAll();
        break;
      }
      case "toggle-page": {
        if (!state.stage) return;
        const p = Number(target.dataset.page);
        const set = new Set(state.stage.selectedPages);
        if (set.has(p)) set.delete(p);
        else set.add(p);
        state.stage.selectedPages = ReadingRules.sorted([...set]);
        renderAll();
        break;
      }
      case "preset-pages": {
        if (!state.stage) return;
        const raw = target.dataset.pages;
        state.stage.selectedPages = raw
          ? ReadingRules.sorted(raw.split(",").map(Number).filter((n) => !Number.isNaN(n)))
          : [];
        renderAll();
        break;
      }
      case "stage-confirm-log": {
        confirmStep1Log();
        break;
      }
      case "select-answer": {
        if (!state.stage) return;
        state.stage.draftAnswers[target.dataset.qid] = Number(target.dataset.opt);
        state.stage.validationMessage = "";
        renderAll();
        break;
      }
      case "toggle-source-preview": {
        if (!state.stage) return;
        const qid = target.dataset.qid;
        state.stage.openSourceQuestionId =
          state.stage.openSourceQuestionId === qid ? null : qid;
        renderAll();
        break;
      }
      case "toggle-dictation-word": {
        const wid = target.dataset.wid;
        const idx = state.dictationWordIds.indexOf(wid);
        if (idx >= 0) {
          state.dictationWordIds.splice(idx, 1);
          showToast("已从默写词本移除");
        } else {
          state.dictationWordIds.push(wid);
          showToast("已加入默写词本");
        }
        renderAll();
        break;
      }
      case "stage-defer-review": {
        state.stage = null;
        showToast("已保存为「待补答」，稍后可沿用原冻结快照继续完成");
        renderAll();
        break;
      }
      case "stage-submit-review": {
        submitStep2Review();
        break;
      }
      default:
        break;
    }
  });

  // 输入与滑块事件（保留输入框焦点，避免整页重绘打断打字）
  document.addEventListener("input", (event) => {
    const el = event.target;
    if (el.id === "finder-search-input") {
      state.searchQuery = el.value;
      const container = document.getElementById("finder-results-container");
      if (container) container.innerHTML = renderFinderResultsHtml();
      return;
    }
    if (el.id === "bookmark-page-input" && state.stage) {
      state.stage.bookmarkPageInput = el.value;
      return;
    }
    if (el.id === "bookmark-note-input" && state.stage) {
      state.stage.bookmarkNoteInput = el.value;
      return;
    }
    if (el.dataset.action === "media-seek") {
      state.mediaPlayer.currentSeconds = Number(el.value) || 0;
      const lbl = document.querySelector("[data-live-media-time]");
      if (lbl) lbl.textContent = formatSeconds(state.mediaPlayer.currentSeconds);
      return;
    }
    if (el.dataset.action === "stage-seek" && state.stage) {
      state.stage.playerSeconds = Number(el.value) || 0;
      state.stage.usedVideo = true;
      const lbl = document.querySelector("[data-live-player-time]");
      if (lbl) lbl.textContent = formatSeconds(state.stage.playerSeconds);
    }
  });

  document.addEventListener("change", (event) => {
    const el = event.target;
    if (el.id === "mark-schedule-checkbox" && state.stage) {
      state.stage.markScheduleDone = el.checked;
      return;
    }
    if (el.dataset.action === "pdf-jump-input") {
      const res = getResource(state.selectedResourceId);
      const count = (res && res.pages ? res.pages.length : 1);
      const num = parseInt(el.value, 10);
      if (Number.isInteger(num)) {
        state.pdfViewer.pageIndex = Math.min(count - 1, Math.max(0, num - 1));
        renderAll();
      }
    }
    if (el.id === "bookmark-page-input" && state.stage) {
      renderAll();
    }
  });

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      if (state.showDemoPopover || state.showDictationDrawer || (state.bookPdfDrawer && state.bookPdfDrawer.open)) {
        state.showDemoPopover = false;
        state.showDictationDrawer = false;
        state.bookPdfDrawer = null;
        renderAll();
      }
    }
  });

  // =========================================================================
  // 10. 轻量模拟播放时钟（仅局部更新节点，不打断交互与焦点）
  // =========================================================================
  setInterval(() => {
    // 伴读舞台播放 & 计时
    if (state.stage && state.stage.phase === "reading") {
      state.stage.elapsedSeconds += 1;
      const elapsedEl = document.querySelector("[data-live-elapsed]");
      if (elapsedEl) elapsedEl.textContent = formatSeconds(state.stage.elapsedSeconds);

      if (state.stage.playing) {
        const book = getResource(state.stage.bookId);
        const lesson = book.lessons.find((l) => l.id === state.stage.lessonId) || book.lessons[0];
        state.stage.playerSeconds = Math.min(
          lesson.durationSeconds,
          state.stage.playerSeconds + state.stage.playbackSpeed
        );
        if (state.stage.playerSeconds >= lesson.durationSeconds) {
          state.stage.playing = false;
          renderAll();
          return;
        }
        const timeEl = document.querySelector("[data-live-player-time]");
        const sliderEl = document.querySelector("[data-live-player-slider]");
        if (timeEl) timeEl.textContent = formatSeconds(state.stage.playerSeconds);
        if (sliderEl) sliderEl.value = String(Math.floor(state.stage.playerSeconds));
      }
    }

    // 独立音视频资料播放器
    if (
      state.activeTab === "library" &&
      state.selectedResourceId &&
      state.mediaPlayer.playing
    ) {
      const res = getResource(state.selectedResourceId);
      if (res && res.resourceType === "media") {
        const track = res.tracks[state.mediaPlayer.trackIndex];
        if (track) {
          state.mediaPlayer.currentSeconds = Math.min(
            track.durationSeconds,
            state.mediaPlayer.currentSeconds + state.mediaPlayer.speed
          );
          if (state.mediaPlayer.currentSeconds >= track.durationSeconds) {
            state.mediaPlayer.playing = false;
            renderAll();
            return;
          }
          const timeEl = document.querySelector("[data-live-media-time]");
          const sliderEl = document.querySelector("[data-live-media-slider]");
          if (timeEl) timeEl.textContent = formatSeconds(state.mediaPlayer.currentSeconds);
          if (sliderEl) sliderEl.value = String(Math.floor(state.mediaPlayer.currentSeconds));
        }
      }
    }
  }, 1000);

  // 初始化渲染
  renderAll();
})();
