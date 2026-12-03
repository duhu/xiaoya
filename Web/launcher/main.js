import { GridStack } from "gridstack";
import "gridstack/dist/gridstack.min.css";
import { animate } from "motion";
import {
  Check,
  Image as ImageIcon,
  LayoutGrid,
  Lock,
  Maximize2,
  Minus,
  MoreHorizontal,
  Plus,
  RefreshCw,
  RotateCcw,
  SlidersHorizontal,
  Sprout,
  Trash2,
  X,
  createElement as createLucideIcon,
} from "lucide";

import { callBridge, onHostLifecycleEvent } from "./bridge.js";
import { initDabingDesktopPet } from "./dabing-pet.js";
import {
  createDefaultDockConfig,
  loadDockConfig,
  materializePinnedIds,
  moveDockApp,
  resetDockConfig,
  resolveDockApps,
  saveDockConfig,
  toggleDockApp,
} from "./dock-config.js";
import {
  BUILTIN_LAYOUT_PRESETS,
  buildPresetLayout,
  deleteCustomLayoutSlot,
  loadCustomLayoutSlots,
  saveCustomLayoutSlot,
} from "./layout-presets.js";
import { describeConnection } from "./status.js";
import {
  GRID_COLUMNS,
  GRID_ROWS,
  MAX_WIDGETS,
  addWidget,
  canPlaceWidget,
  cloneLayout,
  computeResponsiveCellHeight,
  cycleWidgetSize,
  findFirstFreeSlot,
  fitLayoutToGrid,
  formatAnalogAngles,
  formatClockAnchor,
  formatClockSnapshot,
  moveWidget,
  removeWidget,
  resizeWidget,
} from "./desktop-engine.js";

const menubarDateEl = document.getElementById("menubar-date");
const menubarTimeEl = document.getElementById("menubar-time");
const syncPillEl = document.getElementById("sync-pill");
const syncLabelEl = document.getElementById("sync-label");
const editPillBarEl = document.getElementById("edit-pill-bar");
const btnEditDesktopEl = document.getElementById("btn-edit-desktop");
const btnRestoreDeviceDraftEl = document.getElementById("btn-restore-device-draft");
const btnParentEl = document.getElementById("btn-parent");
const btnToggleGalleryEl = document.getElementById("btn-toggle-gallery");
const btnOpenWallpaperEl = document.getElementById("btn-open-wallpaper");
const btnOpenLayoutsEl = document.getElementById("btn-open-layouts");
const btnOpenDockConfigEl = document.getElementById("btn-open-dock-config");

const desktopStageEl = document.getElementById("desktop-stage");
const desktopCanvasEl = document.getElementById("desktop-canvas-wrap");
const desktopGridEl = document.getElementById("desktop-grid");
const dockEl = document.getElementById("dock");
const wallpaperImgEl = document.getElementById("wallpaper-img");
const recoveryBannerEl = document.getElementById("recovery-banner");
const recoveryBannerTextEl = document.getElementById("recovery-banner-text");

const widgetGalleryEl = document.getElementById("widget-gallery");
const galleryStripEl = document.getElementById("gallery-strip");
const inspectorPopoverEl = document.getElementById("inspector-popover");
const wallpaperPopoverEl = document.getElementById("wallpaper-popover");
const wallpaperPresetGridEl = document.getElementById("wallpaper-preset-grid");
const layoutsPopoverEl = document.getElementById("layouts-popover");
const layoutPresetGridEl = document.getElementById("layout-preset-grid");
const inputCustomLayoutNameEl = document.getElementById("input-custom-layout-name");
const btnSaveCustomLayoutEl = document.getElementById("btn-save-custom-layout");
const customLayoutListEl = document.getElementById("custom-layout-list");
const dockPopoverEl = document.getElementById("dock-popover");
const dockSizeSegEl = document.getElementById("dock-size-seg");
const chkDockQuickActionsEl = document.getElementById("chk-dock-quick-actions");
const dockAppConfigListEl = document.getElementById("dock-app-config-list");
const btnResetDockConfigEl = document.getElementById("btn-reset-dock-config");
const sliderScrimEl = document.getElementById("slider-scrim");
const sliderBlurEl = document.getElementById("slider-blur");
const scrimValueEl = document.getElementById("scrim-value");
const blurValueEl = document.getElementById("blur-value");
const btnPickCustomWpEl = document.getElementById("btn-pick-custom-wp");
const contextMenuEl = document.getElementById("context-menu");
const toastPillEl = document.getElementById("toast-pill");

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
  managedDesktop: false,
  allowDesktopEditing: true,
  baseETag: null,
  editBaseETag: null,
  localDraft: null,
  savedDockConfig: null,
  savingDesktop: false,
  isGalleryOpen: false,
  selectedWidgetId: null,
  stagedAssetIds: [],
  toastTimer: null,
  grid: null,
  syncingGrid: false,
  liveSyncRaf: null,
  dockConfig: loadDockConfig(),
  currentCellHeight: null,
};

function makeIcon(iconDef, size = 16) {
  return createLucideIcon(iconDef, { width: size, height: size, "stroke-width": 1.9 });
}

function hydrateStaticIcons() {
  document.getElementById("icon-brand").replaceChildren(makeIcon(Sprout, 14));
  btnParentEl.replaceChildren(makeIcon(Lock, 13), document.createTextNode(" 家长"));
  btnToggleGalleryEl.replaceChildren(makeIcon(Plus, 13), document.createTextNode(" 添加组件"));
  btnOpenWallpaperEl.replaceChildren(makeIcon(ImageIcon, 13), document.createTextNode(" 壁纸"));
  btnOpenLayoutsEl.replaceChildren(makeIcon(LayoutGrid, 13), document.createTextNode(" 布局方案"));
  btnOpenDockConfigEl.replaceChildren(makeIcon(SlidersHorizontal, 13), document.createTextNode(" 程序坞"));
  document.getElementById("btn-close-wallpaper").replaceChildren(makeIcon(X, 14));
  document.getElementById("btn-close-layouts").replaceChildren(makeIcon(X, 14));
  document.getElementById("btn-close-dock-config").replaceChildren(makeIcon(X, 14));
  btnPickCustomWpEl.replaceChildren(makeIcon(ImageIcon, 14), document.createTextNode(" 导入本机图片…"));
}

function activeLayout() {
  return state.isEditing ? state.draftLayout : state.savedLayout;
}

function showToast(msg) {
  toastPillEl.textContent = msg;
  toastPillEl.classList.remove("hidden");
  animate(toastPillEl, { opacity: [0, 1], y: [-8, 0] }, { duration: 0.22 });
  if (state.toastTimer) clearTimeout(state.toastTimer);
  state.toastTimer = setTimeout(() => {
    toastPillEl.classList.add("hidden");
  }, 2400);
}

function showRecoveryNotice(message) {
  if (!message) return;
  recoveryBannerTextEl.textContent = message;
  recoveryBannerEl.classList.remove("hidden");
}

function applyWallpaperAndBackdrop(layout) {
  const wallpaper = layout?.wallpaper;
  const backdrop = layout?.wallpaperBackdrop || { scrimOpacity: 0.16, blurRadius: 0 };

  document.documentElement.style.setProperty("--scrim-opacity", String(backdrop.scrimOpacity ?? 0.16));
  document.documentElement.style.setProperty("--wp-blur", `${backdrop.blurRadius ?? 0}px`);
  sliderScrimEl.value = String(Math.round((backdrop.scrimOpacity ?? 0.16) * 100));
  scrimValueEl.textContent = `${sliderScrimEl.value}%`;
  sliderBlurEl.value = String(Math.round(backdrop.blurRadius ?? 0));
  blurValueEl.textContent = `${sliderBlurEl.value} px`;

  for (const cls of PRESET_CLASSES) document.body.classList.remove(cls);
  if (!wallpaper || wallpaper.kind === "preset") {
    document.body.classList.add(`wp-${wallpaper?.id || "morning-paper"}`);
    wallpaperImgEl.classList.add("hidden");
    wallpaperImgEl.removeAttribute("src");
    return;
  }
  if (wallpaper.kind === "custom" && wallpaper.url) {
    document.body.classList.add("wp-custom-active");
    if (wallpaperImgEl.getAttribute("src") !== wallpaper.url) {
      wallpaperImgEl.src = wallpaper.url;
    }
    wallpaperImgEl.classList.remove("hidden");
    return;
  }
  document.body.classList.add("wp-morning-paper");
  wallpaperImgEl.classList.add("hidden");
}

wallpaperImgEl.addEventListener("error", () => {
  applyWallpaperAndBackdrop({
    wallpaper: { kind: "preset", id: "morning-paper" },
    wallpaperBackdrop: activeLayout()?.wallpaperBackdrop,
  });
  showRecoveryNotice("自定义壁纸加载失败，已自动回退为晨光暖白背景。");
});

function updateLiveClocks() {
  const now = new Date();
  const nowMs = now.getTime();
  const snap = formatClockSnapshot(now);
  const angles = formatAnalogAngles(now);

  menubarDateEl.textContent = snap.shortDateText;
  menubarTimeEl.textContent = snap.timeText;

  for (const el of desktopGridEl.querySelectorAll("[data-clock-time]")) el.textContent = snap.timeText;
  for (const el of desktopGridEl.querySelectorAll("[data-clock-date]")) el.textContent = snap.dateText;
  for (const el of desktopGridEl.querySelectorAll("[data-clock-greeting]")) el.textContent = snap.greeting;

  for (const h of desktopGridEl.querySelectorAll("[data-analog-hour]")) {
    h.setAttribute("transform", `rotate(${angles.hourDeg} 50 50)`);
  }
  for (const m of desktopGridEl.querySelectorAll("[data-analog-minute]")) {
    m.setAttribute("transform", `rotate(${angles.minuteDeg} 50 50)`);
  }
  for (const s of desktopGridEl.querySelectorAll("[data-analog-second]")) {
    s.setAttribute("transform", `rotate(${angles.secondDeg} 50 50)`);
  }

  for (const anchorEl of desktopGridEl.querySelectorAll("[data-anchor-mode]")) {
    const formatted = formatClockAnchor(
      {
        mode: anchorEl.dataset.anchorMode,
        targetEpochMs: Number(anchorEl.dataset.anchorTarget),
        label: anchorEl.dataset.anchorLabel || undefined,
      },
      nowMs
    );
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
    showToast("请先点顶部「完成」或「取消」退出编辑后再打开应用");
    return;
  }
  try {
    showToast(`正在打开 ${state.appsById.get(appId)?.name || appId}…`);
    const params = taskId ? { appId, taskId } : { appId };
    await callBridge("launcher.openApp", params);
  } catch (err) {
    showToast(`打开失败：${err.code ?? "ERROR"}`);
  }
}

async function toggleTaskCompleted(task, checkboxBtn) {
  if (state.isEditing) return;
  const nextCompleted = task.status !== "completed";
  task.status = nextCompleted ? "completed" : "pending";
  renderWidgetContentsInPlace();
  if (checkboxBtn) {
    animate(checkboxBtn, { scale: [0.82, 1.18, 1] }, { type: "spring", stiffness: 500, damping: 24 });
  }
  try {
    await callBridge("launcher.toggleTask", { taskId: task.taskId, completed: nextCompleted });
    showToast(nextCompleted ? `已完成「${task.title}」` : `已恢复「${task.title}」为待完成`);
  } catch (err) {
    task.status = nextCompleted ? "pending" : "completed";
    renderWidgetContentsInPlace();
    showToast(`更新任务状态失败 (${err.code ?? "ERR"})`);
  }
}

/* ===========================================================================
   Widget Renderers
   =========================================================================== */
