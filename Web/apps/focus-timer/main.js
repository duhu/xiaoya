import { callBridge, onHostLifecycleEvent } from "./bridge.js";
import {
  FOCUS_STATE,
  MAX_HISTORY_RECORDS,
  STATE_LABELS,
  applyGapResolution,
  buildDesktopSummary,
  changeFocusState,
  computeElapsedMs,
  computeLiveSnapshot,
  createFocusSession,
  extendFocusTarget,
  finalizeFocusSession,
  formatTimerClock,
  restoreSessionAfterReload,
} from "./engine.js";
import { ALLOWED_SERVER_PRESETS, HomeServiceClient, normalizeServerUrl } from "./sync-client.js";

const screenSetupEl = document.getElementById("screen-setup");
const screenActiveEl = document.getElementById("screen-active");
const screenReviewEl = document.getElementById("screen-review");

const inputGoalEl = document.getElementById("input-goal");
const inputMinutesEl = document.getElementById("input-minutes");
const btnStartEl = document.getElementById("btn-start");
const historyListEl = document.getElementById("history-list");
const setupPendingTagEl = document.getElementById("setup-pending-tag");
const quoteTextEl = document.getElementById("quote-text");

const activeGoalNameEl = document.getElementById("active-goal-name");
const ringStageEl = document.getElementById("ring-stage");
const ringCanvas = document.getElementById("ring-canvas");
const ringCtx = ringCanvas.getContext("2d");
const ringStateBadgeEl = document.getElementById("ring-state-badge");
const ringClockEl = document.getElementById("ring-clock");
const ringSubEl = document.getElementById("ring-sub");
const btnFinishEl = document.getElementById("btn-finish");
const statFocusEl = document.getElementById("stat-focus");
const statRatioEl = document.getElementById("stat-ratio");
const statDistractedEl = document.getElementById("stat-distracted");
const statInterruptedEl = document.getElementById("stat-interrupted");
const liveRainbowBarEl = document.getElementById("live-rainbow-bar");

const revTitleEl = document.getElementById("rev-title");
const revSubEl = document.getElementById("rev-sub");
const revEnergyPillEl = document.getElementById("rev-energy-pill");
const revFocusEl = document.getElementById("rev-focus");
const revRatioEl = document.getElementById("rev-ratio");
const revLongestEl = document.getElementById("rev-longest");
const revLapsesEl = document.getElementById("rev-lapses");
const revRainbowBarEl = document.getElementById("rev-rainbow-bar");
const revSyncMsgEl = document.getElementById("rev-sync-msg");
const btnRetrySyncEl = document.getElementById("btn-retry-sync");

const btnConnEl = document.getElementById("btn-conn");
const connTextEl = document.getElementById("conn-text");
const starChipEl = document.getElementById("star-chip");
const brandDotEl = document.getElementById("brand-dot");

const modalGapEl = document.getElementById("modal-gap");
const gapDescEl = document.getElementById("gap-desc");
const modalConnEl = document.getElementById("modal-conn");
const selectServerPresetEl = document.getElementById("select-server-preset");
const inputServerUrlEl = document.getElementById("input-server-url");
const inputAuthTokenEl = document.getElementById("input-auth-token");
const connModalStatusEl = document.getElementById("conn-modal-status");

let docRevision = 0;
let pendingGapMs = 0;
let persistTimer = null;

let appDoc = {
  schemaVersion: 1,
  settings: {
    serverUrl: "",
    authToken: "",
    deviceId: "mac-xiaoya",
    lastMinutes: 20,
    lastGoal: "专注学习",
  },
  activeSession: null,
  lastRecord: null,
  history: [],
  pendingOutbox: [],
  starBalance: null,
};

const homeClient = new HomeServiceClient({
  onStatusChange: () => renderConnectionPill(),
  onStarBalance: (balance) => {
    appDoc.starBalance = balance;
    renderStarChip();
  },
  onQuote: (text) => {
    if (text) quoteTextEl.textContent = text;
  },
  onRemoteCommand: (cmd) => handleRemoteCommand(cmd),
});

