// 🎆 星空放烟花（10~15秒解压微游戏插件）
// 点夜空任意处升空绚丽烟花，偶尔飘过祈福孔明灯点中炸出双环金色大烟花

const PALETTES = [
  ['#fde047', '#fb923c', '#f43f5e'],
  ['#34d399', '#38bdf8', '#a78bfa'],
  ['#f472b6', '#c084fc', '#fde68a'],
  ['#60a5fa', '#34d399', '#ffffff'],
];

export default {
  meta: {
    id: 'firework_sky',
    name: '星空放烟花',
    icon: '🎆',
    hint: '轻点夜空任意位置绽放绚丽烟花，击中漂浮孔明灯触发双环大烟花',
    controlHint: '👆 点夜空任意地方放烟花！',
    accent: '#a78bfa',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore, getProgress }) {
    let raf = 0;
    let alive = true;
    const stars = Array.from({ length: 58 }, () => ({
      x: Math.random() * width,
      y: Math.random() * height * 0.72,
      r: 1.1 + Math.random() * 2.1,
      phase: Math.random() * Math.PI * 2,
    }));
    const rockets = [];
    const sparks = [];
    const lanterns = [];
    const popups = [];
    let fwIdx = 0;
    let lanternTimer = 1.1;
    let lastDragLaunch = 0;

    function explode(x, y, mega = false) {
      const pal = PALETTES[Math.floor(Math.random() * PALETTES.length)];
      const rings = mega ? 2 : 1;
      for (let ring = 0; ring < rings; ring++) {
        const count = mega ? (ring === 0 ? 36 : 24) : 28;
        const baseSpd = mega ? (ring === 0 ? 270 : 150) : 210;
        for (let i = 0; i < count; i++) {
          const ang = (i / count) * Math.PI * 2 + Math.random() * 0.14;
          const spd = baseSpd * (0.7 + Math.random() * 0.55);
          sparks.push({
            x,
            y,
            vx: Math.cos(ang) * spd,
            vy: Math.sin(ang) * spd,
            color: mega && ring === 1 ? '#fde047' : pal[i % pal.length],
            r: mega ? 4.4 : 3.4,
            life: 1,
            decay: 0.78 + Math.random() * 0.35,
          });
        }
      }
      sfx.play(mega ? 'bonus' : 'firework', fwIdx++);
    }

    function launchTo(tx, ty) {
      const clampedY = Math.max(95, Math.min(height * 0.78, ty));
      // Check if user tapped near a floating lantern
      let hitLantern = false;
      for (let i = lanterns.length - 1; i >= 0; i--) {
        const l = lanterns[i];
        if (Math.hypot(tx - l.x, clampedY - l.y) <= 58) {
          lanterns.splice(i, 1);
          hitLantern = true;
          addScore(3);
          explode(l.x, l.y, true);
          popups.push({ x: l.x, y: l.y - 24, text: '🏮 许愿大烟花 +3!', color: '#fde047', life: 1 });
          break;
        }
      }
      if (!hitLantern) {
        addScore(1);
        rockets.push({
          sx: tx + (Math.random() - 0.5) * 90,
          sy: height + 10,
          tx,
          ty: clampedY,
          t: 0,
          dur: 0.28 + Math.random() * 0.12,
          color: PALETTES[fwIdx % PALETTES.length][0],
        });
        popups.push({ x: tx, y: clampedY - 12, text: '✨ +1', color: '#ffffff', life: 0.9 });
      }
    }

    function spawnLantern() {
      lanterns.push({
        x: width * (0.14 + Math.random() * 0.72),
        y: height * 0.85,
        vy: -(48 + Math.random() * 32),
        sway: Math.random() * Math.PI * 2,
      });
    }

    function onDown(ev) {
      const pt = toCanvasPoint(ev);
      lastDragLaunch = performance.now();
      launchTo(pt.x, pt.y);
    }
    function onMove(ev) {
      if (ev.pointerType === 'mouse' && ev.buttons === 0) return;
      const now = performance.now();
      if (now - lastDragLaunch < 170) return;
      lastDragLaunch = now;
      const pt = toCanvasPoint(ev);
      launchTo(pt.x, pt.y);
    }

    canvas.addEventListener('pointerdown', onDown);
    canvas.addEventListener('pointermove', onMove);

    // Welcome opening firework
    explode(width * 0.5, height * 0.34, false);
    spawnLantern();

    let prev = performance.now();
    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;
      const prog = getProgress();

      // Deep indigo starry sky
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#0a1026');
      bg.addColorStop(0.65, '#132044');
      bg.addColorStop(1, '#1a2f4a');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Twinkling stars
      stars.forEach((s) => {
        const alpha = 0.35 + 0.55 * Math.abs(Math.sin(now * 0.002 + s.phase));
        ctx.fillStyle = `rgba(255,252,230,${alpha.toFixed(2)})`;
        ctx.beginPath();
        ctx.arc(s.x, s.y, s.r, 0, Math.PI * 2);
        ctx.fill();
      });

      // Glowing crescent moon
      ctx.save();
      ctx.fillStyle = '#fef08a';
      ctx.beginPath();
      ctx.arc(width - 135, 130, 38, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#0f1836';
      ctx.beginPath();
      ctx.arc(width - 120, 120, 34, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();

      // Cozy hillside horizon
      ctx.fillStyle = '#0c1c28';
      ctx.beginPath();
      ctx.moveTo(0, height);
      ctx.quadraticCurveTo(width * 0.28, height - 90, width * 0.56, height - 42);
      ctx.quadraticCurveTo(width * 0.82, height - 8, width, height - 70);
      ctx.lineTo(width, height);
      ctx.closePath();
      ctx.fill();

      // Floating glowing lanterns
      lanternTimer -= dt;
      if (lanternTimer <= 0 && prog < 0.88 && lanterns.length < 3) {
        spawnLantern();
        lanternTimer = 2.0 + Math.random() * 1.4;
      }
      for (let i = lanterns.length - 1; i >= 0; i--) {
        const l = lanterns[i];
        l.y += l.vy * dt;
        l.sway += dt * 2.2;
        l.x += Math.sin(l.sway) * 22 * dt;
        if (l.y < -50) { lanterns.splice(i, 1); continue; }
        ctx.save();
        const g = ctx.createRadialGradient(l.x, l.y, 4, l.x, l.y, 42);
        g.addColorStop(0, 'rgba(253,224,71,0.95)');
        g.addColorStop(0.55, 'rgba(251,146,60,0.65)');
        g.addColorStop(1, 'rgba(251,146,60,0)');
        ctx.fillStyle = g;
        ctx.beginPath();
        ctx.arc(l.x, l.y, 42, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#fb923c';
        ctx.beginPath();
        ctx.ellipse(l.x, l.y, 18, 23, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#fef08a';
        ctx.beginPath();
        ctx.ellipse(l.x, l.y + 4, 10, 12, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      // Rising rockets
      for (let i = rockets.length - 1; i >= 0; i--) {
        const r = rockets[i];
        r.t += dt / r.dur;
        const u = Math.min(1, r.t);
        const ease = 1 - Math.pow(1 - u, 2);
        const cx = r.sx + (r.tx - r.sx) * ease;
        const cy = r.sy + (r.ty - r.sy) * ease;
        ctx.save();
        ctx.strokeStyle = r.color;
        ctx.lineWidth = 4;
        ctx.beginPath();
        ctx.moveTo(cx, cy);
        ctx.lineTo(cx - (r.tx - r.sx) * 0.08, cy + 28);
        ctx.stroke();
        ctx.fillStyle = '#ffffff';
        ctx.beginPath();
        ctx.arc(cx, cy, 4.5, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
        if (r.t >= 1) {
          rockets.splice(i, 1);
          explode(r.tx, r.ty, false);
        }
      }

      // Firework sparks with gravity & soft trails
      for (let i = sparks.length - 1; i >= 0; i--) {
        const sp = sparks[i];
        const ox = sp.x, oy = sp.y;
        sp.x += sp.vx * dt;
        sp.y += sp.vy * dt;
        sp.vx *= 0.965;
        sp.vy = sp.vy * 0.965 + 185 * dt;
        sp.life -= dt * sp.decay;
        if (sp.life <= 0) { sparks.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = Math.max(0, sp.life);
        ctx.strokeStyle = sp.color;
        ctx.lineWidth = sp.r * sp.life;
        ctx.lineCap = 'round';
        ctx.beginPath();
        ctx.moveTo(ox, oy);
        ctx.lineTo(sp.x, sp.y);
        ctx.stroke();
        ctx.restore();
      }

      // Popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 42 * dt;
        p.life -= dt * 1.25;
        if (p.life <= 0) { popups.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = Math.min(1, p.life * 1.4);
        ctx.fillStyle = p.color;
        ctx.font = '800 26px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif';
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
      },
    };
  },
};