function buildAnalogClockSVG() {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("viewBox", "0 0 100 100");
  svg.setAttribute("class", "analog-svg");

  const face = document.createElementNS(ns, "circle");
  face.setAttribute("cx", "50");
  face.setAttribute("cy", "50");
  face.setAttribute("r", "46");
  face.setAttribute("fill", "rgba(255,254,250,0.92)");
  face.setAttribute("stroke", "rgba(23,54,40,0.14)");
  face.setAttribute("stroke-width", "1.5");
  svg.appendChild(face);

  for (let i = 0; i < 12; i++) {
    const tick = document.createElementNS(ns, "line");
    const isMajor = i % 3 === 0;
    tick.setAttribute("x1", "50");
    tick.setAttribute("y1", isMajor ? "9" : "10");
    tick.setAttribute("x2", "50");
    tick.setAttribute("y2", isMajor ? "16" : "14");
    tick.setAttribute("stroke", isMajor ? "#173628" : "rgba(23,54,40,0.35)");
    tick.setAttribute("stroke-width", isMajor ? "2.4" : "1.4");
    tick.setAttribute("stroke-linecap", "round");
    tick.setAttribute("transform", `rotate(${i * 30} 50 50)`);
    svg.appendChild(tick);
  }

  const hourHand = document.createElementNS(ns, "line");
  hourHand.setAttribute("x1", "50");
  hourHand.setAttribute("y1", "54");
  hourHand.setAttribute("x2", "50");
  hourHand.setAttribute("y2", "27");
  hourHand.setAttribute("stroke", "#173628");
  hourHand.setAttribute("stroke-width", "3.6");
  hourHand.setAttribute("stroke-linecap", "round");
  hourHand.dataset.analogHour = "1";

  const minHand = document.createElementNS(ns, "line");
  minHand.setAttribute("x1", "50");
  minHand.setAttribute("y1", "55");
  minHand.setAttribute("x2", "50");
  minHand.setAttribute("y2", "18");
  minHand.setAttribute("stroke", "#25563d");
  minHand.setAttribute("stroke-width", "2.6");
  minHand.setAttribute("stroke-linecap", "round");
  minHand.dataset.analogMinute = "1";

  const secHand = document.createElementNS(ns, "line");
  secHand.setAttribute("x1", "50");
  secHand.setAttribute("y1", "58");
  secHand.setAttribute("x2", "50");
  secHand.setAttribute("y2", "15");
  secHand.setAttribute("stroke", "#c96f2d");
  secHand.setAttribute("stroke-width", "1.3");
  secHand.setAttribute("stroke-linecap", "round");
  secHand.dataset.analogSecond = "1";

  const pin = document.createElementNS(ns, "circle");
  pin.setAttribute("cx", "50");
  pin.setAttribute("cy", "50");
  pin.setAttribute("r", "3");
  pin.setAttribute("fill", "#173628");

  svg.append(hourHand, minHand, secHand, pin);
  return svg;
}

function buildClockInner(widget) {
  const style = widget.settings?.clockStyle || "digital";
  const snap = formatClockSnapshot(new Date());

  if (style === "analog") {
    const wrap = document.createElement("div");
    wrap.className = "clock-analog-wrap";
    wrap.appendChild(buildAnalogClockSVG());
    if (widget.colSpan >= 4) {
      const meta = document.createElement("div");
      meta.className = "analog-meta";
      if (widget.settings?.showGreeting !== false) {
        const g = document.createElement("div");
        g.className = "clock-greeting";
        g.dataset.clockGreeting = "1";
        g.textContent = snap.greeting;
        meta.appendChild(g);
      }
      const t = document.createElement("div");
      t.className = "analog-digital-sm";
      t.dataset.clockTime = "1";
      t.textContent = snap.timeText;
      const d = document.createElement("div");
      d.className = "clock-date-sub";
      d.dataset.clockDate = "1";
      d.textContent = snap.dateText;
      meta.append(t, d);
      wrap.appendChild(meta);
    }
    return wrap;
  }

  const wrap = document.createElement("div");
  wrap.className = "clock-digital";
  if (style !== "minimal" && widget.settings?.showGreeting !== false) {
    const g = document.createElement("div");
    g.className = "clock-greeting";
    g.dataset.clockGreeting = "1";
    g.textContent = snap.greeting;
    wrap.appendChild(g);
  }
  const time = document.createElement("div");
  time.className = "clock-time-big";
  time.dataset.clockTime = "1";
  time.textContent = snap.timeText;
  wrap.appendChild(time);

  if (style !== "minimal") {
    const date = document.createElement("div");
    date.className = "clock-date-sub";
    date.dataset.clockDate = "1";
    date.textContent = snap.dateText;
    wrap.appendChild(date);
  }
  return wrap;
}

function buildTasksInner(widget) {
  const frag = document.createDocumentFragment();
  const head = document.createElement("div");
  head.className = "w-head";
  const h2 = document.createElement("h2");
  h2.textContent = "今日学习任务";
  const doneCount = state.tasks.filter((t) => t.status === "completed").length;
  const hint = document.createElement("span");
  hint.className = "w-head-hint";
  hint.textContent = state.tasks.length ? `已完成 ${doneCount} / ${state.tasks.length}` : "0 项";
  head.append(h2, hint);
  frag.appendChild(head);

  const list = document.createElement("div");
  list.className = "task-list";
  const maxItems = typeof widget.settings?.maxItems === "number" ? widget.settings.maxItems : state.tasks.length;
  const items = state.tasks.slice(0, maxItems);

  if (!items.length) {
    const empty = document.createElement("div");
    empty.className = "placeholder-box";
    empty.textContent = "今日暂无任务，可以从下方程序坞打开学习工具。";
    list.appendChild(empty);
  } else {
    for (const task of items) {
      const isDone = task.status === "completed";
      const row = document.createElement("div");
      row.className = `task-row${isDone ? " is-done" : ""}`;

      const checkBtn = document.createElement("button");
      checkBtn.type = "button";
      checkBtn.className = `task-check-btn${isDone ? " checked" : ""}`;
      checkBtn.setAttribute("aria-label", isDone ? `取消完成 ${task.title}` : `标记完成 ${task.title}`);
      checkBtn.appendChild(makeIcon(Check, 13));
      checkBtn.addEventListener("click", (e) => {
        e.stopPropagation();
        toggleTaskCompleted(task, checkBtn);
      });

      const info = document.createElement("div");
      info.className = "task-info";
      const title = document.createElement("div");
      title.className = "task-title";
      title.textContent = task.title;
      const sub = document.createElement("div");
      sub.className = "task-sub";
      sub.textContent = `${task.subject} · ${isDone ? "已完成" : "待完成"}`;
      info.append(title, sub);

      row.append(checkBtn, info);

      if (task.appId && state.appsById.has(task.appId)) {
        const go = document.createElement("button");
        go.type = "button";
        go.className = "task-go-btn";
        go.textContent = "开始";
        go.addEventListener("click", (e) => {
          e.stopPropagation();
          openApp(task.appId, task.taskId);
        });
        row.appendChild(go);
      }
      list.appendChild(row);
    }
  }
  frag.appendChild(list);
  return frag;
}

function buildSummaryInner(widget) {
  const appId = widget.settings?.appId;
  const app = appId ? state.appsById.get(appId) : null;
  if (!app) {
    const box = document.createElement("div");
    box.className = "placeholder-box";
    const strong = document.createElement("strong");
    strong.textContent = appId ? `${appId}（策略已停用）` : "未绑定应用";
    const desc = document.createElement("span");
    desc.textContent = "重新启用后自动恢复，或点右上角 ··· 更换应用。";
    box.append(strong, desc);
    return box;
  }

  const summary = state.appSummaries[app.id] || null;
  const btn = document.createElement("button");
  btn.type = "button";
  btn.className = "summary-btn";
  btn.addEventListener("click", () => openApp(app.id));

  const top = document.createElement("div");
  top.className = "summary-top";
  const chip = document.createElement("span");
  chip.className = "summary-app-chip";
  const icon = document.createElement("img");
  icon.className = "summary-app-icon";
  icon.src = app.iconUrl;
  icon.alt = app.name;
  const nameSpan = document.createElement("span");
  nameSpan.textContent = app.name;
  chip.append(icon, nameSpan);

  const badge = document.createElement("span");
  badge.className = `summary-badge tone-${summary?.tone || "neutral"}`;
  badge.textContent = summary?.badge || "点此进入";
  top.append(chip, badge);
  btn.appendChild(top);

  const title = document.createElement("div");
  title.className = "summary-title";
  title.textContent = summary?.title || app.name;
  const subtitle = document.createElement("div");
  subtitle.className = "summary-subtitle";
  subtitle.textContent = summary?.subtitle || "进入应用后自动同步学习进度与摘要";
  btn.append(title, subtitle);

  if (summary?.clockAnchor) {
    const anchor = document.createElement("div");
    anchor.className = "summary-anchor";
    anchor.dataset.anchorMode = summary.clockAnchor.mode;
    anchor.dataset.anchorTarget = String(summary.clockAnchor.targetEpochMs);
    if (summary.clockAnchor.label) anchor.dataset.anchorLabel = summary.clockAnchor.label;
    const formatted = formatClockAnchor(summary.clockAnchor, Date.now());
    const l = document.createElement("span");
    l.dataset.anchorLabelText = "1";
    l.textContent = formatted?.label || "";
    const t = document.createElement("span");
    t.className = "summary-anchor-time";
    t.dataset.anchorTimeText = "1";
    t.textContent = formatted?.text || "--:--";
    if (formatted?.overtime) anchor.classList.add("overtime");
    anchor.append(l, t);
    btn.appendChild(anchor);
  } else if (summary?.progress && summary.progress.total > 0) {
    const row = document.createElement("div");
    row.className = "summary-prog-row";
    const prog = document.createElement("progress");
    prog.className = "summary-prog";
    prog.max = summary.progress.total;
    prog.value = summary.progress.current;
    const txt = document.createElement("span");
    txt.className = "summary-prog-label";
    txt.textContent = `${summary.progress.current} / ${summary.progress.total}`;
    row.append(prog, txt);
    btn.appendChild(row);
  }
  return btn;
}

function buildShortcutsInner(widget) {
  const mode = widget.settings?.mode === "single" ? "single" : "all";
  if (mode === "single") {
    const appId = widget.settings?.appId;
    const app = appId ? state.appsById.get(appId) : null;
    if (!app) {
      const box = document.createElement("div");
      box.className = "placeholder-box";
      box.textContent = appId ? `${appId} 已停用` : "未指定应用";
      return box;
    }
    const tile = document.createElement("button");
    tile.type = "button";
    tile.className = "shortcut-tile single-fill";
    tile.addEventListener("click", () => openApp(app.id));
    const img = document.createElement("img");
    img.className = "shortcut-icon";
    img.src = app.iconUrl;
    img.alt = app.name;
    const info = document.createElement("div");
    const name = document.createElement("div");
    name.className = "shortcut-name";
    name.textContent = app.name;
    const meta = document.createElement("div");
    meta.className = "shortcut-meta";
    meta.textContent = app.offline === "bundled" ? "离线可用" : app.offline;
    info.append(name, meta);
    tile.append(img, info);
    return tile;
  }

  const frag = document.createDocumentFragment();
  const head = document.createElement("div");
  head.className = "w-head";
  const h2 = document.createElement("h2");
  h2.textContent = "学习工具";
  const hint = document.createElement("span");
  hint.className = "w-head-hint";
  hint.textContent = `${state.apps.length} 个`;
  head.append(h2, hint);
  frag.appendChild(head);

  const grid = document.createElement("div");
  grid.className = "shortcuts-grid";
  for (const app of state.apps) {
    const tile = document.createElement("button");
    tile.type = "button";
    tile.className = "shortcut-tile";
    tile.addEventListener("click", () => openApp(app.id));
    const img = document.createElement("img");
    img.className = "shortcut-icon";
    img.src = app.iconUrl;
    img.alt = app.name;
    const info = document.createElement("div");
    const name = document.createElement("div");
    name.className = "shortcut-name";
    name.textContent = app.name;
    const meta = document.createElement("div");
    meta.className = "shortcut-meta";
    meta.textContent = `v${app.version}`;
    info.append(name, meta);
    tile.append(img, info);
    grid.appendChild(tile);
  }
  frag.appendChild(grid);
  return frag;
}

