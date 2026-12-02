import assert from "node:assert/strict";
import { test } from "node:test";
import {
  FOCUS_STATE,
  applyGapResolution,
  buildDesktopSummary,
  changeFocusState,
  classifyHttpResult,
  computeEnergyCells,
  createFocusSession,
  extendFocusTarget,
  finalizeFocusSession,
  restoreSessionAfterReload,
} from "../apps/focus-timer/engine.js";

test("matches iPad/Android 60s bucket energy rule (25s min, tie-break focus wins, 60-bucket cap)", () => {
  // 15 full minutes of focus -> 15 energy cells
  const full15 = [{ state: FOCUS_STATE.FOCUS, start: 0, end: 15 * 60_000 }];
  assert.equal(computeEnergyCells(full15, 15 * 60_000), 15);

  // 24s bucket (< 25s) gets 0; 25s bucket gets 1
  assert.equal(computeEnergyCells([{ state: FOCUS_STATE.FOCUS, start: 0, end: 24_999 }], 24_999), 0);
  assert.equal(computeEnergyCells([{ state: FOCUS_STATE.FOCUS, start: 0, end: 25_000 }], 25_000), 1);

  // Exact 30s focus vs 30s distracted tie -> focus wins (1 point)
  const tie = [
    { state: FOCUS_STATE.FOCUS, start: 0, end: 30_000 },
    { state: FOCUS_STATE.DISTRACTED, start: 30_000, end: 60_000 },
  ];
  assert.equal(computeEnergyCells(tie, 60_000), 1);

  // 29s focus vs 31s distracted -> distracted wins (0 points)
  const lost = [
    { state: FOCUS_STATE.FOCUS, start: 0, end: 29_000 },
    { state: FOCUS_STATE.DISTRACTED, start: 29_000, end: 60_000 },
  ];
  assert.equal(computeEnergyCells(lost, 60_000), 0);

  // 75 minutes continuous focus caps at 60 cells
  assert.equal(computeEnergyCells([{ state: FOCUS_STATE.FOCUS, start: 0, end: 75 * 60_000 }], 75 * 60_000), 60);
});

test("merges < 3s mis-tap bounce back into previous state (FocusTimer.swift parity)", () => {
  const t0 = 1_764_648_000_000;
  let s = createFocusSession({ goal: "数学口算", minutes: 10, wallNowMs: t0, perfNowMs: 0, id: "mac_test_1" });
  // Focus for 60s, then switch to distracted at 60s
  s = changeFocusState(s, FOCUS_STATE.DISTRACTED, { elapsedMs: 60_000, perfNowMs: 60_000, wallNowMs: t0 + 60_000 });
  // Bounce back to focus after only 2s -> should merge cleanly into a single continuous focus segment!
  s = changeFocusState(s, FOCUS_STATE.FOCUS, { elapsedMs: 62_000, perfNowMs: 62_000, wallNowMs: t0 + 62_000 });
  const rec = finalizeFocusSession(s, { elapsedMs: 120_000 });
  assert.equal(rec.segments.length, 1);
  assert.equal(rec.segments[0].state, FOCUS_STATE.FOCUS);
  assert.equal(rec.totals[0], 120_000);
  assert.equal(rec.lapses, 0);
  assert.equal(rec.created, t0);
  assert.equal(rec.energyCells, 2);
});

test("detects unverified closed gap > 30s and marks confirmed sleep/lock gap as interrupted", () => {
  const t0 = 1_764_648_000_000;
  let s = createFocusSession({ goal: "语文阅读", minutes: 20, wallNowMs: t0, perfNowMs: 1000, id: "mac_gap" });
  s = extendFocusTarget(s, 5);
  assert.equal(s.targetMs, 25 * 60_000);

  // Simulate reopen 90s later
  const restored = restoreSessionAfterReload(s, { perfNowMs: 500, wallNowMs: t0 + 90_000 });
  assert.equal(restored.unverifiedGapMs, 90_000);

  // Mark gap as interrupted
  const resolved = applyGapResolution(restored.session, {
    mode: "mark_interrupted",
    gapMs: 90_000,
    perfNowMs: 500,
    wallNowMs: t0 + 90_000,
  });
  const rec = finalizeFocusSession(resolved, { elapsedMs: 150_000 });
  assert.equal(rec.totals[FOCUS_STATE.INTERRUPTED], 90_000);
  assert.equal(rec.totals[FOCUS_STATE.FOCUS], 60_000);
});

test("classifies HTTP sync outcomes accurately and builds live countdown desktop summary", () => {
  assert.equal(classifyHttpResult(200, { ok: true }), "acked");
  assert.equal(classifyHttpResult(401, { ok: false, error: "unauthorized" }), "auth_required");
  assert.equal(classifyHttpResult(400, { ok: false, error: "invalid_session" }), "permanent_error");
  assert.equal(classifyHttpResult(503, null), "transient_error");

  const t0 = 1_764_648_000_000;
  const s = createFocusSession({ goal: "英语背词", minutes: 10, wallNowMs: t0, perfNowMs: 0 });
  const summary = buildDesktopSummary({ activeSession: s, pendingOutbox: [] }, { elapsedMs: 60_000, wallNowMs: t0 + 60_000 });
  assert.equal(summary.title, "英语背词");
  assert.equal(summary.badge, "专注中");
  assert.equal(summary.clockAnchor.mode, "countdown");
  assert.equal(summary.clockAnchor.targetEpochMs, t0 + 600_000);
});
