// 🐟 荷塘逗锦鲤（10~15秒解压微游戏插件）
// 清凉碧绿的荷花池里游动着橙红与金色锦鲤，轻点水面泛起涟漪、拍中锦鲤跃出灿烂水花

export default {
  meta: {
    id: 'koi_pond',
    name: '荷塘逗锦鲤',
    icon: '🐟',
    hint: '点水面泛起清凉涟漪，点中游动的锦鲤与金色锦鲤王跃出水花',
    controlHint: '👆 点游来游去的小鱼！',
    accent: '#0ea5e9',
  },

  mount({ canvas, ctx, width, height, sfx, toCanvasPoint, addScore }) {
    let raf = 0;
    let alive = true;
    const pads = [
      { x: width * 0.16, y: height * 0.28, r: 58, notch: 0.4, lotus: true },
      { x: width * 0.84, y: height * 0.72, r: 66, notch: 2.3, lotus: true },
      { x: width * 0.80, y: height * 0.26, r: 46, notch: 1.5, lotus: false },
      { x: width * 0.20, y: height * 0.78, r: 50, notch: 4.1, lotus: false },
    ];
    const fishList = [];
    const ripples = [];
    const splashes = [];
    const popups = [];
    let splashIdx = 0;

    function spawnFish(golden = false) {
      const fromLeft = Math.random() < 0.5;
      const spd = golden ? (190 + Math.random() * 65) : (115 + Math.random() * 75);
      const ang = fromLeft ? ((Math.random() - 0.5) * 0.6) : (Math.PI + (Math.random() - 0.5) * 0.6);
      fishList.push({
        x: fromLeft ? -50 : width + 50,
        y: 130 + Math.random() * (height - 230),
        vx: Math.cos(ang) * spd,
        vy: Math.sin(ang) * spd,
        speed: spd,
        golden,
        color: golden ? '#fbbf24' : (Math.random() < 0.5 ? '#f97316' : '#f43f5e'),
        len: golden ? 68 : 54,
        phase: Math.random() * Math.PI * 2,
        boost: 0,
      });
    }

    for (let i = 0; i < 6; i++) {
      spawnFish(i === 2);
      fishList[i].x = width * (0.18 + Math.random() * 0.64);
    }

    function onDown(ev) {
      const pt = toCanvasPoint(ev);
      ripples.push({ x: pt.x, y: pt.y, r: 12, maxR: 110, life: 1 });
      let hit = false;
      for (let i = fishList.length - 1; i >= 0; i--) {
        const f = fishList[i];
        if (Math.hypot(pt.x - f.x, pt.y - f.y) <= f.len * 0.95) {
          hit = true;
          const pts = f.golden ? 3 : 1;
          addScore(pts);
          sfx.play(f.golden ? 'bonus' : 'splash', splashIdx++);
          // Joyful splash & fish darts away happily
          ripples.push({ x: f.x, y: f.y, r: 16, maxR: 145, life: 1 });
          for (let k = 0; k < (f.golden ? 16 : 10); k++) {
            const a = Math.random() * Math.PI * 2;
            const s = 80 + Math.random() * 190;
            splashes.push({
              x: f.x,
              y: f.y,
              vx: Math.cos(a) * s,
              vy: Math.sin(a) * s,
              r: 4 + Math.random() * 5,
              color: f.golden ? '#fef08a' : '#bae6fd',
              life: 1,
            });
          }
          popups.push({
            x: f.x,
            y: f.y - 26,
            text: f.golden ? '👑 金锦鲤 +3!' : '💦 +1',
            color: f.golden ? '#fde047' : '#ffffff',
            life: 1,
          });
          // Replace caught fish smoothly with a fresh swimmer
          fishList.splice(i, 1);
          spawnFish(Math.random() < 0.22);
          break;
        }
      }
      if (!hit) {
        sfx.play('pop', splashIdx++);
      }
    }

    canvas.addEventListener('pointerdown', onDown);

    let prev = performance.now();
    function frame(now) {
      if (!alive) return;
      const dt = Math.min(0.05, (now - prev) / 1000);
      prev = now;

      // Clear sunlit turquoise pond
      const bg = ctx.createRadialGradient(width * 0.5, height * 0.45, 40, width * 0.5, height * 0.5, width * 0.72);
      bg.addColorStop(0, '#0e7490');
      bg.addColorStop(0.6, '#0f566c');
      bg.addColorStop(1, '#0b3b4c');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, width, height);

      // Expanding water ripples
      for (let i = ripples.length - 1; i >= 0; i--) {
        const rp = ripples[i];
        rp.life -= dt * 1.25;
        rp.r += (rp.maxR - rp.r) * dt * 3.2;
        if (rp.life <= 0) { ripples.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = rp.life * 0.75;
        ctx.strokeStyle = '#bae6fd';
        ctx.lineWidth = 3 * rp.life;
        ctx.beginPath();
        ctx.arc(rp.x, rp.y, rp.r, 0, Math.PI * 2);
        ctx.stroke();
        ctx.restore();
      }

      // Swimming koi fish
      while (fishList.length < 6) spawnFish(Math.random() < 0.2);
      for (let i = fishList.length - 1; i >= 0; i--) {
        const f = fishList[i];
        f.phase += dt * 9;
        // Gentle curved steering
        const turn = Math.sin(now * 0.001 + i * 1.9) * 0.65 * dt;
        const ang = Math.atan2(f.vy, f.vx) + turn;
        f.vx = Math.cos(ang) * f.speed;
        f.vy = Math.sin(ang) * f.speed;
        f.x += f.vx * dt;
        f.y += f.vy * dt;
        if (f.y < 105) f.vy = Math.abs(f.vy);
        if (f.y > height - 70) f.vy = -Math.abs(f.vy);
        if (f.x < -90 || f.x > width + 90) {
          fishList.splice(i, 1);
          continue;
        }

        const heading = Math.atan2(f.vy, f.vx);
        const wag = Math.sin(f.phase) * 10;
        ctx.save();
        ctx.translate(f.x, f.y);
        ctx.rotate(heading);

        // Soft underwater shadow
        ctx.fillStyle = 'rgba(0,0,0,0.18)';
        ctx.beginPath();
        ctx.ellipse(-4, 10, f.len * 0.55, f.len * 0.22, 0, 0, Math.PI * 2);
        ctx.fill();

        // Wagging tail fin
        ctx.fillStyle = f.golden ? '#fef08a' : '#fed7aa';
        ctx.beginPath();
        ctx.moveTo(-f.len * 0.42, 0);
        ctx.lineTo(-f.len * 0.85, -15 + wag);
        ctx.lineTo(-f.len * 0.72, wag * 0.5);
        ctx.lineTo(-f.len * 0.85, 15 + wag);
        ctx.closePath();
        ctx.fill();

        // Side fins
        ctx.beginPath();
        ctx.ellipse(2, -16, 12, 6, -0.5, 0, Math.PI * 2);
        ctx.ellipse(2, 16, 12, 6, 0.5, 0, Math.PI * 2);
        ctx.fill();

        // Koi body
        ctx.fillStyle = f.color;
        ctx.beginPath();
        ctx.ellipse(0, 0, f.len * 0.52, f.len * 0.24, 0, 0, Math.PI * 2);
        ctx.fill();

        // Calico / gold shimmer spot
        ctx.fillStyle = f.golden ? '#fffbeb' : '#ffffff';
        ctx.beginPath();
        ctx.ellipse(-6, 0, f.len * 0.16, f.len * 0.13, 0, 0, Math.PI * 2);
        ctx.fill();

        // Cute eyes
        ctx.fillStyle = '#0f172a';
        ctx.beginPath();
        ctx.arc(f.len * 0.32, -6, 3, 0, Math.PI * 2);
        ctx.arc(f.len * 0.32, 6, 3, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      // Floating lily pads & lotus blossoms on top
      pads.forEach((p) => {
        ctx.save();
        ctx.translate(p.x, p.y);
        ctx.fillStyle = '#15803d';
        ctx.beginPath();
        ctx.moveTo(0, 0);
        ctx.arc(0, 0, p.r, p.notch, p.notch + Math.PI * 1.82);
        ctx.closePath();
        ctx.fill();
        ctx.strokeStyle = 'rgba(134,239,172,0.45)';
        ctx.lineWidth = 2;
        ctx.stroke();

        if (p.lotus) {
          for (let k = 0; k < 8; k++) {
            const a = (k / 8) * Math.PI * 2;
            ctx.fillStyle = k % 2 === 0 ? '#f472b6' : '#fbcfe8';
            ctx.beginPath();
            ctx.ellipse(Math.cos(a) * 14, Math.sin(a) * 14, 13, 6, a, 0, Math.PI * 2);
            ctx.fill();
          }
          ctx.fillStyle = '#fde047';
          ctx.beginPath();
          ctx.arc(0, 0, 7, 0, Math.PI * 2);
          ctx.fill();
        }
        ctx.restore();
      });

      // Water droplets
      for (let i = splashes.length - 1; i >= 0; i--) {
        const s = splashes[i];
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        s.vx *= 0.94;
        s.vy *= 0.94;
        s.life -= dt * 1.7;
        if (s.life <= 0) { splashes.splice(i, 1); continue; }
        ctx.save();
        ctx.globalAlpha = s.life;
        ctx.fillStyle = s.color;
        ctx.beginPath();
        ctx.arc(s.x, s.y, s.r * s.life, 0, Math.PI * 2);
        ctx.fill();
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
