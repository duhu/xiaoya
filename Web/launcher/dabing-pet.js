import {
  DABING_SCARF_STYLES,
  computeDabingCelebrationPose,
  drawDabingCelebration,
  drawDabingCompanion,
  getDabingScarfStyle,
} from "../apps/focus-timer/orchard/dabing_sprite.js";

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
  idle: ["今天想先写哪项作业呀？", "偶尔也要抬头看看远处休息眼睛哦", "点我可以摸头、喂零食或玩毛线球～"],
};

function pick(list) {
  return list[Math.floor(Math.random() * list.length)];
}

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v));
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

function savePetState(data) {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(data));
  } catch {}
}

export function initDabingDesktopPet({ onVisibilityChange } = {}) {
  const saved = loadSavedPetState();
  const pet = {
    visible: saved.visible !== false,
    scarfId: typeof saved.scarfId === "string" ? saved.scarfId : "classic",
    mood: typeof saved.mood === "number" ? clamp(saved.mood, 20, 100) : 86,
    energy: typeof saved.energy === "number" ? clamp(saved.energy, 20, 100) : 80,
    bondXp: typeof saved.bondXp === "number" ? Math.max(0, saved.bondXp) : 12,
    posX: typeof saved.posX === "number" ? saved.posX : null,
    posY: typeof saved.posY === "number" ? saved.posY : null,
    flipX: Boolean(saved.flipX),

    mode: "sleep", // sleep | rest | curious | happy | play | snack
    modeUntilMs: 0,
    nextAutoChangeMs: performance.now() + 18_000,
    focusActive: false,
    isEditingDesktop: false,
    playCombo: 0,
    pointerInside: false,
    scarfMenuOpen: false,

    particles: [],
    zzzTimer: 0,
    yarn: null,
    snackFlight: null,
  };

  function persist() {
    savePetState({
      visible: pet.visible,
      scarfId: pet.scarfId,
      mood: Math.round(pet.mood),
      energy: Math.round(pet.energy),
      bondXp: pet.bondXp,
      posX: pet.posX,
      posY: pet.posY,
      flipX: pet.flipX,
    });
  }

  function bondLevel() {
    return 1 + Math.floor(pet.bondXp / 25);
  }

  // Build floating DOM container
  const root = document.createElement("aside");
  root.id = "dabing-pet-root";
  root.className = "dabing-pet-root";
  root.setAttribute("aria-label", "桌面陪伴宠物大饼");

  const bubbleEl = document.createElement("div");
  bubbleEl.className = "dabing-bubble hidden";

  const statusPill = document.createElement("div");
  statusPill.className = "dabing-status-pill";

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

  const toolbar = document.createElement("div");
  toolbar.className = "dabing-actions";

  const scarfTray = document.createElement("div");
  scarfTray.className = "dabing-scarf-tray hidden";

  const btnPet = makeActionBtn("摸摸", "轻拍摸头");
  const btnPlay = makeActionBtn("玩球", "和毛线球一起玩");
  const btnSnack = makeActionBtn("零食", "投喂小零食");
  const btnSleep = makeActionBtn("叫醒", "切换打盹或清醒");
  const btnScarf = makeActionBtn("围巾", "换一条针织围巾");
  const btnHide = makeActionBtn("收起", "暂时让大饼回窝休息");
  toolbar.append(btnPet, btnPlay, btnSnack, btnSleep, btnScarf, btnHide);

  function buildScarfTray() {
    scarfTray.textContent = "";
    for (const style of DABING_SCARF_STYLES) {
      const swatch = document.createElement("button");
      swatch.type = "button";
      swatch.className = `dabing-swatch${style.id === pet.scarfId ? " active" : ""}`;
      swatch.title = style.name;
      swatch.style.setProperty("--swatch-color", style.main);
      swatch.addEventListener("click", (e) => {
        e.stopPropagation();
        pet.scarfId = style.id;
        pet.scarfMenuOpen = false;
        scarfTray.classList.add("hidden");
        buildScarfTray();
        triggerHappy(`换上「${style.name}」围巾啦，好看吗？`, 3200);
        persist();
      });
      scarfTray.appendChild(swatch);
    }
  }
  buildScarfTray();

  root.append(bubbleEl, statusPill, canvas, scarfTray, toolbar);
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
    const scarf = getDabingScarfStyle(pet.scarfId);
    const stateName =
      pet.mode === "sleep"
        ? "打盹中"
        : pet.mode === "play"
          ? `玩球 ×${pet.playCombo}`
          : pet.mode === "happy"
            ? "超开心"
            : pet.mode === "snack"
              ? "吃零食"
              : pet.mode === "curious"
                ? "好奇张望"
                : "乖乖陪你";
    statusPill.textContent = `大饼 · ${stateName} · 亲密 Lv.${bondLevel()} · 心情 ${Math.round(pet.mood)}%`;
    btnSleep.textContent = pet.mode === "sleep" ? "叫醒" : "打盹";
    btnScarf.title = `当前：${scarf.name}`;
  }

  function spawnParticles(kind, count, originX = CANVAS_W * 0.5, originY = CANVAS_H * 0.52) {
    for (let i = 0; i < count; i += 1) {
      const angle = -Math.PI / 2 + (Math.random() - 0.5) * 1.4;
      const speed = 28 + Math.random() * 44;
      pet.particles.push({
        kind,
        x: originX + (Math.random() - 0.5) * 32,
        y: originY + (Math.random() - 0.5) * 16,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - 10,
        life: 0,
        maxLife: 0.9 + Math.random() * 0.65,
        size: kind === "zzz" ? 11 + Math.random() * 5 : 10 + Math.random() * 6,
      });
    }
  }

  function triggerHappy(line, durationMs = 3000) {
    pet.mode = "happy";
    pet.modeUntilMs = performance.now() + durationMs;
    pet.nextAutoChangeMs = performance.now() + 26_000;
    pet.mood = clamp(pet.mood + 6, 0, 100);
    pet.bondXp += 2;
    spawnParticles("heart", 5);
    spawnParticles("star", 4);
    say(line, durationMs + 500);
    updateStatusUI();
    persist();
  }

  function startYarnPlay() {
    if (pet.focusActive) {
      say("正在专注中呢，等这轮专注结束大饼再陪你玩毛线球！", 3000);
      return;
    }
    pet.mode = "play";
    pet.playCombo = 1;
    pet.modeUntilMs = performance.now() + 14_000;
    pet.nextAutoChangeMs = performance.now() + 22_000;
    pet.yarn = {
      x: 42,
      y: 66,
      vx: 76,
      vy: -120,
      r: 13,
      rot: 0,
      color: getDabingScarfStyle(pet.scarfId).main,
    };
    pet.mood = clamp(pet.mood + 8, 0, 100);
    pet.energy = clamp(pet.energy - 4, 20, 100);
    pet.bondXp += 3;
    spawnParticles("star", 4, 48, 72);
    say(pick(PET_LINES.playStart), 3600);
    updateStatusUI();
    persist();
  }

  function batYarnBall() {
    if (!pet.yarn) {
      startYarnPlay();
      return;
    }
    pet.playCombo += 1;
    pet.modeUntilMs = performance.now() + 12_000;
    pet.yarn.vx = (pet.yarn.x < CANVAS_W * 0.5 ? 1 : -1) * (88 + Math.random() * 44);
    pet.yarn.vy = -(135 + Math.random() * 55);
    pet.mood = clamp(pet.mood + 4, 0, 100);
    pet.bondXp += 2;
    spawnParticles("star", 5, pet.yarn.x, pet.yarn.y);
    say(`${pick(PET_LINES.playHit)}（连颠 ×${pet.playCombo}）`, 2200);
    updateStatusUI();
    persist();
  }

  function feedSnack() {
    const snack = pick(SNACKS);
    pet.mode = "snack";
    pet.modeUntilMs = performance.now() + 3400;
    pet.nextAutoChangeMs = performance.now() + 26_000;
    pet.yarn = null;
    pet.snackFlight = {
      emoji: snack.emoji,
      startX: 28,
      startY: 36,
      targetX: CANVAS_W * 0.52,
      targetY: CANVAS_H * 0.62,
      t: 0,
      eaten: false,
      line: snack.line,
    };
    pet.mood = clamp(pet.mood + 7, 0, 100);
    pet.energy = clamp(pet.energy + 12, 0, 100);
    pet.bondXp += 3;
    updateStatusUI();
    persist();
  }

  function toggleSleep() {
    pet.yarn = null;
    if (pet.mode === "sleep") {
      pet.mode = "curious";
      pet.modeUntilMs = performance.now() + 4500;
      pet.nextAutoChangeMs = performance.now() + 24_000;
      spawnParticles("star", 3);
      say(pick(PET_LINES.wake));
    } else {
      pet.mode = "sleep";
      pet.modeUntilMs = 0;
      pet.nextAutoChangeMs = performance.now() + 45_000;
      say(pick(PET_LINES.sleep));
    }
    updateStatusUI();
  }

  function setVisible(nextVisible, announce = false) {
    pet.visible = Boolean(nextVisible);
    root.classList.toggle("hidden", !pet.visible);
    if (pet.visible && announce) {
      triggerHappy("大饼跑出来陪你啦！", 2800);
    }
    persist();
    onVisibilityChange?.(pet.visible);
  }

  // Position & drag logic (clamped cleanly inside viewport)
  function applyPosition() {
    const margin = 14;
    const maxX = Math.max(margin, window.innerWidth - CANVAS_W - margin);
    const maxY = Math.max(54, window.innerHeight - CANVAS_H - 36);
    if (pet.posX === null || pet.posY === null) {
      pet.posX = maxX - 8;
      pet.posY = maxY;
    } else {
      pet.posX = clamp(pet.posX, margin, maxX);
      pet.posY = clamp(pet.posY, 54, maxY);
    }
    root.style.left = `${Math.round(pet.posX)}px`;
    root.style.top = `${Math.round(pet.posY)}px`;
  }

  let dragState = null;
  canvas.addEventListener("pointerdown", (e) => {
    if (e.button !== 0) return;
    e.stopPropagation();
    const rect = canvas.getBoundingClientRect();
    const cx = e.clientX - rect.left;
    const cy = e.clientY - rect.top;

    // Direct click on bouncing yarn ball bats it immediately!
    if (pet.mode === "play" && pet.yarn) {
      const dist = Math.hypot(cx - pet.yarn.x, cy - pet.yarn.y);
      if (dist <= pet.yarn.r + 16) {
        batYarnBall();
        return;
      }
    }

    dragState = {
      pointerId: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      origX: pet.posX ?? 0,
      origY: pet.posY ?? 0,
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
      root.classList.add("dragging");
      if (pet.mode === "sleep") {
        pet.mode = "curious";
        say("哎呀被抱起来啦，要带我去哪个角落？", 2400);
      }
    }
    if (dragState.moved) {
      pet.posX = dragState.origX + dx;
      pet.posY = dragState.origY + dy;
      if (Math.abs(dx) > 12) pet.flipX = dx < 0;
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

    // Simple click = pet / wake / bat ball!
    if (pet.focusActive) {
      spawnParticles("heart", 3);
      say(pick(PET_LINES.focus), 3000);
      return;
    }
    if (pet.mode === "sleep") {
      pet.mode = "curious";
      pet.modeUntilMs = performance.now() + 4000;
      pet.nextAutoChangeMs = performance.now() + 24_000;
      spawnParticles("heart", 3);
      say(pick(PET_LINES.wake));
      updateStatusUI();
    } else if (pet.mode === "play") {
      batYarnBall();
    } else {
      triggerHappy(pick(PET_LINES.pet), 2800);
    }
  }

  canvas.addEventListener("pointerup", finishDrag);
  canvas.addEventListener("pointercancel", finishDrag);

  root.addEventListener("pointerenter", () => {
    pet.pointerInside = true;
    root.classList.add("hovered");
    updateStatusUI();
  });
  root.addEventListener("pointerleave", () => {
    pet.pointerInside = false;
    pet.scarfMenuOpen = false;
    scarfTray.classList.add("hidden");
    root.classList.remove("hovered");
  });

  btnPet.addEventListener("click", (e) => {
    e.stopPropagation();
    if (pet.focusActive) {
      spawnParticles("heart", 3);
      say(pick(PET_LINES.focus), 3000);
    } else {
      triggerHappy(pick(PET_LINES.pet), 2800);
    }
  });
  btnPlay.addEventListener("click", (e) => {
    e.stopPropagation();
    if (pet.mode === "play") batYarnBall();
    else startYarnPlay();
  });
  btnSnack.addEventListener("click", (e) => {
    e.stopPropagation();
    feedSnack();
  });
  btnSleep.addEventListener("click", (e) => {
    e.stopPropagation();
    toggleSleep();
  });
  btnScarf.addEventListener("click", (e) => {
    e.stopPropagation();
    pet.scarfMenuOpen = !pet.scarfMenuOpen;
    scarfTray.classList.toggle("hidden", !pet.scarfMenuOpen);
  });
  btnHide.addEventListener("click", (e) => {
    e.stopPropagation();
    setVisible(false);
  });

  window.addEventListener("resize", applyPosition);
  applyPosition();
  root.classList.toggle("hidden", !pet.visible);
  updateStatusUI();

  // Main 60fps animation loop (automatically paused when document hidden or pet hidden)
  let lastFrameMs = performance.now();
  function frame(nowMs) {
    requestAnimationFrame(frame);
    if (!pet.visible || document.hidden) {
      lastFrameMs = nowMs;
      return;
    }

    const dt = Math.min(0.05, Math.max(0.001, (nowMs - lastFrameMs) / 1000));
    lastFrameMs = nowMs;
    const timeSec = nowMs / 1000;

    // Mode timeouts & gentle autonomous life
    if (pet.modeUntilMs > 0 && nowMs >= pet.modeUntilMs) {
      pet.modeUntilMs = 0;
      pet.yarn = null;
      pet.mode = pet.focusActive ? "sleep" : "rest";
      updateStatusUI();
    }

    if (nowMs >= pet.nextAutoChangeMs && !pet.focusActive && pet.mode !== "play" && pet.mode !== "happy" && pet.mode !== "snack") {
      const hour = new Date().getHours();
      const sleepyBias = hour >= 21 || hour < 7 ? 0.65 : 0.35;
      const roll = Math.random();
      if (roll < sleepyBias) {
        pet.mode = "sleep";
      } else if (roll < sleepyBias + 0.35) {
        pet.mode = "rest";
      } else {
        pet.mode = "curious";
      }
      pet.nextAutoChangeMs = nowMs + 18_000 + Math.random() * 18_000;
      updateStatusUI();
    }

    // Spawn soft floating Zzz while sleeping
    if (pet.mode === "sleep") {
      pet.zzzTimer += dt;
      if (pet.zzzTimer >= 1.45) {
        pet.zzzTimer = 0;
        spawnParticles("zzz", 1, CANVAS_W * 0.58, CANVAS_H * 0.44);
      }
    }

    // Update yarn ball physics
    if (pet.mode === "play" && pet.yarn) {
      const y = pet.yarn;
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
      pet.flipX = y.x < CANVAS_W * 0.5;
    }

    // Update thrown snack arc
    if (pet.snackFlight) {
      pet.snackFlight.t += dt * 1.45;
      if (pet.snackFlight.t >= 1 && !pet.snackFlight.eaten) {
        pet.snackFlight.eaten = true;
        spawnParticles("heart", 4);
        spawnParticles("star", 5);
        say(pet.snackFlight.line, 3000);
        pet.snackFlight = null;
      }
    }

    // Render Dabing on crisp retina canvas
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, CANVAS_W, CANVAS_H);

    const centerX = CANVAS_W * 0.5;
    const groundY = CANVAS_H - 18;

    if (pet.mode === "happy" || pet.mode === "play" || pet.mode === "snack") {
      const pose = computeDabingCelebrationPose(timeSec * (pet.mode === "play" ? 1.25 : 1.0));
      const hopX = pet.mode === "play" && pet.yarn ? clamp((pet.yarn.x - centerX) * 0.22, -16, 16) : 0;
      ctx.save();
      if (pet.flipX) {
        ctx.translate(centerX + hopX, 0);
        ctx.scale(-1, 1);
        drawDabingCelebration(ctx, 0, groundY, 0.96, pose, timeSec, pet.scarfId);
      } else {
        drawDabingCelebration(ctx, centerX + hopX, groundY, 0.96, pose, timeSec, pet.scarfId);
      }
      ctx.restore();
    } else {
      const companionMode =
        pet.mode === "sleep" ? "sleep" : pet.mode === "curious" ? "distracted" : "break";
      drawDabingCompanion(ctx, centerX, groundY, 1.04, {
        mode: companionMode,
        timeSec,
        scarfId: pet.scarfId,
        flipX: pet.flipX,
        showShadow: true,
      });
    }

    // Draw yarn ball
    if (pet.mode === "play" && pet.yarn) {
      const y = pet.yarn;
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
    if (pet.snackFlight && !pet.snackFlight.eaten) {
      const sf = pet.snackFlight;
      const u = clamp(sf.t, 0, 1);
      const sx = sf.startX + (sf.targetX - sf.startX) * u;
      const sy = sf.startY + (sf.targetY - sf.startY) * u - Math.sin(u * Math.PI) * 52;
      ctx.save();
      ctx.font = "22px -apple-system, Apple Color Emoji, sans-serif";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(sf.emoji, sx, sy);
      ctx.restore();
    }

    // Draw floating particles (hearts / stars / zzz)
    for (let i = pet.particles.length - 1; i >= 0; i -= 1) {
      const p = pet.particles[i];
      p.life += dt;
      if (p.life >= p.maxLife) {
        pet.particles.splice(i, 1);
        continue;
      }
      const prog = p.life / p.maxLife;
      if (p.kind === "zzz") {
        p.x += Math.sin(prog * 5) * 10 * dt;
        p.y -= 24 * dt;
      } else {
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.vy += 45 * dt;
      }
      ctx.save();
      ctx.globalAlpha = Math.max(0, 1 - prog);
      ctx.font = `700 ${Math.round(p.size)}px -apple-system, BlinkMacSystemFont, sans-serif`;
      ctx.textAlign = "center";
      if (p.kind === "zzz") {
        ctx.fillStyle = "#5c7c93";
        ctx.fillText("z", p.x, p.y);
      } else if (p.kind === "heart") {
        ctx.fillStyle = "#e46b8c";
        ctx.fillText("♥", p.x, p.y);
      } else {
        ctx.fillStyle = "#e2a72e";
        ctx.fillText("✦", p.x, p.y);
      }
      ctx.restore();
    }
  }
  requestAnimationFrame(frame);

  return {
    isVisible: () => pet.visible,
    setVisible,
    toggleVisible: () => setVisible(!pet.visible, true),
    setEditingDesktop: (editing) => {
      pet.isEditingDesktop = Boolean(editing);
      root.classList.toggle("editing-muted", pet.isEditingDesktop);
    },
    setFocusActive: (active) => {
      const next = Boolean(active);
      if (next !== pet.focusActive) {
        pet.focusActive = next;
        if (next) {
          pet.yarn = null;
          pet.mode = "sleep";
          pet.modeUntilMs = 0;
          say(pick(PET_LINES.focus), 3200);
          updateStatusUI();
        }
      }
    },
  };
}
