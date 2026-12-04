export const GRID_COLUMNS = 64;
export const GRID_ROWS = 40;
export const GRID_CELL_SIZE = 16;
export const MAX_GRID_CELLS = 512;
export const MAX_WIDGETS = 24;
export const MAX_LIVE_WIDGETS = 3;

export function computeDesktopGrid(width, height) {
  const cells = (span) => Math.min(MAX_GRID_CELLS, Math.max(1, Math.floor(span / GRID_CELL_SIZE)));
  return { columns: cells(width), rows: cells(height) };
}

export function cloneLayout(layout) {
  return JSON.parse(JSON.stringify(layout));
}

export function rectanglesOverlap(a, b) {
  const horizontal = a.col < b.col + b.colSpan && a.col + a.colSpan > b.col;
  const vertical = a.row < b.row + b.rowSpan && a.row + a.rowSpan > b.row;
  return horizontal && vertical;
}

export function hasCollision(widgets, candidate, ignoreId = null) {
  for (const other of widgets) {
    if (ignoreId && other.id === ignoreId) continue;
    if (rectanglesOverlap(candidate, other)) return true;
  }
  return false;
}

export function isWithinGridBounds(rect, columns = GRID_COLUMNS, rows = GRID_ROWS) {
  return (
    Number.isInteger(rect.col) &&
    Number.isInteger(rect.row) &&
    Number.isInteger(rect.colSpan) &&
    Number.isInteger(rect.rowSpan) &&
    rect.col >= 0 &&
    rect.row >= 0 &&
    rect.colSpan >= 1 &&
    rect.rowSpan >= 1 &&
    rect.col + rect.colSpan <= columns &&
    rect.row + rect.rowSpan <= rows
  );
}

export function isAllowedSize(type, colSpan, rowSpan, catalogByType) {
  const entry = catalogByType.get(type);
  if (!entry) {
    return colSpan >= 1 && colSpan <= GRID_COLUMNS && rowSpan >= 1 && rowSpan <= 8;
  }
  if (
    typeof entry.minColSpan === "number" &&
    typeof entry.maxColSpan === "number" &&
    typeof entry.minRowSpan === "number" &&
    typeof entry.maxRowSpan === "number"
  ) {
    return (
      colSpan >= entry.minColSpan &&
      colSpan <= entry.maxColSpan &&
      rowSpan >= entry.minRowSpan &&
      rowSpan <= entry.maxRowSpan
    );
  }
  return entry.allowedSizes.some((s) => s.colSpan === colSpan && s.rowSpan === rowSpan);
}

export function widgetPlacementConflict(layout, candidate, catalogByType, ignoreId = candidate.id) {
  const peers = layout.widgets.filter((widget) => widget.id !== ignoreId && widget.type === candidate.type);
  if (candidate.type === "live-app") {
    if (peers.some((widget) => widget.settings?.appId === candidate.settings?.appId)) return "APP_WIDGET_EXISTS";
    if (peers.length >= MAX_LIVE_WIDGETS) return "LIVE_WIDGET_LIMIT";
  }
  if (catalogByType.get(candidate.type)?.allowMultiple === false && peers.length) return "SINGLETON_EXISTS";
  return null;
}

export function canPlaceWidget(layout, candidate, catalogByType, ignoreId = candidate.id) {
  if (!isWithinGridBounds(candidate, layout.columns, layout.rows)) return false;
  if (!isAllowedSize(candidate.type, candidate.colSpan, candidate.rowSpan, catalogByType)) return false;
  if (widgetPlacementConflict(layout, candidate, catalogByType, ignoreId)) return false;
  return !hasCollision(layout.widgets, candidate, ignoreId);
}

export function findFirstFreeSlot(layout, colSpan, rowSpan) {
  const columns = layout.columns || GRID_COLUMNS;
  for (let row = 0; row <= (layout.rows ?? GRID_ROWS) - rowSpan; row++) {
    for (let col = 0; col <= columns - colSpan; col++) {
      const candidate = { col, row, colSpan, rowSpan };
      if (!hasCollision(layout.widgets, candidate, null)) {
        return { col, row };
      }
    }
  }
  return null;
}

