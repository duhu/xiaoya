// 🍉 疯狂切水果（10~15秒解压微游戏插件）
// 底部抛起多种水果 + 压轴「作业大西瓜」，手指/鼠标滑动连切得分

const FRUITS = [
  { name: 'watermelon', r: 48, outer: '#15803d', inner: '#ef4444', ring: '#dcfce7', seed: '#1f2937' },
  { name: 'orange', r: 40, outer: '#ea580c', inner: '#fb923c', ring: '#ffedd5', seed: '#fef3c7' },
  { name: 'kiwi', r: 38, outer: '#78502b', inner: '#84cc16', ring: '#ecfccb', seed: '#1e293b' },
  { name: 'berry', r: 36, outer: '#be123c', inner: '#fb7185', ring: '#ffe4e6', seed: '#fef08a' },
  { name: 'lemon', r: 39, outer: '#ca8a04', inner: '#fde047', ring: '#fef9c3', seed: '#ffffff' },
];

function segCircleHit(x1, y1, x2, y2, cx, cy, r) {
  const dx = x2 - x1;
  const dy = y2 - y1;
  const lenSq = dx * dx + dy * dy;
  if (lenSq < 1e-4) return Math.hypot(cx - x1, cy - y1) <= r;
  let t = ((cx - x1) * dx + (cy - y1) * dy) / lenSq;
  t = Math.max(0, Math.min(1, t));
  const px = x1 + t * dx;
  const py = y1 + t * dy;
  return Math.hypot(cx - px, cy - py) <= r;
}

