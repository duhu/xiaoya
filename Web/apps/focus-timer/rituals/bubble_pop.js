// 🫧 戳泡泡大作战（10~15秒解压微游戏插件）
// 梦幻彩虹泡泡与金色加分星星泡泡不断升起，点破或划破奏出五声音阶

const HUES = ['#34d399', '#38bdf8', '#a78bfa', '#fb7185', '#fbbf24'];

export default {
  meta: {
    id: 'bubble_pop',
    name: '戳泡泡大作战',
    icon: '🫧',
    hint: '梦幻泡泡随风飘起，点破或划破奏出清脆乐声',
    controlHint: '👆 点破或划破飘起来的泡泡！',
    accent: '#38bdf8',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore, getProgress }) {
    let raf = 0;
    let alive = true;
    let pointerDown = false;
    const bubbles = [];
    const bursts = [];
    const popups = [];
    let spawnTimer = 0;
    let noteIdx = 0;

    function spawnBubble(golden = false) {
      const r = golden ? 50 : 34 + Math.random() * 34;
      bubbles.push({
        x: r + 30 + Math.random() * (width - r * 2 - 60),
        y: height + r + 15,
        r,
        vy: -(75 + Math.random() * 95),
        swayAmp: 16 + Math.random() * 28,
        swayFreq: 1.5 + Math.random() * 2,
        phase: Math.random() * Math.PI * 2,
        hue: golden ? '#fbbf24' : HUES[Math.floor(Math.random() * HUES.length)],
        golden,
        age: 0,
      });
    }

    function popAt(pt) {
      for (let i = bubbles.length - 1; i >= 0; i--) {
        const b = bubbles[i];
        if (Math.hypot(pt.x - b.curX, pt.y - b.curY) <= b.r + 22) {
          bubbles.splice(i, 1);
          const pts = b.golden ? 3 : 1;
          addScore(pts);
          sfx.play(b.golden ? 'bonus' : 'pop', noteIdx++);
          bursts.push({
            x: b.curX,
            y: b.curY,
            r: b.r,
            hue: b.hue,
            t: 0,
            sparks: Array.from({ length: b.golden ? 14 : 9 }, (_, k) => ({
              ang: (k / (b.golden ? 14 : 9)) * Math.PI * 2 + Math.random() * 0.3,
              dist: 0.7 + Math.random() * 0.9,
            })),
          });
          popups.push({
            x: b.curX,
            y: b.curY - 8,
            text: b.golden ? '⭐ 彩虹泡泡 +3!' : '+1',
            color: b.golden ? '#fde047' : '#ffffff',
            life: 1,
          });
        }
      }
    }

    function onDown(ev) {
      pointerDown = true;
      popAt(toCanvasPoint(ev));
    }
    function onMove(ev) {
      if (!pointerDown && ev.pointerType === 'mouse' && ev.buttons === 0) return;
      popAt(toCanvasPoint(ev));
    }
    function onUp() { pointerDown = false; }

    canvas.addEventListener('pointerdown', onDown);
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);

    // Pre-populate a gentle welcome cluster
    for (let i = 0; i < 6; i++) {
      spawnBubble(i === 2);
      bubbles[bubbles.length - 1].y = height * (0.45 + Math.random() * 0.45);
    }

    let prev = performance.now();
    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;
      const prog = getProgress();

      // Dreamy twilight sky gradient
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#0f2d40');
      bg.addColorStop(0.6, '#144457');
      bg.addColorStop(1, '#12333d');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Spawn bubbles
      spawnTimer -= dt;
      if (spawnTimer <= 0 && prog < 0.92) {
        const golden = Math.random() < 0.16;
        spawnBubble(golden);
        if (Math.random() < 0.45) spawnBubble(false);
        spawnTimer = 0.34 + Math.random() * 0.24;
      }

      // Update & draw bubbles
      for (let i = bubbles.length - 1; i >= 0; i--) {
        const b = bubbles[i];
        b.age += dt;
        b.y += b.vy * dt;
        b.curX = b.x + Math.sin(b.age * b.swayFreq + b.phase) * b.swayAmp;
        b.curY = b.y;
        if (b.curY < -b.r - 30) {
          bubbles.splice(i, 1);
          continue;
        }

        ctx.save();
        const grad = ctx.createRadialGradient(
          b.curX - b.r * 0.3, b.curY - b.r * 0.3, b.r * 0.1,
          b.curX, b.curY, b.r
        );
        if (b.golden) {
          grad.addColorStop(0, 'rgba(255,255,255,0.95)');
          grad.addColorStop(0.55, 'rgba(253,224,71,0.48)');
          grad.addColorStop(1, 'rgba(245,158,11,0.38)');
        } else {
          grad.addColorStop(0, 'rgba(255,255,255,0.88)');
          grad.addColorStop(0.6, 'rgba(255,255,255,0.16)');
          grad.addColorStop(1, `${b.hue}66`);
        }
        ctx.fillStyle = grad;
        ctx.strokeStyle = b.hue;
        ctx.lineWidth = b.golden ? 3.2 : 2.2;
        ctx.beginPath();
        ctx.arc(b.curX, b.curY, b.r, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();

        // Specular highlight
        ctx.fillStyle = 'rgba(255,255,255,0.88)';
        ctx.beginPath();
        ctx.ellipse(b.curX - b.r * 0.32, b.curY - b.r * 0.32, b.r * 0.22, b.r * 0.12, -0.65, 0, Math.PI * 2);
        ctx.fill();

        if (b.golden) {
          ctx.fillStyle = '#fffbeb';
          ctx.font = '700 28px sans-serif';
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillText('★', b.curX, b.curY + 2);
        }
        ctx.restore();
      }

      // Pop ripples
      for (let i = bursts.length - 1; i >= 0; i--) {
        const br = bursts[i];
        br.t += dt * 3.1;
        if (br.t >= 1) {
          bursts.splice(i, 1);
          continue;
        }
        ctx.save();
        ctx.globalAlpha = 1 - br.t;
        ctx.strokeStyle = br.hue;
        ctx.lineWidth = 4 * (1 - br.t) + 1;
        ctx.beginPath();
        ctx.arc(br.x, br.y, br.r * (0.95 + br.t * 0.9), 0, Math.PI * 2);
        ctx.stroke();
        br.sparks.forEach((s) => {
          const dist = br.r * (0.6 + br.t * s.dist);
          ctx.fillStyle = br.hue;
          ctx.beginPath();
          ctx.arc(br.x + Math.cos(s.ang) * dist, br.y + Math.sin(s.ang) * dist, 5 * (1 - br.t), 0, Math.PI * 2);
          ctx.fill();
        });
        ctx.restore();
      }

      // Floating score popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 48 * dt;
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
        canvas.removeEventListener('pointermove', onMove);
        window.removeEventListener('pointerup', onUp);
      },
    };
  },
};