export function fitLayoutToGrid(layout, catalogByType) {
  const fitted = { ...layout, widgets: [] };
  const displaced = [];
  const liveAppIds = new Set();
  const uniqueWidgets = layout.widgets.filter((widget) => {
    if (widget.type !== "live-app") return true;
    const appId = widget.settings?.appId;
    if (liveAppIds.has(appId)) return false;
    liveAppIds.add(appId);
    return true;
  });
  for (const widget of orderedForNarrowViewport(uniqueWidgets)) {
    if (canPlaceWidget(fitted, widget, catalogByType, null)) {
      fitted.widgets.push({ ...widget });
    } else {
      displaced.push(widget);
    }
  }

  for (const widget of displaced) {
    if (widgetPlacementConflict(fitted, widget, catalogByType, null)) continue;
    const { colSpan, rowSpan } = widget;
    const entry = catalogByType.get(widget.type);
    const sizes = [
      { colSpan, rowSpan: Math.min(rowSpan, fitted.rows ?? GRID_ROWS) },
      ...(entry?.allowedSizes ?? []),
      { colSpan: entry?.minColSpan ?? colSpan, rowSpan: entry?.minRowSpan ?? Math.min(rowSpan, fitted.rows ?? GRID_ROWS) },
    ];
    for (const size of sizes) {
      if (size.colSpan > colSpan || size.rowSpan > rowSpan) continue;
      if (!isAllowedSize(widget.type, size.colSpan, size.rowSpan, catalogByType)) continue;
      const slot = findFirstFreeSlot(fitted, size.colSpan, size.rowSpan);
      if (!slot) continue;
      fitted.widgets.push({ ...widget, ...size, ...slot });
      break;
    }
  }

  const byId = new Map(fitted.widgets.map((widget) => [widget.id, widget]));
  return {
    layout: { ...layout, widgets: layout.widgets.map(({ id }) => byId.get(id)).filter(Boolean) },
    removed: layout.widgets.length - fitted.widgets.length,
  };
}

export function placeWidgetAt(layout, widgetId, targetCol, targetRow, catalogByType) {
  const idx = layout.widgets.findIndex((w) => w.id === widgetId);
  if (idx < 0) return { ok: false, reason: "NOT_FOUND", layout };
  const current = layout.widgets[idx];
  const candidate = { ...current, col: targetCol, row: targetRow };
  if (!canPlaceWidget(layout, candidate, catalogByType, widgetId)) {
    return { ok: false, reason: "CONFLICT", layout };
  }
  const next = cloneLayout(layout);
  next.widgets[idx] = candidate;
  return { ok: true, layout: next };
}

export function moveWidget(layout, widgetId, dCol, dRow, catalogByType) {
  const current = layout.widgets.find((w) => w.id === widgetId);
  if (!current) return { ok: false, reason: "NOT_FOUND", layout };
  return placeWidgetAt(layout, widgetId, current.col + dCol, current.row + dRow, catalogByType);
}

export function resizeWidget(layout, widgetId, size, catalogByType) {
  const idx = layout.widgets.findIndex((w) => w.id === widgetId);
  if (idx < 0) return { ok: false, reason: "NOT_FOUND", layout };
  const current = layout.widgets[idx];
  const columns = layout.columns || GRID_COLUMNS;
  const clampedCol = Math.min(current.col, Math.max(0, columns - size.colSpan));
  const candidate = {
    ...current,
    col: clampedCol,
    colSpan: size.colSpan,
    rowSpan: size.rowSpan,
  };
  if (!canPlaceWidget(layout, candidate, catalogByType, widgetId)) {
    return { ok: false, reason: "CONFLICT", layout };
  }
  const next = cloneLayout(layout);
  next.widgets[idx] = candidate;
  return { ok: true, layout: next };
}

export function cycleWidgetSize(layout, widgetId, direction, catalogByType) {
  const current = layout.widgets.find((w) => w.id === widgetId);
  if (!current) return { ok: false, reason: "NOT_FOUND", layout };
  const entry = catalogByType.get(current.type);
  if (!entry || entry.allowedSizes.length < 2) {
    return { ok: false, reason: "NO_ALT_SIZE", layout };
  }
  const curIdx = entry.allowedSizes.findIndex(
    (s) => s.colSpan === current.colSpan && s.rowSpan === current.rowSpan
  );
  const start = curIdx >= 0 ? curIdx : 0;
  for (let step = 1; step < entry.allowedSizes.length; step++) {
    const nextIdx = (start + direction * step + entry.allowedSizes.length) % entry.allowedSizes.length;
    const attempt = resizeWidget(layout, widgetId, entry.allowedSizes[nextIdx], catalogByType);
    if (attempt.ok) return attempt;
  }
  return { ok: false, reason: "CONFLICT", layout };
}

