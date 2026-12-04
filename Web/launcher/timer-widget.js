const STORAGE_KEY = "xiaoya_desktop_timer_v1";
const MINUTE_MS = 60_000;
const PRESET_MINUTES = [5, 10, 15, 25, 45];
const SVG_NS = "http://www.w3.org/2000/svg";
const RING_RADIUS = 74;
const RING_CIRCUMFERENCE = 2 * Math.PI * RING_RADIUS;
const DEFAULT_TIMER = {
  mode: "countdown",
  minutes: 25,
  elapsedMs: 0,
  startedAt: null,
  soundEnabled: true,
};

function loadTimer() {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY));
    if (
      saved
      && ["countdown", "stopwatch"].includes(saved.mode)
      && Number.isInteger(saved.minutes) && saved.minutes >= 1 && saved.minutes <= 720
      && Number.isFinite(saved.elapsedMs) && saved.elapsedMs >= 0
      && (saved.startedAt === null || Number.isFinite(saved.startedAt))
    ) {
      return {
        ...DEFAULT_TIMER,
        ...saved,
        soundEnabled: typeof saved.soundEnabled === "boolean" ? saved.soundEnabled : true,
      };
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

function playGentleChime() {
  try {
    const AudioCtx = globalThis.AudioContext || globalThis.webkitAudioContext;
    if (!AudioCtx) return;
    const ctx = new AudioCtx();
    const now = ctx.currentTime;
    const notes = [523.25, 659.25, 783.99]; // C5 - E5 - G5 warm triad
    notes.forEach((freq, index) => {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = "sine";
      osc.frequency.setValueAtTime(freq, now + index * 0.14);
      gain.gain.setValueAtTime(0.0001, now + index * 0.14);
      gain.gain.exponentialRampToValueAtTime(0.12, now + index * 0.14 + 0.03);
      gain.gain.exponentialRampToValueAtTime(0.0001, now + index * 0.14 + 0.72);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(now + index * 0.14);
      osc.stop(now + index * 0.14 + 0.75);
    });
    setTimeout(() => {
      try {
        ctx.close();
      } catch {
        // Ignore audio context close error.
      }
    }, 1500);
  } catch {
    // Ignore audio errors when autoplay is blocked.
  }
}

function svgEl(tag, attrs = {}) {
  const el = document.createElementNS(SVG_NS, tag);
  for (const [key, value] of Object.entries(attrs)) {
    el.setAttribute(key, String(value));
  }
  return el;
}

function createIcon(kind) {
  const svg = svgEl("svg", {
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "currentColor",
    "stroke-width": "2.2",
    "stroke-linecap": "round",
    "stroke-linejoin": "round",
    "aria-hidden": "true",
  });
  if (kind === "play") {
    svg.append(svgEl("polygon", { points: "7 5 19 12 7 19 7 5", fill: "currentColor", stroke: "none" }));
  } else if (kind === "pause") {
    svg.append(
      svgEl("rect", { x: "6", y: "5", width: "4.2", height: "14", rx: "1.5", fill: "currentColor", stroke: "none" }),
      svgEl("rect", { x: "13.8", y: "5", width: "4.2", height: "14", rx: "1.5", fill: "currentColor", stroke: "none" }),
    );
  } else if (kind === "reset") {
    svg.append(
      svgEl("path", { d: "M3 12a9 9 0 1 0 3-6.7L3 8" }),
      svgEl("path", { d: "M3 3v5h5" }),
    );
  } else if (kind === "sound-on") {
    svg.append(
      svgEl("polygon", { points: "11 5 6 9 2 9 2 15 6 15 11 19 11 5" }),
      svgEl("path", { d: "M15.5 8.5a5 5 0 0 1 0 7" }),
      svgEl("path", { d: "M18.8 5.8a9 9 0 0 1 0 12.4" }),
    );
  } else if (kind === "sound-off") {
    svg.append(
      svgEl("polygon", { points: "11 5 6 9 2 9 2 15 6 15 11 19 11 5" }),
      svgEl("line", { x1: "22", y1: "9", x2: "16", y2: "15" }),
      svgEl("line", { x1: "16", y1: "9", x2: "22", y2: "15" }),
    );
  } else if (kind === "edit") {
    svg.append(
      svgEl("path", { d: "M12 20h9" }),
      svgEl("path", { d: "M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z" }),
    );
  }
  return svg;
}

function makeButton(text, className, ariaLabel) {
  const el = document.createElement("button");
  el.type = "button";
  el.className = className;
  if (text) el.textContent = text;
  if (ariaLabel) el.setAttribute("aria-label", ariaLabel);
  return el;
}

function buildDialSvg() {
  const svg = svgEl("svg", {
    class: "timer-ring-svg",
    viewBox: "0 0 180 180",
    "aria-hidden": "true",
  });

  // Subtle 12-hour clock ticks around the dial
  const ticksGroup = svgEl("g", { class: "timer-ring-ticks" });
  for (let i = 0; i < 12; i += 1) {
    const angle = (i * 30) * (Math.PI / 180);
    const isMajor = i % 3 === 0;
    const innerR = isMajor ? 58 : 61;
    const outerR = 64.5;
    ticksGroup.append(svgEl("line", {
      x1: (90 + innerR * Math.sin(angle)).toFixed(2),
      y1: (90 - innerR * Math.cos(angle)).toFixed(2),
      x2: (90 + outerR * Math.sin(angle)).toFixed(2),
      y2: (90 - outerR * Math.cos(angle)).toFixed(2),
      class: isMajor ? "timer-tick major" : "timer-tick",
    }));
  }

  const track = svgEl("circle", {
    class: "timer-ring-track",
    cx: "90",
    cy: "90",
    r: String(RING_RADIUS),
  });

  const progress = svgEl("circle", {
    class: "timer-ring-progress",
    cx: "90",
    cy: "90",
    r: String(RING_RADIUS),
    "stroke-dasharray": RING_CIRCUMFERENCE.toFixed(2),
    "stroke-dashoffset": "0",
    transform: "rotate(-90 90 90)",
  });

  const knobGroup = svgEl("g", {
    class: "timer-ring-knob-group",
    transform: "rotate(0 90 90)",
  });
  const knob = svgEl("circle", {
    class: "timer-ring-knob",
    cx: "90",
    cy: String(90 - RING_RADIUS),
    r: "4.6",
  });
  knobGroup.append(knob);

  svg.append(ticksGroup, track, progress, knobGroup);
  return { svg, progress, knobGroup };
}

export function buildTimerWidget(editing) {
  timer ??= loadTimer();
  let isCustomOpen = false;
  let lastActionIcon = "";
  let lastSoundState = null;

  const widget = document.createElement("div");
  widget.className = "timer-widget";
  widget.tabIndex = editing ? -1 : 0;

  // 1. Header: Segmented Mode Switch + Sound Toggle
  const header = document.createElement("div");
  header.className = "timer-header";

  const modes = document.createElement("div");
  modes.className = "timer-mode";
  modes.setAttribute("role", "group");
  modes.setAttribute("aria-label", "计时方式");
  const modeButtons = new Map([
    ["countdown", makeButton("倒计时", "timer-mode-button")],
    ["stopwatch", makeButton("正计时", "timer-mode-button")],
  ]);
  modes.append(...modeButtons.values());

  const soundBtn = makeButton("", "timer-icon-btn timer-sound-btn", "提示音开关");
  header.append(modes, soundBtn);

  // 2. Center Stage: SVG Progress Dial + Interactive Reading + Inline Custom Form
  const stage = document.createElement("div");
  stage.className = "timer-stage";

  const dial = document.createElement("div");
  dial.className = "timer-dial";
  const { svg: ringSvg, progress: ringProgress, knobGroup: ringKnobGroup } = buildDialSvg();

  const readoutWrap = document.createElement("div");
  readoutWrap.className = "timer-readout";

  const readingBtn = document.createElement("button");
  readingBtn.type = "button";
  readingBtn.className = "timer-reading-btn";
  readingBtn.setAttribute("aria-label", "点击自定义时长");
  const display = document.createElement("span");
  display.className = "timer-reading";
  display.setAttribute("role", "timer");
  readingBtn.append(display);

  const subStatus = document.createElement("span");
  subStatus.className = "timer-substatus";
  subStatus.setAttribute("role", "status");

  readoutWrap.append(readingBtn, subStatus);

  // Compact horizontal bar progress (shown only in ultra-short strip mode via CSS container query)
  const linearTrack = document.createElement("div");
  linearTrack.className = "timer-linear-track";
  const linearFill = document.createElement("div");
  linearFill.className = "timer-linear-fill";
  linearTrack.append(linearFill);

  // Inline custom duration stepper popover inside the dial
  const customForm = document.createElement("form");
  customForm.className = "timer-custom-form";
  customForm.hidden = true;

  const customRow = document.createElement("div");
  customRow.className = "timer-custom-row";
  const minusBtn = makeButton("-5", "timer-step-btn", "减少 5 分钟");
  const minutesInput = document.createElement("input");
  minutesInput.type = "number";
  minutesInput.min = "1";
  minutesInput.max = "720";
  minutesInput.step = "1";
  minutesInput.className = "timer-custom-input";
  minutesInput.setAttribute("aria-label", "倒计时分钟数");
  minutesInput.required = true;
  const plusBtn = makeButton("+5", "timer-step-btn", "增加 5 分钟");
  customRow.append(minusBtn, minutesInput, plusBtn);

  const customActions = document.createElement("div");
  customActions.className = "timer-custom-actions";
  const customUnit = document.createElement("span");
  customUnit.className = "timer-custom-unit";
  customUnit.textContent = "分钟";
  const customCancel = makeButton("取消", "timer-mini-btn");
  const customConfirm = makeButton("确定", "timer-mini-btn primary");
  customConfirm.type = "submit";
  customActions.append(customUnit, customCancel, customConfirm);
  customForm.append(customRow, customActions);

  dial.append(ringSvg, readoutWrap, customForm);
  stage.append(dial, linearTrack);

  // 3. Quick Presets Row (Idle/Paused Countdown) OR Quick Extend Row (Running Countdown)
  const quickBar = document.createElement("div");
  quickBar.className = "timer-quick-bar";

  const presetRow = document.createElement("div");
  presetRow.className = "timer-chip-row";
  presetRow.setAttribute("role", "group");
  presetRow.setAttribute("aria-label", "快捷时长");
  const presetButtons = new Map();
  for (const mins of PRESET_MINUTES) {
    const chip = makeButton(`${mins}分`, "timer-chip", `设为 ${mins} 分钟`);
    presetButtons.set(mins, chip);
    presetRow.append(chip);
  }
  const customChip = makeButton("", "timer-chip timer-chip-custom", "自定义分钟数");
  customChip.append(createIcon("edit"));
  presetRow.append(customChip);

  const extendRow = document.createElement("div");
  extendRow.className = "timer-chip-row";
  extendRow.hidden = true;
  const addOneBtn = makeButton("+1分", "timer-chip timer-chip-extend", "延长 1 分钟");
  const addFiveBtn = makeButton("+5分", "timer-chip timer-chip-extend", "延长 5 分钟");
  extendRow.append(addOneBtn, addFiveBtn);

  quickBar.append(presetRow, extendRow);

  // 4. Primary & Secondary Actions
  const actions = document.createElement("div");
  actions.className = "timer-actions";

  const toggleBtn = makeButton("", "timer-action timer-action-primary");
  const toggleIconWrap = document.createElement("span");
  toggleIconWrap.className = "timer-action-icon";
  const toggleText = document.createElement("span");
  toggleBtn.append(toggleIconWrap, toggleText);

  const resetBtn = makeButton("", "timer-action timer-action-secondary", "重置计时器");
  const resetIconWrap = document.createElement("span");
  resetIconWrap.className = "timer-action-icon";
  resetIconWrap.append(createIcon("reset"));
  const resetText = document.createElement("span");
  resetText.className = "timer-reset-label";
  resetText.textContent = "重置";
  resetBtn.append(resetIconWrap, resetText);

  actions.append(toggleBtn, resetBtn);
  widget.append(header, stage, quickBar, actions);

  const syncSoundIcon = () => {
    if (lastSoundState === timer.soundEnabled) return;
    lastSoundState = timer.soundEnabled;
    soundBtn.replaceChildren(createIcon(timer.soundEnabled ? "sound-on" : "sound-off"));
    soundBtn.setAttribute("aria-pressed", String(timer.soundEnabled));
    soundBtn.title = timer.soundEnabled ? "结束提示音：已开启" : "结束提示音：已静音";
  };

  widget.updateTimer = (now) => {
    const current = timerSnapshot(timer, now);
    if (current.finished && timer.startedAt !== null) {
      saveTimer({ elapsedMs: current.elapsed, startedAt: null });
      if (timer.soundEnabled) {
        playGentleChime();
      }
    }

    if (display.textContent !== current.text) {
      display.textContent = current.text;
    }

    const stateTag = current.finished
      ? "finished"
      : current.running
        ? "running"
        : current.elapsed > 0
          ? "paused"
          : "idle";

    widget.dataset.mode = timer.mode;
    widget.dataset.state = stateTag;
    widget.dataset.longTime = String(current.text.length > 5);
    widget.dataset.finished = String(current.finished);

    // Smooth circular & linear progress ratio (0..1)
    const ratio = timer.mode === "countdown"
      ? (current.finished ? 1 : Math.max(0, Math.min(1, 1 - current.elapsed / (timer.minutes * MINUTE_MS))))
      : (current.elapsed % MINUTE_MS) / MINUTE_MS;

    const dashOffset = RING_CIRCUMFERENCE * (1 - ratio);
    ringProgress.setAttribute("stroke-dashoffset", dashOffset.toFixed(2));
    ringKnobGroup.setAttribute("transform", `rotate(${(ratio * 360).toFixed(2)} 90 90)`);
    ringKnobGroup.style.opacity = ratio > 0.005 ? "1" : "0";
    linearFill.style.transform = `scaleX(${ratio.toFixed(4)})`;

    // Status caption
    let caption = "";
    if (timer.mode === "countdown") {
      if (current.finished) caption = "时间到啦";
      else if (current.running) caption = "专注进行中";
      else if (current.elapsed > 0) caption = "已暂停";
      else caption = `${timer.minutes} 分钟倒计时`;
    } else {
      if (current.running) caption = "正计时中";
      else if (current.elapsed > 0) caption = "已暂停";
      else caption = "准备开始";
    }
    if (subStatus.textContent !== caption) subStatus.textContent = caption;

    // Primary button icon & label
    const nextLabel = current.running ? "暂停" : current.finished ? "再来一次" : current.elapsed > 0 ? "继续" : "开始";
    const nextIcon = current.running ? "pause" : "play";
    if (toggleText.textContent !== nextLabel) toggleText.textContent = nextLabel;
    if (lastActionIcon !== nextIcon) {
      lastActionIcon = nextIcon;
      toggleIconWrap.replaceChildren(createIcon(nextIcon));
    }

    syncSoundIcon();

    // Quick bar visibility: countdown presets when idle/finished, +1/+5 extend when running/paused
    const isCountdown = timer.mode === "countdown";
    quickBar.hidden = !isCountdown || isCustomOpen;
    const showExtend = isCountdown && (current.running || current.elapsed > 0) && !current.finished;
    presetRow.hidden = showExtend;
    extendRow.hidden = !showExtend;

    for (const [mins, chip] of presetButtons) {
      chip.setAttribute("aria-pressed", String(timer.minutes === mins));
      chip.disabled = editing || isCustomOpen;
    }
    customChip.disabled = editing || isCustomOpen;
    addOneBtn.disabled = editing || isCustomOpen || timer.minutes >= 720;
    addFiveBtn.disabled = editing || isCustomOpen || timer.minutes >= 720;

    for (const [mode, modeButton] of modeButtons) {
      modeButton.setAttribute("aria-pressed", String(timer.mode === mode));
      modeButton.disabled = editing || current.running || isCustomOpen;
    }

    const canEditDuration = isCountdown && !current.running && !editing && !isCustomOpen;
    readingBtn.disabled = !canEditDuration;
    readingBtn.title = canEditDuration ? "点击修改倒计时分钟数" : "";
    soundBtn.disabled = editing;
    toggleBtn.disabled = editing || isCustomOpen;
    resetBtn.disabled = editing || isCustomOpen || (!current.running && current.elapsed === 0 && !current.finished);
  };

  const refresh = () => widget.updateTimer(Date.now());

  const openCustomDuration = () => {
    if (editing || timer.mode !== "countdown") return;
    const current = timerSnapshot(timer, Date.now());
    if (current.running) return;
    isCustomOpen = true;
    minutesInput.value = String(timer.minutes);
    readoutWrap.hidden = true;
    customForm.hidden = false;
    refresh();
    minutesInput.focus();
    minutesInput.select();
  };

  const closeCustomDuration = () => {
    isCustomOpen = false;
    customForm.hidden = true;
    readoutWrap.hidden = false;
    refresh();
  };

  const clampMinutes = (val) => Math.max(1, Math.min(720, Math.round(val)));

  for (const [mode, modeButton] of modeButtons) {
    modeButton.addEventListener("click", () => {
      if (mode === timer.mode) return;
      saveTimer({ mode, elapsedMs: 0, startedAt: null });
      refresh();
    });
  }

  soundBtn.addEventListener("click", () => {
    saveTimer({ soundEnabled: !timer.soundEnabled });
    refresh();
  });

  readingBtn.addEventListener("click", openCustomDuration);
  customChip.addEventListener("click", openCustomDuration);

  for (const [mins, chip] of presetButtons) {
    chip.addEventListener("click", () => {
      saveTimer({ mode: "countdown", minutes: mins, elapsedMs: 0, startedAt: null });
      refresh();
    });
  }

  const extendBy = (deltaMinutes) => {
    const nextMinutes = clampMinutes(timer.minutes + deltaMinutes);
    saveTimer({ minutes: nextMinutes });
    refresh();
  };
  addOneBtn.addEventListener("click", () => extendBy(1));
  addFiveBtn.addEventListener("click", () => extendBy(5));

  minusBtn.addEventListener("click", () => {
    const val = Number.parseInt(minutesInput.value, 10) || timer.minutes;
    minutesInput.value = String(clampMinutes(val - 5));
    minutesInput.focus();
  });
  plusBtn.addEventListener("click", () => {
    const val = Number.parseInt(minutesInput.value, 10) || timer.minutes;
    minutesInput.value = String(clampMinutes(val + 5));
    minutesInput.focus();
  });
  customCancel.addEventListener("click", closeCustomDuration);

  customForm.addEventListener("submit", (event) => {
    event.preventDefault();
    if (!minutesInput.checkValidity()) return;
    saveTimer({ minutes: clampMinutes(minutesInput.valueAsNumber), elapsedMs: 0, startedAt: null });
    closeCustomDuration();
  });

  customForm.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    event.stopPropagation();
    closeCustomDuration();
  });

  const handleToggle = () => {
    const now = Date.now();
    const current = timerSnapshot(timer, now);
    saveTimer(
      current.running
        ? { elapsedMs: current.elapsed, startedAt: null }
        : { elapsedMs: current.finished ? 0 : current.elapsed, startedAt: now },
    );
    refresh();
  };

  const handleReset = () => {
    saveTimer({ elapsedMs: 0, startedAt: null });
    refresh();
  };

  toggleBtn.addEventListener("click", handleToggle);
  resetBtn.addEventListener("click", handleReset);

  widget.addEventListener("keydown", (event) => {
    if (editing || isCustomOpen || event.target instanceof HTMLInputElement) return;
    if (event.code === "Space" && event.target === widget) {
      event.preventDefault();
      handleToggle();
    } else if ((event.key === "r" || event.key === "R") && !event.metaKey && !event.ctrlKey) {
      event.preventDefault();
      handleReset();
    }
  });

  refresh();
  return widget;
}
