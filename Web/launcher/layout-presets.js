import { GRID_COLUMNS, GRID_ROWS } from "./desktop-engine.js";

export const CUSTOM_LAYOUTS_STORAGE_KEY = "xiaoya_custom_desktop_layouts_v3";
export const MAX_CUSTOM_LAYOUT_SLOTS = 8;

function cloneObj(value) {
  return JSON.parse(JSON.stringify(value));
}

const clock = {
  id: "widget-clock-default", type: "clock", col: 0, row: 0, colSpan: 16, rowSpan: 8,
  settings: { showGreeting: true, clockStyle: "digital", surface: "clear" },
};
const timer = {
  id: "widget-timer-default", type: "timer", col: 17, row: 0, colSpan: 16, rowSpan: 10,
  settings: { surface: "glass" },
};

export const BUILTIN_LAYOUT_PRESETS = [
  { id: "balanced", name: "并排", tagline: "时钟和计时器横向排列", buildWidgets: () => cloneObj([clock, timer]) },
  {
    id: "focus-studio", name: "专注", tagline: "放大计时器",
    buildWidgets: () => cloneObj([clock, { ...timer, col: 17, colSpan: 24, rowSpan: 14 }]),
  },
  {
    id: "minimal", name: "纵向", tagline: "时钟在上，计时器在下",
    buildWidgets: () => cloneObj([clock, { ...timer, col: 0, row: 9 }]),
  },
];

export function buildPresetLayout(presetId, _apps, currentLayout) {
  const preset = BUILTIN_LAYOUT_PRESETS.find(({ id }) => id === presetId) || BUILTIN_LAYOUT_PRESETS[0];
  return {
    schemaVersion: 1,
    columns: GRID_COLUMNS,
    rows: GRID_ROWS,
    wallpaper: cloneObj(currentLayout?.wallpaper || { kind: "preset", id: "morning-paper" }),
    wallpaperBackdrop: cloneObj(currentLayout?.wallpaperBackdrop || { scrimOpacity: 0.16, blurRadius: 0 }),
    widgets: preset.buildWidgets(),
  };
}

export function loadCustomLayoutSlots(storage = typeof localStorage !== "undefined" ? localStorage : null) {
  if (!storage) return [];
  try {
    const raw = storage.getItem(CUSTOM_LAYOUTS_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter(
        (item) =>
          item &&
          typeof item.id === "string" &&
          typeof item.name === "string" &&
          item.layout &&
          Array.isArray(item.layout.widgets)
      )
      .slice(0, MAX_CUSTOM_LAYOUT_SLOTS);
  } catch {
    return [];
  }
}

export function saveCustomLayoutSlot(
  { name, layout },
  storage = typeof localStorage !== "undefined" ? localStorage : null
) {
  const cleanName = String(name || "").trim().slice(0, 24);
  if (!cleanName) {
    throw new Error("请先给自定义布局起个名字");
  }
  const existing = loadCustomLayoutSlots(storage);
  const now = Date.now();
  const cloned = cloneObj(layout);

  // Overwrite slot with the same name, otherwise prepend up to MAX_CUSTOM_LAYOUT_SLOTS
  const sameIdx = existing.findIndex((s) => s.name === cleanName);
  let savedSlot;
  let next;
  if (sameIdx >= 0) {
    savedSlot = { ...existing[sameIdx], name: cleanName, updatedAtMs: now, layout: cloned };
    next = [savedSlot, ...existing.filter((_, i) => i !== sameIdx)];
  } else {
    savedSlot = {
      id: `custom-${now.toString(36)}-${Math.random().toString(36).slice(2, 6)}`,
      name: cleanName,
      updatedAtMs: now,
      layout: cloned,
    };
    next = [savedSlot, ...existing].slice(0, MAX_CUSTOM_LAYOUT_SLOTS);
  }

  if (storage) {
    storage.setItem(CUSTOM_LAYOUTS_STORAGE_KEY, JSON.stringify(next));
  }
  return { slot: savedSlot, slots: next };
}

export function deleteCustomLayoutSlot(
  slotId,
  storage = typeof localStorage !== "undefined" ? localStorage : null
) {
  const next = loadCustomLayoutSlots(storage).filter((s) => s.id !== slotId);
  if (storage) {
    storage.setItem(CUSTOM_LAYOUTS_STORAGE_KEY, JSON.stringify(next));
  }
  return next;
}
