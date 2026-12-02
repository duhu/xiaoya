import { callBridge, onHostLifecycleEvent } from "./bridge.js";
import { describeConnection } from "./status.js";
import {
  GRID_COLUMNS,
  addWidget,
  cloneLayout,
  cycleWidgetSize,
  formatClockAnchor,
  formatClockSnapshot,
  moveWidget,
  orderedForNarrowViewport,
  placeWidgetAt,
  removeWidget,
  resizeWidget,
} from "./desktop-engine.js";

const dateEl = document.getElementById("date-label");
const syncPill = document.getElementById("sync-pill");
const toastEl = document.getElementById("toast-label");
const layoutMetaEl = document.getElementById("layout-meta");
const desktopGridEl = document.getElementById("desktop-grid");
const wallpaperImgEl = document.getElementById("wallpaper-img");
const wallpaperScrimEl = document.getElementById("wallpaper-scrim");

const normalActionsEl = document.getElementById("normal-actions");
const editActionsEl = document.getElementById("edit-actions");
const editHintBarEl = document.getElementById("edit-hint-bar");
const recoveryBannerEl = document.getElementById("recovery-banner");
const recoveryBannerTextEl = document.getElementById("recovery-banner-text");

const modalAddWidgetEl = document.getElementById("modal-add-widget");
const widgetCatalogListEl = document.getElementById("widget-catalog-list");
const modalWallpaperEl = document.getElementById("modal-wallpaper");
const wallpaperPresetGridEl = document.getElementById("wallpaper-preset-grid");

const PRESET_CLASSES = ["wp-morning-paper", "wp-forest-mist", "wp-sky-breeze", "wp-warm-linen", "wp-custom-active"];

const state = {
  apps: [],
  appsById: new Map(),
  tasks: [],
  appSummaries: {},
  diagnostics: [],
  presets: [],
  widgetCatalog: [],
  catalogByType: new Map(),
  savedLayout: null,
  draftLayout: null,
  isEditing: false,
  selectedWidgetId: null,
  stagedAssetIds: [],
  drag: null,
  isNarrow: window.innerWidth <= 900,
};

function setToast(msg) {
  toastEl.textContent = msg;
}

function activeLayout() {
  return state.isEditing ? state.draftLayout : state.savedLayout;
}

function showRecoveryNotice(message) {
  if (!message) return;
  recoveryBannerTextEl.textContent = message;
  recoveryBannerEl.classList.remove("hidden");
}

function applyWallpaper(wallpaper) {
  for (const cls of PRESET_CLASSES) {
    document.body.classList.remove(cls);
  }
  if (!wallpaper || wallpaper.kind === "preset") {
    const presetId = wallpaper?.id || "morning-paper";
    document.body.classList.add(`wp-${presetId}`);
    wallpaperImgEl.classList.add("hidden");
    wallpaperScrimEl.classList.add("hidden");
    wallpaperImgEl.removeAttribute("src");
    return;
  }
  if (wallpaper.kind === "custom" && wallpaper.url) {
    document.body.classList.add("wp-custom-active");
    wallpaperImgEl.src = wallpaper.url;
    wallpaperImgEl.classList.remove("hidden");
    wallpaperScrimEl.classList.remove("hidden");
    return;
  }
  document.body.classList.add("wp-morning-paper");
  wallpaperImgEl.classList.add("hidden");
  wallpaperScrimEl.classList.add("hidden");
}

wallpaperImgEl.addEventListener("error", () => {
  applyWallpaper({ kind: "preset", id: "morning-paper" });
  showRecoveryNotice("自定义壁纸加载失败，已自动回退为晨光暖白背景。");
});

function updateLiveClocks() {
  const now = new Date();
  const nowMs = now.getTime();
  const snap = formatClockSnapshot(now);
  dateEl.textContent = snap.dateText;

  for (const el of desktopGridEl.querySelectorAll("[data-clock-time]")) {
    el.textContent = snap.timeText;
  }
  for (const el of desktopGridEl.querySelectorAll("[data-clock-date]")) {
    el.textContent = snap.dateText;
  }
  for (const el of desktopGridEl.querySelectorAll("[data-clock-greeting]")) {
    el.textContent = snap.greeting;
  }

  for (const anchorEl of desktopGridEl.querySelectorAll("[data-anchor-mode]")) {
    const mode = anchorEl.dataset.anchorMode;
    const targetEpochMs = Number(anchorEl.dataset.anchorTarget);
    const label = anchorEl.dataset.anchorLabel || undefined;
    const formatted = formatClockAnchor({ mode, targetEpochMs, label }, nowMs);
    if (!formatted) continue;
    anchorEl.classList.toggle("overtime", formatted.overtime);
    const labelNode = anchorEl.querySelector("[data-anchor-label-text]");
    const timeNode = anchorEl.querySelector("[data-anchor-time-text]");
    if (labelNode) labelNode.textContent = formatted.label;
    if (timeNode) timeNode.textContent = formatted.text;
  }
}