function buildLiveAppInner(widget) {
  const appId = widget.settings?.appId;
  const app = appId ? state.appsById.get(appId) : null;
  if (!app || !app.supportsDesktopWidget) {
    const box = document.createElement("div");
    box.className = "placeholder-box";
    const strong = document.createElement("strong");
    strong.textContent = app ? `${app.name}（未开放桌面嵌入）` : `${appId || "未指定应用"}（已停用）`;
    const desc = document.createElement("span");
    desc.textContent = "请在策略中启用 allowDesktopWidget，或点右上角 ··· 更换应用。";
    box.append(strong, desc);
    return box;
  }

  const frag = document.createDocumentFragment();
  const viewport = document.createElement("div");
  viewport.className = "live-app-viewport";
  viewport.dataset.liveWidgetId = widget.id;
  viewport.dataset.liveAppId = app.id;

  const hint = document.createElement("div");
  hint.className = "live-app-overlay-hint";
  const badge = document.createElement("div");
  badge.className = "live-app-hint-badge";
  const icon = document.createElement("img");
  icon.className = "summary-app-icon";
  icon.src = app.iconUrl;
  icon.alt = app.name;
  const nameSpan = document.createElement("span");
  nameSpan.textContent = app.name;
  badge.append(icon, nameSpan);
  const strong = document.createElement("strong");
  strong.textContent = state.isEditing ? "编辑模式 · 拖动或调整尺寸" : "正在加载实时窗口…";
  const sub = document.createElement("span");
  sub.textContent = state.isEditing
    ? "应用实例在后台保持运行，点右上角「完成」立即恢复交互。"
    : "独立隔离容器运行中，点右上角角标可一键全屏展开。";
  hint.append(badge, strong, sub);
  viewport.appendChild(hint);

  frag.appendChild(viewport);
  return frag;
}

function populateWidgetShell(shell, widget) {
  const surface = widget.settings?.surface || (widget.type === "clock" ? "clear" : "glass");
  shell.className = `widget-shell surface-${surface}${state.isEditing && state.selectedWidgetId === widget.id ? " selected" : ""}`;
  shell.dataset.widgetId = widget.id;
  shell.dataset.type = widget.type;

  const inner = shell.querySelector(".widget-inner");
  inner.textContent = "";
  switch (widget.type) {
    case "clock":
      inner.appendChild(buildClockInner(widget));
      break;
    case "today-tasks":
      inner.appendChild(buildTasksInner(widget));
      break;
    case "app-summary":
      inner.appendChild(buildSummaryInner(widget));
      break;
    case "app-shortcuts":
      inner.appendChild(buildShortcutsInner(widget));
      break;
    case "live-app":
      inner.appendChild(buildLiveAppInner(widget));
      break;
    default: {
      const box = document.createElement("div");
      box.className = "placeholder-box";
      box.textContent = `未识别组件 (${widget.type})`;
      inner.appendChild(box);
    }
  }
}

function buildWidgetDOM(widget) {
  const shell = document.createElement("div");
  shell.tabIndex = 0;

  const removeBtn = document.createElement("button");
  removeBtn.type = "button";
  removeBtn.className = "widget-badge-remove";
  removeBtn.title = "移除组件";
  removeBtn.appendChild(makeIcon(Minus, 14));
  removeBtn.addEventListener("pointerdown", (e) => e.stopPropagation());
  removeBtn.addEventListener("mousedown", (e) => e.stopPropagation());
  removeBtn.addEventListener("click", (e) => {
    e.stopPropagation();
    deleteWidgetById(widget.id);
  });

  const moreBtn = document.createElement("button");
  moreBtn.type = "button";
  moreBtn.className = "widget-badge-more";
  moreBtn.title = "外观与属性设置";
  moreBtn.appendChild(makeIcon(MoreHorizontal, 14));
  moreBtn.addEventListener("pointerdown", (e) => e.stopPropagation());
  moreBtn.addEventListener("mousedown", (e) => e.stopPropagation());
  moreBtn.addEventListener("click", (e) => {
    e.stopPropagation();
    openInspectorForWidget(widget.id, moreBtn.getBoundingClientRect());
  });

  const inner = document.createElement("div");
  inner.className = "widget-inner";

  shell.append(removeBtn, moreBtn, inner);
  shell.addEventListener("click", () => {
    if (!state.isEditing) return;
    state.selectedWidgetId = widget.id;
    updateSelectionHighlight();
  });
  shell.addEventListener("contextmenu", (e) => {
    e.preventDefault();
    e.stopPropagation();
    openWidgetContextMenu(widget.id, e.clientX, e.clientY);
  });

  populateWidgetShell(shell, widget);
  return shell;
}

function updateSelectionHighlight() {
  for (const shell of desktopGridEl.querySelectorAll(".widget-shell")) {
    shell.classList.toggle("selected", state.isEditing && shell.dataset.widgetId === state.selectedWidgetId);
  }
}

function isAnyOverlayCoveringCanvas() {
  return (
    state.isEditing ||
    state.isGalleryOpen ||
    !inspectorPopoverEl.classList.contains("hidden") ||
    !wallpaperPopoverEl.classList.contains("hidden") ||
    !layoutsPopoverEl.classList.contains("hidden") ||
    !dockPopoverEl.classList.contains("hidden") ||
    !contextMenuEl.classList.contains("hidden")
  );
}

function scheduleLiveWidgetsSync() {
  if (state.liveSyncRaf) cancelAnimationFrame(state.liveSyncRaf);
  state.liveSyncRaf = requestAnimationFrame(() => {
    state.liveSyncRaf = null;
    syncLiveWidgetsToHost();
  });
}

async function syncLiveWidgetsToHost() {
  const stageRect = desktopStageEl.getBoundingClientRect();
  const visible = !isAnyOverlayCoveringCanvas();
  const slots = [];
  for (const vp of desktopGridEl.querySelectorAll(".live-app-viewport")) {
    const widgetId = vp.dataset.liveWidgetId;
    const appId = vp.dataset.liveAppId;
    if (!widgetId || !appId) continue;
    const rect = vp.getBoundingClientRect();
    // Clip vertically against desktopStage so native overlay never bleeds over menubar or dock.
    const clippedTop = Math.max(rect.top, stageRect.top);
    const clippedBottom = Math.min(rect.bottom, stageRect.bottom);
    const clippedLeft = Math.max(rect.left, stageRect.left);
    const clippedRight = Math.min(rect.right, stageRect.right);
    const width = Math.max(0, clippedRight - clippedLeft);
    const height = Math.max(0, clippedBottom - clippedTop);
    const computedRadius = Math.round(parseFloat(getComputedStyle(vp).borderTopLeftRadius) || 22);
    slots.push({
      widgetId,
      appId,
      x: Math.round(clippedLeft),
      y: Math.round(clippedTop),
      width: Math.round(width),
      height: Math.round(height),
      cornerRadius: computedRadius,
    });
  }
  try {
    await callBridge("launcher.syncLiveWidgets", { visible, slots });
  } catch {
    // Ignore transient stale-session sync while transitioning states.
  }
}

function renderWidgetContentsInPlace() {
  const layout = activeLayout();
  if (!layout) return;
  const byId = new Map(layout.widgets.map((w) => [w.id, w]));
  for (const shell of desktopGridEl.querySelectorAll(".widget-shell")) {
    const widget = byId.get(shell.dataset.widgetId);
    if (widget) populateWidgetShell(shell, widget);
  }
  updateLiveClocks();
  scheduleLiveWidgetsSync();
}

/* ===========================================================================
   GridStack Initialization & Two-Way Sync
   =========================================================================== */
function updateResponsiveGridMetrics() {
  const nextCellH = computeResponsiveCellHeight(desktopCanvasEl.clientHeight);
  if (nextCellH === state.currentCellHeight) return;
  state.currentCellHeight = nextCellH;
  desktopGridEl.style.setProperty("--grid-cell-h", `${nextCellH}px`);
  if (state.grid) {
    state.grid.cellHeight(nextCellH);
    scheduleLiveWidgetsSync();
  }
}

function initGridStack() {
  if (state.grid) return;
  updateResponsiveGridMetrics();
  state.grid = GridStack.init(
    {
      column: GRID_COLUMNS,
      maxRow: GRID_ROWS,
      cellHeight: state.currentCellHeight,
      margin: 8,
      float: true,
      animate: true,
      staticGrid: true,
      acceptWidgets: ".gallery-draggable",
      resizable: { handles: "se" },
      draggable: { handle: ".widget-shell", cancel: "button, select, input, .task-check-btn" },
    },
    desktopGridEl
  );

  state.grid.on("change", (_event, items) => {
    if (state.syncingGrid || !state.isEditing || !state.draftLayout || !items) return;
    const byId = new Map(state.draftLayout.widgets.map((w) => [w.id, w]));
    for (const node of items) {
      const id = node.id || node.el?.getAttribute("gs-id");
      const target = id ? byId.get(id) : null;
      if (!target) continue;
      target.col = Math.max(0, Math.round(node.x ?? target.col));
      target.row = Math.max(0, Math.round(node.y ?? target.row));
      target.colSpan = Math.max(1, Math.round(node.w ?? target.colSpan));
      target.rowSpan = Math.max(1, Math.round(node.h ?? target.rowSpan));
    }
    renderWidgetContentsInPlace();
  });

  // Handle widget dragged directly from the bottom Widget Gallery onto the desktop!
  state.grid.on("dropped", (_event, _prevNode, newNode) => {
    if (!state.isEditing || !state.draftLayout || !newNode?.el) return;
    const rawSpec = newNode.el.dataset.gallerySpec;
    const droppedX = newNode.x;
    const droppedY = newNode.y;
    state.syncingGrid = true;
    state.grid.removeWidget(newNode.el, true);
    state.syncingGrid = false;
    if (!rawSpec) return;

    try {
      const spec = JSON.parse(rawSpec);
      const entry = state.catalogByType.get(spec.type);
      if (!entry) return;
      if (!entry.allowMultiple && state.draftLayout.widgets.some((w) => w.type === spec.type)) {
        showToast(`「${entry.name}」已在桌面上`);
        return;
      }
      if (spec.type === "live-app" && state.draftLayout.widgets.filter((w) => w.type === "live-app").length >= 3) {
        showToast("桌面最多同时运行 3 个实时交互应用");
        return;
      }
      if (state.draftLayout.widgets.length >= MAX_WIDGETS) {
        showToast("桌面组件已达到数量上限");
        return;
      }
      syncDraftCoordsFromGrid();
      const id = `w-${spec.type}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 5)}`;
      const w = spec.colSpan || entry.defaultSize.colSpan;
      const h = spec.rowSpan || entry.defaultSize.rowSpan;
      const clampedX = Math.max(0, Math.min(GRID_COLUMNS - w, droppedX ?? 0));
      const clampedY = Math.max(0, droppedY ?? 0);
      const instance = {
        id,
        type: spec.type,
        col: clampedX,
        row: clampedY,
        colSpan: w,
        rowSpan: h,
        settings: spec.settings || {},
      };
      if (!canPlaceWidget(state.draftLayout, instance, state.catalogByType)) {
        const slot = findFirstFreeSlot(state.draftLayout, w, h);
        if (!slot) {
          showToast("桌面没有足够的空间");
          return;
        }
        Object.assign(instance, slot);
        if (!canPlaceWidget(state.draftLayout, instance, state.catalogByType)) return;
      }
      state.draftLayout.widgets.push(instance);
      state.selectedWidgetId = id;
      mountSingleWidgetInGrid(instance, true);
      syncDraftCoordsFromGrid();
      renderGallery();
      showToast(`已将「${spec.label || entry.name}」拖放到桌面`);
    } catch {
      // Ignore malformed drop spec.
    }
  });
}

