import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  createDefaultDockConfig,
  loadDockConfig,
  moveDockApp,
  resetDockConfig,
  resolveDockApps,
  saveDockConfig,
  toggleDockApp,
} from "../launcher/dock-config.js";
import {
  BUILTIN_LAYOUT_PRESETS,
  buildPresetLayout,
  deleteCustomLayoutSlot,
  loadCustomLayoutSlots,
  saveCustomLayoutSlot,
} from "../launcher/layout-presets.js";
import {
  GRID_CELL_SIZE,
  addWidget,
  canPlaceWidget,
  computeDesktopGrid,
  cycleWidgetSize,
  fitLayoutToGrid,
  formatClockAnchor,
  formatClockSnapshot,
  isWithinGridBounds,
  moveWidget,
  orderedForNarrowViewport,
  placeWidgetAt,
  removeWidget,
  resizeWidget,
} from "../launcher/desktop-engine.js";

const catalog = new Map([
  [
    "clock",
    {
      type: "clock",
      defaultSize: { colSpan: 4, rowSpan: 2 },
      allowedSizes: [
        { colSpan: 3, rowSpan: 2 },
        { colSpan: 4, rowSpan: 2 },
        { colSpan: 6, rowSpan: 2 },
      ],
      allowMultiple: false,
    },
  ],
  [
    "app-summary",
    {
      type: "app-summary",
      defaultSize: { colSpan: 4, rowSpan: 2 },
      allowedSizes: [
        { colSpan: 3, rowSpan: 2 },
        { colSpan: 4, rowSpan: 2 },
        { colSpan: 6, rowSpan: 2 },
      ],
      allowMultiple: true,
    },
  ],
]);

