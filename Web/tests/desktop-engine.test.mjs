import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  BUILTIN_LAYOUT_PRESETS,
  buildPresetLayout,
  deleteCustomLayoutSlot,
  loadCustomLayoutSlots,
  saveCustomLayoutSlot,
} from "../launcher/layout-presets.js";
import {
  addWidget,
  cycleWidgetSize,
  formatClockAnchor,
  formatClockSnapshot,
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

test("built-in desktop layout presets stay within 12 columns without overlap and custom layout slots persist cleanly", () => {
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
      assert.equal(layout.columns, 12);
      assert.ok(layout.widgets.length >= 3);
      for (let i = 0; i < layout.widgets.length; i += 1) {
        const w = layout.widgets[i];
        assert.ok(w.col >= 0 && w.col + w.colSpan <= 12, `${preset.id}:${w.id} exceeds 12 cols`);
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