async function openApp(appId, taskId) {
  if (state.isEditing) {
    setToast("请先保存或取消桌面编辑后再打开应用");
    return;
  }
  try {
    setToast(`正在启动 ${appId}…`);
    const params = taskId ? { appId, taskId } : { appId };
    await callBridge("launcher.openApp", params);
  } catch (err) {
    setToast(`启动失败：${err.code ?? "ERROR"} (${err.message})`);
  }
}

function buildEditBar(widget) {
  const bar = document.createElement("div");
  bar.className = "widget-edit-bar";

  const entry = state.catalogByType.get(widget.type);
  const label = document.createElement("span");
  label.className = "widget-edit-label";
  label.textContent = `${entry ? entry.name : widget.type} · ${widget.colSpan}×${widget.rowSpan}`;
  bar.appendChild(label);

  const tools = document.createElement("div");
  tools.className = "widget-edit-tools";

  if (widget.type === "app-summary" || (widget.type === "app-shortcuts" && widget.settings?.mode === "single")) {
    const select = document.createElement("select");
    select.className = "widget-select";
    select.setAttribute("aria-label", "选择绑定应用");
    const currentAppId = widget.settings?.appId || "";
    const knownIds = new Set(state.apps.map((a) => a.id));
    if (currentAppId && !knownIds.has(currentAppId)) {
      const opt = document.createElement("option");
      opt.value = currentAppId;
      opt.textContent = `${currentAppId}（已停用）`;
      select.appendChild(opt);
    }
    for (const app of state.apps) {
      const opt = document.createElement("option");
      opt.value = app.id;
      opt.textContent = app.name;
      select.appendChild(opt);
    }
    select.value = currentAppId;
    select.addEventListener("pointerdown", (e) => e.stopPropagation());
    select.addEventListener("change", () => {
      updateWidgetSettings(widget.id, { ...widget.settings, appId: select.value });
    });
    tools.appendChild(select);
  }

  const moveBtns = [
    ["←", -1, 0, "左移"],
    ["→", 1, 0, "右移"],
    ["↑", 0, -1, "上移"],
    ["↓", 0, 1, "下移"],
  ];
  for (const [text, dc, dr, title] of moveBtns) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "widget-tool-btn";
    btn.textContent = text;
    btn.title = title;
    btn.addEventListener("pointerdown", (e) => e.stopPropagation());
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      applyDraftMutation(moveWidget(state.draftLayout, widget.id, dc, dr, state.catalogByType), widget.id);
    });
    tools.appendChild(btn);
  }

  if (entry && entry.allowedSizes.length > 1) {
    const sizeBtn = document.createElement("button");
    sizeBtn.type = "button";
    sizeBtn.className = "widget-tool-btn";
    sizeBtn.textContent = "尺寸";
    sizeBtn.title = "切换组件尺寸";
    sizeBtn.addEventListener("pointerdown", (e) => e.stopPropagation());
    sizeBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      applyDraftMutation(cycleWidgetSize(state.draftLayout, widget.id, 1, state.catalogByType), widget.id);
    });
    tools.appendChild(sizeBtn);
  }

  const removeBtn = document.createElement("button");
  removeBtn.type = "button";
  removeBtn.className = "widget-tool-btn remove";
  removeBtn.textContent = "移除";
  removeBtn.addEventListener("pointerdown", (e) => e.stopPropagation());
  removeBtn.addEventListener("click", (e) => {
    e.stopPropagation();
    const res = removeWidget(state.draftLayout, widget.id);
    if (res.ok) {
      state.draftLayout = res.layout;
      if (state.selectedWidgetId === widget.id) state.selectedWidgetId = null;
      renderDesktop();
      setToast("已移除组件（保存后生效）");
    }
  });
  tools.appendChild(removeBtn);

  bar.appendChild(tools);
  return bar;
}