function currentElapsedMs() {
  if (!appDoc.activeSession) return 0;
  return computeElapsedMs(appDoc.activeSession, { perfNowMs: performance.now(), wallNowMs: Date.now() });
}

function showScreen(name) {
  screenSetupEl.classList.toggle("hidden", name !== "setup");
  screenActiveEl.classList.toggle("hidden", name !== "active");
  screenReviewEl.classList.toggle("hidden", name !== "review");
}

function renderStarChip() {
  if (typeof appDoc.starBalance === "number") {
    starChipEl.textContent = `★ ${appDoc.starBalance}`;
    starChipEl.classList.remove("hidden");
  } else {
    starChipEl.classList.add("hidden");
  }
}

function pendingCount() {
  return (appDoc.pendingOutbox || []).filter((x) => !x.quarantined && !x.completed).length;
}

function renderConnectionPill() {
  const pending = pendingCount();
  const st = homeClient.connectionState;
  btnConnEl.classList.remove("online", "warn");

  if (!appDoc.settings.serverUrl) {
    connTextEl.textContent = pending > 0 ? `本机离线 · 待同步 ${pending}` : "本机离线";
  } else if (st === "connected_sse") {
    btnConnEl.classList.add("online");
    connTextEl.textContent = pending > 0 ? `长连接 · 补传 ${pending}` : "家庭服务长连接";
  } else if (st === "connected_poll") {
    btnConnEl.classList.add("online");
    connTextEl.textContent = pending > 0 ? `已连接 · 补传 ${pending}` : "家庭服务在线";
  } else if (st === "auth_required") {
    btnConnEl.classList.add("warn");
    connTextEl.textContent = "口令需验证";
  } else {
    btnConnEl.classList.add("warn");
    connTextEl.textContent = pending > 0 ? `离线 · 待同步 ${pending}` : "服务未连";
  }

  setupPendingTagEl.classList.toggle("hidden", pending === 0);
  setupPendingTagEl.textContent = `待同步 ${pending}`;
  connModalStatusEl.textContent = `待同步：${pending} 条`;
}

function renderHistory() {
  historyListEl.textContent = "";
  const list = (appDoc.history || []).slice(0, 6);
  if (!list.length) {
    const empty = document.createElement("div");
    empty.className = "history-item";
    empty.textContent = "还没有专注记录，开启今天第一轮吧！";
    historyListEl.appendChild(empty);
    return;
  }
  for (const rec of list) {
    const row = document.createElement("div");
    row.className = "history-item";
    const left = document.createElement("div");
    const strong = document.createElement("strong");
    strong.textContent = rec.goal;
    const small = document.createElement("small");
    small.textContent = `${rec.dayKey} · 专注 ${formatTimerClock(rec.totals?.[0] || 0)} · ${rec.ratio ?? 100}%`;
    left.append(strong, small);
    const right = document.createElement("span");
    right.className = "energy-pill";
    right.textContent = `+${rec.energyCells} 能量`;
    row.append(left, right);
    historyListEl.appendChild(row);
  }
}

function renderRainbowBar(container, segments, totalMs) {
  container.textContent = "";
  if (!totalMs || !segments?.length) return;
  for (const seg of segments) {
    const dur = Math.max(0, seg.end - seg.start);
    if (!dur) continue;
    const bar = document.createElement("div");
    bar.className = `seg-s${seg.state}`;
    bar.style.flex = String(dur);
    container.appendChild(bar);
  }
}