function makeBaseLayout() {
  return {
    schemaVersion: 1,
    columns: 12,
    rows: 6,
    wallpaper: { kind: "preset", id: "morning-paper" },
    widgets: [
      { id: "clock-1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2, settings: {} },
      { id: "sum-1", type: "app-summary", col: 4, row: 0, colSpan: 4, rowSpan: 2, settings: { appId: "demo-hello" } },
    ],
  };
}

test("detects collision on move/place and allows valid placement", () => {
  const base = makeBaseLayout();
  const conflict = moveWidget(base, "clock-1", 1, 0, catalog);
  assert.equal(conflict.ok, false);
  assert.equal(conflict.reason, "CONFLICT");

  const moved = placeWidgetAt(base, "clock-1", 8, 0, catalog);
  assert.equal(moved.ok, true);
  assert.equal(moved.layout.widgets[0].col, 8);
});

test("one live widget per app across click, drop, movement, re-add and saved layouts", () => {
  const live = new Map([["live-app", {
    defaultSize: { colSpan: 30, rowSpan: 22 },
    allowedSizes: [{ colSpan: 30, rowSpan: 22 }],
    allowMultiple: true,
  }]]);
  const empty = { ...makeBaseLayout(), columns: 120, rows: 60, widgets: [] };
  const add = (layout, appId, id = appId) => addWidget(layout, "live-app", live, { appId }, () => id);
  const first = add(empty, "focus-timer");
  assert.equal(first.ok, true);
  assert.equal(add(first.layout, "focus-timer", "duplicate").reason, "APP_WIDGET_EXISTS");
  const drop = { ...first.layout.widgets[0], id: "duplicate", col: 70 };
  assert.equal(canPlaceWidget(first.layout, drop, live), false);
  assert.equal(canPlaceWidget(first.layout, { ...drop, settings: { appId: "word-buddy" } }, live), true);
  const moved = placeWidgetAt(first.layout, first.widgetId, 70, 0, live);
  assert.equal(moved.ok, true);
  const priorCopy = { ...drop, col: 0 };
  assert.deepEqual(fitLayoutToGrid({
    ...moved.layout, widgets: [...moved.layout.widgets, priorCopy],
  }, live).layout.widgets, moved.layout.widgets);
  assert.equal(add(removeWidget(moved.layout, first.widgetId).layout, "focus-timer").ok, true);

  const second = add(first.layout, "word-buddy");
  const third = add(second.layout, "app-three");
  assert.equal(third.ok, true);
  assert.equal(add(third.layout, "app-four").reason, "LIVE_WIDGET_LIMIT");
});

test("resizes within allowed sizes, clamps right edge, and preserves singleton rules", () => {
  const base = makeBaseLayout();
  const blocked = resizeWidget(base, "clock-1", { colSpan: 6, rowSpan: 2 }, catalog);
  assert.equal(blocked.ok, false);

  const shrunk = cycleWidgetSize(base, "clock-1", -1, catalog);
  assert.equal(shrunk.ok, true);
  assert.equal(shrunk.layout.widgets[0].colSpan, 3);

  const dupClock = addWidget(base, "clock", catalog);
  assert.equal(dupClock.ok, false);
  assert.equal(dupClock.reason, "SINGLETON_EXISTS");

  const added = addWidget(base, "app-summary", catalog, { appId: "demo-reader" }, () => "sum-2");
  assert.equal(added.ok, true);
  assert.equal(added.layout.widgets[2].col, 8);
  assert.equal(added.layout.widgets[2].row, 0);

  const removed = removeWidget(added.layout, "sum-2");
  assert.equal(removed.ok, true);
  assert.equal(removed.layout.widgets.length, 2);
});

test("orders widgets by row then col for narrow viewports without mutating wide coordinates", () => {
  const widgets = [
    { id: "b", row: 2, col: 0 },
    { id: "c", row: 0, col: 8 },
    { id: "a", row: 0, col: 0 },
  ];
  const ordered = orderedForNarrowViewport(widgets);
  assert.deepEqual(
    ordered.map((w) => w.id),
    ["a", "c", "b"]
  );
  assert.equal(widgets[0].id, "b");
});

test("formats universal clock snapshot and countdown/overtime/countup anchors", () => {
  const snap = formatClockSnapshot(new Date(2026, 11, 2, 16, 5, 0));
  assert.equal(snap.timeText, "16:05");
  assert.equal(snap.greeting, "下午好，保持专注");

  const now = 1_700_000_000_000;
  const remaining = formatClockAnchor({ mode: "countdown", targetEpochMs: now + 125_000, label: "剩余" }, now);
  assert.deepEqual(remaining, { label: "剩余", text: "02:05", overtime: false });

  const overtime = formatClockAnchor({ mode: "countdown", targetEpochMs: now - 65_000, label: "剩余" }, now);
  assert.deepEqual(overtime, { label: "已超时", text: "+01:05", overtime: true });

  const countup = formatClockAnchor({ mode: "countup", targetEpochMs: now - 3661_000, label: "已专注" }, now);
  assert.deepEqual(countup, { label: "已专注", text: "1:01:01", overtime: false });
});

test("GridStack v14 integration uses makeWidget(el, opts) and removes prior nodes before batchUpdate", () => {
  const launcherSrc = readFileSync(new URL("../launcher/main.js", import.meta.url), "utf8");
  assert.equal(
    launcherSrc.includes("state.grid.addWidget("),
    false,
    "GridStack v11+ removed addWidget(el, opts); launcher must use makeWidget(el, opts)"
  );
  assert.equal(launcherSrc.includes("state.grid.makeWidget(itemEl,"), true);
  assert.equal(launcherSrc.includes("minW: entry?.minColSpan"), true);
  assert.equal(launcherSrc.includes("minH: entry?.minRowSpan"), true);

  const removeAllIdx = launcherSrc.indexOf("state.grid.removeAll(");
  const batchIdx = launcherSrc.indexOf("state.grid.batchUpdate()");
  assert.ok(removeAllIdx > 0 && batchIdx > 0 && removeAllIdx < batchIdx, "removeAll must execute before batchUpdate to avoid leaking DOM nodes");
});

test("built-in desktop layouts fit their default grid without overlap and custom slots persist", () => {
  const appSets = [
    [
      { id: "focus-timer", supportsDesktopWidget: true },
      { id: "mental-math", supportsDesktopWidget: true },
      { id: "demo-reader", supportsDesktopWidget: false },
    ],
    [{ id: "demo-hello", supportsDesktopWidget: false }],
  ];

  const overlaps = (a, b) =>
    a.col < b.col + b.colSpan &&
    a.col + a.colSpan > b.col &&
    a.row < b.row + b.rowSpan &&
    a.row + a.rowSpan > b.row;

  for (const apps of appSets) {
    for (const preset of BUILTIN_LAYOUT_PRESETS) {
      const layout = buildPresetLayout(preset.id, apps, null);
      assert.deepEqual([layout.columns, layout.rows], [64, 40]);
      assert.deepEqual(layout.widgets.map((widget) => widget.type), ["clock", "timer"]);
      for (let i = 0; i < layout.widgets.length; i += 1) {
        const w = layout.widgets[i];
        assert.ok(isWithinGridBounds(w), `${preset.id}:${w.id} exceeds the desktop grid`);
        for (let j = i + 1; j < layout.widgets.length; j += 1) {
          assert.equal(overlaps(w, layout.widgets[j]), false, `${preset.id} has overlap`);
        }
      }
    }
  }

  // Custom saved layout slots
  const store = new Map();
  const mockStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => store.set(k, String(v)),
  };

  const sampleLayout = buildPresetLayout("focus-studio", appSets[0], null);
  const saved = saveCustomLayoutSlot({ name: "周末画画桌", layout: sampleLayout }, mockStorage);
  assert.equal(saved.slots.length, 1);
  assert.equal(loadCustomLayoutSlots(mockStorage)[0].name, "周末画画桌");

  // Same name updates in place rather than duplicating
  saveCustomLayoutSlot({ name: "周末画画桌", layout: buildPresetLayout("minimal", appSets[0], null) }, mockStorage);
  assert.equal(loadCustomLayoutSlots(mockStorage).length, 1);

  const afterDel = deleteCustomLayoutSlot(saved.slot.id, mockStorage);
  assert.equal(afterDel.length, 0);
});