function updateWidgetSettings(widgetId, nextSettings) {
  if (!state.draftLayout) return;
  const next = cloneLayout(state.draftLayout);
  const target = next.widgets.find((w) => w.id === widgetId);
  if (!target) return;
  target.settings = nextSettings;
  state.draftLayout = next;
  renderDesktop();
}

function applyDraftMutation(result, widgetId) {
  if (result.ok) {
    state.draftLayout = result.layout;
    state.selectedWidgetId = widgetId;
    renderDesktop();
    return;
  }
  const card = desktopGridEl.querySelector(`[data-widget-id="${widgetId}"]`);
  if (card) {
    card.classList.add("conflict-flash");
    setTimeout(() => card.classList.remove("conflict-flash"), 420);
  }
  setToast(result.reason === "CONFLICT" ? "目标位置已被占用或超出网格边界，已保留原位" : "当前无法执行该调整");
}

function renderClockBody(widget) {
  const body = document.createElement("div");
  body.className = "widget-body clock-widget";
  const snap = formatClockSnapshot(new Date());

  if (widget.settings?.showGreeting !== false) {
    const greet = document.createElement("div");
    greet.className = "clock-greeting";
    greet.dataset.clockGreeting = "1";
    greet.textContent = snap.greeting;
    body.appendChild(greet);
  }

  const time = document.createElement("div");
  time.className = "clock-time";
  time.dataset.clockTime = "1";
  time.textContent = snap.timeText;

  const date = document.createElement("div");
  date.className = "clock-date";
  date.dataset.clockDate = "1";
  date.textContent = snap.dateText;

  body.append(time, date);
  return body;
}

function renderTasksBody(widget) {
  const body = document.createElement("div");
  body.className = "widget-body";

  const head = document.createElement("div");
  head.className = "panel-head";
  const h2 = document.createElement("h2");
  h2.textContent = "今日学习任务";
  const count = document.createElement("span");
  count.className = "hint";
  count.textContent = `${state.tasks.length} 项`;
  head.append(h2, count);
  body.appendChild(head);

  const list = document.createElement("div");
  list.className = "task-list";
  const maxItems = typeof widget.settings?.maxItems === "number" ? widget.settings.maxItems : state.tasks.length;
  const visibleTasks = state.tasks.slice(0, maxItems);

  if (!visibleTasks.length) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = "今天暂无待办任务，可以直接打开学习工具。";
    list.appendChild(empty);
  } else {
    for (const task of visibleTasks) {
      const row = document.createElement("div");
      row.className = "task-card";
      const info = document.createElement("div");
      const title = document.createElement("div");
      title.className = "task-title";
      title.textContent = task.title;
      const meta = document.createElement("div");
      meta.className = "task-meta";
      meta.textContent = `${task.subject} · ${task.status}`;
      info.append(title, meta);
      row.appendChild(info);

      if (task.appId && state.appsById.has(task.appId)) {
        const btn = document.createElement("button");
        btn.className = "btn-primary btn-sm";
        btn.type = "button";
        btn.textContent = "开始";
        btn.disabled = state.isEditing;
        btn.addEventListener("click", () => openApp(task.appId, task.taskId));
        row.appendChild(btn);
      }
      list.appendChild(row);
    }
  }

  body.appendChild(list);
  return body;
}