export default {
  meta: {
    id: 'fruit_slice',
    name: '疯狂切水果',
    icon: '🍉',
    hint: '底部不断抛起水果与压轴大西瓜，划动屏幕连切解压',
    controlHint: '✋ 在屏幕上快速划一划！',
    accent: '#ef4444',
  },

  mount({ canvas, ctx, width, height, task, sfx, toCanvasPoint, addScore, getProgress }) {
    let raf = 0;
    let alive = true;
    let pointerDown = false;
    let lastPt = null;
    const trail = [];
    const fruits = [];
    const halves = [];
    const drops = [];
    const popups = [];
    let spawnCooldown = 0;
    let bossSpawned = false;
    let sliceIndex = 0;
    let comboCount = 0;
    let lastSliceTime = 0;

    function spawnFruit(isBoss = false) {
      const spec = isBoss
        ? { name: 'boss', r: 74, outer: '#047857', inner: '#f43f5e', ring: '#fef08a', seed: '#14532d' }
        : FRUITS[Math.floor(Math.random() * FRUITS.length)];
      const x = isBoss ? width * (0.38 + Math.random() * 0.24) : width * (0.14 + Math.random() * 0.72);
      const targetPeakY = isBoss ? height * 0.26 : height * (0.18 + Math.random() * 0.28);
      const gravity = isBoss ? 860 : 980;
      const rise = Math.max(220, height + spec.r - targetPeakY);
      const vy = -Math.sqrt(2 * gravity * rise);
      const vx = ((width / 2 - x) * (0.35 + Math.random() * 0.55)) + (Math.random() - 0.5) * 160;
      fruits.push({
        spec,
        isBoss,
        label: isBoss ? (task?.title || '作业大西瓜').slice(0, 8) : '',
        x,
        y: height + spec.r + 12,
        vx,
        vy,
        gravity,
        rot: Math.random() * Math.PI * 2,
        vrot: (Math.random() - 0.5) * 4.2,
        sliced: false,
      });
    }

    function sliceFruit(f, angle, now) {
      f.sliced = true;
      if (now - lastSliceTime < 340) comboCount += 1;
      else comboCount = 1;
      lastSliceTime = now;

      const pts = f.isBoss ? 5 : (comboCount >= 3 ? 2 : 1);
      addScore(pts);
      sfx.play(f.isBoss ? 'bonus' : 'slice', sliceIndex++);

      const nx = -Math.sin(angle);
      const ny = Math.cos(angle);
      [-1, 1].forEach((side) => {
        halves.push({
          spec: f.spec,
          isBoss: f.isBoss,
          x: f.x + nx * side * 10,
          y: f.y + ny * side * 10,
          vx: f.vx + nx * side * 170,
          vy: f.vy - 60 + ny * side * 90,
          rot: angle,
          vrot: side * (3.2 + Math.random() * 2.5),
          side,
          alpha: 1,
        });
      });

      const dropCount = f.isBoss ? 28 : 14;
      for (let i = 0; i < dropCount; i++) {
        const a = Math.random() * Math.PI * 2;
        const spd = 120 + Math.random() * 340;
        drops.push({
          x: f.x,
          y: f.y,
          vx: Math.cos(a) * spd,
          vy: Math.sin(a) * spd - 80,
          r: 4 + Math.random() * 7,
          color: i % 3 === 0 ? f.spec.ring : f.spec.inner,
          life: 1,
        });
      }

      popups.push({
        x: f.x,
        y: f.y - 16,
        text: f.isBoss ? '🍉 作业大西瓜 +5!' : (comboCount >= 3 ? `✨ ${comboCount}连击 +${pts}` : `+${pts}`),
        color: f.isBoss ? '#fde047' : '#ffffff',
        scale: f.isBoss ? 1.45 : 1,
        life: 1,
      });
    }

    function handleMove(pt, now) {
      trail.push({ x: pt.x, y: pt.y, t: now });
      if (trail.length > 22) trail.shift();
      if (lastPt) {
        const dx = pt.x - lastPt.x;
        const dy = pt.y - lastPt.y;
        if (Math.hypot(dx, dy) > 4) {
          const angle = Math.atan2(dy, dx);
          for (const f of fruits) {
            if (!f.sliced && segCircleHit(lastPt.x, lastPt.y, pt.x, pt.y, f.x, f.y, f.spec.r + 14)) {
              sliceFruit(f, angle, now);
            }
          }
        }
      }
      lastPt = pt;
    }

    function onDown(ev) {
      pointerDown = true;
      lastPt = toCanvasPoint(ev);
      trail.push({ x: lastPt.x, y: lastPt.y, t: performance.now() });
      // Allow tapping directly on a fruit too for young kids
      const now = performance.now();
      for (const f of fruits) {
        if (!f.sliced && Math.hypot(lastPt.x - f.x, lastPt.y - f.y) <= f.spec.r + 20) {
          sliceFruit(f, -0.35, now);
        }
      }
    }
    function onMove(ev) {
      if (!pointerDown && ev.pointerType === 'mouse' && ev.buttons === 0) return;
      handleMove(toCanvasPoint(ev), performance.now());
    }
    function onUp() {
      pointerDown = false;
      lastPt = null;
    }

    canvas.addEventListener('pointerdown', onDown);
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);

    function drawWholeFruit(f) {
      const { r, outer, inner, ring, seed } = f.spec;
      ctx.save();
      ctx.translate(f.x, f.y);
      ctx.rotate(f.rot);

      // Glow behind boss fruit
      if (f.isBoss) {
        ctx.shadowColor = '#fde047';
        ctx.shadowBlur = 24;
      }
      ctx.fillStyle = outer;
      ctx.beginPath();
      ctx.arc(0, 0, r, 0, Math.PI * 2);
      ctx.fill();
      ctx.shadowBlur = 0;

      ctx.fillStyle = ring;
      ctx.beginPath();
      ctx.arc(0, 0, r * 0.86, 0, Math.PI * 2);
      ctx.fill();

      ctx.fillStyle = inner;
      ctx.beginPath();
      ctx.arc(0, 0, r * 0.77, 0, Math.PI * 2);
      ctx.fill();

      // Seeds
      ctx.fillStyle = seed;
      for (let i = 0; i < 6; i++) {
        const a = (i / 6) * Math.PI * 2;
        ctx.beginPath();
        ctx.ellipse(Math.cos(a) * r * 0.42, Math.sin(a) * r * 0.42, 4, 2.2, a, 0, Math.PI * 2);
        ctx.fill();
      }

      // Gloss
      ctx.fillStyle = 'rgba(255,255,255,0.34)';
      ctx.beginPath();
      ctx.ellipse(-r * 0.28, -r * 0.3, r * 0.25, r * 0.13, -0.6, 0, Math.PI * 2);
      ctx.fill();

      if (f.isBoss && f.label) {
        ctx.rotate(-f.rot);
        ctx.fillStyle = '#fff';
        ctx.font = '800 20px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText(f.label, 0, 0);
      }
      ctx.restore();
    }

    function drawHalf(h) {
      const { r, outer, inner, ring } = h.spec;
      ctx.save();
      ctx.globalAlpha = h.alpha;
      ctx.translate(h.x, h.y);
      ctx.rotate(h.rot);
      ctx.beginPath();
      if (h.side < 0) ctx.arc(0, 0, r, Math.PI, Math.PI * 2);
      else ctx.arc(0, 0, r, 0, Math.PI);
      ctx.closePath();
      ctx.fillStyle = outer;
      ctx.fill();

      ctx.beginPath();
      if (h.side < 0) ctx.arc(0, 0, r * 0.85, Math.PI, Math.PI * 2);
      else ctx.arc(0, 0, r * 0.85, 0, Math.PI);
      ctx.closePath();
      ctx.fillStyle = ring;
      ctx.fill();

      ctx.beginPath();
      if (h.side < 0) ctx.arc(0, 0, r * 0.75, Math.PI, Math.PI * 2);
      else ctx.arc(0, 0, r * 0.75, 0, Math.PI);
      ctx.closePath();
      ctx.fillStyle = inner;
      ctx.fill();
      ctx.restore();
    }

    let prev = performance.now();
    // Kick off first joyful wave immediately
    spawnFruit(false);
    spawnFruit(false);

    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;
      const prog = getProgress();

      // Warm orchard wood-tone background
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#133a2c');
      bg.addColorStop(1, '#0c231c');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Subtle dojo spotlight
      const spot = ctx.createRadialGradient(width / 2, height * 0.45, 40, width / 2, height * 0.45, width * 0.55);
      spot.addColorStop(0, 'rgba(52, 211, 153, 0.14)');
      spot.addColorStop(1, 'rgba(0, 0, 0, 0)');
      ctx.fillStyle = spot;
      ctx.fillRect(0, 0, width, height);

      // Spawn waves
      spawnCooldown -= dt;
      if (spawnCooldown <= 0 && prog < 0.90) {
        const count = Math.random() < 0.45 ? 2 : 1;
        for (let i = 0; i < count; i++) spawnFruit(false);
        spawnCooldown = 0.52 + Math.random() * 0.34;
      }
      if (!bossSpawned && prog >= 0.62) {
        bossSpawned = true;
        spawnFruit(true);
      }

      // Update & draw fruits
      for (let i = fruits.length - 1; i >= 0; i--) {
        const f = fruits[i];
        f.x += f.vx * dt;
        f.y += f.vy * dt;
        f.vy += f.gravity * dt;
        f.rot += f.vrot * dt;
        if (f.sliced || f.y > height + 140) {
          fruits.splice(i, 1);
          continue;
        }
        drawWholeFruit(f);
      }

      // Update & draw sliced halves
      for (let i = halves.length - 1; i >= 0; i--) {
        const h = halves[i];
        h.x += h.vx * dt;
        h.y += h.vy * dt;
        h.vy += 1080 * dt;
        h.rot += h.vrot * dt;
        h.alpha -= dt * 0.95;
        if (h.alpha <= 0 || h.y > height + 140) {
          halves.splice(i, 1);
          continue;
        }
        drawHalf(h);
      }

      // Juice drops
      for (let i = drops.length - 1; i >= 0; i--) {
        const d = drops[i];
        d.x += d.vx * dt;
        d.y += d.vy * dt;
        d.vy += 760 * dt;
        d.life -= dt * 1.6;
        if (d.life <= 0) {
          drops.splice(i, 1);
          continue;
        }
        ctx.save();
        ctx.globalAlpha = d.life;
        ctx.fillStyle = d.color;
        ctx.beginPath();
        ctx.arc(d.x, d.y, d.r * d.life, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      // Katana blade trail
      while (trail.length && now - trail[0].t > 160) trail.shift();
      if (trail.length >= 2) {
        ctx.save();
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        for (let i = 1; i < trail.length; i++) {
          const frac = i / trail.length;
          ctx.strokeStyle = `rgba(236, 253, 245, ${frac * 0.95})`;
          ctx.lineWidth = 2 + frac * 12;
          ctx.shadowColor = '#34d399';
          ctx.shadowBlur = 12;
          ctx.beginPath();
          ctx.moveTo(trail[i - 1].x, trail[i - 1].y);
          ctx.lineTo(trail[i].x, trail[i].y);
          ctx.stroke();
        }
        ctx.restore();
      }

      // Score popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 54 * dt;
        p.life -= dt * 1.25;
        if (p.life <= 0) {
          popups.splice(i, 1);
          continue;
        }
        ctx.save();
        ctx.globalAlpha = Math.min(1, p.life * 1.4);
        ctx.fillStyle = p.color;
        ctx.font = `800 ${Math.round(28 * p.scale)}px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif`;
        ctx.textAlign = 'center';
        ctx.fillText(p.text, p.x, p.y);
        ctx.restore();
      }

      raf = requestAnimationFrame(frame);
    }
    raf = requestAnimationFrame(frame);

    return {
      unmount() {
        alive = false;
        cancelAnimationFrame(raf);
        canvas.removeEventListener('pointerdown', onDown);
        canvas.removeEventListener('pointermove', onMove);
        window.removeEventListener('pointerup', onUp);
      },
    };
  },
};