function renderReview(record, settlement = null) {
  if (!record) return;
  revTitleEl.textContent = record.early
    ? `「${record.goal}」先告一段落啦`
    : `太棒啦！「${record.goal}」完成啦`;
  revEnergyPillEl.textContent = `+${record.energyCells} 成长能量`;

  const starText =
    settlement && typeof settlement.netStars === "number"
      ? ` · 本轮小星星 ${settlement.netStars >= 0 ? "+" : ""}${settlement.netStars} 颗`
      : "";
  revSubEl.textContent = `按统一分钟格规则结算 +${record.energyCells} 点基础成长能量${starText}`;

  revFocusEl.textContent = formatTimerClock(record.totals[0]);
  revRatioEl.textContent = `${record.ratio}%`;
  revLongestEl.textContent = formatTimerClock(record.longest);
  revLapsesEl.textContent = `${record.lapses} 次 / ${formatTimerClock(record.totals[2])}`;
  renderRainbowBar(revRainbowBarEl, record.segments, record.total);

  const pendingEntry = (appDoc.pendingOutbox || []).find((x) => x.record?.id === record.id && !x.completed);
  if (!pendingEntry) {
    revSyncMsgEl.textContent = appDoc.settings.serverUrl ? "已与家庭服务完成同步" : "本机复盘已保存（纯离线模式）";
    btnRetrySyncEl.classList.add("hidden");
  } else if (pendingEntry.quarantined) {
    revSyncMsgEl.textContent = `上传被服务端拒绝：${pendingEntry.lastError || "请检查记录"}`;
    btnRetrySyncEl.classList.add("hidden");
  } else {
    revSyncMsgEl.textContent = appDoc.settings.serverUrl
      ? `本地复盘已保存 · 待同步（${pendingEntry.lastError || "等待连接"}）`
      : "本地复盘已保存 · 配置家庭服务后可自动补传";
    btnRetrySyncEl.classList.toggle("hidden", !appDoc.settings.serverUrl);
  }
  showScreen("review");
}

function drawRing(snap, session) {
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  const size = Math.max(160, Math.round(ringStageEl.clientWidth || 280));
  if (ringCanvas.width !== Math.round(size * dpr)) {
    ringCanvas.width = Math.round(size * dpr);
    ringCanvas.height = Math.round(size * dpr);
  }
  ringCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
  const cx = size / 2;
  const cy = size / 2;
  const r = size * 0.43;
  const colors = ["#10b981", "#f59e0b", "#0ea5e9"];

  ringCtx.clearRect(0, 0, size, size);
  const grad = ringCtx.createRadialGradient(cx, cy, 0, cx, cy, r);
  grad.addColorStop(
    0,
    snap.overtime
      ? "rgba(184, 66, 43, 0.12)"
      : session.state === 1
      ? "rgba(245, 158, 11, 0.13)"
      : session.state === 2
      ? "rgba(14, 165, 233, 0.13)"
      : "rgba(16, 185, 129, 0.13)"
  );
  grad.addColorStop(1, "rgba(255, 255, 255, 0.01)");
  ringCtx.fillStyle = grad;
  ringCtx.beginPath();
  ringCtx.arc(cx, cy, r, 0, Math.PI * 2);
  ringCtx.fill();

  ringCtx.lineWidth = Math.max(8, size * 0.044);
  ringCtx.strokeStyle = "rgba(25, 48, 38, 0.09)";
  ringCtx.beginPath();
  ringCtx.arc(cx, cy, r, 0, Math.PI * 2);
  ringCtx.stroke();

  const denom = Math.max(session.targetMs, snap.elapsedMs, 1);
  let angle = -Math.PI / 2;
  ringCtx.lineCap = "round";
  for (const seg of snap.segments) {
    const span = Math.min(Math.PI * 2, ((seg.end - seg.start) / denom) * Math.PI * 2);
    if (span <= 0.002) continue;
    ringCtx.strokeStyle = snap.overtime ? "#c74e2b" : colors[seg.state] || colors[0];
    ringCtx.beginPath();
    ringCtx.arc(cx, cy, r, angle, angle + span);
    ringCtx.stroke();
    angle += span;
  }
}