function renderShortcutsBody(widget) {
  const body = document.createElement("div");
  body.className = "widget-body";
  const mode = widget.settings?.mode === "single" ? "single" : "all";

  if (mode === "single") {
    const appId = widget.settings?.appId;
    const app = appId ? state.appsById.get(appId) : null;
    if (!app) {
      const box = document.createElement("div");
      box.className = "placeholder-box";
      const title = document.createElement("strong");
      title.textContent = appId ? `应用 ${appId} 已停用` : "未指定应用";
      const desc = document.createElement("span");
      desc.textContent = state.isEditing
        ? "策略暂未启用该应用，重新启用后自动恢复原位置。"
        : "该快捷方式暂时不可用。";
      box.append(title, desc);
      body.appendChild(box);
      return body;
    }

    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "app-card single-mode";
    btn.disabled = state.isEditing;
    btn.addEventListener("click", () => openApp(app.id));

    const img = document.createElement("img");
    img.className = "app-icon";
    img.src = app.iconUrl;
    img.alt = app.name;

    const info = document.createElement("div");
    const name = document.createElement("div");
    name.className = "app-name";
    name.textContent = app.name;
    const meta = document.createElement("div");
    meta.className = "app-meta";
    meta.textContent = `v${app.version} · ${app.offline === "bundled" ? "离线可用" : app.offline}`;
    info.append(name, meta);

    btn.append(img, info);
    body.appendChild(btn);
    return body;
  }

  const head = document.createElement("div");
  head.className = "panel-head";
  const h2 = document.createElement("h2");
  h2.textContent = "学习工具箱";
  const count = document.createElement("span");
  count.className = "hint";
  count.textContent = `${state.apps.length} 个可用`;
  head.append(h2, count);
  body.appendChild(head);

  const grid = document.createElement("div");
  grid.className = "app-grid";
  if (!state.apps.length) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = "当前策略未启用学习工具。";
    grid.appendChild(empty);
  } else {
    for (const app of state.apps) {
      const card = document.createElement("button");
      card.type = "button";
      card.className = "app-card";
      card.disabled = state.isEditing;
      card.addEventListener("click", () => openApp(app.id));

      const img = document.createElement("img");
      img.className = "app-icon";
      img.src = app.iconUrl;
      img.alt = app.name;

      const info = document.createElement("div");
      const name = document.createElement("div");
      name.className = "app-name";
      name.textContent = app.name;
      const meta = document.createElement("div");
      meta.className = "app-meta";
      meta.textContent = `v${app.version} · ${app.offline === "bundled" ? "离线可用" : app.offline}`;
      info.append(name, meta);

      card.append(img, info);
      grid.appendChild(card);
    }
  }
  body.appendChild(grid);
  return body;
}

function renderSummaryBody(widget) {
  const body = document.createElement("div");
  body.className = "widget-body";
  const appId = widget.settings?.appId;
  const app = appId ? state.appsById.get(appId) : null;

  if (!app) {
    const box = document.createElement("div");
    box.className = "placeholder-box";
    const strong = document.createElement("strong");
    strong.textContent = appId ? `${appId}（策略已停用）` : "未绑定应用";
    const desc = document.createElement("span");
    desc.textContent = state.isEditing
      ? "原位置已保留，策略恢复启用后将自动显示摘要，或可在此移除。"
      : "当前应用未启用。";
    box.append(strong, desc);
    body.appendChild(box);
    return body;
  }

  const summary = state.appSummaries[app.id] || null;
  const btn = document.createElement("button");
  btn.type = "button";
  btn.className = "summary-card-btn";
  btn.disabled = state.isEditing;
  btn.addEventListener("click", () => openApp(app.id));

  const top = document.createElement("div");
  top.className = "summary-top";

  const tag = document.createElement("span");
  tag.className = "summary-app-tag";
  const icon = document.createElement("img");
  icon.className = "summary-mini-icon";
  icon.src = app.iconUrl;
  icon.alt = app.name;
  const appNameSpan = document.createElement("span");
  appNameSpan.textContent = app.name;
  tag.append(icon, appNameSpan);
  top.appendChild(tag);

  const badge = document.createElement("span");
  badge.className = `summary-badge tone-${summary?.tone || "neutral"}`;
  badge.textContent = summary?.badge || "点此打开";
  top.appendChild(badge);
  btn.appendChild(top);

  const title = document.createElement("div");
  title.className = "summary-title";
  title.textContent = summary?.title || app.name;
  btn.appendChild(title);

  const subtitle = document.createElement("div");
  subtitle.className = "summary-subtitle";
  subtitle.textContent = summary?.subtitle || "打开应用后会自动同步最近进度与摘要";
  btn.appendChild(subtitle);

  if (summary?.clockAnchor) {
    const anchorRow = document.createElement("div");
    anchorRow.className = "summary-anchor";
    anchorRow.dataset.anchorMode = summary.clockAnchor.mode;
    anchorRow.dataset.anchorTarget = String(summary.clockAnchor.targetEpochMs);
    if (summary.clockAnchor.label) {
      anchorRow.dataset.anchorLabel = summary.clockAnchor.label;
    }
    const formatted = formatClockAnchor(summary.clockAnchor, Date.now());
    const labelSpan = document.createElement("span");
    labelSpan.dataset.anchorLabelText = "1";
    labelSpan.textContent = formatted?.label || "";
    const timeSpan = document.createElement("span");
    timeSpan.className = "summary-anchor-time";
    timeSpan.dataset.anchorTimeText = "1";
    timeSpan.textContent = formatted?.text || "--:--";
    if (formatted?.overtime) anchorRow.classList.add("overtime");
    anchorRow.append(labelSpan, timeSpan);
    btn.appendChild(anchorRow);
  } else if (summary?.progress && summary.progress.total > 0) {
    const wrap = document.createElement("div");
    wrap.className = "summary-progress-wrap";
    const prog = document.createElement("progress");
    prog.className = "summary-progress-bar";
    prog.max = summary.progress.total;
    prog.value = summary.progress.current;
    const text = document.createElement("span");
    text.className = "summary-progress-text";
    text.textContent = `${summary.progress.current} / ${summary.progress.total}`;
    wrap.append(prog, text);
    btn.appendChild(wrap);
  }

  body.appendChild(btn);
  return body;
}

