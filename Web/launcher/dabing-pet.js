import {
  DABING_SCARF_STYLES,
  computeDabingCelebrationPose,
  drawDabingCelebration,
  drawDabingCompanion,
  getDabingScarfStyle,
} from "../apps/focus-timer/orchard/dabing_sprite.js";
import {
  applyCareAction,
  applyGentleCareDecay,
  applyOrchardPetSync,
  clampMeter,
  computeBondInfo,
  createInitialPetProfile,
  formatLocalDateKey,
  performDailyCheckIn,
  stepPatrolWalk,
} from "./dabing-pet-engine.js";

const STORAGE_KEY = "xiaoya_dabing_desktop_pet_v1";

const SNACKS = [
  { emoji: "🍎", name: "脆甜苹果片", line: "咔嚓咔嚓！苹果脆片真香～" },
  { emoji: "🍑", name: "蜜桃小饼干", line: "唔姆唔姆，桃子味好好吃！" },
  { emoji: "🍊", name: "阳光甜橙糖", line: "酸酸甜甜，元气满满啦！" },
  { emoji: "🍐", name: "清露雪梨干", line: "润润嗓子，陪你继续加油！" },
];

const PET_LINES = {
  wake: ["唔…睡得好香呀，伸个懒腰！", "早呀！大饼醒过来陪你啦～", "揉揉眼睛，今天也要开心学习哦！"],
  pet: ["嘿嘿，摸头最舒服啦～", "尾巴摇起来啦，最喜欢你了！", "贴贴！再摸一下好不好？", "大饼感觉充满了能量！"],
  focus: ["嘘～大饼乖乖趴着，陪你专心长大", "认真的时候最酷啦，大饼帮你守着角落", "加油加油，大饼等你这轮结束一起玩！"],
  sleep: ["呼呼…去梦里追毛线球啦…", "困困的，先打个小盹哦…", "大饼在角落里安心睡着啦"],
  playStart: ["耶！毛线球来啦，点毛线球和我接球！", "看我飞扑接球！点小球继续颠～"],
  playHit: ["接住啦！", "漂亮！再来一球！", "嘿咻！大饼超敏捷的！", "毛线球飞起来啦！"],
  patrolStart: ["哒哒哒～大饼去桌面巡逻散个步！", "伸展一下四条小短腿，巡逻开始！", "去那边闻闻有没有小蝴蝶～"],
  patrolEnd: ["巡逻完毕！桌面一切安全，乖乖坐好～", "散完步好舒服呀，回来陪你啦！"],
  drink: ["咕嘟咕嘟～小朋友也要记得喝口温水哦！", "清凉解渴！喝完水更有精神啦～"],
  groom: ["毛线梳得蓬松软乎乎，好舒服呀～", "嘿嘿，现在是大饼最帅的蓬松造型！"],
  focusWin: ["太棒啦！！刚刚完成一轮专注，大饼为你欢呼！", "哇塞！专注打卡成功，亲密 +10 啦！"],
};

function pick(list) {
  return list[Math.floor(Math.random() * list.length)];
}

function loadSavedPetState() {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" ? parsed : {};
  } catch {
    return {};
  }
}

function savePetState(profile) {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(profile));
  } catch {}
}