function tickActiveUI() {
  const s = appDoc.activeSession;
  if (!s || pendingGapMs > 0) return;

  const elapsed = currentElapsedMs();
  const snap = computeLiveSnapshot(s, elapsed);
  const clockText = snap.overtime
    ? `+${formatTimerClock(-snap.remainingMs)}`
    : formatTimerClock(snap.remainingMs, { roundUp: true });

  activeGoalNameEl.textContent = s.goal;
  ringClockEl.textContent = clockText;
  ringClockEl.classList.toggle("overtime", snap.overtime);
  ringSubEl.textContent = snap.overtime
    ? "已到点 · 完成后手动结束"
    : `已进行 ${formatTimerClock(elapsed)} · 共 ${Math.round(s.targetMs / 60_000)} 分`;

  ringStateBadgeEl.textContent = STATE_LABELS[s.state];
  ringStateBadgeEl.className = `state-badge s${s.state}`;
  brandDotEl.style.background = ["#10b981", "#f59e0b", "#0ea5e9"][s.state];

  document.querySelectorAll(".state-btn[data-fstate]").forEach((btn) => {
    btn.classList.toggle("active", Number(btn.dataset.fstate) === s.state);
  });
  btnFinishEl.classList.toggle("overtime", snap.overtime);
  btnFinishEl.textContent = snap.overtime ? "结束并保存" : "结束本轮";

  statFocusEl.textContent = formatTimerClock(snap.totals[0]);
  statRatioEl.textContent = `${snap.ratio}%`;
  statDistractedEl.textContent = formatTimerClock(snap.totals[1]);
  statInterruptedEl.textContent = formatTimerClock(snap.totals[2]);
  renderRainbowBar(liveRainbowBarEl, snap.segments, Math.max(elapsed, 1));
  drawRing(snap, s);
}

async function persistDocument(immediate = true) {
  if (!immediate) {
    if (persistTimer) clearTimeout(persistTimer);
    persistTimer = setTimeout(() => persistDocument(true), 250);
    return;
  }
  if (persistTimer) {
    clearTimeout(persistTimer);
    persistTimer = null;
  }
  const nowWall = Date.now();
  const elapsed = currentElapsedMs();
  if (appDoc.activeSession) {
    appDoc.activeSession.lastAnchorElapsedMs = elapsed;
    appDoc.activeSession.lastAnchorWallMs = nowWall;
    appDoc.activeSession.lastAnchorPerfMs = performance.now();
  }
  const summary = buildDesktopSummary(appDoc, { elapsedMs: elapsed, wallNowMs: nowWall });
  try {
    const res = await callBridge("app.saveDocument", {
      document: appDoc,
      summary,
    });
    docRevision = res.savedRevision;
  } catch {
    // Ignore transient errors during shutdown/stale session.
  }
}

async function flushOutboxAndPersist() {
  if (!appDoc.settings.serverUrl) return;
  await homeClient.flushOutbox(appDoc.pendingOutbox, async (entry) => {
    appDoc.pendingOutbox = appDoc.pendingOutbox.filter((x) => !x.completed);
    await persistDocument(true);
    renderConnectionPill();
    if (appDoc.lastRecord && entry.record?.id === appDoc.lastRecord.id && !screenReviewEl.classList.contains("hidden")) {
      renderReview(appDoc.lastRecord, entry.starSettlement || null);
    }
  });
  renderConnectionPill();
}

function getHeartbeatPayload() {
  const s = appDoc.activeSession;
  if (!s) {
    return { running: false, state: 0, remainingMs: 0 };
  }
  const elapsed = currentElapsedMs();
  return {
    running: true,
    sessionId: s.id,
    goal: s.goal,
    state: s.state,
    plannedMs: s.plannedMs,
    targetMs: s.targetMs,
    elapsedMs: elapsed,
    remainingMs: Math.max(0, s.targetMs - elapsed),
  };
}