function renderUnknownBody(widget) {
  const body = document.createElement("div");
  body.className = "widget-body";
  const box = document.createElement("div");
  box.className = "placeholder-box";
  const strong = document.createElement("strong");
  strong.textContent = `未识别组件 (${widget.type})`;
  const desc = document.createElement("span");
  desc.textContent = "该组件来自其他版本，可在此安全移除，不影响桌面正常加载。";
  box.append(strong, desc);
  body.appendChild(box);
  return body;
}

function attachDragHandlers(card, widget) {
  card.addEventListener("pointerdown", (e) => {
    if (!state.isEditing || state.isNarrow) return;
    if (e.button !== 0) return;
    if (e.target.closest("button, select")) return;

    state.selectedWidgetId = widget.id;
    const gridRect = desktopGridEl.getBoundingClientRect();
    const gap = 16;
    const colWidth = (gridRect.width - gap * (GRID_COLUMNS - 1)) / GRID_COLUMNS;
    const rowHeight = 92;

    const preview = document.createElement("div");
    preview.className = `drop-preview col-${widget.col} row-${widget.row} span-c-${widget.colSpan} span-r-${widget.rowSpan}`;
    let lastCol = widget.col;
    let lastRow = widget.row;
    let moved = false;
    let lastValid = true;

    const startX = e.clientX;
    const startY = e.clientY;
    card.setPointerCapture(e.pointerId);

    const onMove = (ev) => {
      const dx = ev.clientX - startX;
      const dy = ev.clientY - startY;
      if (!moved && Math.hypot(dx, dy) < 8) return;
      if (!moved) {
        moved = true;
        desktopGridEl.appendChild(preview);
      }
      const dCol = Math.round(dx / (colWidth + gap));
      const dRow = Math.round(dy / (rowHeight + gap));
      const targetCol = Math.max(0, Math.min(GRID_COLUMNS - widget.colSpan, widget.col + dCol));
      const targetRow = Math.max(0, Math.min(39 - widget.rowSpan, widget.row + dRow));
      if (targetCol === lastCol && targetRow === lastRow) return;
      lastCol = targetCol;
      lastRow = targetRow;

      const attempt = placeWidgetAt(state.draftLayout, widget.id, targetCol, targetRow, state.catalogByType);
      lastValid = attempt.ok;
      preview.className = `drop-preview col-${targetCol} row-${targetRow} span-c-${widget.colSpan} span-r-${widget.rowSpan}${
        attempt.ok ? "" : " conflict"
      }`;
    };

    const onUp = () => {
      card.removeEventListener("pointermove", onMove);
      card.removeEventListener("pointerup", onUp);
      card.removeEventListener("pointercancel", onUp);
      preview.remove();
      if (moved) {
        if (lastValid && (lastCol !== widget.col || lastRow !== widget.row)) {
          applyDraftMutation(placeWidgetAt(state.draftLayout, widget.id, lastCol, lastRow, state.catalogByType), widget.id);
        } else if (!lastValid) {
          setToast("目标位置已被占用，组件已保留在原位置");
          renderDesktop();
        }
      } else {
        renderDesktop();
      }
    };

    card.addEventListener("pointermove", onMove);
    card.addEventListener("pointerup", onUp);
    card.addEventListener("pointercancel", onUp);
  });
}

