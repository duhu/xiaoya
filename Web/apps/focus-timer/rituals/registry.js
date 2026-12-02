// Pluggable 10-15s Mystery Surprise Micro-Game Engine for 小米成长
// Adding a new micro-game = drop one module in /rituals/<id>.js and register it below.

import fruitSliceGame from './fruit_slice.js';
import bubblePopGame from './bubble_pop.js';
import whackMoleGame from './whack_mole.js';
import balloonPartyGame from './balloon_party.js';
import fireworkSkyGame from './firework_sky.js';
import starCatcherGame from './star_catcher.js';
import koiPondGame from './koi_pond.js';
import rainbowPianoGame from './rainbow_piano.js';

export const BUILTIN_RITUALS = [
  fruitSliceGame,
  bubblePopGame,
  whackMoleGame,
  balloonPartyGame,
  fireworkSkyGame,
  starCatcherGame,
  koiPondGame,
  rainbowPianoGame,
];

export function subjectColor(subject) {
  const map = {
    '语文': '#0d9668',
    '数学': '#0284c7',
    '英语': '#d97706',
    '阅读': '#ea580c',
    '兴趣': '#7c3aed',
    '其他': '#5b786a',
  };
  return map[subject] || '#0d9668';
}

// Procedural WebAudio micro-game SFX (pentatonic notes, crisp slices, pops, boings, fanfare)
export function createSfx() {
  let ctx = null;
  let muted = false;

  function ensure() {
    if (muted) return null;
    if (!ctx && (window.AudioContext || window.webkitAudioContext)) {
      ctx = new (window.AudioContext || window.webkitAudioContext)();
    }
    if (ctx && ctx.state === 'suspended') {
      ctx.resume().catch(() => {});
    }
    return ctx;
  }

  function tone(freq, dur, type = 'sine', gainVal = 0.14, delay = 0, endFreq = null) {
    const ac = ensure();
    if (!ac) return;
    const now = ac.currentTime + delay;
    const osc = ac.createOscillator();
    const g = ac.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, now);
    if (endFreq != null) {
      osc.frequency.exponentialRampToValueAtTime(Math.max(40, endFreq), now + dur);
    }
    g.gain.setValueAtTime(0.0001, now);
    g.gain.exponentialRampToValueAtTime(gainVal, now + 0.012);
    g.gain.exponentialRampToValueAtTime(0.0001, now + dur);
    osc.connect(g);
    g.connect(ac.destination);
    osc.start(now);
    osc.stop(now + dur + 0.02);
  }

  function noiseBurst(dur = 0.12, gainVal = 0.14, highpass = 1500) {
    const ac = ensure();
    if (!ac) return;
    const len = Math.max(1, Math.floor(ac.sampleRate * dur));
    const buf = ac.createBuffer(1, len, ac.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      data[i] = (Math.random() * 2 - 1) * (1 - i / len);
    }
    const src = ac.createBufferSource();
    src.buffer = buf;
    const filt = ac.createBiquadFilter();
    filt.type = 'highpass';
    filt.frequency.value = highpass;
    const g = ac.createGain();
    g.gain.setValueAtTime(gainVal, ac.currentTime);
    g.gain.exponentialRampToValueAtTime(0.0001, ac.currentTime + dur);
    src.connect(filt);
    filt.connect(g);
    g.connect(ac.destination);
    src.start();
  }

  const PENTATONIC = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5];

  return {
    setMuted(v) { muted = !!v; },
    play(kind, index = 0) {
      try {
        if (muted) return;
        if (kind === 'slice') {
          noiseBurst(0.11, 0.15, 1700);
          tone(760 + (index % 4) * 90, 0.11, 'triangle', 0.12, 0, 260);
        } else if (kind === 'bonus') {
          tone(659.25, 0.12, 'triangle', 0.15, 0);
          tone(880, 0.14, 'triangle', 0.15, 0.07);
          tone(1318.5, 0.22, 'sine', 0.16, 0.14);
        } else if (kind === 'pop') {
          const f = PENTATONIC[index % PENTATONIC.length];
          tone(f, 0.11, 'sine', 0.16, 0, f * 1.45);
        } else if (kind === 'boing') {
          const f = 260 + (index % 5) * 45;
          tone(f, 0.18, 'triangle', 0.18, 0, f * 2.1);
          tone(f * 2.2, 0.10, 'sine', 0.08, 0.08, f * 1.6);
        } else if (kind === 'balloon') {
          noiseBurst(0.08, 0.18, 1200);
          const f = PENTATONIC[index % PENTATONIC.length];
          tone(f, 0.13, 'sine', 0.11, 0.02, f * 1.25);
        } else if (kind === 'firework') {
          noiseBurst(0.18, 0.15, 900);
          const f = PENTATONIC[index % PENTATONIC.length];
          tone(f * 0.75, 0.22, 'triangle', 0.11, 0.02, f * 1.4);
        } else if (kind === 'splash') {
          noiseBurst(0.10, 0.11, 1800);
          const f = PENTATONIC[index % PENTATONIC.length];
          tone(f, 0.14, 'sine', 0.14, 0, f * 1.55);
        } else if (kind === 'piano') {
          const major7 = [523.25, 587.33, 659.25, 698.46, 783.99, 880.0, 1046.5];
          const f = major7[Math.abs(index) % major7.length];
          tone(f, 0.34, 'triangle', 0.18, 0);
          tone(f * 2, 0.22, 'sine', 0.06, 0);
        } else if (kind === 'reveal') {
          [523.25, 659.25, 783.99].forEach((f, i) => tone(f, 0.18, 'triangle', 0.12, i * 0.065));
        } else if (kind === 'tick') {
          tone(880, 0.05, 'sine', 0.06, 0);
        } else if (kind === 'chime') {
          tone(587.33, 0.16, 'sine', 0.11, 0);
          tone(880, 0.22, 'triangle', 0.11, 0.08);
        } else if (kind === 'celebrate') {
          [523.25, 659.25, 783.99, 1046.5].forEach((f, i) => tone(f, 0.28, 'triangle', 0.14, i * 0.09));
        }
      } catch (_) {}
    },
  };
}

