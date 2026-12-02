/**
 * Focus Timer Domain Engine — 1:1 parity with iPad/Android FocusTimer.swift rules:
 * - 60s bucket energy cells (>= 25s bucket, focus > 0 && focus >= distracted && focus >= interrupted, max 60 buckets)
 * - < 3s mis-tap bounce-back segment merge
 * - created records session start timestamp (ms)
 * - Dual monotonic + wall-clock recovery with explicit unverified-gap detection (> 30s)
 */

export const FOCUS_STATE = {
  FOCUS: 0,
  DISTRACTED: 1,
  INTERRUPTED: 2,
};

export const STATE_LABELS = ["专注中", "走神了", "等一下"];
export const STATE_SHORT_LABELS = ["专注", "走神", "中断"];
export const UNVERIFIED_GAP_THRESHOLD_MS = 30_000;
export const MAX_HISTORY_RECORDS = 30;
export const MAX_ENERGY_BUCKETS = 60;
export const MIN_ENERGY_BUCKET_MS = 25_000;
export const MIS_TAP_MERGE_MS = 3_000;

export function makeSessionId() {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return `mac_${crypto.randomUUID().toLowerCase()}`;
  }
  return `mac_${Date.now().toString(36)}_${Math.random().toString(16).slice(2, 10)}`;
}

export function formatDayKey(epochMs) {
  const d = new Date(epochMs);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  return `${y}-${m}-${day}`;
}