function renderDesktop() {
  const layout = activeLayout();
  if (!layout) return;

  applyWallpaper(layout.wallpaper);
  desktopGridEl.classList.toggle("is-editing", state.isEditing);
  normalActionsEl.classList.toggle("hidden", state.isEditing);
  editActionsEl.classList.toggle("hidden", !state.isEditing);
  editHintBarEl.classList.toggle("hidden", !state.isEditing);
  desktopGridEl.textContent = "";

  const widgets = state.isNarrow ? orderedForNarrowViewport(layout.widgets) : layout.widgets;

  for (const widget of widgets) {
    const isKnown = state.catalogByType.has(widget.type);
    if (!isKnown && !state.isEditing) continue;

    const card = document.createElement("section");
    card.className = [
      "widget-card",
      `col-${widget.col}`,
      `row-${widget.row}`,
      `span-c-${widget.colSpan}`,
      `span-r-${widget.rowSpan}`,
      state.isEditing ? "editing" : "",
      state.isEditing && state.selectedWidgetId === widget.id ? "selected" : "",
    ]
      .filter(Boolean)
      .join(" ");
    card.dataset.widgetId = widget.id;
    card.dataset.type = widget.type;

    if (state.isEditing) {
      card.tabIndex = 0;
      card.setAttribute("aria-label", `${state.catalogByType.get(widget.type)?.name || widget.type}，可编辑组件`);
      card.addEventListener("focus", () => {
        state.selectedWidgetId = widget.id;
      });
      card.appendChild(buildEditBar(widget));
      attachDragHandlers(card, widget);
    }

    let body;
    switch (widget.type) {
      case "clock":
        body = renderClockBody(widget);
        break;
      case "today-tasks":
        body = renderTasksBody(widget);
        break;
      case "app-shortcuts":
        body = renderShortcutsBody(widget);
        break;
      case "app-summary":
        body = renderSummaryBody(widget);
        break;
      default:
        body = renderUnknownBody(widget);
        break;
    }
    card.appendChild(body);
    desktopGridEl.appendChild(card);
  }

  layoutMetaEl.textContent = `${layout.widgets.length} 个组件 · ${state.isNarrow ? "窄屏流式视图" : "12 列基准网格"}`;
  updateLiveClocks();
}

function enterEditMode() {
  if (!state.savedLayout || state.isEditing) return;
  state.isEditing = true;
  state.draftLayout = cloneLayout(state.savedLayout);
  state.stagedAssetIds = [];
  state.selectedWidgetId = state.draftLayout.widgets[0]?.id || null;
  renderDesktop();
  setToast("已进入编辑桌面，调整完成后点击「保存布局」");
}

async function cancelEditMode() {
  if (!state.isEditing) return;
  const toDiscard = [...state.stagedAssetIds];
  state.isEditing = false;
  state.draftLayout = null;
  state.selectedWidgetId = null;
  state.stagedAssetIds = [];
  closeModals();
  renderDesktop();
  if (toDiscard.length > 0) {
    try {
      await callBridge("launcher.discardStagedWallpapers", { assetIds: toDiscard });
    } catch {
      // Ignore cleanup errors on cancel.
    }
  }
  setToast("已取消本次编辑，恢复保存前的桌面布局");
}

async function saveEditMode() {
  if (!state.isEditing || !state.draftLayout) return;
  try {
    const res = await callBridge("launcher.saveDesktop", { layout: state.draftLayout });
    state.savedLayout = res.layout;
    state.isEditing = false;
    state.draftLayout = null;
    state.selectedWidgetId = null;
    state.stagedAssetIds = [];
    closeModals();
    renderDesktop();
    setToast("桌面布局与背景已保存");
  } catch (err) {
    setToast(`保存布局失败：${err.code ?? "ERROR"} (${err.message})`);
  }
}

function resetDraftToDefault() {
  if (!state.isEditing) return;
  const enabledIds = state.apps.map((a) => a.id);
  const widgets = [
    { id: "widget-clock-default", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2, settings: { showGreeting: true } },
  ];
  enabledIds.slice(0, 2).forEach((appId, idx) => {
    widgets.push({
      id: `widget-summary-${appId}`,
      type: "app-summary",
      col: 4 + idx * 4,
      row: 0,
      colSpan: 4,
      rowSpan: 2,
      settings: { appId },
    });
  });
  widgets.push(
    { id: "widget-tasks-default", type: "today-tasks", col: 0, row: 2, colSpan: 6, rowSpan: 4, settings: {} },
    { id: "widget-apps-default", type: "app-shortcuts", col: 6, row: 2, colSpan: 6, rowSpan: 4, settings: { mode: "all" } }
  );
  state.draftLayout = {
    schemaVersion: 1,
    columns: 12,
    wallpaper: { kind: "preset", id: "morning-paper" },
    widgets,
  };
  renderDesktop();
  setToast("已重置为默认布局（点击「保存布局」确认）");
}

function closeModals() {
  modalAddWidgetEl.classList.add("hidden");
  modalWallpaperEl.classList.add("hidden");
}