function syncDraftCoordsFromGrid() {
  if (!state.grid || !state.draftLayout) return;
  const nodes = state.grid.engine.nodes;
  const byId = new Map(state.draftLayout.widgets.map((w) => [w.id, w]));
  for (const node of nodes) {
    const id = node.id || node.el?.getAttribute("gs-id");
    const target = id ? byId.get(id) : null;
    if (!target) continue;
    target.col = Math.max(0, Math.round(node.x ?? target.col));
    target.row = Math.max(0, Math.round(node.y ?? target.row));
    target.colSpan = Math.max(1, Math.round(node.w ?? target.colSpan));
    target.rowSpan = Math.max(1, Math.round(node.h ?? target.rowSpan));
  }
}

function mountSingleWidgetInGrid(widget, animatePop = false) {
  const entry = state.catalogByType.get(widget.type);
  const itemEl = document.createElement("div");
  itemEl.className = "grid-stack-item";
  itemEl.setAttribute("gs-id", widget.id);

  const contentEl = document.createElement("div");
  contentEl.className = "grid-stack-item-content";
  const shell = buildWidgetDOM(widget);
  contentEl.appendChild(shell);
  itemEl.appendChild(contentEl);

  const prevSyncing = state.syncingGrid;
  state.syncingGrid = true;
  // GridStack v11+ removed addWidget(el, opts); makeWidget(el, opts) preserves x/y/w/h and min/max constraints.
  state.grid.makeWidget(itemEl, {
    id: widget.id,
    x: widget.col,
    y: widget.row,
    w: widget.colSpan,
    h: widget.rowSpan,
    minW: entry?.minColSpan ?? 1,
    maxW: entry?.maxColSpan ?? GRID_COLUMNS,
    minH: entry?.minRowSpan ?? 1,
    maxH: Math.min(entry?.maxRowSpan ?? GRID_ROWS, GRID_ROWS),
  });
  state.syncingGrid = prevSyncing;

  if (animatePop) {
    animate(shell, { scale: [0.86, 1.03, 1], opacity: [0, 1] }, { type: "spring", stiffness: 420, damping: 26 });
  }
}

function rebuildGridFromLayout() {
  initGridStack();
  const layout = activeLayout();
  if (!layout) return;

  applyWallpaperAndBackdrop(layout);
  document.body.classList.toggle("is-editing", state.isEditing);
  editPillBarEl.classList.toggle("hidden", !state.isEditing);
  renderEditingControls();

  state.syncingGrid = true;
  // IMPORTANT: removeAll MUST run outside batchUpdate(), otherwise GridStack v14 skips
  // _notify(removedNodes) and leaks prior .grid-stack-item DOM elements underneath new ones.
  state.grid.removeAll(true, false);
  for (const stale of desktopGridEl.querySelectorAll(".grid-stack-item")) {
    stale.remove();
  }
  state.grid.setStatic(!state.isEditing);
  updateResponsiveGridMetrics();
  state.grid.batchUpdate();
  for (const widget of layout.widgets) {
    if (!state.catalogByType.has(widget.type) && !state.isEditing) continue;
    mountSingleWidgetInGrid(widget, false);
  }
  state.grid.batchUpdate(false);
  state.syncingGrid = false;
  updateLiveClocks();
  renderDock();
  scheduleLiveWidgetsSync();
  // Re-sync live overlay coordinates once the edit-mode scale transition settles.
  setTimeout(scheduleLiveWidgetsSync, 320);
}

function deleteWidgetById(widgetId) {
  if (!state.isEditing || !state.draftLayout) return;
  closePopovers();
  if (state.grid) {
    const matchedNode = state.grid.engine.nodes.find((n) => (n.id || n.el?.getAttribute("gs-id")) === widgetId);
    const el = matchedNode?.el || desktopGridEl.querySelector(`.grid-stack-item[gs-id="${widgetId}"]`);
    if (el) {
      state.syncingGrid = true;
      state.grid.removeWidget(el, true, false);
      if (el.parentElement) el.remove();
      state.syncingGrid = false;
    }
  }
  const res = removeWidget(state.draftLayout, widgetId);
  state.draftLayout = res.layout;
  if (state.selectedWidgetId === widgetId) state.selectedWidgetId = null;
  renderGallery();
  scheduleLiveWidgetsSync();
  showToast("已移除组件（点击「完成」保存）");
}

/* ===========================================================================
   Floating macOS Dock
   =========================================================================== */
function setDockConfig(config) {
  if (!ensureDesktopEditingAllowed()) return false;
  if (state.managedDesktop) {
    if (!enterEditMode(false)) return false;
    state.dockConfig = saveDockConfig(config, null);
  } else {
    state.dockConfig = saveDockConfig(config);
  }
  return true;
}

function resetActiveDockConfig() {
  if (!ensureDesktopEditingAllowed()) return false;
  if (state.managedDesktop) return setDockConfig(createDefaultDockConfig());
  state.dockConfig = resetDockConfig();
  return true;
}

function renderDock() {
  dockEl.textContent = "";
  dockEl.classList.remove("dock-size-compact", "dock-size-normal", "dock-size-large");
  dockEl.classList.add(`dock-size-${state.dockConfig.size}`);

  const visibleApps = resolveDockApps(state.apps, state.dockConfig);
  dockEl.classList.toggle("hidden", visibleApps.length === 0 && !state.dockConfig.showQuickActions);

  for (const app of visibleApps) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "dock-item";
    btn.dataset.dockAppId = app.id;
    btn.setAttribute("aria-label", app.name);
    const img = document.createElement("img");
    img.src = app.iconUrl;
    img.alt = app.name;
    img.draggable = false;
    const tip = document.createElement("span");
    tip.className = "dock-tooltip";
    tip.textContent = app.name;
    btn.append(img, tip);
    btn.addEventListener("click", () => {
      animate(btn, { y: [0, -12, 0] }, { type: "spring", stiffness: 520, damping: 20 });
      openApp(app.id);
    });
    dockEl.appendChild(btn);
  }

  if (state.dockConfig.showQuickActions) {
    if (visibleApps.length > 0) {
      const sep = document.createElement("span");
      sep.className = "dock-sep";
      dockEl.appendChild(sep);
    }

    const editDockBtn = document.createElement("button");
    editDockBtn.type = "button";
    editDockBtn.className = `dock-item action${state.isEditing ? " active" : ""}`;
    editDockBtn.append(makeIcon(LayoutGrid, 20));
    const editTip = document.createElement("span");
    editTip.className = "dock-tooltip";
    editTip.textContent = state.isEditing ? "小组件库" : "编辑桌面";
    editDockBtn.setAttribute("aria-label", editTip.textContent);
    editDockBtn.appendChild(editTip);
    editDockBtn.addEventListener("click", () => {
      if (!state.isEditing) {
        enterEditMode(true);
      } else {
        toggleGallery();
      }
    });

    const wpDockBtn = document.createElement("button");
    wpDockBtn.type = "button";
    wpDockBtn.className = "dock-item action";
    wpDockBtn.append(makeIcon(ImageIcon, 20));
    const wpTip = document.createElement("span");
    wpTip.className = "dock-tooltip";
    wpTip.textContent = "壁纸与氛围";
    wpDockBtn.setAttribute("aria-label", wpTip.textContent);
    wpDockBtn.appendChild(wpTip);
    wpDockBtn.addEventListener("click", () => {
      if (!state.isEditing) enterEditMode(false);
      openWallpaperPopover();
    });

    const dockCfgBtn = document.createElement("button");
    dockCfgBtn.type = "button";
    dockCfgBtn.className = "dock-item action";
    dockCfgBtn.append(makeIcon(SlidersHorizontal, 19));
    const cfgTip = document.createElement("span");
    cfgTip.className = "dock-tooltip";
    cfgTip.textContent = "自定义程序坞";
    dockCfgBtn.setAttribute("aria-label", cfgTip.textContent);
    dockCfgBtn.appendChild(cfgTip);
    dockCfgBtn.addEventListener("click", () => {
      openDockConfigPopover();
    });

    const refreshDockBtn = document.createElement("button");
    refreshDockBtn.type = "button";
    refreshDockBtn.className = "dock-item action";
    refreshDockBtn.append(makeIcon(RefreshCw, 19));
    const refTip = document.createElement("span");
    refTip.className = "dock-tooltip";
    refTip.textContent = "刷新状态";
    refreshDockBtn.setAttribute("aria-label", refTip.textContent);
    refreshDockBtn.appendChild(refTip);
    refreshDockBtn.addEventListener("click", () => {
      refreshStatus();
      showToast("已刷新桌面状态与摘要");
    });

    if (state.allowDesktopEditing) dockEl.append(editDockBtn, wpDockBtn, dockCfgBtn);
    dockEl.appendChild(refreshDockBtn);
  }
}

function renderDockConfigPopover(focusAppId, focusAction) {
  for (const btn of dockSizeSegEl.querySelectorAll("[data-dock-size]")) {
    const selected = btn.dataset.dockSize === state.dockConfig.size;
    btn.classList.toggle("active", selected);
    btn.setAttribute("aria-pressed", String(selected));
  }
  chkDockQuickActionsEl.checked = state.dockConfig.showQuickActions;

  dockAppConfigListEl.textContent = "";
  const pinnedIds = materializePinnedIds(state.dockConfig, state.apps);
  const pinnedSet = new Set(pinnedIds);

  // Show pinned apps first in their custom order, followed by unpinned enabled apps
  const ordered = [
    ...pinnedIds.map((id) => state.appsById.get(id)).filter(Boolean),
    ...state.apps.filter((a) => !pinnedSet.has(a.id)),
  ];

  for (const app of ordered) {
    const isPinned = pinnedSet.has(app.id);
    const idx = pinnedIds.indexOf(app.id);

    const row = document.createElement("div");
    row.className = "dock-app-config-row";

    const left = document.createElement("label");
    left.className = "dock-app-config-left";
    const chk = document.createElement("input");
    chk.type = "checkbox";
    chk.checked = isPinned;
    chk.addEventListener("change", () => {
      if (!setDockConfig(toggleDockApp(state.dockConfig, app.id, state.apps))) return;
      renderDock();
      renderDockConfigPopover(app.id, "pin");
    });
    const img = document.createElement("img");
    img.src = app.iconUrl;
    img.alt = "";
    const nameSpan = document.createElement("span");
    nameSpan.textContent = app.name;
    left.append(chk, img, nameSpan);

    const btns = document.createElement("div");
    btns.className = "dock-app-config-btns";
    let nextFocus = chk;
    if (isPinned) {
      const upBtn = document.createElement("button");
      upBtn.type = "button";
      upBtn.className = "pill-btn sm ghost";
      upBtn.textContent = "↑";
      upBtn.title = "向左移动";
      upBtn.setAttribute("aria-label", `将${app.name}向左移动`);
      upBtn.disabled = idx <= 0;
      upBtn.addEventListener("click", () => {
        if (!setDockConfig(moveDockApp(state.dockConfig, app.id, -1, state.apps))) return;
        renderDock();
        renderDockConfigPopover(app.id, "left");
      });

      const downBtn = document.createElement("button");
      downBtn.type = "button";
      downBtn.className = "pill-btn sm ghost";
      downBtn.textContent = "↓";
      downBtn.title = "向右移动";
      downBtn.setAttribute("aria-label", `将${app.name}向右移动`);
      downBtn.disabled = idx < 0 || idx >= pinnedIds.length - 1;
      downBtn.addEventListener("click", () => {
        if (!setDockConfig(moveDockApp(state.dockConfig, app.id, 1, state.apps))) return;
        renderDock();
        renderDockConfigPopover(app.id, "right");
      });
      btns.append(upBtn, downBtn);
      if (focusAction === "left" && !upBtn.disabled) nextFocus = upBtn;
      if (focusAction === "right" && !downBtn.disabled) nextFocus = downBtn;
    }

    row.append(left, btns);
    dockAppConfigListEl.appendChild(row);
    if (app.id === focusAppId) nextFocus.focus();
  }
}

