// 🔨 温柔打地鼠（10~15秒解压微游戏插件）
// 9 个草地洞口探出俏皮小地鼠与金色皇冠星星，点中冒花得星

export default {
  meta: {
    id: 'whack_mole',
    name: '温柔打地鼠',
    icon: '🔨',
    hint: '草地里冒出调皮小地鼠和金色小星，轻点拍中冒小花',
    controlHint: '👆 冒头就点它！',
    accent: '#f59e0b',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore, getProgress }) {
    let raf = 0;
    let alive = true;
    let hitIndex = 0;

    // 3x3 meadow holes centered in stage
    const cols = 3;
    const rows = 3;
    const gridW = Math.min(width * 0.72, 820);
    const gridH = Math.min(height * 0.66, 500);
    const startX = (width - gridW) / 2 + gridW / (cols * 2);
    const startY = height * 0.24 + gridH / (rows * 2);
    const stepX = gridW / cols;
    const stepY = gridH / rows;

    const holes = [];
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        holes.push({
          x: startX + c * stepX,
          y: startY + r * stepY,
          state: 'idle', // idle | up | bonked
          timer: 0,
          duration: 1.2,
          rise: 0,
          kind: 'mole', // mole | mushroom | star
          bonkT: 0,
        });
      }
    }

    const stars = [];
    const popups = [];
    let spawnCooldown = 0.12;

    function popOne() {
      const idle = holes.filter((h) => h.state === 'idle');
      if (!idle.length) return;
      const h = idle[Math.floor(Math.random() * idle.length)];
      const roll = Math.random();
      h.kind = roll < 0.18 ? 'star' : (roll < 0.52 ? 'mushroom' : 'mole');
      h.state = 'up';
      h.timer = 0;
      h.duration = h.kind === 'star' ? 1.15 : (1.35 + Math.random() * 0.55);
      h.rise = 0;
    }

    function onDown(ev) {
      const pt = toCanvasPoint(ev);
      for (const h of holes) {
        if (h.state !== 'up' || h.rise < 0.25) continue;
        const hitY = h.y - 38 * h.rise;
        if (Math.hypot(pt.x - h.x, pt.y - hitY) <= 78) {
          h.state = 'bonked';
          h.bonkT = 0;
          const pts = h.kind === 'star' ? 3 : 1;
          addScore(pts);
          sfx.play(h.kind === 'star' ? 'bonus' : 'boing', hitIndex++);
          for (let k = 0; k < 10; k++) {
            const ang = (k / 10) * Math.PI * 2 + Math.random() * 0.3;
            const spd = 90 + Math.random() * 170;
            stars.push({
              x: h.x,
              y: hitY,
              vx: Math.cos(ang) * spd,
              vy: Math.sin(ang) * spd - 60,
              color: k % 2 === 0 ? '#fde047' : '#34d399',
              life: 1,
            });
          }
          popups.push({
            x: h.x,
            y: hitY - 34,
            text: h.kind === 'star' ? '🌟 皇冠星星 +3!' : '🌸 +1',
            color: h.kind === 'star' ? '#fde047' : '#ffffff',
            life: 1,
          });
          break;
        }
      }
    }

    canvas.addEventListener('pointerdown', onDown);

    function drawCritter(h) {
      const lift = h.rise * 66;
      ctx.save();
      // Clip to area above burrow lip
      ctx.beginPath();
      ctx.rect(h.x - 90, h.y - 140, 180, 148);
      ctx.clip();

      const cy = h.y + 34 - lift;
      if (h.kind === 'star') {
        // Golden star buddy
        ctx.fillStyle = '#fbbf24';
        ctx.strokeStyle = '#fef08a';
        ctx.lineWidth = 4;
        ctx.beginPath();
        ctx.arc(h.x, cy, 44, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = '#fffbeb';
        ctx.font = '800 38px sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('★', h.x, cy + 2);
      } else if (h.kind === 'mushroom') {
        // Bouncy red-cap mushroom
        ctx.fillStyle = '#fef3c7';
        ctx.beginPath();
        ctx.roundRect(h.x - 24, cy + 6, 48, 42, 16);
        ctx.fill();
        ctx.fillStyle = '#ef4444';
        ctx.beginPath();
        ctx.arc(h.x, cy + 8, 48, Math.PI, Math.PI * 2);
        ctx.closePath();
        ctx.fill();
        ctx.fillStyle = '#ffffff';
        [[-20, -14, 8], [16, -18, 9], [0, -28, 6]].forEach(([dx, dy, rr]) => {
          ctx.beginPath();
          ctx.arc(h.x + dx, cy + 8 + dy, rr, 0, Math.PI * 2);
          ctx.fill();
        });
        // Happy face
        ctx.fillStyle = '#1f2937';
        if (h.state === 'bonked') {
          ctx.font = '800 18px sans-serif';
          ctx.textAlign = 'center';
          ctx.fillText('★  ★', h.x, cy + 24);
        } else {
          ctx.beginPath();
          ctx.arc(h.x - 10, cy + 20, 4, 0, Math.PI * 2);
          ctx.arc(h.x + 10, cy + 20, 4, 0, Math.PI * 2);
          ctx.fill();
        }
      } else {
        // Cute smiling mole
        ctx.fillStyle = '#925c36';
        ctx.beginPath();
        ctx.arc(h.x, cy + 6, 44, Math.PI, Math.PI * 2);
        ctx.lineTo(h.x + 44, cy + 54);
        ctx.lineTo(h.x - 44, cy + 54);
        ctx.closePath();
        ctx.fill();

        // Rosy snout
        ctx.fillStyle = '#f8d5b8';
        ctx.beginPath();
        ctx.ellipse(h.x, cy + 16, 20, 14, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#f43f5e';
        ctx.beginPath();
        ctx.ellipse(h.x, cy + 12, 7, 5, 0, 0, Math.PI * 2);
        ctx.fill();

        // Eyes
        ctx.fillStyle = '#1f2937';
        if (h.state === 'bonked') {
          ctx.font = '800 18px sans-serif';
          ctx.textAlign = 'center';
          ctx.fillText('★   ★', h.x, cy - 2);
        } else {
          ctx.beginPath();
          ctx.arc(h.x - 15, cy - 4, 5, 0, Math.PI * 2);
          ctx.arc(h.x + 15, cy - 4, 5, 0, Math.PI * 2);
          ctx.fill();
          ctx.fillStyle = '#fff';
          ctx.beginPath();
          ctx.arc(h.x - 16.5, cy - 5.5, 2, 0, Math.PI * 2);
          ctx.arc(h.x + 13.5, cy - 5.5, 2, 0, Math.PI * 2);
          ctx.fill();
        }
      }
      ctx.restore();
    }

    let prev = performance.now();
    popOne();
    popOne();

    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;
      const prog = getProgress();

      // Sunny spring meadow background
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#1b6b4a');
      bg.addColorStop(0.35, '#2b8a5b');
      bg.addColorStop(1, '#1a5a3c');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Decorative meadow patches
      ctx.fillStyle = 'rgba(255,255,255,0.06)';
      ctx.beginPath();
      ctx.ellipse(width * 0.2, height * 0.85, 260, 90, 0, 0, Math.PI * 2);
      ctx.ellipse(width * 0.82, height * 0.25, 220, 80, 0, 0, Math.PI * 2);
      ctx.fill();

      // Spawn critters
      spawnCooldown -= dt;
      const activeCnt = holes.filter((h) => h.state === 'up').length;
      if (spawnCooldown <= 0 && prog < 0.92 && activeCnt < 3) {
        popOne();
        spawnCooldown = 0.42 + Math.random() * 0.28;
      }

      // Draw burrows + critters
      for (const h of holes) {
        if (h.state === 'up') {
          h.timer += dt;
          if (h.timer < 0.22) h.rise = h.timer / 0.22;
          else if (h.timer < h.duration - 0.22) h.rise = 1;
          else if (h.timer < h.duration) h.rise = Math.max(0, (h.duration - h.timer) / 0.22);
          else {
            h.state = 'idle';
            h.rise = 0;
          }
        } else if (h.state === 'bonked') {
          h.bonkT += dt;
          h.rise = Math.max(0, 1 - h.bonkT * 2.8);
          if (h.bonkT >= 0.36) {
            h.state = 'idle';
            h.rise = 0;
          }
        }

        // Burrow dark interior
        ctx.fillStyle = '#0e3021';
        ctx.beginPath();
        ctx.ellipse(h.x, h.y + 8, 72, 26, 0, 0, Math.PI * 2);
        ctx.fill();

        if (h.rise > 0.02) drawCritter(h);

        // Front grassy rim
        ctx.strokeStyle = '#6ee7b7';
        ctx.lineWidth = 5;
        ctx.beginPath();
        ctx.ellipse(h.x, h.y + 12, 76, 22, 0, 0.08 * Math.PI, 0.92 * Math.PI);
        ctx.stroke();
      }

      // Burst stars
      for (let i = stars.length - 1; i >= 0; i--) {
        const s = stars[i];
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        s.vy += 460 * dt;
        s.life -= dt * 1.8;
        if (s.life <= 0) {
          stars.splice(i, 1);
          continue;
        }
        ctx.save();
        ctx.globalAlpha = s.life;
        ctx.fillStyle = s.color;
        ctx.beginPath();
        ctx.arc(s.x, s.y, 6 * s.life, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      // Score popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 50 * dt;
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