function startSession(minutes, goal, homeworkId = null, homeworkTitle = null) {
  const mins = Math.min(180, Math.max(1, Math.round(Number(minutes) || 20)));
  const cleanGoal = (goal || "").trim() || "专注学习";
  appDoc.settings.lastMinutes = mins;
  appDoc.settings.lastGoal = cleanGoal;
  appDoc.activeSession = createFocusSession({
    goal: cleanGoal,
    minutes: mins,
    homeworkId,
    homeworkTitle,
    wallNowMs: Date.now(),
    perfNowMs: performance.now(),
  });
  pendingGapMs = 0;
  showScreen("active");
  tickActiveUI();
  persistDocument(true);
  homeClient.sendHeartbeat(getHeartbeatPayload()).catch(() => {});
}

function switchState(nextState) {
  if (!appDoc.activeSession) return;
  appDoc.activeSession = changeFocusState(appDoc.activeSession, nextState, {
    elapsedMs: currentElapsedMs(),
    perfNowMs: performance.now(),
    wallNowMs: Date.now(),
  });
  tickActiveUI();
  persistDocument(true);
  homeClient.sendHeartbeat(getHeartbeatPayload()).catch(() => {});
}

function extendByMinutes(addMins) {
  if (!appDoc.activeSession) return;
  appDoc.activeSession = extendFocusTarget(appDoc.activeSession, addMins);
  tickActiveUI();
  persistDocument(true);
  homeClient.sendHeartbeat(getHeartbeatPayload()).catch(() => {});
}

async function finishSession(overrideElapsedMs = null) {
  if (!appDoc.activeSession) return;
  const elapsed = overrideElapsedMs != null ? overrideElapsedMs : currentElapsedMs();
  const record = finalizeFocusSession(appDoc.activeSession, { elapsedMs: elapsed });
  appDoc.activeSession = null;
  appDoc.lastRecord = record;
  appDoc.history = [record, ...(appDoc.history || []).filter((x) => x.id !== record.id)].slice(0, MAX_HISTORY_RECORDS);
  appDoc.pendingOutbox = [
    ...(appDoc.pendingOutbox || []).filter((x) => x.record?.id !== record.id),
    {
      record,
      sessionSynced: false,
      homeworkSynced: !record.homeworkId,
      quarantined: false,
      completed: false,
      starSettlement: null,
      lastError: null,
    },
  ];
  brandDotEl.style.background = "#10b981";
  await persistDocument(true);
  renderHistory();
  renderConnectionPill();
  renderReview(record);
  await flushOutboxAndPersist();
  homeClient.sendHeartbeat(getHeartbeatPayload()).catch(() => {});
}

async function cancelSession() {
  appDoc.activeSession = null;
  pendingGapMs = 0;
  brandDotEl.style.background = "#10b981";
  await persistDocument(true);
  showScreen("setup");
  homeClient.sendHeartbeat(getHeartbeatPayload()).catch(() => {});
}

function handleRemoteCommand(cmd) {
  if (!cmd || !cmd.type) return;
  if (cmd.type === "start" && !appDoc.activeSession) {
    startSession(cmd.minutes || 20, cmd.goal || "专注学习", cmd.homeworkId || null, cmd.homeworkTitle || null);
  } else if (cmd.type === "state" && appDoc.activeSession) {
    switchState(Number(cmd.state));
  } else if (cmd.type === "extend" && appDoc.activeSession && cmd.sessionId === appDoc.activeSession.id) {
    extendByMinutes(Number(cmd.minutes || 5));
  } else if (cmd.type === "finish" && appDoc.activeSession) {
    finishSession();
  } else if (cmd.type === "reset" && appDoc.activeSession) {
    cancelSession();
  }
}

/* ===========================================================================
   Event Bindings
   =========================================================================== */
function updateStartButtonLabel() {
  const m = Math.min(180, Math.max(1, Math.round(Number(inputMinutesEl.value) || 20)));
  btnStartEl.textContent = `开始 ${m} 分钟专注`;
  document.querySelectorAll(".dur-chip").forEach((b) => {
    b.classList.toggle("active", Number(b.dataset.mins) === m);
  });
}