function openAddWidgetModal() {
  if (!state.isEditing || !state.draftLayout) return;
  widgetCatalogListEl.textContent = "";
  const firstAppId = state.apps[0]?.id;

  for (const entry of state.widgetCatalog) {
    const row = document.createElement("div");
    row.className = "catalog-item";

    const info = document.createElement("div");
    const title = document.createElement("strong");
    title.textContent = entry.name;
    const desc = document.createElement("p");
    desc.textContent = `${entry.description}（默认 ${entry.defaultSize.colSpan}×${entry.defaultSize.rowSpan}）`;
    info.append(title, desc);
    row.appendChild(info);

    const exists = !entry.allowMultiple && state.draftLayout.widgets.some((w) => w.type === entry.type);
    const needsApp = entry.type === "app-summary" && !firstAppId;

    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "btn-primary btn-sm";
    btn.textContent = exists ? "已添加" : "添加";
    btn.disabled = exists || needsApp;
    btn.addEventListener("click", () => {
      const settings =
        entry.type === "app-summary"
          ? { appId: firstAppId }
          : entry.type === "app-shortcuts"
          ? { mode: "all" }
          : entry.type === "clock"
          ? { showGreeting: true }
          : {};
      const added = addWidget(state.draftLayout, entry.type, state.catalogByType, settings);
      if (added.ok) {
        state.draftLayout = added.layout;
        state.selectedWidgetId = added.widgetId;
        closeModals();
        renderDesktop();
        setToast(`已添加「${entry.name}」`);
      } else {
        setToast(`无法添加组件：${added.reason}`);
      }
    });
    row.appendChild(btn);
    widgetCatalogListEl.appendChild(row);
  }
  modalAddWidgetEl.classList.remove("hidden");
}

function openWallpaperModal() {
  if (!state.isEditing || !state.draftLayout) return;
  wallpaperPresetGridEl.textContent = "";
  const currentWp = state.draftLayout.wallpaper;

  for (const preset of state.presets) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = `preset-btn${currentWp?.kind === "preset" && currentWp.id === preset.id ? " active" : ""}`;

    const swatch = document.createElement("div");
    swatch.className = `preset-swatch swatch-${preset.id}`;
    const name = document.createElement("strong");
    name.textContent = preset.name;
    const desc = document.createElement("span");
    desc.className = "preset-desc";
    desc.textContent = preset.description;

    btn.append(swatch, name, desc);
    btn.addEventListener("click", () => {
      state.draftLayout = { ...state.draftLayout, wallpaper: { kind: "preset", id: preset.id } };
      closeModals();
      renderDesktop();
      setToast(`已预览背景「${preset.name}」（保存后生效）`);
    });
    wallpaperPresetGridEl.appendChild(btn);
  }
  modalWallpaperEl.classList.remove("hidden");
}

async function pickCustomWallpaper() {
  if (!state.isEditing || !state.draftLayout) return;
  try {
    const res = await callBridge("launcher.pickWallpaper", {});
    if (res.cancelled || !res.asset) {
      setToast("未选择新壁纸");
      return;
    }
    state.stagedAssetIds.push(res.asset.id);
    state.draftLayout = {
      ...state.draftLayout,
      wallpaper: {
        kind: "custom",
        assetId: res.asset.id,
        ext: res.asset.ext,
        url: res.asset.url,
      },
    };
    closeModals();
    renderDesktop();
    setToast(`已预览自定义壁纸（${res.asset.width}×${res.asset.height}），点击「保存布局」生效`);
  } catch (err) {
    setToast(`导入壁纸失败：${err.code ?? "ERROR"} (${err.message})`);
  }
}

async function loadDesktopConfig() {
  const data = await callBridge("launcher.getDesktop", {});
  state.savedLayout = data.layout;
  state.presets = data.presets || [];
  state.widgetCatalog = data.widgetCatalog || [];
  state.catalogByType = new Map(state.widgetCatalog.map((item) => [item.type, item]));
  if (data.recoveredFromCorruption && data.recoveryDiagnostic) {
    showRecoveryNotice(data.recoveryDiagnostic);
  }
}

