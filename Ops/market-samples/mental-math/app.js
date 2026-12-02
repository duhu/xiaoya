// 口算小达人 — 小芽学习桌面 Tier 2/3 标准示例应用（零依赖、严格 CSP）

const STORAGE_KEY = "xiaoya_mental_math_v1";
const DAILY_GOAL = 15;

// --- Zero-dependency Bridge v2 client ---
const pendingBridge = new Map();
let bridgeReady = false;

function isInXiaoyaHost() {
  return Boolean(window.webkit?.messageHandlers?.xiaoyaBridge);
}

function makeReqId() {
  return typeof crypto !== "undefined" && crypto.randomUUID
    ? crypto.randomUUID()
    : `mm-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

window.__xiaoyaHostReceive = function (msg) {
  if (!msg || typeof msg !== "object") return;
  if (msg.kind === "response" && msg.requestId && pendingBridge.has(msg.requestId)) {
    const { resolve, reject } = pendingBridge.get(msg.requestId);
    pendingBridge.delete(msg.requestId);
    if (msg.ok) resolve(msg.result);
    else reject(Object.assign(new Error(msg.error?.message || "Bridge error"), { code: msg.error?.code }));
  }
};

function callBridge(method, params = {}) {
  if (!isInXiaoyaHost()) return Promise.resolve(null);
  return new Promise((resolve, reject) => {
    const requestId = makeReqId();
    pendingBridge.set(requestId, { resolve, reject });
    try {
      window.webkit.messageHandlers.xiaoyaBridge.postMessage({
        protocolVersion: 2,
        requestId,
        method,
        params,
      });
    } catch (err) {
      pendingBridge.delete(requestId);
      reject(err);
    }
  });
}

// --- WebAudio gentle chimes ---
let audioCtx = null;
function playTone(ok) {
  if (!state.soundEnabled) return;
  try {
    const Ctx = window.AudioContext || window.webkitAudioContext;
    if (!Ctx) return;
    if (!audioCtx) audioCtx = new Ctx();
    const now = audioCtx.currentTime;
    const osc = audioCtx.createOscillator();
    const gain = audioCtx.createGain();
    osc.type = ok ? "sine" : "triangle";
    osc.frequency.setValueAtTime(ok ? 587.33 : 240, now);
    if (ok) osc.frequency.exponentialRampToValueAtTime(880, now + 0.14);
    gain.gain.setValueAtTime(0.11, now);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.22);
    osc.connect(gain);
    gain.connect(audioCtx.destination);
    osc.start(now);
    osc.stop(now + 0.24);
  } catch {}
}

// --- App state ---
function todayKey() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

const state = {
  level: "add20",
  soundEnabled: true,
  dayKey: todayKey(),
  todaySolved: 0,
  todayCorrect: 0,
  streak: 0,
  bestStreak: 0,
  docRevision: 0,
  current: null,
  locked: false,
};

const questionEl = document.getElementById("mm-question");
const feedbackEl = document.getElementById("mm-feedback");
const choicesEl = document.getElementById("mm-choices");
const statsEl = document.getElementById("mm-stats");
const goalLabelEl = document.getElementById("mm-goal-label");
const progressFillEl = document.getElementById("mm-progress-fill");
const bestEl = document.getElementById("mm-best");
const btnSoundEl = document.getElementById("btn-sound");

function randInt(lo, hi) {
  return lo + Math.floor(Math.random() * (hi - lo + 1));
}

function generateQuestion(level) {
  let a = 0;
  let b = 0;
  let op = "+";
  let answer = 0;

  if (level === "add20") {
    if (Math.random() < 0.55) {
      a = randInt(2, 15);
      b = randInt(1, 20 - a);
      op = "+";
      answer = a + b;
    } else {
      a = randInt(5, 20);
      b = randInt(1, a - 1);
      op = "-";
      answer = a - b;
    }
  } else if (level === "add100") {
    if (Math.random() < 0.5) {
      a = randInt(12, 75);
      b = randInt(5, 99 - a);
      op = "+";
      answer = a + b;
    } else {
      a = randInt(24, 98);
      b = randInt(6, a - 5);
      op = "-";
      answer = a - b;
    }
  } else {
    a = randInt(2, 9);
    b = randInt(2, 9);
    op = "×";
    answer = a * b;
  }

  const options = new Set([answer]);
  let guard = 0;
  while (options.size < 4 && guard < 40) {
    guard += 1;
    const spread = level === "mul9" ? randInt(-9, 9) : randInt(-5, 5);
    const cand = answer + spread;
    if (cand >= 0 && cand !== answer) options.add(cand);
  }
  const shuffled = Array.from(options).sort(() => Math.random() - 0.5);
  return { text: `${a} ${op} ${b} = ?`, answer, options: shuffled };
}

function persistState() {
  const payload = {
    level: state.level,
    soundEnabled: state.soundEnabled,
    dayKey: state.dayKey,
    todaySolved: state.todaySolved,
    todayCorrect: state.todayCorrect,
    streak: state.streak,
    bestStreak: state.bestStreak,
  };
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(payload));
  } catch {}

  if (!bridgeReady) return;
  callBridge("app.saveDocument", {
    document: payload,
    expectedRevision: state.docRevision,
    summary: buildSummary(),
  })
    .then((res) => {
      if (typeof res?.savedRevision === "number") state.docRevision = res.savedRevision;
    })
    .catch(() => {});
}

function buildSummary() {
  return {
    title: "口算小达人",
    subtitle: `今日答对 ${state.todayCorrect}/${DAILY_GOAL} 题 · 最高连对 ${state.bestStreak}`,
    badge: state.todayCorrect >= DAILY_GOAL ? "已达标" : "练习中",
    tone: state.todayCorrect >= DAILY_GOAL ? "success" : "accent",
    progress: {
      current: Math.min(state.todayCorrect, DAILY_GOAL),
      total: DAILY_GOAL,
    },
  };
}

function renderMeta() {
  statsEl.textContent = `今日 ${state.todayCorrect} 题 · 连对 ${state.streak}`;
  const pct = Math.min(100, Math.round((state.todayCorrect / DAILY_GOAL) * 100));
  goalLabelEl.textContent =
    state.todayCorrect >= DAILY_GOAL
      ? `今日目标已完成！（${state.todayCorrect} 题）`
      : `今日目标：${state.todayCorrect} / ${DAILY_GOAL} 题`;
  progressFillEl.style.width = `${pct}%`;
  bestEl.textContent = `最高连对：${state.bestStreak}`;
  btnSoundEl.textContent = state.soundEnabled ? "🔊" : "🔇";

  for (const btn of document.querySelectorAll(".mm-pill")) {
    btn.classList.toggle("active", btn.dataset.level === state.level);
  }
}

function nextQuestion() {
  state.locked = false;
  state.current = generateQuestion(state.level);
  questionEl.textContent = state.current.text;
  feedbackEl.textContent = "选出正确答案吧！";
  feedbackEl.className = "mm-feedback";
  choicesEl.textContent = "";

  for (const val of state.current.options) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "mm-choice-btn";
    btn.textContent = String(val);
    btn.addEventListener("click", () => handleAnswer(val, btn));
    choicesEl.appendChild(btn);
  }
}

function handleAnswer(val, btnEl) {
  if (state.locked || !state.current) return;
  if (state.dayKey !== todayKey()) {
    state.dayKey = todayKey();
    state.todaySolved = 0;
    state.todayCorrect = 0;
  }
  state.todaySolved += 1;

  if (val === state.current.answer) {
    state.locked = true;
    state.todayCorrect += 1;
    state.streak += 1;
    state.bestStreak = Math.max(state.bestStreak, state.streak);
    btnEl.classList.add("correct");
    feedbackEl.textContent = state.streak >= 3 ? `太棒啦！已经连续答对 ${state.streak} 题！` : "答对啦！真厉害！";
    feedbackEl.className = "mm-feedback ok";
    playTone(true);
    renderMeta();
    persistState();
    setTimeout(nextQuestion, 520);
  } else {
    state.streak = 0;
    btnEl.classList.add("wrong");
    feedbackEl.textContent = "差一点点，再仔细算一算～";
    feedbackEl.className = "mm-feedback err";
    playTone(false);
    renderMeta();
    persistState();
  }
}

for (const pill of document.querySelectorAll(".mm-pill")) {
  pill.addEventListener("click", () => {
    state.level = pill.dataset.level || "add20";
    renderMeta();
    persistState();
    nextQuestion();
  });
}

btnSoundEl.addEventListener("click", () => {
  state.soundEnabled = !state.soundEnabled;
  renderMeta();
  persistState();
});

async function boot() {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw) {
      const saved = JSON.parse(raw);
      if (saved.level) state.level = saved.level;
      if (typeof saved.soundEnabled === "boolean") state.soundEnabled = saved.soundEnabled;
      if (saved.dayKey === todayKey()) {
        state.todaySolved = Number(saved.todaySolved || 0);
        state.todayCorrect = Number(saved.todayCorrect || 0);
        state.streak = Number(saved.streak || 0);
      }
      state.bestStreak = Number(saved.bestStreak || 0);
    }
  } catch {}

  renderMeta();
  nextQuestion();

  if (isInXiaoyaHost()) {
    try {
      await callBridge("app.ready", { sdkVersion: "2.0.0" });
      bridgeReady = true;
      const docRes = await callBridge("app.getDocument", {});
      if (typeof docRes?.revision === "number") state.docRevision = docRes.revision;
      const d = docRes?.document;
      if (d && typeof d === "object") {
        if (d.level) state.level = d.level;
        if (typeof d.soundEnabled === "boolean") state.soundEnabled = d.soundEnabled;
        if (d.dayKey === todayKey()) {
          state.todaySolved = Math.max(state.todaySolved, Number(d.todaySolved || 0));
          state.todayCorrect = Math.max(state.todayCorrect, Number(d.todayCorrect || 0));
          state.streak = Math.max(state.streak, Number(d.streak || 0));
        }
        state.bestStreak = Math.max(state.bestStreak, Number(d.bestStreak || 0));
        renderMeta();
      }
      await callBridge("app.publishSummary", { summary: buildSummary() });
    } catch {}
  }
}

boot();