function openDockConfigPopover() {
  if (!ensureDesktopEditingAllowed()) return;
  if (state.managedDesktop && !enterEditMode(false)) return;
  closePopovers();
  renderDockConfigPopover();
  dockPopoverEl.classList.remove("hidden");
  dockSizeSegEl.querySelector(".active")?.focus();
  scheduleLiveWidgetsSync();
  animate(dockPopoverEl, { y: [10, 0], opacity: [0, 1] }, { type: "spring", stiffness: 420, damping: 28 });
}

/* ===========================================================================
   Bottom Slide-Up Widget Gallery (Click OR Drag directly onto Desktop!)
   =========================================================================== */
function buildGalleryItems() {
  const firstAppId = state.apps[0]?.id;
  const items = [];

  // Put interactive live desktop apps at the very front so users never confuse them with read-only summary cards!
  const sortedApps = [...state.apps].sort((a, b) => (a.id === "focus-timer" ? -1 : b.id === "focus-timer" ? 1 : 0));
  for (const app of sortedApps) {
    if (app.supportsDesktopWidget) {
      items.push({
        label: `${app.name} · 实时运行`,
        type: "live-app",
        colSpan: 5,
        rowSpan: 4,
        previewBig: "⚡ 桌面直接运行",
        previewSub: "完整交互 · 可一键全屏展开",
        settings: { appId: app.id, surface: "glass" },
      });
    }
  }

  items.push(
    {
      label: "透明大时钟",
      type: "clock",
      colSpan: 4,
      rowSpan: 2,
      previewBig: "16:20",
      previewSub: "无框悬浮在壁纸上",
      settings: { showGreeting: true, clockStyle: "digital", surface: "clear" },
    },
    {
      label: "指针表盘时钟",
      type: "clock",
      colSpan: 4,
      rowSpan: 2,
      previewBig: "◔ 16:20",
      previewSub: "毛玻璃经典表盘",
      settings: { showGreeting: true, clockStyle: "analog", surface: "glass" },
    },
    {
      label: "今日任务清单",
      type: "today-tasks",
      colSpan: 5,
      rowSpan: 4,
      previewBig: "☑ 2 项",
      previewSub: "桌面直接勾选完成",
      settings: { surface: "glass" },
    },
    {
      label: "学习工具箱",
      type: "app-shortcuts",
      colSpan: 5,
      rowSpan: 3,
      previewBig: `${state.apps.length} 应用`,
      previewSub: "全部已启用工具网格",
      settings: { mode: "all", surface: "glass" },
    }
  );

  for (const app of sortedApps) {
    const sum = state.appSummaries[app.id];
    items.push({
      label: `${app.name} · 精简摘要卡`,
      type: "app-summary",
      colSpan: 4,
      rowSpan: 2,
      previewBig: sum?.badge || app.name.slice(0, 4),
      previewSub: sum?.subtitle || "只读状态卡 · 点击打开全屏",
      settings: { appId: app.id, surface: "glass" },
    });
  }

  if (firstAppId) {
    items.push({
      label: "单应用快捷卡",
      type: "app-shortcuts",
      colSpan: 3,
      rowSpan: 2,
      previewBig: "快捷入口",
      previewSub: "绑定单个学习工具",
      settings: { mode: "single", appId: firstAppId, surface: "glass" },
    });
  }
  return items;
}

function renderGallery() {
  if (!state.draftLayout) return;
  galleryStripEl.textContent = "";
  const items = buildGalleryItems();

  const liveAppCount = state.draftLayout.widgets.filter((w) => w.type === "live-app").length;
  for (const item of items) {
    const entry = state.catalogByType.get(item.type);
    const singletonExists = entry && !entry.allowMultiple && state.draftLayout.widgets.some((w) => w.type === item.type);
    const liveLimitReached = item.type === "live-app" && liveAppCount >= 3;
    const exists = singletonExists || liveLimitReached;

    const card = document.createElement("div");
    card.className = `gallery-card${exists ? " disabled" : " gallery-draggable"}`;
    card.setAttribute("gs-w", String(item.colSpan));
    card.setAttribute("gs-h", String(item.rowSpan));
    card.dataset.gallerySpec = JSON.stringify(item);

    const preview = document.createElement("div");
    preview.className = "gallery-preview";
    const big = document.createElement("div");
    big.className = "gallery-preview-big";
    big.textContent = item.previewBig;
    const sub = document.createElement("div");
    sub.className = "gallery-preview-sub";
    sub.textContent = item.previewSub;
    preview.append(big, sub);

    const foot = document.createElement("div");
    foot.className = "gallery-foot";
    const name = document.createElement("span");
    name.className = "gallery-name";
    name.textContent = item.label;
    const tag = document.createElement("span");
    tag.className = "gallery-add-tag";
    tag.textContent = exists ? "已添加" : "+ 添加";
    foot.append(name, tag);

    card.append(preview, foot);
    if (!exists) {
      card.addEventListener("click", () => {
        const added = addWidget(state.draftLayout, item.type, state.catalogByType, item.settings);
        if (!added.ok) {
          showToast(`无法添加：${added.reason}`);
          return;
        }
        state.draftLayout = added.layout;
        const created = state.draftLayout.widgets.find((w) => w.id === added.widgetId);
        if (created) {
          state.selectedWidgetId = created.id;
          mountSingleWidgetInGrid(created, true);
          syncDraftCoordsFromGrid();
        }
        renderGallery();
        showToast(`已添加「${item.label}」`);
      });
    }
    galleryStripEl.appendChild(card);
  }

  if (state.isEditing) {
    const draggableEls = Array.from(galleryStripEl.querySelectorAll(".gallery-draggable"));
    const dragWidgets = draggableEls.map((el) => ({
      w: Number(el.getAttribute("gs-w")) || 4,
      h: Number(el.getAttribute("gs-h")) || 2,
    }));
    GridStack.setupDragIn(draggableEls, { appendTo: "body", helper: "clone" }, dragWidgets);
  }
}

function setGalleryOpen(open) {
  state.isGalleryOpen = open;
  document.body.classList.toggle("gallery-open", open);
  if (open) {
    renderGallery();
    widgetGalleryEl.classList.remove("hidden");
    animate(widgetGalleryEl, { y: [110, 0], opacity: [0, 1] }, { type: "spring", stiffness: 380, damping: 30 });
  } else {
    widgetGalleryEl.classList.add("hidden");
  }
}

function toggleGallery() {
  setGalleryOpen(!state.isGalleryOpen);
}

/* ===========================================================================
   Floating Widget Inspector & Wallpaper Popover & Context Menu
   =========================================================================== */
function closePopovers() {
  inspectorPopoverEl.classList.add("hidden");
  wallpaperPopoverEl.classList.add("hidden");
  layoutsPopoverEl.classList.add("hidden");
  dockPopoverEl.classList.add("hidden");
  contextMenuEl.classList.add("hidden");
  scheduleLiveWidgetsSync();
}

function positionPopoverNear(el, anchorRect) {
  const width = 288;
  const margin = 12;
  let left = anchorRect.right + 8;
  if (left + width > window.innerWidth - margin) {
    left = Math.max(margin, anchorRect.left - width - 8);
  }
  const top = Math.max(46, Math.min(window.innerHeight - 320, anchorRect.top));
  el.style.left = `${left}px`;
  el.style.top = `${top}px`;
}

function updateWidgetSetting(widgetId, patch, immediateSave = false) {
  if (!ensureDesktopEditingAllowed()) return;
  if (state.managedDesktop && !enterEditMode(false)) return;
  const targetLayout = state.isEditing ? state.draftLayout : state.savedLayout;
  if (!targetLayout) return;
  const widget = targetLayout.widgets.find((w) => w.id === widgetId);
  if (!widget) return;
  widget.settings = { ...(widget.settings || {}), ...patch };
  renderWidgetContentsInPlace();
  if (immediateSave && !state.isEditing) {
    callBridge("launcher.saveDesktop", { layout: state.savedLayout })
      .then((res) => {
        if (res?.layout) state.savedLayout = res.layout;
      })
      .catch((err) => {
        showToast(`保存组件设置失败：${err.code ?? "ERR"} (${err.message})`);
      });
  }
}

function switchAppWidgetMode(widgetId, targetType) {
  if (!ensureDesktopEditingAllowed()) return;
  if (state.managedDesktop && !enterEditMode(false)) return;
  const targetLayout = state.isEditing ? state.draftLayout : state.savedLayout;
  if (!targetLayout) return;
  const widget = targetLayout.widgets.find((w) => w.id === widgetId);
  if (!widget || widget.type === targetType) return;
  if (targetType === "live-app") {
    const liveCount = targetLayout.widgets.filter((w) => w.type === "live-app").length;
    if (liveCount >= 3) {
      showToast("桌面最多同时运行 3 个实时交互应用");
      return;
    }
  }
  const candidate = { ...widget, type: targetType };
  const targetEntry = state.catalogByType.get(targetType);
  if (targetEntry) {
    candidate.colSpan = Math.min(targetEntry.maxColSpan, Math.max(targetEntry.minColSpan, widget.colSpan));
    candidate.rowSpan = Math.min(targetEntry.maxRowSpan, Math.max(targetEntry.minRowSpan, widget.rowSpan));
    candidate.col = Math.min(widget.col, GRID_COLUMNS - candidate.colSpan);
    candidate.row = Math.min(widget.row, GRID_ROWS - candidate.rowSpan);
  }
  if (!canPlaceWidget(targetLayout, candidate, state.catalogByType)) {
    const others = { ...targetLayout, widgets: targetLayout.widgets.filter((item) => item.id !== widgetId) };
    const slot = findFirstFreeSlot(others, candidate.colSpan, candidate.rowSpan);
    if (!slot) {
      showToast("桌面没有足够的空间切换组件形态");
      return;
    }
    Object.assign(candidate, slot);
  }
  Object.assign(widget, candidate);
  closePopovers();
  rebuildGridFromLayout();
  if (state.isEditing) {
    syncDraftCoordsFromGrid();
    renderGallery();
    showToast(targetType === "live-app" ? "已切换为桌面实时运行窗口（点击「完成」保存）" : "已切换为精简摘要卡（点击「完成」保存）");
  } else {
    callBridge("launcher.saveDesktop", { layout: state.savedLayout })
      .then((res) => {
        if (res?.layout) state.savedLayout = res.layout;
        showToast(targetType === "live-app" ? "已切换为桌面实时运行窗口" : "已切换为精简摘要卡");
      })
      .catch((err) => {
        showToast(`切换展示形态失败：${err.code ?? "ERR"} (${err.message})`);
      });
  }
}