async function refreshStatus() {
  try {
    const status = await callBridge("launcher.getStatus", {});
    const connection = describeConnection(status);
    syncPill.className = connection.className;
    syncPill.textContent = connection.label;
    state.apps = status.apps || [];
    state.appsById = new Map(state.apps.map((a) => [a.id, a]));
    state.tasks = status.tasks || [];
    state.appSummaries = status.appSummaries || {};
    state.diagnostics = status.diagnostics || [];
    renderDesktop();
  } catch (err) {
    // A native panel or tool can take over while a status request is in flight.
    if (err.code === "STALE_SESSION") return;
    syncPill.className = "status-pill offline";
    syncPill.textContent = `状态异常 (${err.code ?? "ERR"})`;
  }
}

document.addEventListener("keydown", (e) => {
  if (!state.isEditing || !state.draftLayout) return;
  if (e.target.closest("select, input")) return;

  if (e.key === "Escape") {
    if (!modalAddWidgetEl.classList.contains("hidden") || !modalWallpaperEl.classList.contains("hidden")) {
      closeModals();
    } else {
      cancelEditMode();
    }
    return;
  }

  const widgetId = state.selectedWidgetId;
  if (!widgetId) return;

  if (e.key === "ArrowLeft") {
    e.preventDefault();
    applyDraftMutation(moveWidget(state.draftLayout, widgetId, -1, 0, state.catalogByType), widgetId);
  } else if (e.key === "ArrowRight") {
    e.preventDefault();
    applyDraftMutation(moveWidget(state.draftLayout, widgetId, 1, 0, state.catalogByType), widgetId);
  } else if (e.key === "ArrowUp") {
    e.preventDefault();
    applyDraftMutation(moveWidget(state.draftLayout, widgetId, 0, -1, state.catalogByType), widgetId);
  } else if (e.key === "ArrowDown") {
    e.preventDefault();
    applyDraftMutation(moveWidget(state.draftLayout, widgetId, 0, 1, state.catalogByType), widgetId);
  } else if (e.key === "[" || e.key === "]") {
    e.preventDefault();
    const dir = e.key === "]" ? 1 : -1;
    applyDraftMutation(cycleWidgetSize(state.draftLayout, widgetId, dir, state.catalogByType), widgetId);
  } else if (e.key === "Delete" || e.key === "Backspace") {
    e.preventDefault();
    const res = removeWidget(state.draftLayout, widgetId);
    if (res.ok) {
      state.draftLayout = res.layout;
      state.selectedWidgetId = state.draftLayout.widgets[0]?.id || null;
      renderDesktop();
      setToast("已移除组件（保存后生效）");
    }
  }
});

window.addEventListener("resize", () => {
  const narrow = window.innerWidth <= 900;
  if (narrow !== state.isNarrow) {
    state.isNarrow = narrow;
    renderDesktop();
  }
});

document.addEventListener("visibilitychange", () => {
  if (!document.hidden) {
    updateLiveClocks();
  }
});

document.getElementById("btn-edit-desktop").addEventListener("click", enterEditMode);
document.getElementById("btn-cancel-edit").addEventListener("click", cancelEditMode);
document.getElementById("btn-save-edit").addEventListener("click", saveEditMode);
document.getElementById("btn-reset-default").addEventListener("click", resetDraftToDefault);
document.getElementById("btn-add-widget").addEventListener("click", openAddWidgetModal);
document.getElementById("btn-wallpaper").addEventListener("click", openWallpaperModal);
document.getElementById("btn-close-add").addEventListener("click", closeModals);
document.getElementById("btn-close-wp").addEventListener("click", closeModals);
document.getElementById("btn-pick-custom-wp").addEventListener("click", pickCustomWallpaper);
document.getElementById("btn-dismiss-banner").addEventListener("click", () => {
  recoveryBannerEl.classList.add("hidden");
});

document.getElementById("btn-refresh").addEventListener("click", () => {
  refreshStatus();
  setToast("已刷新本地状态与组件摘要");
});

document.getElementById("btn-parent").addEventListener("click", async () => {
  try {
    await callBridge("launcher.requestParentUnlock", {});
  } catch (err) {
    setToast(`家长入口暂不可用：${err.code ?? err.message}`);
  }
});

onHostLifecycleEvent((event) => {
  if (event?.type === "status.changed") {
    updateLiveClocks();
    refreshStatus();
  }
});

async function boot() {
  updateLiveClocks();
  setInterval(updateLiveClocks, 1_000);
  try {
    await callBridge("launcher.ready", {});
    await loadDesktopConfig();
    await refreshStatus();
    setToast("学习桌面已就绪 · 点击任意卡片开始学习或进入「编辑桌面」自定义布局");
  } catch (err) {
    setToast(`初始化失败：${err.code ?? err.message}`);
  }
}

boot();