export function formatTimerClock(ms, { roundUp = false } = {}) {
  const clamped = Math.max(0, Number(ms) || 0);
  const totalSec = Math.floor((clamped + (roundUp ? 999 : 0)) / 1000);
  const mins = Math.floor(totalSec / 60);
  const secs = totalSec % 60;
  return `${String(mins).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;
}

export function createFocusSession({
  goal,
  minutes,
  homeworkId = null,
  homeworkTitle = null,
  wallNowMs = Date.now(),
  perfNowMs = 0,
  id = makeSessionId(),
}) {
  const clampedMinutes = Math.min(180, Math.max(1, Math.round(Number(minutes) || 20)));
  const plannedMs = clampedMinutes * 60_000;
  return {
    id,
    goal: (goal || "").trim() || "专注学习",
    created: Math.round(wallNowMs),
    plannedMs,
    targetMs: plannedMs,
    homeworkId,
    homeworkTitle,
    state: FOCUS_STATE.FOCUS,
    segmentStartMs: 0,
    closedSegments: [],
    lastAnchorElapsedMs: 0,
    lastAnchorWallMs: Math.round(wallNowMs),
    lastAnchorPerfMs: perfNowMs,
    suspendedAtWallMs: null,
  };
}

export function computeElapsedMs(session, { perfNowMs, wallNowMs }) {
  if (!session) return 0;
  if (typeof session.lastAnchorPerfMs === "number" && typeof perfNowMs === "number" && perfNowMs >= session.lastAnchorPerfMs) {
    const dt = Math.max(0, Math.round(perfNowMs - session.lastAnchorPerfMs));
    return Math.max(session.segmentStartMs, session.lastAnchorElapsedMs + dt);
  }
  const dtWall = Math.max(0, Math.round((wallNowMs ?? Date.now()) - session.lastAnchorWallMs));
  return Math.max(session.segmentStartMs, session.lastAnchorElapsedMs + dtWall);
}

/**
 * Re-anchors a restored session from persistent storage to the current page's monotonic clock.
 * Returns `{ session, unverifiedGapMs }` when the WebView was closed for > 30s so UI can confirm with the child.
 */
export function restoreSessionAfterReload(savedSession, { perfNowMs, wallNowMs }) {
  if (!savedSession) return { session: null, unverifiedGapMs: 0 };
  const gapMs = Math.max(0, Math.round(wallNowMs - (savedSession.lastAnchorWallMs || savedSession.created)));
  if (gapMs > UNVERIFIED_GAP_THRESHOLD_MS) {
    return {
      session: {
        ...savedSession,
        lastAnchorPerfMs: perfNowMs,
      },
      unverifiedGapMs: gapMs,
    };
  }
  const resumedElapsed = Math.max(savedSession.segmentStartMs, (savedSession.lastAnchorElapsedMs || 0) + gapMs);
  return {
    session: {
      ...savedSession,
      lastAnchorElapsedMs: resumedElapsed,
      lastAnchorWallMs: Math.round(wallNowMs),
      lastAnchorPerfMs: perfNowMs,
    },
    unverifiedGapMs: 0,
  };
}

/**
 * Applies a confirmed sleep/lock interval or user-approved gap decision onto the session.
 */
export function applyGapResolution(session, { mode, gapMs, perfNowMs, wallNowMs }) {
  if (!session) return null;
  const safeGap = Math.max(0, Math.round(gapMs));
  const baseElapsed = Math.max(session.segmentStartMs, session.lastAnchorElapsedMs || 0);

  if (mode === "ignore_gap") {
    return {
      ...session,
      lastAnchorElapsedMs: baseElapsed,
      lastAnchorWallMs: Math.round(wallNowMs),
      lastAnchorPerfMs: perfNowMs,
      suspendedAtWallMs: null,
    };
  }

  if (mode === "mark_interrupted") {
    const prevState = session.state;
    const closed = [...session.closedSegments];
    if (baseElapsed > session.segmentStartMs) {
      closed.push({ state: prevState, start: session.segmentStartMs, end: baseElapsed });
    }
    const afterGap = baseElapsed + safeGap;
    if (safeGap > 0) {
      closed.push({ state: FOCUS_STATE.INTERRUPTED, start: baseElapsed, end: afterGap });
    }
    return {
      ...session,
      state: prevState,
      segmentStartMs: afterGap,
      closedSegments: mergeAdjacentSegments(closed),
      lastAnchorElapsedMs: afterGap,
      lastAnchorWallMs: Math.round(wallNowMs),
      lastAnchorPerfMs: perfNowMs,
      suspendedAtWallMs: null,
    };
  }

  // "continue_current": treat gap as elapsed in current state
  const afterGap = baseElapsed + safeGap;
  return {
    ...session,
    lastAnchorElapsedMs: afterGap,
    lastAnchorWallMs: Math.round(wallNowMs),
    lastAnchorPerfMs: perfNowMs,
    suspendedAtWallMs: null,
  };
}

/**
 * Exact 1:1 port of FocusTimer.swift `change(to:at:)` including 3-second mis-tap merge.
 */
export function changeFocusState(session, nextState, { elapsedMs, perfNowMs, wallNowMs }) {
  if (!session) return null;
  const ns = Math.max(0, Math.min(2, Number(nextState) || 0));
  if (session.state === ns) return session;

  const end = Math.max(session.segmentStartMs, Math.round(elapsedMs));
  const closed = [...session.closedSegments];
  let segmentStartMs = session.segmentStartMs;

  if (end - segmentStartMs < MIS_TAP_MERGE_MS && closed.length > 0) {
    const previous = closed[closed.length - 1];
    if (previous.state === ns) {
      segmentStartMs = previous.start;
      closed.pop();
    } else {
      // Absorb <3s flicker into new state starting from previous segment end (exact Swift parity)
      // Wait: Swift keeps segmentStart unchanged when previous.state != next, so the short duration counts toward next!
    }
  } else {
    closed.push({ state: session.state, start: segmentStartMs, end });
    segmentStartMs = end;
  }

  return {
    ...session,
    state: ns,
    segmentStartMs,
    closedSegments: closed,
    lastAnchorElapsedMs: end,
    lastAnchorWallMs: Math.round(wallNowMs),
    lastAnchorPerfMs: perfNowMs,
  };
}

export function extendFocusTarget(session, addMinutes) {
  if (!session) return null;
  const mins = Math.max(1, Math.min(60, Math.round(Number(addMinutes) || 0)));
  return {
    ...session,
    targetMs: session.targetMs + mins * 60_000,
  };
}

export function mergeAdjacentSegments(rawSegments) {
  const merged = [];
  for (const seg of rawSegments) {
    const duration = Math.max(0, Math.round(seg.end) - Math.round(seg.start));
    if (duration <= 0) continue;
    if (merged.length > 0 && merged[merged.length - 1].state === seg.state) {
      merged[merged.length - 1].end = Math.round(seg.end);
    } else {
      merged.push({ state: seg.state, start: Math.round(seg.start), end: Math.round(seg.end) });
    }
  }
  return merged;
}

/**
 * Exact 1:1 port of FocusRecord.energyCells in FocusTimer.swift:
 * 60-second buckets from t=0 up to 60 buckets; bucket length >= 25s; focus > 0 && focus >= distracted && focus >= interrupted.
 */
export function computeEnergyCells(segments, totalMs) {
  const total = Math.max(0, Math.round(totalMs));
  const bucketCount = Math.min(MAX_ENERGY_BUCKETS, Math.floor((total + 59_999) / 60_000));
  let cells = 0;
  for (let i = 0; i < bucketCount; i++) {
    const start = i * 60_000;
    const end = Math.min(start + 60_000, total);
    if (end - start < MIN_ENERGY_BUCKET_MS) continue;
    const counts = [0, 0, 0];
    for (const seg of segments) {
      const overlap = Math.max(0, Math.min(seg.end, end) - Math.max(seg.start, start));
      if (overlap > 0 && seg.state >= 0 && seg.state <= 2) {
        counts[seg.state] += overlap;
      }
    }
    if (counts[0] > 0 && counts[0] >= counts[1] && counts[0] >= counts[2]) {
      cells += 1;
    }
  }
  return cells;
}

export function computeLiveSnapshot(session, elapsedMs) {
  const end = Math.max(session.segmentStartMs, Math.round(elapsedMs));
  const allSegments = mergeAdjacentSegments([
    ...session.closedSegments,
    { state: session.state, start: session.segmentStartMs, end },
  ]);
  const totals = [0, 0, 0];
  let longest = 0;
  let lapses = 0;
  for (const seg of allSegments) {
    const dur = Math.max(0, seg.end - seg.start);
    totals[seg.state] += dur;
    if (seg.state === FOCUS_STATE.FOCUS && dur > longest) longest = dur;
    if (seg.state === FOCUS_STATE.DISTRACTED) lapses += 1;
  }
  const ratio = end > 0 ? Math.round((totals[0] * 100) / end) : 100;
  const remainingMs = session.targetMs - end;
  return {
    elapsedMs: end,
    remainingMs,
    overtime: remainingMs <= 0,
    segments: allSegments,
    totals,
    longest,
    ratio,
    lapses,
  };
}

/**
 * Freezes a running FocusSession into a durable FocusRecord compatible with dev-xiaoai POST /api/v1/sessions.
 */
export function finalizeFocusSession(session, { elapsedMs }) {
  const end = Math.max(1000, Math.round(elapsedMs));
  const snap = computeLiveSnapshot(session, end);
  const early = end < session.plannedMs;
  const energyCells = computeEnergyCells(snap.segments, end);
  const dayKey = formatDayKey(session.created);

  return {
    id: session.id,
    goal: session.goal,
    created: session.created,
    dayKey,
    planned: session.plannedMs,
    total: end,
    longest: snap.longest,
    early,
    totals: snap.totals,
    energyCells,
    segments: snap.segments,
    ratio: snap.ratio,
    lapses: snap.lapses,
    homeworkId: session.homeworkId ?? null,
    homeworkTitle: session.homeworkTitle ?? null,
  };
}

export function buildSessionUploadPayload(record) {
  return {
    id: record.id,
    goal: record.goal,
    created: record.created,
    dayKey: record.dayKey,
    planned: record.planned,
    total: record.total,
    longest: record.longest,
    early: record.early,
    totals: record.totals,
    energyCells: record.energyCells,
    segments: record.segments,
  };
}

export function buildHomeworkWritebackPayload(record) {
  return {
    addFocusMs: record.totals[0],
    addElapsedMs: record.total,
    sessionId: record.id,
  };
}

export function classifyHttpResult(status, body) {
  if (status >= 200 && status < 300 && body?.ok) {
    return "acked";
  }
  if (status === 401 || status === 403 || body?.error === "unauthorized") {
    return "auth_required";
  }
  if (status === 400 || status === 422) {
    return "permanent_error";
  }
  return "transient_error";
}

export function buildDesktopSummary(doc, { elapsedMs = 0, wallNowMs = Date.now() } = {}) {
  const pendingCount = (doc.pendingOutbox || []).filter((item) => !item.quarantined).length;

  if (doc.activeSession) {
    const s = doc.activeSession;
    const remainingMs = s.targetMs - elapsedMs;
    const targetEpochMs = Math.round(wallNowMs + remainingMs);
    const stateBadge = STATE_LABELS[s.state] || "专注中";
    const tone = s.state === FOCUS_STATE.FOCUS ? "accent" : "warning";
    return {
      title: s.goal,
      subtitle: `${stateBadge} · 目标 ${Math.round(s.plannedMs / 60_000)} 分钟`,
      badge: stateBadge,
      tone,
      clockAnchor: {
        mode: "countdown",
        targetEpochMs,
        label: remainingMs >= 0 ? "剩余" : "已超时",
      },
    };
  }

  const last = doc.lastRecord;
  if (last) {
    const focusMin = Math.max(1, Math.round((last.totals?.[0] || 0) / 60_000));
    return {
      title: last.goal,
      subtitle: `有效专注 ${focusMin} 分钟 · +${last.energyCells} 点能量`,
      badge: pendingCount > 0 ? `待同步 ${pendingCount}` : "已完成",
      tone: pendingCount > 0 ? "warning" : "success",
      progress: {
        current: Math.max(0, Math.min(100, last.ratio ?? 100)),
        total: 100,
      },
    };
  }

  return {
    title: "准备开始专注",
    subtitle: "选一个学习目标，开启 10–40 分钟专注计时",
    badge: "待开始",
    tone: "neutral",
  };
}