function openInspectorForWidget(widgetId, anchorRect) {
  if (!ensureDesktopEditingAllowed()) return;
  closePopovers();
  const layout = activeLayout();
  const widget = layout?.widgets.find((w) => w.id === widgetId);
  if (!widget) return;

  const entry = state.catalogByType.get(widget.type);
  inspectorPopoverEl.textContent = "";

  const head = document.createElement("div");
  head.className = "pop-head";
  const title = document.createElement("strong");
  title.textContent = `${entry?.name || widget.type} · 外观与设置`;
  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "icon-circle-btn";
  closeBtn.appendChild(makeIcon(X, 14));
  closeBtn.addEventListener("click", closePopovers);
  head.append(title, closeBtn);
  inspectorPopoverEl.appendChild(head);

  // 0. Quick mode switch between live-app and app-summary for apps supporting desktop widgets
  if (widget.type === "app-summary" || widget.type === "live-app") {
    const boundApp = widget.settings?.appId ? state.appsById.get(widget.settings.appId) : null;
    if (boundApp?.supportsDesktopWidget) {
      const modeBlock = document.createElement("div");
      const modeLabel = document.createElement("div");
      modeLabel.className = "pop-label";
      modeLabel.textContent = "桌面展示形态";
      const modeSeg = document.createElement("div");
      modeSeg.className = "segmented";
      for (const [val, text] of [
        ["live-app", "⚡ 实时运行"],
        ["app-summary", "精简摘要卡"],
      ]) {
        const b = document.createElement("button");
        b.type = "button";
        b.className = `seg-btn${widget.type === val ? " active" : ""}`;
        b.textContent = text;
        b.addEventListener("click", () => switchAppWidgetMode(widgetId, val));
        modeSeg.appendChild(b);
      }
      modeBlock.append(modeLabel, modeSeg);
      inspectorPopoverEl.appendChild(modeBlock);
    }
  }

  // 1. Surface material selector (Glass / Paper / Clear)
  const surfBlock = document.createElement("div");
  const surfLabel = document.createElement("div");
  surfLabel.className = "pop-label";
  surfLabel.textContent = "卡片材质风格";
  const surfSeg = document.createElement("div");
  surfSeg.className = "segmented";
  const curSurface = widget.settings?.surface || (widget.type === "clock" ? "clear" : "glass");
  for (const [val, text] of [
    ["glass", "毛玻璃"],
    ["paper", "暖白纸面"],
    ["clear", "无框悬浮"],
  ]) {
    const b = document.createElement("button");
    b.type = "button";
    b.className = `seg-btn${curSurface === val ? " active" : ""}`;
    b.textContent = text;
    b.addEventListener("click", () => {
      updateWidgetSetting(widgetId, { surface: val }, !state.isEditing);
      openInspectorForWidget(widgetId, anchorRect);
    });
    surfSeg.appendChild(b);
  }
  surfBlock.append(surfLabel, surfSeg);
  inspectorPopoverEl.appendChild(surfBlock);

  // 2. Clock style selector
  if (widget.type === "clock") {
    const clkBlock = document.createElement("div");
    const clkLabel = document.createElement("div");
    clkLabel.className = "pop-label";
    clkLabel.textContent = "时钟样式";
    const clkSeg = document.createElement("div");
    clkSeg.className = "segmented";
    const curStyle = widget.settings?.clockStyle || "digital";
    for (const [val, text] of [
      ["digital", "数字大钟"],
      ["analog", "指针表盘"],
      ["minimal", "极简透明"],
    ]) {
      const b = document.createElement("button");
      b.type = "button";
      b.className = `seg-btn${curStyle === val ? " active" : ""}`;
      b.textContent = text;
      b.addEventListener("click", () => {
        updateWidgetSetting(widgetId, { clockStyle: val }, !state.isEditing);
        openInspectorForWidget(widgetId, anchorRect);
      });
      clkSeg.appendChild(b);
    }
    clkBlock.append(clkLabel, clkSeg);
    inspectorPopoverEl.appendChild(clkBlock);
  }

  // 3. App selector for app-summary, live-app, or single app-shortcuts
  if (
    widget.type === "app-summary" ||
    widget.type === "live-app" ||
    (widget.type === "app-shortcuts" && widget.settings?.mode === "single")
  ) {
    const appBlock = document.createElement("div");
    const appLabel = document.createElement("div");
    appLabel.className = "pop-label";
    appLabel.textContent = "绑定学习应用";
    const sel = document.createElement("select");
    sel.className = "pop-select";
    const candidates = widget.type === "live-app" ? state.apps.filter((a) => a.supportsDesktopWidget) : state.apps;
    for (const app of candidates) {
      const opt = document.createElement("option");
      opt.value = app.id;
      opt.textContent = app.name;
      sel.appendChild(opt);
    }
    sel.value = widget.settings?.appId || candidates[0]?.id || "";
    sel.addEventListener("change", () => {
      updateWidgetSetting(widgetId, { appId: sel.value }, !state.isEditing);
    });
    appBlock.append(appLabel, sel);
    inspectorPopoverEl.appendChild(appBlock);
  }

  // 4. Quick preset sizes (edit mode)
  if (state.isEditing && entry?.allowedSizes?.length > 1) {
    const szBlock = document.createElement("div");
    const szLabel = document.createElement("div");
    szLabel.className = "pop-label";
    szLabel.textContent = "快捷尺寸（也可直接拖卡片右下角自由缩放）";
    const szSeg = document.createElement("div");
    szSeg.className = "segmented";
    const labels = ["小", "中", "大"];
    entry.allowedSizes.slice(0, 3).forEach((sz, idx) => {
      const b = document.createElement("button");
      b.type = "button";
      const isCur = widget.colSpan === sz.colSpan && widget.rowSpan === sz.rowSpan;
      b.className = `seg-btn${isCur ? " active" : ""}`;
      b.textContent = `${labels[idx] || ""} ${sz.colSpan}×${sz.rowSpan}`;
      b.addEventListener("click", () => {
        const el = desktopGridEl.querySelector(`.grid-stack-item[gs-id="${widgetId}"]`);
        if (el && state.grid) {
          state.grid.update(el, { w: sz.colSpan, h: sz.rowSpan });
          syncDraftCoordsFromGrid();
          renderWidgetContentsInPlace();
          openInspectorForWidget(widgetId, anchorRect);
        }
      });
      szSeg.appendChild(b);
    });
    szBlock.append(szLabel, szSeg);
    inspectorPopoverEl.appendChild(szBlock);
  }

  if (state.isEditing) {
    const div = document.createElement("div");
    div.className = "pop-divider";
    const del = document.createElement("button");
    del.type = "button";
    del.className = "pill-btn full";
    del.style.color = "var(--rust)";
    del.append(makeIcon(Trash2, 13), document.createTextNode(" 移除此组件"));
    del.addEventListener("click", () => deleteWidgetById(widgetId));
    inspectorPopoverEl.append(div, del);
  }

  positionPopoverNear(inspectorPopoverEl, anchorRect);
  inspectorPopoverEl.classList.remove("hidden");
  scheduleLiveWidgetsSync();
  animate(inspectorPopoverEl, { scale: [0.92, 1], opacity: [0, 1] }, { type: "spring", stiffness: 460, damping: 28 });
}

function openWallpaperPopover() {
  if (!enterEditMode(false)) return;
  closePopovers();
  const layout = activeLayout();
  if (!layout) return;
  wallpaperPresetGridEl.textContent = "";
  const curWp = layout.wallpaper;

  for (const preset of state.presets) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = `preset-btn${curWp?.kind === "preset" && curWp.id === preset.id ? " active" : ""}`;
    const sw = document.createElement("div");
    sw.className = `preset-swatch swatch-${preset.id}`;
    const name = document.createElement("span");
    name.className = "preset-title";
    name.textContent = preset.name;
    btn.append(sw, name);
    btn.addEventListener("click", () => {
      if (!state.isEditing) enterEditMode(false);
      state.draftLayout.wallpaper = { kind: "preset", id: preset.id };
      applyWallpaperAndBackdrop(state.draftLayout);
      openWallpaperPopover();
    });
    wallpaperPresetGridEl.appendChild(btn);
  }

  wallpaperPopoverEl.classList.remove("hidden");
  scheduleLiveWidgetsSync();
  animate(wallpaperPopoverEl, { y: [-8, 0], opacity: [0, 1], scale: [0.96, 1] }, { type: "spring", stiffness: 440, damping: 28 });
}

function showContextMenu(x, y, items) {
  closePopovers();
  contextMenuEl.textContent = "";
  for (const item of items) {
    if (item === "sep") {
      const sep = document.createElement("div");
      sep.className = "ctx-sep";
      contextMenuEl.appendChild(sep);
      continue;
    }
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = `ctx-item${item.danger ? " danger" : ""}`;
    if (item.icon) btn.appendChild(makeIcon(item.icon, 14));
    btn.appendChild(document.createTextNode(item.label));
    btn.addEventListener("click", () => {
      closePopovers();
      item.action();
    });
    contextMenuEl.appendChild(btn);
  }
  contextMenuEl.classList.remove("hidden");
  const menuW = contextMenuEl.offsetWidth || 204;
  const menuH = contextMenuEl.offsetHeight || 220;
  const left = Math.min(window.innerWidth - menuW - 8, Math.max(8, x));
  const top = Math.min(window.innerHeight - menuH - 8, Math.max(44, y));
  contextMenuEl.style.left = `${left}px`;
  contextMenuEl.style.top = `${top}px`;
  scheduleLiveWidgetsSync();
  animate(contextMenuEl, { scale: [0.94, 1], opacity: [0, 1] }, { duration: 0.14 });
}

function openWidgetContextMenu(widgetId, x, y) {
  const anchor = { left: x, right: x, top: y, bottom: y };
  const items = [
    {
      label: "外观与属性设置…",
      icon: SlidersHorizontal,
      action: () => openInspectorForWidget(widgetId, anchor),
    },
  ];
  if (!state.isEditing) {
    items.push({
      label: "进入编辑桌面",
      icon: LayoutGrid,
      action: () => enterEditMode(false),
    });
  } else {
    items.push("sep", {
      label: "移除此组件",
      icon: Trash2,
      danger: true,
      action: () => deleteWidgetById(widgetId),
    });
  }
  showContextMenu(x, y, items);
}

desktopStageEl.addEventListener("contextmenu", (e) => {
  if (e.target.closest(".widget-shell")) return;
  e.preventDefault();
  showContextMenu(e.clientX, e.clientY, [
    {
      label: state.isEditing ? "完成并保存布局" : "编辑学习桌面",
      icon: LayoutGrid,
      action: () => (state.isEditing ? saveEditMode() : enterEditMode(false)),
    },
    {
      label: "添加桌面小组件…",
      icon: Plus,
      action: () => {
        if (!state.isEditing) enterEditMode(true);
        else setGalleryOpen(true);
      },
    },
    {
      label: "更换壁纸与桌面氛围…",
      icon: ImageIcon,
      action: () => {
        if (!state.isEditing) enterEditMode(false);
        openWallpaperPopover();
      },
    },
    {
      label: "桌面布局方案与自定义保存…",
      icon: LayoutGrid,
      action: () => {
        if (!state.isEditing) enterEditMode(false);
        openLayoutsPopover();
      },
    },
    {
      label: "自定义程序坞（Dock）…",
      icon: SlidersHorizontal,
      action: () => openDockConfigPopover(),
    },
    "sep",
    {
      label: "刷新桌面状态",
      icon: RefreshCw,
      action: () => refreshStatus(),
    },
  ]);
});

