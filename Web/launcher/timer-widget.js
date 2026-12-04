const STORAGE_KEY = "xiaoya_desktop_timer_v1";
const MINUTE_MS = 60_000;
const DEFAULT_TIMER = { mode: "countdown", minutes: 25, elapsedMs: 0, startedAt: null };

function loadTimer() {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY));
    if (saved && ["countdown", "stopwatch"].includes(saved.mode)
        && Number.isInteger(saved.minutes) && saved.minutes >= 1 && saved.minutes <= 720
        && Number.isFinite(saved.elapsedMs) && saved.elapsedMs >= 0
        && (saved.startedAt === null || Number.isFinite(saved.startedAt))) {
      return saved;
    }
  } catch {
    // The timer still works when storage is unavailable.
  }
  return { ...DEFAULT_TIMER };
}

let timer;

function saveTimer(changes) {
  timer = { ...timer, ...changes };
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(timer));
  } catch {
    // Storage failure does not interrupt the current session.
  }
}

export function timerSnapshot(state, now) {
  const duration = state.minutes * MINUTE_MS;
  const elapsed = state.elapsedMs + (state.startedAt === null ? 0 : Math.max(0, now - state.startedAt));
  const finished = state.mode === "countdown" && elapsed >= duration;
  const remaining = state.mode === "countdown" ? Math.max(0, duration - elapsed) : elapsed;
  const seconds = state.mode === "countdown" ? Math.ceil(remaining / 1000) : Math.floor(remaining / 1000);
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor(seconds / 60) % 60;
  const display = [minutes, seconds % 60].map((part) => String(part).padStart(2, "0")).join(":");
  return {
    text: hours ? hours + ":" + display : display,
    elapsed: finished ? duration : elapsed,
    finished,
    running: !finished && state.startedAt !== null,
  };
}

function button(text, className) {
  const element = document.createElement("button");
  element.type = "button";
  element.className = className;
  element.textContent = text;
  return element;
}

export function buildTimerWidget(editing) {
  timer ??= loadTimer();
  const widget = document.createElement("div");
  widget.className = "timer-widget";
  const header = document.createElement("div");
  header.className = "timer-header";
  const title = document.createElement("strong");
  title.textContent = "计时器";
  const modes = document.createElement("div");
  modes.className = "timer-mode";
  modes.setAttribute("role", "group");
  modes.setAttribute("aria-label", "计时方式");
  const modeButtons = new Map([
    ["countdown", button("倒计时", "timer-mode-button")],
    ["stopwatch", button("正计时", "timer-mode-button")],
  ]);
  modes.append(...modeButtons.values());
  header.append(title, modes);

  const dial = document.createElement("div");
  dial.className = "timer-dial";
  const display = document.createElement("span");
  display.className = "timer-reading";
  display.setAttribute("role", "timer");
  const setTime = button("设时长", "timer-set-time");
  const duration = document.createElement("form");
  duration.className = "timer-duration";
  duration.hidden = true;
  const durationLabel = document.createElement("label");
  const minutes = document.createElement("input");
  minutes.type = "number";
  minutes.min = "1";
  minutes.max = "720";
  minutes.step = "1";
  minutes.setAttribute("aria-label", "倒计时分钟数");
  minutes.required = true;
  durationLabel.append(minutes, " 分钟");
  const confirm = button("确定", "timer-action timer-action-secondary");
  confirm.type = "submit";
  duration.append(durationLabel, confirm);
  const status = document.createElement("span");
  status.className = "timer-status";
  status.setAttribute("role", "status");
  dial.append(display, setTime, duration, status);

  const toggle = button("开始", "timer-action timer-action-primary");
  const reset = button("重置", "timer-action timer-action-secondary");
  const actions = document.createElement("div");
  actions.className = "timer-actions";
  actions.append(toggle, reset);
  widget.append(header, dial, actions);

  widget.updateTimer = (now) => {
    const current = timerSnapshot(timer, now);
    if (current.finished && timer.startedAt !== null) {
      saveTimer({ elapsedMs: current.elapsed, startedAt: null });
    }
    if (display.textContent !== current.text) display.textContent = current.text;
    widget.dataset.mode = timer.mode;
    widget.dataset.longTime = String(current.text.length > 5);
    widget.dataset.finished = String(current.finished);
    const progress = timer.mode === "countdown"
      ? 1 - current.elapsed / (timer.minutes * MINUTE_MS) : current.elapsed % MINUTE_MS / MINUTE_MS;
    widget.style.setProperty("--timer-progress", `${current.finished ? 100 : Math.max(0, progress) * 100}%`);
    const action = current.running ? "暂停" : current.finished ? "重新开始" : current.elapsed ? "继续" : "开始";
    if (toggle.textContent !== action) toggle.textContent = action;
    const message = current.finished ? "时间到" : "";
    if (status.textContent !== message) status.textContent = message;
    for (const [mode, modeButton] of modeButtons) {
      modeButton.setAttribute("aria-pressed", String(timer.mode === mode));
      modeButton.disabled = editing || current.running || !duration.hidden;
    }
    setTime.hidden = timer.mode !== "countdown" || current.running || !duration.hidden;
    setTime.disabled = editing;
    toggle.disabled = editing || !duration.hidden;
    reset.disabled = editing || !duration.hidden;
  };

  const refresh = () => widget.updateTimer(Date.now());
  const closeDuration = () => {
    duration.hidden = true;
    display.hidden = false;
    refresh();
    setTime.focus();
  };
  for (const [mode, modeButton] of modeButtons) {
    modeButton.addEventListener("click", () => {
      if (mode === timer.mode) return;
      saveTimer({ mode, elapsedMs: 0, startedAt: null });
      refresh();
    });
  }
  setTime.addEventListener("click", () => {
    minutes.value = String(timer.minutes);
    display.hidden = true;
    duration.hidden = false;
    refresh();
    minutes.focus();
    minutes.select();
  });
  duration.addEventListener("submit", (event) => {
    event.preventDefault();
    if (!minutes.checkValidity()) return;
    saveTimer({ minutes: minutes.valueAsNumber, elapsedMs: 0, startedAt: null });
    closeDuration();
  });
  duration.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    event.stopPropagation();
    closeDuration();
  });
  toggle.addEventListener("click", () => {
    const now = Date.now();
    const current = timerSnapshot(timer, now);
    saveTimer(current.running
      ? { elapsedMs: current.elapsed, startedAt: null }
      : { elapsedMs: current.finished ? 0 : current.elapsed, startedAt: now });
    refresh();
  });
  reset.addEventListener("click", () => {
    saveTimer({ elapsedMs: 0, startedAt: null });
    refresh();
  });
  refresh();
  return widget;
}