document.querySelectorAll(".chip-btn[data-goal]").forEach((btn) => {
  btn.addEventListener("click", () => {
    inputGoalEl.value = btn.dataset.goal;
  });
});

document.querySelectorAll(".dur-chip[data-mins]").forEach((btn) => {
  btn.addEventListener("click", () => {
    inputMinutesEl.value = btn.dataset.mins;
    updateStartButtonLabel();
  });
});

inputMinutesEl.addEventListener("input", updateStartButtonLabel);
btnStartEl.addEventListener("click", () => startSession(inputMinutesEl.value, inputGoalEl.value));

document.querySelectorAll(".state-btn[data-fstate]").forEach((btn) => {
  btn.addEventListener("click", () => switchState(Number(btn.dataset.fstate)));
});

ringStageEl.addEventListener("click", () => {
  if (!appDoc.activeSession) return;
  switchState(appDoc.activeSession.state === FOCUS_STATE.FOCUS ? FOCUS_STATE.DISTRACTED : FOCUS_STATE.FOCUS);
});

document.getElementById("btn-extend-5").addEventListener("click", () => extendByMinutes(5));
btnFinishEl.addEventListener("click", () => finishSession());
document.getElementById("btn-cancel").addEventListener("click", () => cancelSession());
document.getElementById("btn-new-round").addEventListener("click", () => {
  showScreen("setup");
  renderHistory();
});
btnRetrySyncEl.addEventListener("click", () => flushOutboxAndPersist());

// Gap Recovery Modal actions
document.getElementById("btn-gap-interrupted").addEventListener("click", () => {
  appDoc.activeSession = applyGapResolution(appDoc.activeSession, {
    mode: "mark_interrupted",
    gapMs: pendingGapMs,
    perfNowMs: performance.now(),
    wallNowMs: Date.now(),
  });
  pendingGapMs = 0;
  modalGapEl.classList.add("hidden");
  showScreen("active");
  tickActiveUI();
  persistDocument(true);
});

document.getElementById("btn-gap-ignore").addEventListener("click", () => {
  appDoc.activeSession = applyGapResolution(appDoc.activeSession, {
    mode: "ignore_gap",
    gapMs: pendingGapMs,
    perfNowMs: performance.now(),
    wallNowMs: Date.now(),
  });
  pendingGapMs = 0;
  modalGapEl.classList.add("hidden");
  showScreen("active");
  tickActiveUI();
  persistDocument(true);
});

document.getElementById("btn-gap-finish").addEventListener("click", () => {
  const preGapElapsed = appDoc.activeSession?.lastAnchorElapsedMs || 1000;
  pendingGapMs = 0;
  modalGapEl.classList.add("hidden");
  finishSession(preGapElapsed);
});

// Home Service Connection Modal
for (const preset of ALLOWED_SERVER_PRESETS) {
  const opt = document.createElement("option");
  opt.value = preset.url;
  opt.textContent = preset.label;
  selectServerPresetEl.appendChild(opt);
}

selectServerPresetEl.addEventListener("change", () => {
  inputServerUrlEl.value = selectServerPresetEl.value;
});

btnConnEl.addEventListener("click", () => {
  inputServerUrlEl.value = appDoc.settings.serverUrl || "";
  inputAuthTokenEl.value = appDoc.settings.authToken || "";
  selectServerPresetEl.value = ALLOWED_SERVER_PRESETS.some((p) => p.url === appDoc.settings.serverUrl)
    ? appDoc.settings.serverUrl
    : "";
  renderConnectionPill();
  modalConnEl.classList.remove("hidden");
});

document.getElementById("btn-close-conn").addEventListener("click", () => modalConnEl.classList.add("hidden"));

