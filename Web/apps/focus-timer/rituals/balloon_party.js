// 🎈 气球大派对（10~15秒解压微游戏插件）
// 五彩派对气球与金色星星气球不断升空，点破绽放满屏彩纸

const COLORS = [
  { body: '#f43f5e', light: '#fda4af' },
  { body: '#0ea5e9', light: '#7dd3fc' },
  { body: '#f59e0b', light: '#fde68a' },
  { body: '#10b981', light: '#6ee7b7' },
  { body: '#8b5cf6', light: '#c4b5fd' },
];

export default {
  meta: {
    id: 'balloon_party',
    name: '气球大派对',
    icon: '🎈',
    hint: '五颜六色的派对气球缓缓升空，点破炸出漫天彩纸',
    controlHint: '👆 点破升起来的彩色气球！',
    accent: '#f43f5e',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore, getProgress }) {
    let raf = 0;
    let alive = true;
    const balloons = [];
    const confetti = [];
    const popups = [];
    let spawnTimer = 0;
    let popIdx = 0;
    let finaleFired = false;

    function spawnBalloon(star = false) {
      const rx = star ? 44 : 34 + Math.random() * 14;
      const ry = rx * 1.24;
      const palette = star
        ? { body: '#fbbf24', light: '#fef9c3' }
        : COLORS[Math.floor(Math.random() * COLORS.length)];
      balloons.push({
        x: rx + 36 + Math.random() * (width - rx * 2 - 72),
        y: height + ry + 35,
        rx,
        ry,
        vy: -(115 + Math.random() * 95),
        swayAmp: 12 + Math.random() * 20,
        swayFreq: 1.6 + Math.random() * 1.6,
        phase: Math.random() * Math.PI * 2,
        palette,
        star,
        age: 0,
      });
    }

    function popBalloon(idx) {
      const b = balloons[idx];
      balloons.splice(idx, 1);
      const pts = b.star ? 3 : 1;
      addScore(pts);
      sfx.play(b.star ? 'bonus' : 'balloon', popIdx++);

      const count = b.star ? 24 : 14;
      for (let i = 0; i < count; i++) {
        const ang = Math.random() * Math.PI * 2;
        const spd = 100 + Math.random() * 280;
        const c = COLORS[i % COLORS.length].body;
        confetti.push({
          x: b.curX,
          y: b.curY,
          vx: Math.cos(ang) * spd,
          vy: Math.sin(ang) * spd - 90,
          w: 7 + Math.random() * 7,
          h: 4 + Math.random() * 5,
          rot: Math.random() * Math.PI * 2,
          vrot: (Math.random() - 0.5) * 10,
          color: b.star && i % 2 === 0 ? '#fde047' : c,
          life: 1,
        });
      }
      popups.push({
        x: b.curX,
        y: b.curY - 12,
        text: b.star ? '✨ 金气球 +3!' : '+1',
        color: b.star ? '#fde047' : '#ffffff',
        life: 1,
      });
    }

    function onDown(ev) {
      const pt = toCanvasPoint(ev);
      for (let i = balloons.length - 1; i >= 0; i--) {
        const b = balloons[i];
        const dx = (pt.x - b.curX) / (b.rx + 18);
        const dy = (pt.y - b.curY) / (b.ry + 18);
        if (dx * dx + dy * dy <= 1) {
          popBalloon(i);
          break;
        }
      }
    }
    canvas.addEventListener('pointerdown', onDown);

    // Warm start cluster
    for (let i = 0; i < 5; i++) {
      spawnBalloon(i === 1);
      balloons[balloons.length - 1].y = height * (0.55 + Math.random() * 0.4);
    }

    let prev = performance.now();
    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;
      const prog = getProgress();

      // Cheerful festival evening sky
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#1e294f');
      bg.addColorStop(0.55, '#2b3d68');
      bg.addColorStop(1, '#1b3b4b');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Soft warm bokeh dots
      ctx.fillStyle = 'rgba(255, 255, 255, 0.05)';
      [
        [width * 0.16, height * 0.25, 90],
        [width * 0.84, height * 0.30, 120],
        [width * 0.50, height * 0.78, 150],
      ].forEach(([cx, cy, rr]) => {
        ctx.beginPath();
        ctx.arc(cx, cy, rr, 0, Math.PI * 2);
        ctx.fill();
      });

      // Spawn balloons
      spawnTimer -= dt;
      if (spawnTimer <= 0 && prog < 0.92) {
        spawnBalloon(Math.random() < 0.17);
        if (Math.random() < 0.4) spawnBalloon(false);
        spawnTimer = 0.38 + Math.random() * 0.22;
      }
      // Mini festival wave near the end
      if (!finaleFired && prog >= 0.78) {
        finaleFired = true;
        for (let i = 0; i < 5; i++) spawnBalloon(i === 2);
      }

      // Draw balloons
      for (let i = balloons.length - 1; i >= 0; i--) {
        const b = balloons[i];
        b.age += dt;
        b.y += b.vy * dt;
        b.curX = b.x + Math.sin(b.age * b.swayFreq + b.phase) * b.swayAmp;
        b.curY = b.y;
        if (b.curY < -b.ry - 90) {
          balloons.splice(i, 1);
          continue;
        }

        ctx.save();
        // Curly string
        ctx.strokeStyle = 'rgba(255,255,255,0.55)';
        ctx.lineWidth = 2;
        ctx.beginPath();
        ctx.moveTo(b.curX, b.curY + b.ry + 4);
        ctx.quadraticCurveTo(
          b.curX + Math.sin(b.age * 5) * 14,
          b.curY + b.ry + 32,
          b.curX - Math.sin(b.age * 5) * 10,
          b.curY + b.ry + 62
        );
        ctx.stroke();

        // Balloon body
        const grad = ctx.createRadialGradient(
          b.curX - b.rx * 0.32, b.curY - b.ry * 0.3, 4,
          b.curX, b.curY, b.ry
        );
        grad.addColorStop(0, b.palette.light);
        grad.addColorStop(0.55, b.palette.body);
        grad.addColorStop(1, b.palette.body);
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.ellipse(b.curX, b.curY, b.rx, b.ry, 0, 0, Math.PI * 2);
        ctx.fill();

        // Knot
        ctx.fillStyle = b.palette.body;
        ctx.beginPath();
        ctx.moveTo(b.curX - 6, b.curY + b.ry + 5);
        ctx.lineTo(b.curX + 6, b.curY + b.ry + 5);
        ctx.lineTo(b.curX, b.curY + b.ry - 2);
        ctx.closePath();
        ctx.fill();

        // Gloss
        ctx.fillStyle = 'rgba(255,255,255,0.48)';
        ctx.beginPath();
        ctx.ellipse(b.curX - b.rx * 0.34, b.curY - b.ry * 0.32, b.rx * 0.22, b.ry * 0.14, -0.5, 0, Math.PI * 2);
        ctx.fill();

        if (b.star) {
          ctx.fillStyle = '#fffbeb';
          ctx.font = '800 30px sans-serif';
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillText('★', b.curX, b.curY + 2);
        }
        ctx.restore();
      }

      // Confetti ribbons
      for (let i = confetti.length - 1; i >= 0; i--) {
        const c = confetti[i];
        c.x += c.vx * dt;
        c.y += c.vy * dt;
        c.vy += 420 * dt;
        c.vx *= 0.985;
        c.rot += c.vrot * dt;
        c.life -= dt * 1.15;
        if (c.life <= 0) {
          confetti.splice(i, 1);
          continue;
        }
        ctx.save();
        ctx.globalAlpha = Math.min(1, c.life * 1.4);
        ctx.translate(c.x, c.y);
        ctx.rotate(c.rot);
        ctx.fillStyle = c.color;
        ctx.fillRect(-c.w / 2, -c.h / 2, c.w, c.h);
        ctx.restore();
      }

      // Popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 52 * dt;
        p.life -= dt * 1.3;
        if (p.life <= 0) {
          popups.splice(i, 1);
          continue;
        }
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
      },
    };
  },
};
