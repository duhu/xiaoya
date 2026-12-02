// 🎹 彩虹魔法琴（10~15秒解压微游戏插件）
// 7 根彩虹发光魔法琴键，点按或滑奏都能弹出悦耳音符与漫天彩色音符喷泉，弹中发光键双倍加星

const KEYS = [
  { label: 'Do', color: '#f43f5e', light: '#fda4af' },
  { label: 'Re', color: '#f97316', light: '#fdba74' },
  { label: 'Mi', color: '#eab308', light: '#fde047' },
  { label: 'Fa', color: '#10b981', light: '#6ee7b7' },
  { label: 'Sol', color: '#0ea5e9', light: '#7dd3fc' },
  { label: 'La', color: '#6366f1', light: '#a5b4fc' },
  { label: 'Do⁺', color: '#a855f7', light: '#d8b4fe' },
];

export default {
  meta: {
    id: 'rainbow_piano',
    name: '彩虹魔法琴',
    icon: '🎹',
    hint: '点击或滑过 7 根彩虹琴键弹奏清脆旋律，点中发光星键喷出双倍彩星',
    controlHint: '👆 点击或滑过彩虹琴键！',
    accent: '#a855f7',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore }) {
    let raf = 0;
    let alive = true;
    let targetKey = Math.floor(Math.random() * KEYS.length);
    const keyGlow = KEYS.map(() => 0);
    const notes = [];
    const popups = [];
    let pointerDown = false;
    let lastHoverKey = -1;

    const padX = 56;
    const gap = 14;
    const keyW = (width - padX * 2 - gap * (KEYS.length - 1)) / KEYS.length;
    const keyTop = height * 0.44;
    const keyH = height * 0.48;

    function keyIndexAt(x, y) {
      if (y < keyTop - 40) return -1;
      for (let i = 0; i < KEYS.length; i++) {
        const kx = padX + i * (keyW + gap);
        if (x >= kx - 4 && x <= kx + keyW + 4) return i;
      }
      return -1;
    }

    function strikeKey(idx) {
      if (idx < 0 || idx >= KEYS.length) return;
      keyGlow[idx] = 1;
      const hitTarget = idx === targetKey;
      const pts = hitTarget ? 2 : 1;
      addScore(pts);
      sfx.play('piano', idx);

      const kx = padX + idx * (keyW + gap) + keyW / 2;
      const count = hitTarget ? 10 : 5;
      for (let i = 0; i < count; i++) {
        notes.push({
          x: kx + (Math.random() - 0.5) * keyW * 0.6,
          y: keyTop + 10,
          vx: (Math.random() - 0.5) * 140,
          vy: -(210 + Math.random() * 200),
          sym: i % 3 === 0 ? '★' : (i % 2 === 0 ? '♪' : '♫'),
          color: hitTarget && i % 2 === 0 ? '#fde047' : KEYS[idx].light,
          size: hitTarget ? 34 : 26,
          life: 1,
        });
      }
      popups.push({
        x: kx,
        y: keyTop - 20,
        text: hitTarget ? '✨ 完美和弦 +2!' : '♪ +1',
        color: hitTarget ? '#fde047' : '#ffffff',
        life: 1,
      });

      if (hitTarget) {
        let next = Math.floor(Math.random() * KEYS.length);
        if (next === targetKey) next = (next + 2) % KEYS.length;
        targetKey = next;
      }
    }

    function onDown(ev) {
      pointerDown = true;
      const pt = toCanvasPoint(ev);
      const idx = keyIndexAt(pt.x, pt.y);
      lastHoverKey = idx;
      strikeKey(idx);
    }
    function onMove(ev) {
      if (!pointerDown && ev.pointerType === 'mouse' && ev.buttons === 0) return;
      const pt = toCanvasPoint(ev);
      const idx = keyIndexAt(pt.x, pt.y);
      if (idx >= 0 && idx !== lastHoverKey) {
        lastHoverKey = idx;
        strikeKey(idx);
      }
    }
    function onUp() {
      pointerDown = false;
      lastHoverKey = -1;
    }

    canvas.addEventListener('pointerdown', onDown);
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);

    let prev = performance.now();
    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;

      // Dreamy concert hall gradient
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#1a1538');
      bg.addColorStop(0.6, '#261d4a');
      bg.addColorStop(1, '#171530');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Gentle decorative rainbow arc in background
      KEYS.forEach((k, i) => {
        ctx.save();
        ctx.strokeStyle = k.color;
        ctx.globalAlpha = 0.10 + keyGlow[i] * 0.25;
        ctx.lineWidth = 10;
        ctx.beginPath();
        ctx.arc(width / 2, height * 0.56, 170 + i * 26, Math.PI, Math.PI * 2);
        ctx.stroke();
        ctx.restore();
      });

      // Draw 7 rainbow bars
      const pulse = 0.5 + 0.5 * Math.sin(now * 0.009);
      for (let i = 0; i < KEYS.length; i++) {
        keyGlow[i] = Math.max(0, keyGlow[i] - dt * 3.2);
        const k = KEYS[i];
        const kx = padX + i * (keyW + gap);
        const isTarget = i === targetKey;
        const pressOffset = keyGlow[i] * 10;
        const curH = keyH - i * 10;
        const ky = keyTop + (keyH - curH) * 0.4 + pressOffset;

        ctx.save();
        if (isTarget || keyGlow[i] > 0.1) {
          ctx.shadowColor = isTarget ? '#fde047' : k.light;
          ctx.shadowBlur = isTarget ? (18 + pulse * 16) : 20 * keyGlow[i];
        }
        const grad = ctx.createLinearGradient(kx, ky, kx, ky + curH);
        grad.addColorStop(0, keyGlow[i] > 0.2 ? '#ffffff' : k.light);
        grad.addColorStop(0.35, k.color);
        grad.addColorStop(1, k.color);
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.roundRect(kx, ky, keyW, curH, 24);
        ctx.fill();

        if (isTarget) {
          ctx.strokeStyle = '#fef08a';
          ctx.lineWidth = 5;
          ctx.stroke();
        }
        ctx.shadowBlur = 0;

        // Target glowing star cue above bar
        if (isTarget) {
          ctx.fillStyle = '#fde047';
          ctx.font = '800 36px sans-serif';
          ctx.textAlign = 'center';
          ctx.fillText('★', kx + keyW / 2, ky - 18 - pulse * 8);
        }

        // Key solfege label
        ctx.fillStyle = '#ffffff';
        ctx.font = '800 26px -apple-system, BlinkMacSystemFont, sans-serif';
        ctx.textAlign = 'center';
        ctx.fillText(k.label, kx + keyW / 2, ky + curH - 34);
        ctx.restore();
      }

      // Floating musical notes & stars
      for (let i = notes.length - 1; i >= 0; i--) {
        const n = notes[i];
        n.x += n.vx * dt;
        n.y += n.vy * dt;
        n.vy += 260 * dt;
        n.life -= dt * 1.15;
        if (n.life <= 0) { notes.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = Math.min(1, n.life * 1.4);
        ctx.fillStyle = n.color;
        ctx.font = `800 ${n.size}px sans-serif`;
        ctx.textAlign = 'center';
        ctx.fillText(n.sym, n.x, n.y);
        ctx.restore();
      }

      // Popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 44 * dt;
        p.life -= dt * 1.3;
        if (p.life <= 0) { popups.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = Math.min(1, p.life * 1.4);
        ctx.fillStyle = p.color;
        ctx.font = '800 24px -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif';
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