// Dedicated native-style context menu for Dock icons & Dock background (no WebKit image menu!)
dockEl.addEventListener("contextmenu", (e) => {
  e.preventDefault();
  e.stopPropagation();
  const appBtn = e.target.closest("[data-dock-app-id]");
  if (appBtn) {
    const appId = appBtn.dataset.dockAppId;
    const app = state.appsById.get(appId);
    const pinnedIds = materializePinnedIds(state.dockConfig, state.apps);
    const idx = pinnedIds.indexOf(appId);
    const items = [
      {
        label: `打开「${app?.name || appId}」`,
        icon: Maximize2,
        action: () => openApp(appId),
      },
    ];
    if (idx > 0) {
      items.push({
        label: "向左移动",
        icon: Minus,
        action: () => {
          if (!setDockConfig(moveDockApp(state.dockConfig, appId, -1, state.apps))) return;
          renderDock();
        },
      });
    }
    if (idx >= 0 && idx < pinnedIds.length - 1) {
      items.push({
        label: "向右移动",
        icon: Plus,
        action: () => {
          if (!setDockConfig(moveDockApp(state.dockConfig, appId, 1, state.apps))) return;
          renderDock();
        },
      });
    }
    items.push(
      "sep",
      {
        label: "从程序坞移除",
        icon: Trash2,
        danger: true,
        action: () => {
          if (!setDockConfig(toggleDockApp(state.dockConfig, appId, state.apps))) return;
          renderDock();
          showToast(`已将「${app?.name || appId}」从程序坞移除`);
        },
      },
      {
        label: "自定义程序坞…",
        icon: SlidersHorizontal,
        action: () => openDockConfigPopover(),
      }
    );
    showContextMenu(e.clientX, e.clientY, items);
    return;
  }

  showContextMenu(e.clientX, e.clientY, [
    {
      label: "自定义程序坞（Dock）…",
      icon: SlidersHorizontal,
      action: () => openDockConfigPopover(),
    },
    {
      label: "恢复默认程序坞",
      icon: RotateCcw,
      action: () => {
        if (!resetActiveDockConfig()) return;
        renderDock();
        showToast("已恢复默认程序坞");
      },
    },
  ]);
});

// Suppress WebKit's native browser context menu (Open Image in New Window / Copy Image / Look Up) everywhere outside text inputs
document.addEventListener("contextmenu", (e) => {
  if (e.target.closest("input, textarea, [contenteditable='true']")) return;
  e.preventDefault();
});

document.addEventListener("pointerdown", (e) => {
  if (
    !e.target.closest(
      "#inspector-popover, #wallpaper-popover, #layouts-popover, #dock-popover, #context-menu, .widget-badge-more, #btn-open-wallpaper, #btn-open-layouts, #btn-open-dock-config, .dock-item.action"
    )
  ) {
    closePopovers();
  }
});

/* ===========================================================================
   Edit Mode Lifecycle (Enter / Save / Cancel / Reset)
   =========================================================================== */
function renderEditingControls() {
  const canStartEditing = state.allowDesktopEditing && !state.isEditing;
  btnEditDesktopEl.classList.toggle("hidden", !canStartEditing);
  btnRestoreDeviceDraftEl.classList.toggle("hidden",
    !canStartEditing || !state.localDraft || state.localDraft.status === "queued");
  btnPickCustomWpEl.classList.toggle("hidden", state.managedDesktop);
}

function ensureDesktopEditingAllowed() {
  if (state.allowDesktopEditing) return true;
  showToast("家长已关闭桌面编辑");
  return false;
}

function enterEditMode(openGallery = false) {
  if (!state.savedLayout || !ensureDesktopEditingAllowed()) return false;
  if (!state.isEditing) {
    state.isEditing = true;
    state.editBaseETag = state.baseETag;
    state.draftLayout = cloneLayout(state.savedLayout);
    if (state.managedDesktop) {
      state.savedDockConfig = state.dockConfig;
      callBridge("launcher.setDesktopEditing", { editing: true, baseETag: state.editBaseETag })
        .catch((error) => {
          if (!state.isEditing) return;
          finishEditMode();
          scheduleDesktopRefresh();
          showToast(error.message);
        });
    }
    if (!state.draftLayout.wallpaperBackdrop) {
      state.draftLayout.wallpaperBackdrop = { scrimOpacity: 0.16, blurRadius: 0 };
    }
    state.stagedAssetIds = [];
    state.selectedWidgetId = state.draftLayout.widgets[0]?.id || null;
    dabingPet?.setEditingDesktop(true);
    rebuildGridFromLayout();
    animate(editPillBarEl, { y: [-12, 0], opacity: [0, 1] }, { type: "spring", stiffness: 420, damping: 28 });
  }
  if (openGallery) setGalleryOpen(true);
  return true;
}

function finishEditMode() {
  state.isEditing = false;
  state.editBaseETag = null;
  if (state.managedDesktop && state.savedDockConfig) state.dockConfig = state.savedDockConfig;
  state.draftLayout = null;
  state.selectedWidgetId = null;
  state.stagedAssetIds = [];
  closePopovers();
  setGalleryOpen(false);
  dabingPet?.setEditingDesktop(false);
  rebuildGridFromLayout();
}

async function cancelEditMode() {
  if (!state.isEditing || state.savingDesktop) return;
  const toDiscard = [...state.stagedAssetIds];
  finishEditMode();
  if (state.managedDesktop) {
    await callBridge("launcher.setDesktopEditing", { editing: false }).catch(() => {});
    scheduleDesktopRefresh();
  }
  if (toDiscard.length > 0) {
    await callBridge("launcher.discardStagedWallpapers", { assetIds: toDiscard }).catch(() => {});
  }
  showToast("已取消编辑并恢复原桌面");
}

function desktopEditPayload() {
  const payload = { layout: state.draftLayout };
  if (state.managedDesktop) {
    payload.dock = state.dockConfig;
    payload.baseETag = state.editBaseETag;
  }
  return payload;
}

async function saveEditMode() {
  if (!state.isEditing || !state.draftLayout || state.savingDesktop) return;
  syncDraftCoordsFromGrid();
  state.savingDesktop = true;
  try {
    const result = await callBridge("launcher.saveDesktop", desktopEditPayload());
    if (result.layout) state.savedLayout = result.layout;
    finishEditMode();
    if (state.managedDesktop) scheduleDesktopRefresh();
    showToast(result.queued ? "已保存本机草稿，联网后提交" : "桌面布局与氛围已保存");
  } catch (error) {
    if (state.managedDesktop && ["CONFLICT", "FORBIDDEN"].includes(error.code)) {
      finishEditMode();
      scheduleDesktopRefresh();
    }
    showToast(error.message || "桌面保存失败");
  } finally {
    state.savingDesktop = false;
  }
}

function renderMiniGridPreview(widgets) {
  const mini = document.createElement("div");
  mini.className = "layout-mini-grid";
  const maxRow = Math.max(6, ...widgets.map((w) => (w.row || 0) + (w.rowSpan || 2)));
  for (const w of widgets) {
    const blk = document.createElement("div");
    blk.className = `layout-mini-block${w.type === "live-app" ? " live" : ""}`;
    blk.style.left = `${(w.col / GRID_COLUMNS) * 100}%`;
    blk.style.top = `${(w.row / maxRow) * 100}%`;
    blk.style.width = `calc(${(w.colSpan / GRID_COLUMNS) * 100}% - 2px)`;
    blk.style.height = `calc(${(w.rowSpan / maxRow) * 100}% - 2px)`;
    blk.style.margin = "1px";
    mini.appendChild(blk);
  }
  return mini;
}

function applyDraftLayoutSnapshot(nextLayout, toastText) {
  if (!enterEditMode(false)) return;
  const fitted = fitLayoutToGrid(cloneLayout(nextLayout), state.catalogByType);
  state.draftLayout = fitted.layout;
  if (!state.draftLayout.columns) state.draftLayout.columns = GRID_COLUMNS;
  if (!state.draftLayout.wallpaperBackdrop) {
    state.draftLayout.wallpaperBackdrop = { scrimOpacity: 0.16, blurRadius: 0 };
  }
  rebuildGridFromLayout();
  if (state.isGalleryOpen) renderGallery();
  showToast(fitted.removed ? `${toastText}，${fitted.removed} 个组件因空间不足未放入` : toastText);
}

function renderLayoutsPopover() {
  layoutPresetGridEl.textContent = "";
  for (const preset of BUILTIN_LAYOUT_PRESETS) {
    const previewWidgets = preset.buildWidgets(state.apps);
    const card = document.createElement("button");
    card.type = "button";
    card.className = "layout-preset-card";
    const nameEl = document.createElement("div");
    nameEl.className = "layout-preset-name";
    nameEl.textContent = preset.name;
    const descEl = document.createElement("div");
    descEl.className = "layout-preset-desc";
    descEl.textContent = preset.tagline;
    card.append(renderMiniGridPreview(previewWidgets), nameEl, descEl);
    card.addEventListener("click", () => {
      const next = buildPresetLayout(preset.id, state.apps, activeLayout());
      applyDraftLayoutSnapshot(next, `已应用「${preset.name}」布局（点击「完成」保存）`);
      closePopovers();
    });
    layoutPresetGridEl.appendChild(card);
  }

  customLayoutListEl.textContent = "";
  const slots = loadCustomLayoutSlots();
  if (slots.length === 0) {
    const empty = document.createElement("div");
    empty.className = "custom-layout-empty";
    empty.textContent = "还没有保存过自定义布局。排好组件后，在上方起个名字点「保存当前」即可随时切换！";
    customLayoutListEl.appendChild(empty);
    return;
  }

  for (const slot of slots) {
    const row = document.createElement("div");
    row.className = "custom-layout-row";

    const meta = document.createElement("div");
    meta.className = "custom-layout-meta";
    const title = document.createElement("strong");
    title.textContent = slot.name;
    const sub = document.createElement("span");
    const dt = new Date(slot.updatedAtMs || Date.now());
    const dateStr = `${dt.getMonth() + 1}/${dt.getDate()} ${String(dt.getHours()).padStart(2, "0")}:${String(dt.getMinutes()).padStart(2, "0")}`;
    sub.textContent = `${slot.layout.widgets.length} 个组件 · 保存于 ${dateStr}`;
    meta.append(title, sub);

    const actions = document.createElement("div");
    actions.className = "custom-layout-actions";

    const btnApply = document.createElement("button");
    btnApply.type = "button";
    btnApply.className = "pill-btn sm accent";
    btnApply.textContent = "应用";
    btnApply.addEventListener("click", () => {
      applyDraftLayoutSnapshot(slot.layout, `已载入自定义布局「${slot.name}」（点击「完成」保存）`);
      closePopovers();
    });

    const btnDel = document.createElement("button");
    btnDel.type = "button";
    btnDel.className = "pill-btn sm ghost";
    btnDel.textContent = "删除";
    btnDel.addEventListener("click", () => {
      deleteCustomLayoutSlot(slot.id);
      renderLayoutsPopover();
      showToast(`已删除自定义布局「${slot.name}」`);
    });

    actions.append(btnApply, btnDel);
    row.append(meta, actions);
    customLayoutListEl.appendChild(row);
  }
}

function openLayoutsPopover() {
  if (!ensureDesktopEditingAllowed()) return;
  closePopovers();
  renderLayoutsPopover();
  layoutsPopoverEl.classList.remove("hidden");
  scheduleLiveWidgetsSync();
  animate(layoutsPopoverEl, { y: [-8, 0], opacity: [0, 1] }, { type: "spring", stiffness: 420, damping: 28 });
}

function handleSaveCurrentAsCustomLayout() {
  if (!enterEditMode(false)) return;
  syncDraftCoordsFromGrid();
  const layoutToSave = activeLayout();
  if (!layoutToSave) return;
  const rawName = inputCustomLayoutNameEl.value.trim();
  const name = rawName || `我的桌面 ${loadCustomLayoutSlots().length + 1}`;
  try {
    saveCustomLayoutSlot({ name, layout: layoutToSave });
    inputCustomLayoutNameEl.value = "";
    renderLayoutsPopover();
    showToast(`已保存自定义布局「${name}」`);
  } catch (err) {
    showToast(err?.message || "保存自定义布局失败");
  }
}