export function initDabingDesktopPet({ onVisibilityChange } = {}) {
  const profile = createInitialPetProfile(loadSavedPetState(), new Date());
  applyGentleCareDecay(profile, Date.now());

  const runtime = {
    mode: "sleep", // sleep | rest | curious | happy | play | snack | patrol | drink | groom
    modeUntilMs: 0,
    nextAutoChangeMs: performance.now() + 18_000,
    focusActive: false,
    isEditingDesktop: false,
    playCombo: 0,
    pointerInside: false,
    scarfMenuOpen: false,

    particles: [],
    zzzTimer: 0,
    stepPuffTimer: 0,
    yarn: null,
    snackFlight: null,
    patrolTargetX: null,
    patrolSpeed: 74,
    drinkElapsed: 0,
    groomElapsed: 0,
  };

  function persist() {
    savePetState({
      ...profile,
      mood: Math.round(profile.mood),
      energy: Math.round(profile.energy),
      hydration: Math.round(profile.hydration),
      fluff: Math.round(profile.fluff),
    });
  }

  // Build floating DOM container
  const root = document.createElement("aside");
  root.id = "dabing-pet-root";
  root.className = "dabing-pet-root";
  root.setAttribute("aria-label", "桌面陪伴宠物大饼");

  const bubbleEl = document.createElement("div");
  bubbleEl.className = "dabing-bubble hidden";

  // Compact hover Care Status Card (4 care meters + bond level + daily check-in streak)
  const careCard = document.createElement("div");
  careCard.className = "dabing-care-card";

  const canvas = document.createElement("canvas");
  canvas.className = "dabing-canvas";
  const CANVAS_W = 200;
  const CANVAS_H = 164;
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  canvas.width = Math.round(CANVAS_W * dpr);
  canvas.height = Math.round(CANVAS_H * dpr);
  canvas.style.width = `${CANVAS_W}px`;
  canvas.style.height = `${CANVAS_H}px`;
  const ctx = canvas.getContext("2d");

  const scarfTray = document.createElement("div");
  scarfTray.className = "dabing-scarf-tray hidden";

  const toolbar = document.createElement("div");
  toolbar.className = "dabing-actions";

  const btnCheckIn = makeActionBtn("打卡", "每日成长签到奖励");
  const btnPatrol = makeActionBtn("散步", "让大饼沿桌面巡逻散步");
  const btnPlay = makeActionBtn("玩球", "和毛线球一起玩");
  const btnSnack = makeActionBtn("零食", "投喂小零食");
  const btnDrink = makeActionBtn("喝水", "给大饼喂口温水");
  const btnGroom = makeActionBtn("梳毛", "给大饼梳蓬松毛线");
  const btnSleep = makeActionBtn("叫醒", "切换打盹或清醒");
  const btnScarf = makeActionBtn("围巾", "换一条针织围巾（联动果园）");
  const btnHide = makeActionBtn("收起", "暂时让大饼回窝休息");

  const row1 = document.createElement("div");
  row1.className = "dabing-act-row";
  row1.append(btnCheckIn, btnPatrol, btnPlay, btnSnack, btnDrink);

  const row2 = document.createElement("div");
  row2.className = "dabing-act-row";
  row2.append(btnGroom, btnSleep, btnScarf, btnHide);

  toolbar.append(row1, row2);

  function buildScarfTray() {
    scarfTray.textContent = "";
    const orchardSet = new Set(profile.orchardUnlockedScarves || []);
    for (const style of DABING_SCARF_STYLES) {
      const swatch = document.createElement("button");
      swatch.type = "button";
      const fromOrchard = orchardSet.has(style.id);
      swatch.className = `dabing-swatch${style.id === profile.scarfId ? " active" : ""}${fromOrchard ? " orchard-synced" : ""}`;
      swatch.title = fromOrchard ? `${style.name}（小米成长果园已解锁）` : style.name;
      swatch.style.setProperty("--swatch-color", style.main);
      swatch.addEventListener("click", (e) => {
        e.stopPropagation();
        profile.scarfId = style.id;
        runtime.scarfMenuOpen = false;
        scarfTray.classList.add("hidden");
        buildScarfTray();
        triggerHappy(`换上「${style.name}」围巾啦，好看吗？`, 3000, "pet");
        persist();
      });
      scarfTray.appendChild(swatch);
    }
  }
  buildScarfTray();

  root.append(bubbleEl, careCard, canvas, scarfTray, toolbar);
  document.body.appendChild(root);

  function makeActionBtn(label, title) {
    const b = document.createElement("button");
    b.type = "button";
    b.className = "dabing-act-btn";
    b.textContent = label;
    b.title = title;
    b.addEventListener("pointerdown", (e) => e.stopPropagation());
    return b;
  }

  let bubbleTimer = null;
  function say(text, durationMs = 3400) {
    if (!text) return;
    bubbleEl.textContent = text;
    bubbleEl.classList.remove("hidden");
    clearTimeout(bubbleTimer);
    bubbleTimer = setTimeout(() => {
      bubbleEl.classList.add("hidden");
    }, durationMs);
  }

  function updateStatusUI() {
    const bond = computeBondInfo(profile.bondXp);
    const scarf = getDabingScarfStyle(profile.scarfId);
    const todayDone = profile.lastCheckInDate === formatLocalDateKey(new Date());
    const stateLabel =
      runtime.mode === "sleep"
        ? "打盹中"
        : runtime.mode === "patrol"
          ? "巡逻散步中"
          : runtime.mode === "play"
            ? `玩球 ×${runtime.playCombo}`
            : runtime.mode === "drink"
              ? "喝温水中"
              : runtime.mode === "groom"
                ? "梳毛中"
                : runtime.mode === "snack"
                  ? "吃零食"
                  : runtime.mode === "happy"
                    ? "超开心"
                    : runtime.mode === "curious"
                      ? "好奇张望"
                      : "乖乖陪你";

    careCard.innerHTML = "";
    const head = document.createElement("div");
    head.className = "dabing-care-head";
    const left = document.createElement("strong");
    left.textContent = `大饼 · ${stateLabel}`;
    const right = document.createElement("span");
    right.className = "dabing-bond-pill";
    right.textContent = `Lv.${bond.level} ${bond.title}`;
    head.append(left, right);

    const meters = document.createElement("div");
    meters.className = "dabing-meters";
    const items = [
      { label: "心情", val: Math.round(profile.mood), color: "#e46b8c" },
      { label: "精力", val: Math.round(profile.energy), color: "#10b981" },
      { label: "水分", val: Math.round(profile.hydration), color: "#0284c7" },
      { label: "蓬松", val: Math.round(profile.fluff), color: "#d97706" },
    ];
    for (const item of items) {
      const m = document.createElement("div");
      m.className = "dabing-meter-item";
      const lbl = document.createElement("span");
      lbl.textContent = `${item.label} ${item.val}`;
      const track = document.createElement("div");
      track.className = "dabing-meter-track";
      const fill = document.createElement("div");
      fill.className = "dabing-meter-fill";
      fill.style.width = `${clampMeter(item.val, 0, 100)}%`;
      fill.style.background = item.color;
      track.appendChild(fill);
      m.append(lbl, track);
      meters.appendChild(m);
    }

    const foot = document.createElement("div");
    foot.className = "dabing-care-foot";
    foot.textContent = todayDone
      ? `今日已打卡 · 连续 ${profile.streakDays} 天 · 围巾：${scarf.name}`
      : `今日未打卡 · 点「打卡」领亲密奖励`;

    careCard.append(head, meters, foot);

    btnSleep.textContent = runtime.mode === "sleep" ? "叫醒" : "打盹";
    btnCheckIn.textContent = todayDone ? "已打卡" : "打卡";
    btnCheckIn.classList.toggle("highlight", !todayDone);
    btnPatrol.textContent = runtime.mode === "patrol" ? "停下" : "散步";
    btnScarf.title = `当前：${scarf.name}`;
  }

  function spawnParticles(kind, count, originX = CANVAS_W * 0.5, originY = CANVAS_H * 0.52) {
    for (let i = 0; i < count; i += 1) {
      const angle = -Math.PI / 2 + (Math.random() - 0.5) * 1.4;
      const speed = kind === "dust" ? 18 + Math.random() * 18 : 28 + Math.random() * 44;
      runtime.particles.push({
        kind,
        x: originX + (Math.random() - 0.5) * 28,
        y: originY + (Math.random() - 0.5) * 14,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - (kind === "dust" ? 4 : 10),
        life: 0,
        maxLife: kind === "dust" ? 0.55 + Math.random() * 0.25 : 0.9 + Math.random() * 0.65,
        size: kind === "zzz" ? 11 + Math.random() * 5 : kind === "dust" ? 6 + Math.random() * 4 : 10 + Math.random() * 6,
      });
    }
  }

  function triggerHappy(line, durationMs = 3000, careKind = "pet") {
    runtime.mode = "happy";
    runtime.modeUntilMs = performance.now() + durationMs;
    runtime.nextAutoChangeMs = performance.now() + 26_000;
    runtime.yarn = null;
    runtime.patrolTargetX = null;
    const outcome = applyCareAction(profile, careKind);
    spawnParticles("heart", 5);
    spawnParticles("star", 4);
    const fullLine = outcome.leveledUp
      ? `🎉 升级啦！亲密达到 Lv.${outcome.bond.level}「${outcome.bond.title}」！`
      : line;
    say(fullLine, durationMs + 700);
    updateStatusUI();
    persist();
  }

  function handleDailyCheckIn() {
    const res = performDailyCheckIn(profile, new Date());
    if (res.alreadyCheckedIn) {
      triggerHappy(`今天已经打过卡啦（连续 ${res.streakDays} 天），大饼给你比个心！`, 2600, "pet");
      return;
    }
    runtime.mode = "happy";
    runtime.modeUntilMs = performance.now() + 4200;
    runtime.nextAutoChangeMs = performance.now() + 30_000;
    spawnParticles("star", 8);
    spawnParticles("heart", 6);
    const lvNote = res.leveledUp ? ` 升级为 Lv.${res.bond.level}「${res.bond.title}」！` : "";
    say(`✨ 今日成长打卡成功！连续 ${res.streakDays} 天，亲密 +${res.rewardXp}！${lvNote}`, 4400);
    updateStatusUI();
    persist();
  }

  function startPatrol(autoTriggered = false) {
    if (runtime.focusActive) {
      if (!autoTriggered) say("专注中大饼先乖乖守在角落，结束再去散步哦～", 2800);
      return;
    }
    if (runtime.mode === "patrol") {
      runtime.mode = "rest";
      runtime.patrolTargetX = null;
      runtime.modeUntilMs = 0;
      say("好呀，停下来歇一歇～", 2200);
      updateStatusUI();
      return;
    }
    const margin = 20;
    const maxX = Math.max(margin + 60, window.innerWidth - CANVAS_W - margin);
    const curX = profile.posX ?? maxX;
    // Walk toward the opposite half of the screen so the patrol feels purposeful
    const targetX = curX > (margin + maxX) * 0.5
      ? margin + Math.random() * Math.max(40, (maxX - margin) * 0.35)
      : maxX - Math.random() * Math.max(40, (maxX - margin) * 0.35);

    runtime.mode = "patrol";
    runtime.patrolTargetX = targetX;
    runtime.modeUntilMs = performance.now() + 14_000;
    runtime.nextAutoChangeMs = performance.now() + 28_000;
    runtime.yarn = null;
    applyCareAction(profile, "patrol");
    if (!autoTriggered) say(pick(PET_LINES.patrolStart), 3000);
    updateStatusUI();
    persist();
  }

  function startDrinkWater() {
    runtime.mode = "drink";
    runtime.drinkElapsed = 0;
    runtime.modeUntilMs = performance.now() + 3800;
    runtime.nextAutoChangeMs = performance.now() + 26_000;
    runtime.yarn = null;
    runtime.patrolTargetX = null;
    const outcome = applyCareAction(profile, "drink");
    spawnParticles("drop", 6, CANVAS_W * 0.34, CANVAS_H * 0.72);
    const line = outcome.leveledUp
      ? `💧 喝完温水升级到 Lv.${outcome.bond.level}「${outcome.bond.title}」啦！`
      : pick(PET_LINES.drink);
    say(line, 3600);
    updateStatusUI();
    persist();
  }

  function startGrooming() {
    runtime.mode = "groom";
    runtime.groomElapsed = 0;
    runtime.modeUntilMs = performance.now() + 3800;
    runtime.nextAutoChangeMs = performance.now() + 26_000;
    runtime.yarn = null;
    runtime.patrolTargetX = null;
    const outcome = applyCareAction(profile, "groom");
    spawnParticles("star", 5);
    spawnParticles("heart", 4);
    const line = outcome.leveledUp
      ? `✨ 梳毛升级到 Lv.${outcome.bond.level}「${outcome.bond.title}」啦！`
      : pick(PET_LINES.groom);
    say(line, 3600);
    updateStatusUI();
    persist();
  }

  function startYarnPlay() {
    if (runtime.focusActive) {
      say("正在专注中呢，等这轮专注结束大饼再陪你玩毛线球！", 3000);
      return;
    }
    runtime.mode = "play";
    runtime.playCombo = 1;
    runtime.patrolTargetX = null;
    runtime.modeUntilMs = performance.now() + 14_000;
    runtime.nextAutoChangeMs = performance.now() + 22_000;
    runtime.yarn = {
      x: 42,
      y: 66,
      vx: 76,
      vy: -120,
      r: 13,
      rot: 0,
      color: getDabingScarfStyle(profile.scarfId).main,
    };
    applyCareAction(profile, "play");
    spawnParticles("star", 4, 48, 72);
    say(pick(PET_LINES.playStart), 3600);
    updateStatusUI();
    persist();
  }

  function batYarnBall() {
    if (!runtime.yarn) {
      startYarnPlay();
      return;
    }
    runtime.playCombo += 1;
    runtime.modeUntilMs = performance.now() + 12_000;
    runtime.yarn.vx = (runtime.yarn.x < CANVAS_W * 0.5 ? 1 : -1) * (88 + Math.random() * 44);
    runtime.yarn.vy = -(135 + Math.random() * 55);
    applyCareAction(profile, "pet");
    spawnParticles("star", 5, runtime.yarn.x, runtime.yarn.y);
    say(`${pick(PET_LINES.playHit)}（连颠 ×${runtime.playCombo}）`, 2200);
    updateStatusUI();
    persist();
  }

  function feedSnack() {
    const snack = pick(SNACKS);
    runtime.mode = "snack";
    runtime.modeUntilMs = performance.now() + 3400;
    runtime.nextAutoChangeMs = performance.now() + 26_000;
    runtime.yarn = null;
    runtime.patrolTargetX = null;
    runtime.snackFlight = {
      emoji: snack.emoji,
      startX: 28,
      startY: 36,
      targetX: CANVAS_W * 0.52,
      targetY: CANVAS_H * 0.62,
      t: 0,
      eaten: false,
      line: snack.line,
    };
    applyCareAction(profile, "snack");
    updateStatusUI();
    persist();
  }

  function toggleSleep() {
    runtime.yarn = null;
    runtime.patrolTargetX = null;
    if (runtime.mode === "sleep") {
      runtime.mode = "curious";
      runtime.modeUntilMs = performance.now() + 4500;
      runtime.nextAutoChangeMs = performance.now() + 24_000;
      spawnParticles("star", 3);
      say(pick(PET_LINES.wake));
    } else {
      runtime.mode = "sleep";
      runtime.modeUntilMs = 0;
      runtime.nextAutoChangeMs = performance.now() + 45_000;
      say(pick(PET_LINES.sleep));
    }
    updateStatusUI();
  }

  function setVisible(nextVisible, announce = false) {
    profile.visible = Boolean(nextVisible);
    root.classList.toggle("hidden", !profile.visible);
    if (profile.visible && announce) {
      triggerHappy("大饼跑出来陪你啦！", 2800, "pet");
    }
    persist();
    onVisibilityChange?.(profile.visible);
  }

  function applyPosition() {
    const margin = 14;
    const maxX = Math.max(margin, window.innerWidth - CANVAS_W - margin);
    const maxY = Math.max(54, window.innerHeight - CANVAS_H - 42);
    if (profile.posX === null || profile.posY === null) {
      profile.posX = maxX - 8;
      profile.posY = maxY;
    } else {
      profile.posX = clampMeter(profile.posX, margin, maxX);
      profile.posY = clampMeter(profile.posY, 54, maxY);
    }
    root.style.left = `${Math.round(profile.posX)}px`;
    root.style.top = `${Math.round(profile.posY)}px`;
  }

  let dragState = null;
  canvas.addEventListener("pointerdown", (e) => {
    if (e.button !== 0) return;
    e.stopPropagation();
    const rect = canvas.getBoundingClientRect();
    const cx = e.clientX - rect.left;
    const cy = e.clientY - rect.top;

    if (runtime.mode === "play" && runtime.yarn) {
      const dist = Math.hypot(cx - runtime.yarn.x, cy - runtime.yarn.y);
      if (dist <= runtime.yarn.r + 16) {
        batYarnBall();
        return;
      }
    }

    dragState = {
      pointerId: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      origX: profile.posX ?? 0,
      origY: profile.posY ?? 0,
      moved: false,
    };
    canvas.setPointerCapture(e.pointerId);
  });

  canvas.addEventListener("pointermove", (e) => {
    if (!dragState || dragState.pointerId !== e.pointerId) return;
    const dx = e.clientX - dragState.startX;
    const dy = e.clientY - dragState.startY;
    if (!dragState.moved && Math.hypot(dx, dy) > 6) {
      dragState.moved = true;
      runtime.patrolTargetX = null;
      root.classList.add("dragging");
      if (runtime.mode === "sleep" || runtime.mode === "patrol") {
        runtime.mode = "curious";
        say("哎呀被抱起来啦，要带我去哪个角落？", 2400);
      }
    }
    if (dragState.moved) {
      profile.posX = dragState.origX + dx;
      profile.posY = dragState.origY + dy;
      if (Math.abs(dx) > 12) profile.flipX = dx < 0;
      applyPosition();
    }
  });

  function finishDrag(e) {
    if (!dragState || dragState.pointerId !== e.pointerId) return;
    const wasMoved = dragState.moved;
    dragState = null;
    root.classList.remove("dragging");
    try {
      canvas.releasePointerCapture(e.pointerId);
    } catch {}

    if (wasMoved) {
      persist();
      return;
    }

    if (runtime.focusActive) {
      spawnParticles("heart", 3);
      say(pick(PET_LINES.focus), 3000);
      return;
    }
    if (runtime.mode === "sleep") {
      runtime.mode = "curious";
      runtime.modeUntilMs = performance.now() + 4000;
      runtime.nextAutoChangeMs = performance.now() + 24_000;
      spawnParticles("heart", 3);
      say(pick(PET_LINES.wake));
      updateStatusUI();
    } else if (runtime.mode === "play") {
      batYarnBall();
    } else {
      triggerHappy(pick(PET_LINES.pet), 2800, "pet");
    }
  }

  canvas.addEventListener("pointerup", finishDrag);
  canvas.addEventListener("pointercancel", finishDrag);

  root.addEventListener("pointerenter", () => {
    runtime.pointerInside = true;
    root.classList.add("hovered");
    updateStatusUI();
  });
  root.addEventListener("pointerleave", () => {
    runtime.pointerInside = false;
    runtime.scarfMenuOpen = false;
    scarfTray.classList.add("hidden");
    root.classList.remove("hovered");
  });

  btnCheckIn.addEventListener("click", (e) => { e.stopPropagation(); handleDailyCheckIn(); });
  btnPatrol.addEventListener("click", (e) => { e.stopPropagation(); startPatrol(false); });
  btnPlay.addEventListener("click", (e) => {
    e.stopPropagation();
    if (runtime.mode === "play") batYarnBall();
    else startYarnPlay();
  });
  btnSnack.addEventListener("click", (e) => { e.stopPropagation(); feedSnack(); });
  btnDrink.addEventListener("click", (e) => { e.stopPropagation(); startDrinkWater(); });
  btnGroom.addEventListener("click", (e) => { e.stopPropagation(); startGrooming(); });
  btnSleep.addEventListener("click", (e) => { e.stopPropagation(); toggleSleep(); });
  btnScarf.addEventListener("click", (e) => {
    e.stopPropagation();
    runtime.scarfMenuOpen = !runtime.scarfMenuOpen;
    scarfTray.classList.toggle("hidden", !runtime.scarfMenuOpen);
  });
  btnHide.addEventListener("click", (e) => { e.stopPropagation(); setVisible(false); });

  window.addEventListener("resize", applyPosition);
  applyPosition();
  root.classList.toggle("hidden", !profile.visible);
  updateStatusUI();

  // Periodic gentle care decay (every 5 min)
  setInterval(() => {
    if (applyGentleCareDecay(profile, Date.now())) {
      updateStatusUI();
      persist();
    }
  }, 5 * 60_000);

  let lastFrameMs = performance.now();
  function frame(nowMs) {
    requestAnimationFrame(frame);
    if (!profile.visible || document.hidden) {
      lastFrameMs = nowMs;
      return;
    }

    const dt = Math.min(0.05, Math.max(0.001, (nowMs - lastFrameMs) / 1000));
    lastFrameMs = nowMs;
    const timeSec = nowMs / 1000;

    // Mode timeouts
    if (runtime.modeUntilMs > 0 && nowMs >= runtime.modeUntilMs) {
      const wasPatrol = runtime.mode === "patrol";
      runtime.modeUntilMs = 0;
      runtime.yarn = null;
      runtime.patrolTargetX = null;
      runtime.mode = runtime.focusActive ? "sleep" : "rest";
      if (wasPatrol) {
        persist();
      }
      updateStatusUI();
    }

    // Autonomous life cycle (rest / curious / sleep / occasional patrol walk!)
    if (
      nowMs >= runtime.nextAutoChangeMs &&
      !runtime.focusActive &&
      !dragState &&
      !runtime.pointerInside &&
      (runtime.mode === "sleep" || runtime.mode === "rest" || runtime.mode === "curious")
    ) {
      const hour = new Date().getHours();
      const sleepyBias = hour >= 21 || hour < 7 ? 0.62 : 0.28;
      const roll = Math.random();
      if (roll < sleepyBias) {
        runtime.mode = "sleep";
      } else if (roll < sleepyBias + 0.24 && profile.energy > 45) {
        startPatrol(true);
      } else if (roll < sleepyBias + 0.56) {
        runtime.mode = "rest";
      } else {
        runtime.mode = "curious";
      }
      runtime.nextAutoChangeMs = nowMs + 20_000 + Math.random() * 20_000;
      updateStatusUI();
    }

    // Gentle energy recovery while sleeping
    if (runtime.mode === "sleep") {
      profile.energy = clampMeter(profile.energy + dt * 0.45, 0, 100);
      runtime.zzzTimer += dt;
      if (runtime.zzzTimer >= 1.45) {
        runtime.zzzTimer = 0;
        spawnParticles("zzz", 1, CANVAS_W * 0.58, CANVAS_H * 0.44);
      }
    }

    // Patrol walking physics along the desktop floor
    if (runtime.mode === "patrol" && runtime.patrolTargetX !== null && !dragState) {
      const margin = 16;
      const maxX = Math.max(margin, window.innerWidth - CANVAS_W - margin);
      const step = stepPatrolWalk(profile.posX ?? maxX, runtime.patrolTargetX, runtime.patrolSpeed, dt, margin, maxX);
      profile.posX = step.x;
      profile.flipX = step.facingLeft;
      root.style.left = `${Math.round(profile.posX)}px`;

      runtime.stepPuffTimer += dt;
      if (runtime.stepPuffTimer >= 0.34) {
        runtime.stepPuffTimer = 0;
        spawnParticles("dust", 1, CANVAS_W * (profile.flipX ? 0.66 : 0.34), CANVAS_H - 16);
      }
      if (step.arrived) {
        runtime.patrolTargetX = null;
        runtime.mode = "rest";
        runtime.modeUntilMs = 0;
        say(pick(PET_LINES.patrolEnd), 2600);
        updateStatusUI();
        persist();
      }
    }

    // Drink & groom timers
    if (runtime.mode === "drink") {
      runtime.drinkElapsed += dt;
      if (Math.random() < dt * 3.5) {
        spawnParticles("drop", 1, CANVAS_W * 0.34, CANVAS_H * 0.72);
      }
    } else if (runtime.mode === "groom") {
      runtime.groomElapsed += dt;
      if (Math.random() < dt * 4.5) {
        spawnParticles("star", 1, CANVAS_W * 0.52, CANVAS_H * 0.46);
      }
    }

    // Yarn ball physics
    if (runtime.mode === "play" && runtime.yarn) {
      const y = runtime.yarn;
      y.vy += 320 * dt;
      y.x += y.vx * dt;
      y.y += y.vy * dt;
      y.rot += y.vx * 0.03 * dt;
      const floorY = CANVAS_H - 22;
      if (y.y + y.r > floorY) {
        y.y = floorY - y.r;
        y.vy = -Math.abs(y.vy) * 0.72;
        y.vx *= 0.9;
        if (Math.abs(y.vy) < 28) y.vy = -85;
      }
      if (y.x - y.r < 12) {
        y.x = 12 + y.r;
        y.vx = Math.abs(y.vx) * 0.85;
      } else if (y.x + y.r > CANVAS_W - 12) {
        y.x = CANVAS_W - 12 - y.r;
        y.vx = -Math.abs(y.vx) * 0.85;
      }
      profile.flipX = y.x < CANVAS_W * 0.5;
    }

    // Snack parabolic arc
    if (runtime.snackFlight) {
      runtime.snackFlight.t += dt * 1.45;
      if (runtime.snackFlight.t >= 1 && !runtime.snackFlight.eaten) {
        runtime.snackFlight.eaten = true;
        spawnParticles("heart", 4);
        spawnParticles("star", 5);
        say(runtime.snackFlight.line, 3000);
        runtime.snackFlight = null;
      }
    }

    // Render crisp retina Dabing
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, CANVAS_W, CANVAS_H);

    const centerX = CANVAS_W * 0.5;
    const groundY = CANVAS_H - 18;

    if (runtime.mode === "patrol") {
      // True side-profile walking sprite with swinging flared knit boots!
      const walkPose = {
        depthScale: 0.98,
        walking: true,
        cheering: false,
        cheerProgress: 0,
        viewOverride: "side",
        faceX: profile.flipX ? -1 : 1,
        faceY: 0,
        jumpZ: Math.abs(Math.sin(timeSec * 11.5)) * 5,
        happyEyes: true,
      };
      drawDabingCelebration(ctx, centerX, groundY, 0.96, walkPose, timeSec, profile.scarfId);
    } else if (runtime.mode === "happy" || runtime.mode === "play" || runtime.mode === "snack") {
      const pose = computeDabingCelebrationPose(timeSec * (runtime.mode === "play" ? 1.25 : 1.0));
      const hopX = runtime.mode === "play" && runtime.yarn ? clampMeter((runtime.yarn.x - centerX) * 0.22, -16, 16) : 0;
      ctx.save();
      if (profile.flipX) {
        ctx.translate(centerX + hopX, 0);
        ctx.scale(-1, 1);
        drawDabingCelebration(ctx, 0, groundY, 0.96, pose, timeSec, profile.scarfId);
      } else {
        drawDabingCelebration(ctx, centerX + hopX, groundY, 0.96, pose, timeSec, profile.scarfId);
      }
      ctx.restore();
    } else {
      const companionMode =
        runtime.mode === "sleep" || runtime.mode === "groom"
          ? "sleep"
          : runtime.mode === "curious"
            ? "distracted"
            : "break";
      drawDabingCompanion(ctx, centerX, groundY, 1.04, {
        mode: companionMode,
        timeSec,
        scarfId: profile.scarfId,
        flipX: runtime.mode === "drink" ? false : profile.flipX,
        showShadow: true,
      });
    }

    // Draw porcelain water bowl when drinking
    if (runtime.mode === "drink") {
      const bx = centerX - 50;
      const by = groundY - 4;
      ctx.save();
      ctx.beginPath();
      ctx.ellipse(bx, by + 3, 18, 5, 0, 0, Math.PI * 2);
      ctx.fillStyle = "rgba(20, 53, 45, 0.14)";
      ctx.fill();
      ctx.beginPath();
      ctx.roundRect(bx - 16, by - 12, 32, 14, [4, 4, 10, 10]);
      ctx.fillStyle = "#ffffff";
      ctx.strokeStyle = "#88b1bd";
      ctx.lineWidth = 1.6;
      ctx.fill();
      ctx.stroke();
      ctx.beginPath();
      ctx.ellipse(bx, by - 11, 13, 3.8, 0, 0, Math.PI * 2);
      ctx.fillStyle = "#7dd3fc";
      ctx.fill();
      ctx.restore();
    }

    // Draw sweeping wooden brush when grooming
    if (runtime.mode === "groom") {
      const sweep = Math.sin(runtime.groomElapsed * 7.5) * 24;
      const bx = centerX + sweep;
      const by = groundY - 56 + Math.abs(sweep) * 0.12;
      ctx.save();
      ctx.translate(bx, by);
      ctx.rotate(Math.sin(runtime.groomElapsed * 7.5) * 0.22 - 0.15);
      // Brush handle
      ctx.fillStyle = "#d4a373";
      ctx.strokeStyle = "#7f5539";
      ctx.lineWidth = 1.5;
      ctx.beginPath();
      ctx.roundRect(-20, -6, 36, 11, 5);
      ctx.fill();
      ctx.stroke();
      // Soft bristles
      ctx.fillStyle = "#f7f4ee";
      ctx.beginPath();
      ctx.roundRect(-16, 4, 24, 6, 2);
      ctx.fill();
      ctx.restore();
    }

    // Draw yarn ball
    if (runtime.mode === "play" && runtime.yarn) {
      const y = runtime.yarn;
      ctx.save();
      ctx.translate(y.x, y.y);
      ctx.rotate(y.rot);
      ctx.beginPath();
      ctx.arc(0, 0, y.r, 0, Math.PI * 2);
      ctx.fillStyle = y.color;
      ctx.fill();
      ctx.lineWidth = 1.6;
      ctx.strokeStyle = "rgba(255,255,255,0.68)";
      ctx.beginPath();
      ctx.arc(-2, -2, y.r * 0.65, 0.2, 2.4);
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(3, 2, y.r * 0.55, 3.3, 5.6);
      ctx.stroke();
      ctx.restore();
    }

    // Draw flying snack
    if (runtime.snackFlight && !runtime.snackFlight.eaten) {
      const sf = runtime.snackFlight;
      const u = clampMeter(sf.t, 0, 1);
      const sx = sf.startX + (sf.targetX - sf.startX) * u;
      const sy = sf.startY + (sf.targetY - sf.startY) * u - Math.sin(u * Math.PI) * 52;
      ctx.save();
      ctx.font = "22px -apple-system, Apple Color Emoji, sans-serif";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(sf.emoji, sx, sy);
      ctx.restore();
    }

    // Draw floating particles
    for (let i = runtime.particles.length - 1; i >= 0; i -= 1) {
      const p = runtime.particles[i];
      p.life += dt;
      if (p.life >= p.maxLife) {
        runtime.particles.splice(i, 1);
        continue;
      }
      const prog = p.life / p.maxLife;
      if (p.kind === "zzz") {
        p.x += Math.sin(prog * 5) * 10 * dt;
        p.y -= 24 * dt;
      } else if (p.kind === "dust") {
        p.x += p.vx * dt;
        p.y -= 10 * dt;
      } else {
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.vy += 45 * dt;
      }
      ctx.save();
      ctx.globalAlpha = Math.max(0, 1 - prog);
      if (p.kind === "dust") {
        ctx.beginPath();
        ctx.arc(p.x, p.y, p.size * (0.6 + prog * 0.5), 0, Math.PI * 2);
        ctx.fillStyle = "rgba(180, 196, 186, 0.55)";
        ctx.fill();
      } else {
        ctx.font = `700 ${Math.round(p.size)}px -apple-system, BlinkMacSystemFont, sans-serif`;
        ctx.textAlign = "center";
        if (p.kind === "zzz") {
          ctx.fillStyle = "#5c7c93";
          ctx.fillText("z", p.x, p.y);
        } else if (p.kind === "heart") {
          ctx.fillStyle = "#e46b8c";
          ctx.fillText("♥", p.x, p.y);
        } else if (p.kind === "drop") {
          ctx.fillStyle = "#0ea5e9";
          ctx.fillText("💧", p.x, p.y);
        } else {
          ctx.fillStyle = "#e2a72e";
          ctx.fillText("✦", p.x, p.y);
        }
      }
      ctx.restore();
    }
  }
  requestAnimationFrame(frame);

  return {
    isVisible: () => profile.visible,
    setVisible,
    toggleVisible: () => setVisible(!profile.visible, true),
    setEditingDesktop: (editing) => {
      runtime.isEditingDesktop = Boolean(editing);
      root.classList.toggle("editing-muted", runtime.isEditingDesktop);
    },
    setFocusActive: (active) => {
      const next = Boolean(active);
      if (next !== runtime.focusActive) {
        runtime.focusActive = next;
        if (next) {
          runtime.yarn = null;
          runtime.patrolTargetX = null;
          runtime.mode = "sleep";
          runtime.modeUntilMs = 0;
          say(pick(PET_LINES.focus), 3200);
          updateStatusUI();
        }
      }
    },
    applyOrchardSync: (petSync) => {
      const res = applyOrchardPetSync(profile, petSync);
      if (res.scarfChanged) {
        buildScarfTray();
        const scarf = getDabingScarfStyle(profile.scarfId);
        if (!runtime.focusActive) {
          say(`✨ 和小米成长果园同步换上「${scarf.name}」围巾啦！`, 3400);
        }
      }
      if (res.focusCelebrated) {
        runtime.mode = "happy";
        runtime.modeUntilMs = performance.now() + 4500;
        spawnParticles("star", 8);
        spawnParticles("heart", 6);
        say(pick(PET_LINES.focusWin), 4500);
      }
      if (res.scarfChanged || res.focusCelebrated) {
        updateStatusUI();
        persist();
      }
    },
  };
}