function injectOverlayStyles() {
  if (document.getElementById('surprise-game-styles')) return;
  const style = document.createElement('style');
  style.id = 'surprise-game-styles';
  style.textContent = `
    .sg-backdrop {
      position: absolute;
      inset: 0;
      z-index: 95;
      background: rgba(11, 28, 22, 0.86);
      backdrop-filter: blur(10px);
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      animation: sgFadeIn .22s ease;
    }
    .sg-backdrop.sg-fixed {
      position: fixed;
      z-index: 10000;
      padding: 24px;
    }
    @keyframes sgFadeIn { from { opacity: 0; } to { opacity: 1; } }
    .sg-shell {
      position: relative;
      width: 100%;
      height: 100%;
      overflow: hidden;
      display: flex;
      flex-direction: column;
      background: #122922;
    }
    .sg-fixed .sg-shell {
      max-width: 1080px;
      max-height: 680px;
      border-radius: 26px;
      box-shadow: 0 28px 80px rgba(0, 0, 0, 0.55), 0 0 0 2px rgba(255, 255, 255, 0.14);
    }
    .sg-hud {
      position: absolute;
      top: 16px;
      left: 20px;
      right: 20px;
      z-index: 6;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 14px;
      pointer-events: none;
    }
    .sg-pill {
      pointer-events: auto;
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 9px 16px;
      border-radius: 99px;
      background: rgba(12, 34, 27, 0.68);
      backdrop-filter: blur(8px);
      border: 1px solid rgba(255, 255, 255, 0.18);
      color: #fff;
      font-size: 16px;
      font-weight: 750;
      white-space: nowrap;
    }
    .sg-timer-wrap {
      flex: 1;
      max-width: 440px;
      display: flex;
      align-items: center;
      gap: 12px;
      padding: 8px 16px;
      border-radius: 99px;
      background: rgba(12, 34, 27, 0.68);
      backdrop-filter: blur(8px);
      border: 1px solid rgba(255, 255, 255, 0.18);
    }
    .sg-bar-bg {
      flex: 1;
      height: 12px;
      border-radius: 99px;
      background: rgba(255, 255, 255, 0.18);
      overflow: hidden;
    }
    .sg-bar-fg {
      height: 100%;
      width: 100%;
      border-radius: 99px;
      background: linear-gradient(90deg, #34d399, #fbbf24);
      transition: width 0.08s linear;
    }
    .sg-secs {
      min-width: 44px;
      text-align: right;
      color: #fff;
      font-size: 18px;
      font-weight: 800;
      font-variant-numeric: tabular-nums;
    }
    .sg-exit-btn {
      pointer-events: auto;
      border: 1px solid rgba(255, 255, 255, 0.25);
      background: rgba(255, 255, 255, 0.14);
      color: #fff;
      padding: 9px 16px;
      border-radius: 99px;
      font-size: 15px;
      font-weight: 700;
      cursor: pointer;
    }
    .sg-exit-btn:hover { background: rgba(255, 255, 255, 0.24); }
    .sg-canvas {
      width: 100%;
      height: 100%;
      display: block;
      touch-action: none;
      cursor: crosshair;
    }
    .sg-center-banner {
      position: absolute;
      inset: 0;
      z-index: 8;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      pointer-events: none;
      text-align: center;
      padding: 24px;
      transition: opacity .28s ease;
    }
    .sg-card {
      padding: 26px 42px;
      border-radius: 30px;
      background: rgba(255, 255, 255, 0.96);
      color: #14352d;
      box-shadow: 0 24px 60px rgba(0, 0, 0, 0.35);
      transform: scale(1);
      animation: sgPop .32s cubic-bezier(.22, 1.25, .36, 1);
    }
    @keyframes sgPop { from { transform: scale(0.75); opacity: 0; } to { transform: scale(1); opacity: 1; } }
    .sg-card h3 { margin: 8px 0 6px; font-size: 30px; }
    .sg-card p { margin: 0; font-size: 18px; color: #547063; font-weight: 600; }
  `;
  document.head.appendChild(style);
}