test("desktop cells keep a constant size while rows and columns follow the viewport", () => {
  assert.equal(GRID_CELL_SIZE, 16);
  assert.deepEqual(computeDesktopGrid(1180, 620), { columns: 73, rows: 38 });
  assert.deepEqual(computeDesktopGrid(1920, 900), { columns: 120, rows: 56 });
  const large = buildPresetLayout("balanced", [], null);
  const desktopCatalog = new Map(large.widgets.map((widget) => [widget.type, {
    minColSpan: 10, maxColSpan: 32, minRowSpan: 6, maxRowSpan: 24,
  }]));
  const compact = fitLayoutToGrid({ ...large, columns: 25, rows: 25 }, desktopCatalog);
  assert.equal(compact.removed, 0);
  assert.deepEqual(compact.layout.widgets.map((w) => [w.col, w.row]), [[0, 0], [0, 8]]);
  assert.deepEqual(large.widgets.map((w) => [w.col, w.row]), [[0, 0], [17, 0]]);
});

test("reflows legacy rows, shrinks displaced widgets to a supported size, and omits only unplaced widgets", () => {
  const base = makeBaseLayout();
  base.widgets.push(
    { ...base.widgets[1], id: "wide", row: 2, col: 0, rowSpan: 4, colSpan: 9, type: "extra" },
    { ...base.widgets[1], id: "tall", row: 8, col: 9, rowSpan: 2, colSpan: 6 },
    { ...base.widgets[1], id: "legacy", row: 12, col: 0 },
    { ...base.widgets[1], id: "overflow", row: 14, col: 0 },
    { ...base.widgets[1], id: "last", row: 16, col: 0 },
  );
  const result = fitLayoutToGrid(base, catalog);
  assert.equal(result.removed, 1);
  assert.deepEqual(result.layout.widgets.slice(0, 3), base.widgets.slice(0, 3));
  assert.deepEqual(result.layout.widgets.slice(3).map(({ id, col, row, colSpan }) => [id, col, row, colSpan]), [
    ["tall", 8, 0, 3],
    ["legacy", 9, 2, 3],
    ["overflow", 9, 4, 3],
  ]);
  assert.equal(base.widgets.at(-1).row, 16);
  assert.deepEqual(fitLayoutToGrid(result.layout, catalog), { layout: result.layout, removed: 0 });
});

test("Dock persists pin order and size, including temporarily disabled apps", () => {
  const store = new Map();
  const mockStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => store.set(k, String(v)),
    removeItem: (k) => store.delete(k),
  };
  const apps = [
    { id: "focus-timer", name: "小米成长" },
    { id: "demo-reader", name: "电子课本" },
    { id: "mental-math", name: "口算小达人" },
  ];

  let cfg = createDefaultDockConfig();
  assert.deepEqual(resolveDockApps(apps, cfg).map((a) => a.id), ["focus-timer", "demo-reader", "mental-math"]);

  cfg = saveDockConfig(moveDockApp(cfg, "mental-math", -1, apps), mockStorage);
  assert.deepEqual(resolveDockApps(apps, cfg).map((a) => a.id), ["focus-timer", "mental-math", "demo-reader"]);

  cfg = saveDockConfig(toggleDockApp(cfg, "demo-reader", apps), mockStorage);
  assert.deepEqual(resolveDockApps(apps, cfg).map((a) => a.id), ["focus-timer", "mental-math"]);

  cfg = saveDockConfig({ ...cfg, size: "compact", showQuickActions: false }, mockStorage);
  let reloaded = loadDockConfig(mockStorage);
  assert.equal(reloaded.size, "compact");
  assert.equal(reloaded.showQuickActions, false);
  const enabled = apps.filter((app) => app.id !== "focus-timer");
  reloaded = toggleDockApp(reloaded, "demo-reader", enabled);
  reloaded = saveDockConfig(moveDockApp(reloaded, "demo-reader", -1, enabled), mockStorage);
  assert.deepEqual(resolveDockApps(apps, loadDockConfig(mockStorage)).map((app) => app.id), [
    "focus-timer", "demo-reader", "mental-math",
  ]);

  const restored = resetDockConfig(mockStorage);
  assert.equal(restored.pinnedAppIds, null);
  assert.equal(restored.size, "normal");
  assert.deepEqual(loadDockConfig(mockStorage), createDefaultDockConfig());
});
