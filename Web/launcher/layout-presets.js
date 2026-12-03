/**
 * Built-in 12-column desktop layout presets and user-saved custom layout slots.
 * Every preset strictly adheres to DesktopCatalog widget types and bounds.
 */

export const CUSTOM_LAYOUTS_STORAGE_KEY = "xiaoya_custom_desktop_layouts_v1";
export const MAX_CUSTOM_LAYOUT_SLOTS = 8;

function cloneObj(value) {
  return JSON.parse(JSON.stringify(value));
}

function pickPrimaryLiveApp(apps) {
  return (
    apps.find((a) => a.id === "focus-timer" && a.supportsDesktopWidget) ||
    apps.find((a) => a.supportsDesktopWidget) ||
    null
  );
}

function pickSecondaryLiveApp(apps, primaryId) {
  return apps.find((a) => a.id !== primaryId && a.supportsDesktopWidget) || null;
}

function pickSecondaryApp(apps, primaryId) {
  return apps.find((a) => a.id !== primaryId) || apps[0] || null;
}

export const BUILTIN_LAYOUT_PRESETS = [
  {
    id: "balanced",
    name: "经典均衡",
    tagline: "左时钟任务 + 右实时应用，12 列满幅铺排",
    buildWidgets(apps = []) {
      const primaryLive = pickPrimaryLiveApp(apps);
      const secondary = pickSecondaryApp(apps, primaryLive?.id);
      const widgets = [
        {
          id: "widget-clock-balanced",
          type: "clock",
          col: 0,
          row: 0,
          colSpan: 5,
          rowSpan: 2,
          settings: { showGreeting: true, clockStyle: "digital", surface: "clear" },
        },
        {
          id: "widget-tasks-balanced",
          type: "today-tasks",
          col: 0,
          row: 2,
          colSpan: 5,
          rowSpan: 4,
          settings: { surface: "glass" },
        },
      ];
      if (primaryLive) {
        widgets.push({
          id: `widget-live-${primaryLive.id}`,
          type: "live-app",
          col: 5,
          row: 0,
          colSpan: 7,
          rowSpan: 4,
          settings: { appId: primaryLive.id, surface: "glass" },
        });
        if (secondary && secondary.id !== primaryLive.id) {
          widgets.push({
            id: `widget-summary-${secondary.id}`,
            type: "app-summary",
            col: 5,
            row: 4,
            colSpan: 4,
            rowSpan: 2,
            settings: { appId: secondary.id, surface: "glass" },
          });
          widgets.push({
            id: "widget-shortcuts-balanced",
            type: "app-shortcuts",
            col: 9,
            row: 4,
            colSpan: 3,
            rowSpan: 2,
            settings: { mode: "all", surface: "glass" },
          });
        } else {
          widgets.push({
            id: "widget-shortcuts-balanced",
            type: "app-shortcuts",
            col: 5,
            row: 4,
            colSpan: 7,
            rowSpan: 2,
            settings: { mode: "all", surface: "glass" },
          });
        }
      } else {
        widgets.push({
          id: "widget-shortcuts-balanced",
          type: "app-shortcuts",
          col: 5,
          row: 0,
          colSpan: 7,
          rowSpan: 4,
          settings: { mode: "all", surface: "glass" },
        });
      }
      return widgets;
    },
  },
  {
    id: "focus-studio",
    name: "专注沉浸",
    tagline: "左侧 8 列大画布实时专注，右侧时钟与任务",
    buildWidgets(apps = []) {
      const primaryLive = pickPrimaryLiveApp(apps);
      if (!primaryLive) {
        return [
          {
            id: "widget-tasks-focus",
            type: "today-tasks",
            col: 0,
            row: 0,
            colSpan: 8,
            rowSpan: 6,
            settings: { surface: "glass" },
          },
          {
            id: "widget-clock-focus",
            type: "clock",
            col: 8,
            row: 0,
            colSpan: 4,
            rowSpan: 2,
            settings: { showGreeting: true, clockStyle: "digital", surface: "paper" },
          },
          {
            id: "widget-shortcuts-focus",
            type: "app-shortcuts",
            col: 8,
            row: 2,
            colSpan: 4,
            rowSpan: 4,
            settings: { mode: "all", surface: "glass" },
          },
        ];
      }
      return [
        {
          id: `widget-live-${primaryLive.id}`,
          type: "live-app",
          col: 0,
          row: 0,
          colSpan: 8,
          rowSpan: 6,
          settings: { appId: primaryLive.id, surface: "glass" },
        },
        {
          id: "widget-clock-focus",
          type: "clock",
          col: 8,
          row: 0,
          colSpan: 4,
          rowSpan: 2,
          settings: { showGreeting: true, clockStyle: "digital", surface: "paper" },
        },
        {
          id: "widget-tasks-focus",
          type: "today-tasks",
          col: 8,
          row: 2,
          colSpan: 4,
          rowSpan: 4,
          settings: { surface: "glass" },
        },
      ];
    },
  },
  {
    id: "multi-panel",
    name: "多工具工作台",
    tagline: "三区高效并排，适合同时打开多款实时学习工具",
    buildWidgets(apps = []) {
      const primaryLive = pickPrimaryLiveApp(apps);
      const secondaryLive = pickSecondaryLiveApp(apps, primaryLive?.id);
      const secondaryApp = pickSecondaryApp(apps, primaryLive?.id);
      const widgets = [
        {
          id: "widget-clock-multi",
          type: "clock",
          col: 0,
          row: 0,
          colSpan: 3,
          rowSpan: 2,
          settings: { showGreeting: false, clockStyle: "digital", surface: "paper" },
        },
        {
          id: "widget-tasks-multi",
          type: "today-tasks",
          col: 0,
          row: 2,
          colSpan: 3,
          rowSpan: 4,
          settings: { surface: "glass" },
        },
      ];
      if (primaryLive) {
        widgets.push({
          id: `widget-live-${primaryLive.id}`,
          type: "live-app",
          col: 3,
          row: 0,
          colSpan: 5,
          rowSpan: 6,
          settings: { appId: primaryLive.id, surface: "glass" },
        });
      } else {
        widgets.push({
          id: "widget-shortcuts-center",
          type: "app-shortcuts",
          col: 3,
          row: 0,
          colSpan: 5,
          rowSpan: 6,
          settings: { mode: "all", surface: "glass" },
        });
      }

      if (secondaryLive) {
        widgets.push({
          id: `widget-live-${secondaryLive.id}`,
          type: "live-app",
          col: 8,
          row: 0,
          colSpan: 4,
          rowSpan: 4,
          settings: { appId: secondaryLive.id, surface: "glass" },
        });
        widgets.push({
          id: "widget-shortcuts-multi",
          type: "app-shortcuts",
          col: 8,
          row: 4,
          colSpan: 4,
          rowSpan: 2,
          settings: { mode: "all", surface: "glass" },
        });
      } else {
        if (secondaryApp && secondaryApp.id !== primaryLive?.id) {
          widgets.push({
            id: `widget-summary-${secondaryApp.id}`,
            type: "app-summary",
            col: 8,
            row: 0,
            colSpan: 4,
            rowSpan: 2,
            settings: { appId: secondaryApp.id, surface: "glass" },
          });
          widgets.push({
            id: "widget-shortcuts-multi",
            type: "app-shortcuts",
            col: 8,
            row: 2,
            colSpan: 4,
            rowSpan: 4,
            settings: { mode: "all", surface: "glass" },
          });
        } else {
          widgets.push({
            id: "widget-shortcuts-multi",
            type: "app-shortcuts",
            col: 8,
            row: 0,
            colSpan: 4,
            rowSpan: 6,
            settings: { mode: "all", surface: "glass" },
          });
        }
      }
      return widgets;
    },
  },
  {
    id: "minimal",
    name: "极简留白",
    tagline: "大方留出壁纸与大饼互动空间，清爽护眼",
    buildWidgets() {
      return [
        {
          id: "widget-clock-minimal",
          type: "clock",
          col: 0,
          row: 0,
          colSpan: 4,
          rowSpan: 2,
          settings: { showGreeting: true, clockStyle: "digital", surface: "clear" },
        },
        {
          id: "widget-tasks-minimal",
          type: "today-tasks",
          col: 8,
          row: 0,
          colSpan: 4,
          rowSpan: 4,
          settings: { surface: "glass" },
        },
        {
          id: "widget-shortcuts-minimal",
          type: "app-shortcuts",
          col: 0,
          row: 4,
          colSpan: 4,
          rowSpan: 2,
          settings: { mode: "all", surface: "glass" },
        },
      ];
    },
  },
];

export function buildPresetLayout(presetId, apps, currentLayout) {
  const preset = BUILTIN_LAYOUT_PRESETS.find((p) => p.id === presetId) || BUILTIN_LAYOUT_PRESETS[0];
  return {
    schemaVersion: currentLayout?.schemaVersion || 1,
    columns: 12,
    wallpaper: currentLayout?.wallpaper
      ? cloneObj(currentLayout.wallpaper)
      : { kind: "preset", id: "morning-paper" },
    wallpaperBackdrop: currentLayout?.wallpaperBackdrop
      ? cloneObj(currentLayout.wallpaperBackdrop)
      : { scrimOpacity: 0.16, blurRadius: 0 },
    widgets: preset.buildWidgets(apps || []),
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