export class RitualRegistry {
  constructor() {
    this.plugins = new Map();
    this.order = [];
    this.config = {
      mode: 'rotate',
      fixedId: BUILTIN_RITUALS[0].meta.id,
      enabledIds: BUILTIN_RITUALS.map((p) => p.meta.id),
      durationSec: 12,
    };
    this.cursor = 0;
    this.lastPlayedId = null;
    this.activeCancel = null;
    this.sfx = createSfx();
    BUILTIN_RITUALS.forEach((p) => this.register(p));
  }

  register(plugin) {
    if (!plugin || !plugin.meta || !plugin.meta.id || typeof plugin.mount !== 'function') return;
    const id = plugin.meta.id;
    this.plugins.set(id, plugin);
    if (!this.order.includes(id)) this.order.push(id);
  }

  listAll() {
    return this.order.map((id) => this.plugins.get(id).meta);
  }

  setConfig(cfg) {
    if (!cfg) return;
    if (cfg.mode) this.config.mode = cfg.mode;
    if (cfg.fixedId && this.plugins.has(cfg.fixedId)) this.config.fixedId = cfg.fixedId;
    if (Array.isArray(cfg.enabledIds)) {
      this.config.enabledIds = cfg.enabledIds.filter((id) => this.plugins.has(id));
    }
    if (cfg.durationSec != null) {
      const sec = Math.max(10, Math.min(15, Number(cfg.durationSec) || 12));
      this.config.durationSec = sec;
    }
  }

  enabledPlugins() {
    const ids = this.config.enabledIds || [];
    return ids.map((id) => this.plugins.get(id)).filter(Boolean);
  }