export function addWidget(layout, type, catalogByType, settings = {}, idFactory = null) {
  const entry = catalogByType.get(type);
  if (!entry) return { ok: false, reason: "UNKNOWN_TYPE", layout };
  if (layout.widgets.length >= MAX_WIDGETS) return { ok: false, reason: "MAX_WIDGETS", layout };
  const conflict = widgetPlacementConflict(layout, { type, settings }, catalogByType, null);
  if (conflict) return { ok: false, reason: conflict, layout };
  const size = entry.defaultSize;
  const slot = findFirstFreeSlot(layout, size.colSpan, size.rowSpan);
  if (!slot) return { ok: false, reason: "NO_SPACE", layout };

  const id = idFactory ? idFactory() : `w-${type}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`;
  const next = cloneLayout(layout);
  next.widgets.push({
    id,
    type,
    col: slot.col,
    row: slot.row,
    colSpan: size.colSpan,
    rowSpan: size.rowSpan,
    settings: { ...settings },
  });
  return { ok: true, widgetId: id, layout: next };
}

export function removeWidget(layout, widgetId) {
  const next = cloneLayout(layout);
  const before = next.widgets.length;
  next.widgets = next.widgets.filter((w) => w.id !== widgetId);
  return { ok: next.widgets.length !== before, layout: next };
}

export function orderedForNarrowViewport(widgets) {
  return [...widgets].sort((a, b) => (a.row !== b.row ? a.row - b.row : a.col - b.col));
}

export function formatGreeting(hour) {
  if (hour < 6) return "夜深了，早点休息";
  if (hour < 11) return "早上好，开始今天的学习";
  if (hour < 13) return "中午好，劳逸结合";
  if (hour < 18) return "下午好，保持专注";
  return "晚上好，梳理今日收获";
}

export function formatClockSnapshot(date) {
  const hh = String(date.getHours()).padStart(2, "0");
  const mm = String(date.getMinutes()).padStart(2, "0");
  const weekdays = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"];
  const shortWeekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
  const dateText = `${date.getFullYear()} 年 ${date.getMonth() + 1} 月 ${date.getDate()} 日 · ${weekdays[date.getDay()]}`;
  const shortDateText = `${date.getMonth() + 1}月${date.getDate()}日 ${shortWeekdays[date.getDay()]}`;
  return {
    timeText: `${hh}:${mm}`,
    dateText,
    shortDateText,
    greeting: formatGreeting(date.getHours()),
  };
}

export function formatAnalogAngles(date) {
  const sec = date.getSeconds();
  const min = date.getMinutes() + sec / 60;
  const hour = (date.getHours() % 12) + min / 60;
  return {
    hourDeg: hour * 30,
    minuteDeg: min * 6,
    secondDeg: sec * 6,
  };
}

function formatDurationSeconds(totalSeconds) {
  const clamped = Math.max(0, Math.floor(totalSeconds));
  const hours = Math.floor(clamped / 3600);
  const mins = Math.floor((clamped % 3600) / 60);
  const secs = clamped % 60;
  const mm = String(mins).padStart(2, "0");
  const ss = String(secs).padStart(2, "0");
  if (hours > 0) {
    return `${hours}:${mm}:${ss}`;
  }
  return `${mm}:${ss}`;
}

export function formatClockAnchor(anchor, nowMs) {
  if (!anchor || typeof anchor.targetEpochMs !== "number" || !Number.isFinite(anchor.targetEpochMs)) {
    return null;
  }
  if (anchor.mode === "countdown") {
    const diffSec = Math.round((anchor.targetEpochMs - nowMs) / 1000);
    if (diffSec >= 0) {
      return {
        label: anchor.label || "剩余",
        text: formatDurationSeconds(diffSec),
        overtime: false,
      };
    }
    return {
      label: "已超时",
      text: `+${formatDurationSeconds(-diffSec)}`,
      overtime: true,
    };
  }
  if (anchor.mode === "countup") {
    const elapsedSec = Math.max(0, Math.floor((nowMs - anchor.targetEpochMs) / 1000));
    return {
      label: anchor.label || "已进行",
      text: formatDurationSeconds(elapsedSec),
      overtime: false,
    };
  }
  return null;
}