/* ===========================================================================
   Backdrop Sliders & Custom Wallpaper Import
   =========================================================================== */
function handleBackdropSliderChange() {
  if (!enterEditMode(false)) return;
  state.draftLayout.wallpaperBackdrop = {
    scrimOpacity: Number(sliderScrimEl.value) / 100,
    blurRadius: Number(sliderBlurEl.value),
  };
  applyWallpaperAndBackdrop(state.draftLayout);
}

sliderScrimEl.addEventListener("input", handleBackdropSliderChange);
sliderBlurEl.addEventListener("input", handleBackdropSliderChange);

btnPickCustomWpEl.addEventListener("click", async () => {
  if (!state.isEditing) enterEditMode(false);
  try {
    const res = await callBridge("launcher.pickWallpaper", {});
    if (res.cancelled || !res.asset) return;
    state.stagedAssetIds.push(res.asset.id);
    state.draftLayout.wallpaper = {
      kind: "custom",
      assetId: res.asset.id,
      ext: res.asset.ext,
      url: res.asset.url,
    };
    applyWallpaperAndBackdrop(state.draftLayout);
    showToast(`已加载壁纸预览 (${res.asset.width}×${res.asset.height})`);
  } catch (err) {
    showToast(`导入壁纸失败：${err.code ?? "ERR"}`);
  }
});

/* ===========================================================================
   Keyboard Accessibility (Arrow move, [ ] resize, Delete remove, Esc cancel)
   =========================================================================== */
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    if (
      !inspectorPopoverEl.classList.contains("hidden") ||
      !wallpaperPopoverEl.classList.contains("hidden") ||
      !layoutsPopoverEl.classList.contains("hidden") ||
      !dockPopoverEl.classList.contains("hidden") ||
      !contextMenuEl.classList.contains("hidden")
    ) {
      closePopovers();
      return;
    }
    if (state.isGalleryOpen) {
      setGalleryOpen(false);
      return;
    }
    if (state.isEditing) {
      cancelEditMode();
    }
    return;
  }

  if (!state.isEditing || !state.draftLayout || !state.selectedWidgetId) return;
  if (e.target.closest("input, select")) return;
  const id = state.selectedWidgetId;

  const applyKeyMove = (dCol, dRow) => {
    e.preventDefault();
    syncDraftCoordsFromGrid();
    const res = moveWidget(state.draftLayout, id, dCol, dRow, state.catalogByType);
    if (res.ok) {
      state.draftLayout = res.layout;
      const w = state.draftLayout.widgets.find((x) => x.id === id);
      const el = desktopGridEl.querySelector(`.grid-stack-item[gs-id="${id}"]`);
      if (w && el) state.grid.update(el, { x: w.col, y: w.row });
    }
  };

  if (e.key === "ArrowLeft") applyKeyMove(-1, 0);
  else if (e.key === "ArrowRight") applyKeyMove(1, 0);
  else if (e.key === "ArrowUp") applyKeyMove(0, -1);
  else if (e.key === "ArrowDown") applyKeyMove(0, 1);
  else if (e.key === "[" || e.key === "]") {
    e.preventDefault();
    syncDraftCoordsFromGrid();
    const res = cycleWidgetSize(state.draftLayout, id, e.key === "]" ? 1 : -1, state.catalogByType);
    if (res.ok) {
      state.draftLayout = res.layout;
      const w = state.draftLayout.widgets.find((x) => x.id === id);
      const el = desktopGridEl.querySelector(`.grid-stack-item[gs-id="${id}"]`);
      if (w && el) {
        state.grid.update(el, { x: w.col, y: w.row, w: w.colSpan, h: w.rowSpan });
        renderWidgetContentsInPlace();
      }
    }
  } else if (e.key === "Delete" || e.key === "Backspace") {
    e.preventDefault();
    deleteWidgetById(id);
  }
});

/* ===========================================================================
   Bridge Boot & Refresh
   =========================================================================== */
async function loadDesktopConfig() {
  const data = await callBridge("launcher.getDesktop", {});
  if (state.isEditing && data.allowDesktopEditing === false) {
    if (!state.savingDesktop && state.editBaseETag && state.draftLayout) {
      syncDraftCoordsFromGrid();
      const draft = desktopEditPayload();
      callBridge("launcher.saveDesktop", draft).catch(() => {}).finally(scheduleDesktopRefresh);
    }
    finishEditMode();
    showToast("家长已关闭桌面编辑，草稿已保留");
  }
  const previousDraftStatus = state.localDraft?.status;
  state.managedDesktop = !!data.managed;
  state.allowDesktopEditing = data.allowDesktopEditing !== false;
  state.baseETag = data.baseETag ?? null;
  state.localDraft = data.localDraft ?? null;
  renderEditingControls();
  if (state.localDraft?.status === "conflict" && previousDraftStatus !== "conflict") {
    showToast("家长已发布新配置，本机草稿已保留");
  }
  state.savedDockConfig = state.managedDesktop && data.dock ? saveDockConfig(data.dock, null) : loadDockConfig();
  if (!state.isEditing) state.dockConfig = state.savedDockConfig;
  state.presets = data.presets || [];
  state.widgetCatalog = data.widgetCatalog || [];
  state.catalogByType = new Map(state.widgetCatalog.map((item) => [item.type, item]));
  const fitted = fitLayoutToGrid(data.layout, state.catalogByType);
  state.savedLayout = fitted.layout;
  if (data.recoveredFromCorruption && data.recoveryDiagnostic) {
    showRecoveryNotice(data.recoveryDiagnostic);
  } else if (fitted.removed) {
    showRecoveryNotice(`桌面已重排为 6 行，有 ${fitted.removed} 个组件因空间不足未放入。`);
  }
}

let desktopRefreshPending = false;
let desktopRefreshInFlight = false;

async function scheduleDesktopRefresh() {
  desktopRefreshPending = true;
  if (desktopRefreshInFlight) return;
  desktopRefreshInFlight = true;
  try {
    while (desktopRefreshPending) {
      desktopRefreshPending = false;
      await loadDesktopConfig();
      if (!state.isEditing) rebuildGridFromLayout();
    }
  } catch (error) {
    if (error.code !== "STALE_SESSION") showToast(error.message || "无法更新桌面配置");
  } finally {
    desktopRefreshInFlight = false;
  }
}

async function refreshStatus() {
  try {
    const status = await callBridge("launcher.getStatus", {});
    const conn = describeConnection(status);
    syncPillEl.className = conn.className.includes("offline") ? "status-chip offline" : "status-chip";
    syncLabelEl.textContent = conn.label;
    state.apps = status.apps || [];
    state.appsById = new Map(state.apps.map((a) => [a.id, a]));
    state.tasks = status.tasks || [];
    state.appSummaries = status.appSummaries || {};
    const focusSummary = state.appSummaries["focus-timer"];
    dabingPet?.setFocusActive(focusSummary?.clockAnchor?.mode === "countdown");
    if (status.petSync) {
      dabingPet?.applyOrchardSync(status.petSync);
    }
    state.diagnostics = status.diagnostics || [];

    if (!state.grid) {
      rebuildGridFromLayout();
    } else {
      renderWidgetContentsInPlace();
      renderDock();
    }
  } catch (err) {
    if (err.code === "STALE_SESSION") return;
    syncPillEl.className = "status-chip offline";
    syncLabelEl.textContent = `状态异常 (${err.code ?? "ERR"})`;
  }
}

btnEditDesktopEl.addEventListener("click", () => enterEditMode(false));
btnRestoreDeviceDraftEl.addEventListener("click", () => {
  if (!state.localDraft || !enterEditMode(false)) return;
  state.dockConfig = saveDockConfig(state.localDraft.dock, null);
  applyDraftLayoutSnapshot(state.localDraft.layout, "已恢复本机草稿，可继续编辑后保存");
});
btnToggleGalleryEl.addEventListener("click", toggleGallery);
btnOpenWallpaperEl.addEventListener("click", openWallpaperPopover);
btnOpenLayoutsEl.addEventListener("click", openLayoutsPopover);
btnOpenDockConfigEl.addEventListener("click", openDockConfigPopover);
btnSaveCustomLayoutEl.addEventListener("click", handleSaveCurrentAsCustomLayout);
inputCustomLayoutNameEl.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    e.preventDefault();
    handleSaveCurrentAsCustomLayout();
  }
});
dockSizeSegEl.addEventListener("click", (e) => {
  const btn = e.target.closest("[data-dock-size]");
  if (!btn) return;
  if (!setDockConfig({ ...state.dockConfig, size: btn.dataset.dockSize })) return;
  renderDock();
  renderDockConfigPopover();
});
chkDockQuickActionsEl.addEventListener("change", () => {
  if (!setDockConfig({ ...state.dockConfig, showQuickActions: chkDockQuickActionsEl.checked })) return;
  renderDock();
});
btnResetDockConfigEl.addEventListener("click", () => {
  if (!resetActiveDockConfig()) return;
  renderDock();
  renderDockConfigPopover();
  showToast("已恢复默认程序坞");
});
document.getElementById("btn-cancel-edit").addEventListener("click", cancelEditMode);
document.getElementById("btn-save-edit").addEventListener("click", saveEditMode);
document.getElementById("btn-close-gallery").addEventListener("click", () => setGalleryOpen(false));
document.getElementById("btn-close-wallpaper").addEventListener("click", closePopovers);
document.getElementById("btn-close-layouts").addEventListener("click", closePopovers);
document.getElementById("btn-close-dock-config").addEventListener("click", closePopovers);
document.getElementById("btn-dismiss-banner").addEventListener("click", () => recoveryBannerEl.classList.add("hidden"));

btnParentEl.addEventListener("click", async () => {
  try {
    await callBridge("launcher.requestParentUnlock", {});
  } catch (err) {
    showToast(`家长入口暂不可用：${err.code ?? err.message}`);
  }
});

document.addEventListener("visibilitychange", () => {
  if (!document.hidden) {
    updateLiveClocks();
    scheduleLiveWidgetsSync();
  }
});

desktopStageEl.addEventListener("scroll", scheduleLiveWidgetsSync, { passive: true });
window.addEventListener("resize", () => {
  updateResponsiveGridMetrics();
  scheduleLiveWidgetsSync();
});
if (typeof ResizeObserver !== "undefined") {
  const ro = new ResizeObserver(() => {
    updateResponsiveGridMetrics();
    scheduleLiveWidgetsSync();
  });
  ro.observe(desktopCanvasEl);
}

onHostLifecycleEvent((event) => {
  if (event?.type === "status.changed") {
    updateLiveClocks();
    refreshStatus();
  }
  if (event?.type === "desktop.changed") scheduleDesktopRefresh();
});

let dabingPet = null;

async function boot() {
  hydrateStaticIcons();
  updateLiveClocks();
  setInterval(updateLiveClocks, 1_000);

  const btnTogglePet = document.getElementById("btn-toggle-pet");
  dabingPet = initDabingDesktopPet({
    onVisibilityChange: (visible) => {
      if (btnTogglePet) {
        btnTogglePet.style.opacity = visible ? "1" : "0.62";
      }
    },
  });
  if (btnTogglePet) {
    btnTogglePet.style.opacity = dabingPet.isVisible() ? "1" : "0.62";
    btnTogglePet.addEventListener("click", () => {
      dabingPet?.toggleVisible();
    });
  }

  try {
    await callBridge("launcher.ready", {});
    await loadDesktopConfig();
    await refreshStatus();
  } catch (err) {
    showToast(`初始化失败：${err.code ?? err.message}`);
  }
}

boot();