  pickPlugin(forceId = null) {
    if (forceId && this.plugins.has(forceId)) {
      return this.plugins.get(forceId);
    }
    const pool = this.enabledPlugins();
    if (!pool.length) return null;
    if (this.config.mode === 'fixed') {
      return pool.find((plugin) => plugin.meta.id === this.config.fixedId) || pool[0];
    }
    if (this.config.mode === 'random') {
      const candidates = pool.length > 1 ? pool.filter((p) => p.meta.id !== this.lastPlayedId) : pool;
      const chosen = candidates[Math.floor(Math.random() * candidates.length)];
      this.lastPlayedId = chosen.meta.id;
      return chosen;
    }
    const chosen = pool[this.cursor % pool.length];
    this.cursor = (this.cursor + 1) % pool.length;
    this.lastPlayedId = chosen.meta.id;
    return chosen;
  }

  cancelActive() {
    if (this.activeCancel) {
      try { this.activeCancel(); } catch (_) {}
      this.activeCancel = null;
    }
  }

  /**
   * Launch a playable 10-15s mystery surprise micro-game inside `container`.
   * When `preview` is false (kid-facing speaker), game names are NEVER shown!
   */
  launch({ container, task, forceId = null, preview = false, onDone }) {
    this.cancelActive();
    const plugin = this.pickPlugin(forceId);
    if (!plugin || !container) {
      onDone && onDone({ pluginId: '', score: 0 });
      return '';
    }

    injectOverlayStyles();
    const isBody = container === document.body;
    const durationSec = Math.max(10, Math.min(15, Number(this.config.durationSec) || 12));
    const durationMs = durationSec * 1000;

    const backdrop = document.createElement('div');
    backdrop.className = `sg-backdrop${isBody ? ' sg-fixed' : ''}`;
    const taskTitle = (task?.title || '本项任务').slice(0, 18)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

    // Zero spoiler on speaker (`preview === false`): never mention plugin.meta.name!
    const introHeading = preview ? `${plugin.meta.icon} ${plugin.meta.name}（家长试玩）` : '🎁 作业完成！小惊喜来啦';
    const introSub = plugin.meta.controlHint || '尽情玩一会儿吧！';

    backdrop.innerHTML = `
      <div class="sg-shell">
        <div class="sg-hud">
          <div class="sg-pill">✨ ${preview ? '家长试玩模式' : `已完成「${taskTitle}」`}</div>
          <div class="sg-timer-wrap">
            <div class="sg-bar-bg"><div class="sg-bar-fg" id="sg-bar-fg"></div></div>
            <div class="sg-secs" id="sg-secs">${durationSec}s</div>
          </div>
          <div style="display:flex;align-items:center;gap:10px;">
            <div class="sg-pill" id="sg-score-pill">⭐ 0</div>
            <button class="sg-exit-btn" id="sg-exit-btn">${preview ? '关闭试玩 ✕' : '收下奖励 ✓'}</button>
          </div>
        </div>
        <canvas class="sg-canvas"></canvas>
        <div class="sg-center-banner" id="sg-banner">
          <div class="sg-card">
            <div style="font-size:48px;line-height:1;">${preview ? plugin.meta.icon : '🎁'}</div>
            <h3>${introHeading}</h3>
            <p>${introSub}</p>
          </div>
        </div>
      </div>
    `;
    container.appendChild(backdrop);

    const canvas = backdrop.querySelector('canvas');
    const barEl = backdrop.querySelector('#sg-bar-fg');
    const secsEl = backdrop.querySelector('#sg-secs');
    const scoreEl = backdrop.querySelector('#sg-score-pill');
    const exitBtn = backdrop.querySelector('#sg-exit-btn');
    const bannerEl = backdrop.querySelector('#sg-banner');

    // Compute clean logical resolution
    const width = isBody ? Math.min(1080, Math.max(720, canvas.clientWidth || 1040)) : 1280;
    const height = isBody ? Math.min(680, Math.max(480, canvas.clientHeight || 660)) : 800;
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    canvas.width = Math.round(width * dpr);
    canvas.height = Math.round(height * dpr);
    const ctx = canvas.getContext('2d');
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    let score = 0;
    let gameHandle = null;
    let ended = false;
    let timerRaf = 0;
    let introTimer = 0;
    let outroTimer = 0;
    let lastWholeSec = durationSec;

    function toCanvasPoint(ev) {
      const r = canvas.getBoundingClientRect();
      return {
        x: ((ev.clientX - r.left) / (r.width || 1)) * width,
        y: ((ev.clientY - r.top) / (r.height || 1)) * height,
      };
    }

    function teardown() {
      clearTimeout(introTimer);
      clearTimeout(outroTimer);
      cancelAnimationFrame(timerRaf);
      if (gameHandle && typeof gameHandle.unmount === 'function') {
        try { gameHandle.unmount(); } catch (_) {}
        gameHandle = null;
      }
      if (backdrop.parentNode) backdrop.parentNode.removeChild(backdrop);
      this.activeCancel = null;
    }

    const finalize = (immediate = false) => {
      if (ended) return;
      ended = true;
      clearTimeout(introTimer);
      cancelAnimationFrame(timerRaf);
      if (gameHandle && typeof gameHandle.unmount === 'function') {
        try { gameHandle.unmount(); } catch (_) {}
        gameHandle = null;
      }
      if (immediate) {
        if (backdrop.parentNode) backdrop.parentNode.removeChild(backdrop);
        this.activeCancel = null;
        onDone && onDone({ pluginId: plugin.meta.id, score });
        return;
      }
      this.sfx.play('celebrate');
      bannerEl.style.opacity = '1';
      bannerEl.innerHTML = `
        <div class="sg-card">
          <div style="font-size:52px;line-height:1;">🎉</div>
          <h3>太棒啦！收获 ${score} 颗星星</h3>
          <p>${preview ? '试玩结束，随时可以在上方调整时长或切换其他游戏' : `「${taskTitle}」已稳稳划掉，继续加油！`}</p>
        </div>
      `;
      outroTimer = setTimeout(() => {
        if (backdrop.parentNode) backdrop.parentNode.removeChild(backdrop);
        this.activeCancel = null;
        onDone && onDone({ pluginId: plugin.meta.id, score });
      }, 1350);
    };

    exitBtn.addEventListener('click', () => finalize(true));
    this.activeCancel = () => {
      ended = true;
      teardown.call(this);
    };

    this.sfx.play('reveal');

    // Show brief 700ms mystery reveal card, then begin the 10-15s playable countdown!
    introTimer = setTimeout(() => {
      if (ended) return;
      bannerEl.style.opacity = '0';
      const startTime = performance.now();

      try {
        gameHandle = plugin.mount({
          canvas,
          ctx,
          width,
          height,
          durationMs,
          task,
          sfx: this.sfx,
          toCanvasPoint,
          addScore(delta = 1) {
            score += delta;
            scoreEl.textContent = `⭐ ${score}`;
          },
          getRemainingMs() {
            return Math.max(0, durationMs - (performance.now() - startTime));
          },
          getProgress() {
            return Math.min(1, (performance.now() - startTime) / durationMs);
          },
        });
      } catch (err) {
        console.warn('Micro-game plugin error:', err);
        finalize(true);
        return;
      }

      const tickHud = (now) => {
        if (ended) return;
        const elapsed = now - startTime;
        const rem = Math.max(0, durationMs - elapsed);
        const pct = (rem / durationMs) * 100;
        barEl.style.width = `${pct}%`;
        const wholeSec = Math.ceil(rem / 1000);
        secsEl.textContent = `${wholeSec}s`;
        if (wholeSec <= 3 && wholeSec > 0 && wholeSec !== lastWholeSec) {
          this.sfx.play('tick');
        }
        lastWholeSec = wholeSec;
        if (rem <= 0) {
          finalize(false);
          return;
        }
        timerRaf = requestAnimationFrame(tickHud);
      };
      timerRaf = requestAnimationFrame(tickHud);
    }, 720);

    return plugin.meta.id;
  }
}
