// 🧺 小芽接星星（10~15秒解压微游戏插件）
// 左右拖动小芽的能量篮子，接住天上落下的金色星星、翠绿露珠和彩虹流星

export default {
  meta: {
    id: 'star_catcher',
    name: '小芽接星星',
    icon: '🧺',
    hint: '左右拖动小芽的小篮子，接住漫天掉落的星星与彩虹流星',
    controlHint: '✋ 左右拖动小篮子接星星！',
    accent: '#fbbf24',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore, getProgress }) {
    let raf = 0;
    let alive = true;
    let basketX = width * 0.5;
    let targetX = basketX;
    let basketBounce = 0;
    const basketY = height - 96;
    const basketHalfW = 78;

    const drops = [];
    const bursts = [];
    const popups = [];
    let spawnTimer = 0.1;
    let catchIdx = 0;

    function spawnDrop() {
      const roll = Math.random();
      const kind = roll < 0.18 ? 'meteor' : (roll < 0.52 ? 'dew' : 'star');
      drops.push({
        kind,
        x: 70 + Math.random() * (width - 140),
        y: -30,
        vy: kind === 'meteor' ? (320 + Math.random() * 90) : (210 + Math.random() * 110),
        vx: (Math.random() - 0.5) * 40,
        r: kind === 'meteor' ? 28 : 22,
        rot: Math.random() * Math.PI * 2,
      });
    }

    function moveBasket(ev) {
      const pt = toCanvasPoint(ev);
      targetX = Math.max(basketHalfW + 16, Math.min(width - basketHalfW - 16, pt.x));
    }
    function onMove(ev) {
      if (ev.pointerType === 'mouse' && ev.buttons === 0) {
        // Gentle hover follow on desktop too for effortless play!
        moveBasket(ev);
        return;
      }
      moveBasket(ev);
    }

    canvas.addEventListener('pointerdown', moveBasket);
    canvas.addEventListener('pointermove', onMove);

    for (let i = 0; i < 4; i++) {
      spawnDrop();
      drops[drops.length - 1].y = 110 + i * 95;
    }

    function drawStar(cx, cy, spikes, outerR, innerR, color) {
      ctx.save();
      ctx.fillStyle = color;
      ctx.beginPath();
      for (let i = 0; i < spikes * 2; i++) {
        const r = i % 2 === 0 ? outerR : innerR;
        const a = (i * Math.PI) / spikes - Math.PI / 2;
        if (i === 0) ctx.moveTo(cx + Math.cos(a) * r, cy + Math.sin(a) * r);
        else ctx.lineTo(cx + Math.cos(a) * r, cy + Math.sin(a) * r);
      }
      ctx.closePath();
      ctx.fill();
      ctx.restore();
    }

    let prev = performance.now();
    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;
      const prog = getProgress();

      // Lush emerald night sky
      const bg = ctx.createLinearGradient(0, 0, 0, height);
      bg.addColorStop(0, '#0f2830');
      bg.addColorStop(0.7, '#15443e');
      bg.addColorStop(1, '#12362a');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Soft ground hill
      ctx.fillStyle = '#0d2920';
      ctx.beginPath();
      ctx.ellipse(width / 2, height + 40, width * 0.65, 110, 0, 0, Math.PI * 2);
      ctx.fill();

      // Smooth basket tracking
      basketX += (targetX - basketX) * Math.min(1, dt * 16);
      basketBounce = Math.max(0, basketBounce - dt * 5);

      // Spawn falling stars & dewdrops
      spawnTimer -= dt;
      if (spawnTimer <= 0 && prog < 0.92) {
        spawnDrop();
        if (Math.random() < 0.35) spawnDrop();
        spawnTimer = 0.34 + Math.random() * 0.22;
      }

      // Update & draw falling items
      for (let i = drops.length - 1; i >= 0; i--) {
        const d = drops[i];
        d.x += d.vx * dt;
        d.y += d.vy * dt;
        d.rot += dt * 2.4;

        // Check catch
        if (Math.abs(d.x - basketX) <= basketHalfW + d.r * 0.6 && Math.abs(d.y - basketY) <= 44) {
          drops.splice(i, 1);
          const pts = d.kind === 'meteor' ? 3 : 1;
          addScore(pts);
          basketBounce = 1;
          sfx.play(d.kind === 'meteor' ? 'bonus' : 'pop', catchIdx++);
          for (let k = 0; k < (d.kind === 'meteor' ? 14 : 8); k++) {
            const ang = Math.random() * Math.PI * 2;
            const spd = 70 + Math.random() * 170;
            bursts.push({
              x: d.x,
              y: basketY - 12,
              vx: Math.cos(ang) * spd,
              vy: Math.sin(ang) * spd - 90,
              color: d.kind === 'dew' ? '#34d399' : '#fde047',
              life: 1,
            });
          }
          popups.push({
            x: basketX,
            y: basketY - 58,
            text: d.kind === 'meteor' ? '🌟 流星 +3!' : (d.kind === 'dew' ? '💧 +1' : '⭐ +1'),
            color: d.kind === 'meteor' ? '#fde047' : '#ffffff',
            life: 1,
          });
          continue;
        }
        if (d.y > height + 40) { drops.splice(i, 1); continue; }

        if (d.kind === 'dew') {
          ctx.save();
          ctx.fillStyle = '#34d399';
          ctx.beginPath();
          ctx.moveTo(d.x, d.y - 22);
          ctx.quadraticCurveTo(d.x + 20, d.y + 4, d.x, d.y + 20);
          ctx.quadraticCurveTo(d.x - 20, d.y + 4, d.x, d.y - 22);
          ctx.fill();
          ctx.fillStyle = 'rgba(255,255,255,0.65)';
          ctx.beginPath();
          ctx.arc(d.x - 5, d.y + 2, 4, 0, Math.PI * 2);
          ctx.fill();
          ctx.restore();
        } else if (d.kind === 'meteor') {
          // Glowing rainbow meteor tail
          ctx.save();
          const tg = ctx.createLinearGradient(d.x, d.y, d.x, d.y - 78);
          tg.addColorStop(0, 'rgba(253,224,71,0.9)');
          tg.addColorStop(0.5, 'rgba(244,114,182,0.55)');
          tg.addColorStop(1, 'rgba(56,189,248,0)');
          ctx.strokeStyle = tg;
          ctx.lineWidth = 14;
          ctx.lineCap = 'round';
          ctx.beginPath();
          ctx.moveTo(d.x, d.y);
          ctx.lineTo(d.x - d.vx * 0.16, d.y - 72);
          ctx.stroke();
          drawStar(d.x, d.y, 5, 28, 13, '#fde047');
          ctx.restore();
        } else {
          ctx.save();
          ctx.translate(d.x, d.y);
          ctx.rotate(d.rot);
          drawStar(0, 0, 5, 22, 10, '#fbbf24');
          ctx.restore();
        }
      }

      // Draw cute sprout basket
      const by = basketY + Math.sin(basketBounce * Math.PI) * 10;
      ctx.save();
      // Sprout leaves peeking behind rim
      ctx.strokeStyle = '#34d399';
      ctx.lineWidth = 5;
      ctx.beginPath();
      ctx.moveTo(basketX, by - 14);
      ctx.lineTo(basketX, by - 42);
      ctx.stroke();
      ctx.fillStyle = '#34d399';
      ctx.beginPath();
      ctx.ellipse(basketX - 14, by - 44, 15, 8, -0.45, 0, Math.PI * 2);
      ctx.ellipse(basketX + 14, by - 44, 15, 8, 0.45, 0, Math.PI * 2);
      ctx.fill();

      // Wicker basket bowl
      ctx.fillStyle = '#d97706';
      ctx.beginPath();
      ctx.moveTo(basketX - basketHalfW, by - 14);
      ctx.lineTo(basketX + basketHalfW, by - 14);
      ctx.lineTo(basketX + basketHalfW * 0.74, by + 34);
      ctx.lineTo(basketX - basketHalfW * 0.74, by + 34);
      ctx.closePath();
      ctx.fill();

      // Bright woven rim
      ctx.fillStyle = '#fbbf24';
      ctx.beginPath();
      ctx.roundRect(basketX - basketHalfW - 6, by - 22, (basketHalfW + 6) * 2, 16, 8);
      ctx.fill();

      // Cute smiling face on basket
      ctx.fillStyle = '#451a03';
      ctx.beginPath();
      ctx.arc(basketX - 20, by + 8, 4.5, 0, Math.PI * 2);
      ctx.arc(basketX + 20, by + 8, 4.5, 0, Math.PI * 2);
      ctx.fill();
      ctx.strokeStyle = '#451a03';
      ctx.lineWidth = 3;
      ctx.beginPath();
      ctx.arc(basketX, by + 11, 10, 0.15 * Math.PI, 0.85 * Math.PI);
      ctx.stroke();
      ctx.restore();

      // Sparkle bursts
      for (let i = bursts.length - 1; i >= 0; i--) {
        const b = bursts[i];
        b.x += b.vx * dt;
        b.y += b.vy * dt;
        b.vy += 320 * dt;
        b.life -= dt * 1.9;
        if (b.life <= 0) { bursts.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = b.life;
        ctx.fillStyle = b.color;
        ctx.beginPath();
        ctx.arc(b.x, b.y, 5 * b.life, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      // Popups
      for (let i = popups.length - 1; i >= 0; i--) {
        const p = popups[i];
        p.y -= 48 * dt;
        p.life -= dt * 1.35;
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
        canvas.removeEventListener('pointerdown', moveBasket);
        canvas.removeEventListener('pointermove', onMove);
      },
    };
  },
};