document.getElementById("btn-save-conn").addEventListener("click", async () => {
  appDoc.settings.serverUrl = normalizeServerUrl(inputServerUrlEl.value);
  appDoc.settings.authToken = inputAuthTokenEl.value.trim();
  homeClient.configure(appDoc.settings);
  modalConnEl.classList.add("hidden");
  await persistDocument(true);
  homeClient.startLiveChannels(getHeartbeatPayload);
  renderConnectionPill();
  await flushOutboxAndPersist();
});

// Host Lifecycle Events (confirmed suspend/sleep -> interrupted; willClose -> atomic flush!)
onHostLifecycleEvent((event) => {
  if (!event) return;
  if (event.type === "lifecycle.suspend" && appDoc.activeSession) {
    appDoc.activeSession.lastAnchorElapsedMs = currentElapsedMs();
    appDoc.activeSession.lastAnchorWallMs = Date.now();
    appDoc.activeSession.suspendedAtWallMs = Date.now();
    persistDocument(true);
  } else if (event.type === "lifecycle.resume" && appDoc.activeSession && appDoc.activeSession.suspendedAtWallMs) {
    const sleepGap = Math.max(0, Date.now() - appDoc.activeSession.suspendedAtWallMs);
    appDoc.activeSession = applyGapResolution(appDoc.activeSession, {
      mode: sleepGap >= 3000 ? "mark_interrupted" : "continue_current",
      gapMs: sleepGap,
      perfNowMs: performance.now(),
      wallNowMs: Date.now(),
    });
    tickActiveUI();
    persistDocument(true);
  } else if (event.type === "lifecycle.willClose") {
    homeClient.stopLiveChannels();
    persistDocument(true);
  }
});

async function init() {
  try {
    await callBridge("app.ready", { sdkVersion: "2.0.0" });
    const loaded = await callBridge("app.getDocument", {});
    docRevision = loaded.revision || 0;
    if (loaded.document && typeof loaded.document === "object") {
      appDoc = {
        ...appDoc,
        ...loaded.document,
        settings: { ...appDoc.settings, ...(loaded.document.settings || {}) },
        history: Array.isArray(loaded.document.history) ? loaded.document.history : [],
        pendingOutbox: Array.isArray(loaded.document.pendingOutbox) ? loaded.document.pendingOutbox : [],
      };
    }
  } catch {
    // Allow standalone preview even if bridge unavailable.
  }

  inputGoalEl.value = appDoc.settings.lastGoal || "专注学习";
  inputMinutesEl.value = String(appDoc.settings.lastMinutes || 20);
  updateStartButtonLabel();
  renderHistory();
  renderStarChip();

  homeClient.configure(appDoc.settings);
  homeClient.startLiveChannels(getHeartbeatPayload);
  renderConnectionPill();

  if (appDoc.activeSession) {
    const { session, unverifiedGapMs } = restoreSessionAfterReload(appDoc.activeSession, {
      perfNowMs: performance.now(),
      wallNowMs: Date.now(),
    });
    appDoc.activeSession = session;
    if (unverifiedGapMs > 0) {
      pendingGapMs = unverifiedGapMs;
      const mins = Math.max(1, Math.round(unverifiedGapMs / 60_000));
      gapDescEl.textContent = `距离上次保存「${session.goal}」已过去约 ${mins} 分钟，请选择如何处理这段离开的时间：`;
      showScreen("active");
      modalGapEl.classList.remove("hidden");
    } else {
      showScreen("active");
      tickActiveUI();
    }
  } else {
    showScreen("setup");
    if (docRevision === 0) {
      callBridge("app.publishSummary", {
        summary: buildDesktopSummary(appDoc, { elapsedMs: 0, wallNowMs: Date.now() }),
      }).catch(() => {});
    }
  }

  flushOutboxAndPersist().catch(() => {});
  setInterval(() => {
    if (appDoc.activeSession && pendingGapMs === 0) {
      tickActiveUI();
    }
  }, 250);
  setInterval(() => {
    if (appDoc.activeSession && pendingGapMs === 0) {
      persistDocument(true);
    }
  }, 15_000);
}

init();
