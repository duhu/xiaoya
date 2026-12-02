/**
 * Independent 2.5D Procedural Botanical Orchard Renderer & Micro-Physics Engine (Web ES Module).
 * Shares identical deterministic PRNG, species palettes, and ~150-line micro-physics formulas
 * with Android `cn.pang.focushome.orchard.OrchardSceneView` + `OrchardMicroPhysics`.
 *
 * Tree geometry is built locally. Panorama scenery paths load once from the app server.
 */

import {
  drawDabingCompanion,
  computeDabingCelebrationPose,
  drawDabingCelebration,
} from './dabing_sprite.js';

function clamp01(v) {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

function smoothstep(a, b, x) {
  const t = clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

function parseHexRgb(hex, fb = [27, 138, 90]) {
  if (!hex || typeof hex !== 'string') return fb;
  const clean = hex.trim().replace(/^#/, '');
  if (clean.length === 6) {
    const n = parseInt(clean, 16);
    if (!Number.isNaN(n)) return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
  }
  return fb;
}

function blendHex(hex1, hex2, t) {
  const f = clamp01(t);
  const a = parseHexRgb(hex1);
  const b = parseHexRgb(hex2);
  const r = Math.round(a[0] + (b[0] - a[0]) * f);
  const g = Math.round(a[1] + (b[1] - a[1]) * f);
  const bl = Math.round(a[2] + (b[2] - a[2]) * f);
  return `rgb(${r},${g},${bl})`;
}

function rgbaOf(hex, alpha) {
  const [r, g, b] = parseHexRgb(hex);
  return `rgba(${r},${g},${b},${clamp01(alpha).toFixed(3)})`;
}

class Rng {
  constructor(seed) {
    this.state = seed ? (seed | 0) : 104729;
  }
  next() {
    this.state = (this.state + 0x6D2B79F5) | 0;
    let t = Math.imul(this.state ^ (this.state >>> 15), this.state | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  }
}

function evalQuad(x0, y0, cx, cy, x1, y1, t, out) {
  const mt = 1 - t;
  out[0] = mt * mt * x0 + 2 * mt * t * cx + t * t * x1;
  out[1] = mt * mt * y0 + 2 * mt * t * cy + t * t * y1;
  const dx = 2 * mt * (cx - x0) + 2 * t * (x1 - cx);
  const dy = 2 * mt * (cy - y0) + 2 * t * (y1 - cy);
  out[2] = Math.atan2(dy, dx);
}

/** Lightweight ~140-line 2.5D micro-physics kernel (mirror of OrchardMicroPhysics.java) */
class OrchardMicroPhysics {
  constructor() {
    this.springAngle = 0;
    this.springVel = 0;
    this.basketPop = 0;
    this.drops = [];
    this.picks = [];
    this.sparkles = [];
    this.motes = [];
  }

  impulseSway(strength) {
    this.springVel += strength;
  }

  spawnDrop(fruit, startX, startY, targetX, groundY, radius) {
    if (this.drops.some((d) => d.fruitId === fruit.id)) return;
    const vx = (targetX - startX) * 1.15;
    this.drops.push({
      fruitId: fruit.id,
      color: fruit.fruitColor || '#e05246',
      highlight: fruit.fruitHighlight || '#fda4af',
      shape: fruit.fruitShape || 'round',
      x: startX,
      y: startY,
      vx,
      vy: -35,
      groundY,
      radius,
      rot: 0,
      vrot: vx >= 0 ? 2.4 : -2.4,
      bounces: 0,
    });
    this.impulseSway(1.6);
  }

  spawnPick(fruit, startX, startY, basketX, basketY, radius) {
    this.picks.push({
      fruitId: fruit.id,
      color: fruit.fruitColor || '#e05246',
      highlight: fruit.fruitHighlight || '#fda4af',
      shape: fruit.fruitShape || 'round',
      x0: startX,
      y0: startY,
      cx: (startX + basketX) * 0.5,
      cy: Math.min(startY, basketY) - 96,
      x1: basketX,
      y1: basketY,
      x: startX,
      y: startY,
      radius,
      scale: 1,
      rot: 0,
      progress: 0,
    });
    this.spawnBurst(startX, startY, fruit.fruitHighlight || '#fda4af', 8);
    this.impulseSway(2.2);
  }

  spawnEnergyPulse(startX, startY, targetX, targetY, count, color) {
    const n = Math.max(3, Math.min(12, count));
    for (let i = 0; i < n; i++) {
      const spread = (i - (n - 1) * 0.5) * 14;
      this.motes.push({
        x0: startX + spread,
        y0: startY + (i % 3) * 6,
        x1: targetX + (i % 2 === 0 ? -1 : 1) * (4 + (i % 4) * 3),
        y1: targetY - (i % 3) * 8,
        x: startX + spread,
        y: startY,
        progress: -(i * 0.07),
        speed: 1.15 + (i % 3) * 0.14,
        radius: 3.2 + (i % 2) * 1.4,
        color,
      });
    }
    this.impulseSway(1.5);
  }

  spawnBurst(cx, cy, color, count) {
    for (let i = 0; i < count; i++) {
      const ang = (Math.PI * 2 * i) / Math.max(1, count) + 0.25;
      const spd = 55 + (i % 3) * 28;
      const maxLife = 0.52 + (i % 3) * 0.10;
      this.sparkles.push({
        x: cx,
        y: cy,
        vx: Math.cos(ang) * spd,
        vy: Math.sin(ang) * spd - 18,
        size: 3.2 + (i % 2) * 1.8,
        life: maxLife,
        maxLife,
        color,
      });
    }
  }

  step(dtSec) {
    const dt = Math.max(0.004, Math.min(0.05, dtSec));

    // 1. Damped harmonic spring
    const acc = -42 * this.springAngle - 6.2 * this.springVel;
    this.springVel += acc * dt;
    this.springAngle += this.springVel * dt;
    if (Math.abs(this.springAngle) < 0.0005 && Math.abs(this.springVel) < 0.0005) {
      this.springAngle = 0;
      this.springVel = 0;
    }
    if (this.basketPop > 0) this.basketPop = Math.max(0, this.basketPop - dt * 3.2);

    // 2. Gravity + 2 damped bounces + roll friction
    for (let i = this.drops.length - 1; i >= 0; i--) {
      const d = this.drops[i];
      d.vy += 680 * dt;
      d.x += d.vx * dt;
      d.y += d.vy * dt;
      d.rot += d.vrot * dt;
      if (d.y >= d.groundY) {
        d.y = d.groundY;
        if (d.bounces < 2 && Math.abs(d.vy) > 48) {
          d.vy = -d.vy * 0.36;
          d.vx *= 0.68;
          d.vrot *= 0.65;
          d.bounces++;
        } else {
          d.vy = 0;
          d.vx *= 0.84;
          d.vrot *= 0.80;
          if (Math.abs(d.vx) < 8) this.drops.splice(i, 1);
        }
      }
    }

    // 3. Parabolic Bezier pick arc into basket
    for (let i = this.picks.length - 1; i >= 0; i--) {
      const p = this.picks[i];
      p.progress += dt * 1.85;
      const t = Math.min(1, p.progress);
      const ease = t * t * (3 - 2 * t);
      const mt = 1 - ease;
      p.x = mt * mt * p.x0 + 2 * mt * ease * p.cx + ease * ease * p.x1;
      p.y = mt * mt * p.y0 + 2 * mt * ease * p.cy + ease * ease * p.y1;
      p.scale = 1 + Math.sin(ease * Math.PI) * 0.25 - ease * 0.35;
      p.rot = ease * 1.4;
      if (p.progress >= 1) {
        this.basketPop = 1;
        this.spawnBurst(p.x1, p.y1, p.highlight, 6);
        this.picks.splice(i, 1);
      }
    }

    // 4. Sparkles
    for (let i = this.sparkles.length - 1; i >= 0; i--) {
      const s = this.sparkles[i];
      s.life -= dt;
      if (s.life <= 0) {
        this.sparkles.splice(i, 1);
        continue;
      }
      s.vy += 120 * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      s.vx *= 0.94;
    }

    // 5. Energy absorption motes
    for (let i = this.motes.length - 1; i >= 0; i--) {
      const m = this.motes[i];
      m.progress += dt * m.speed;
      if (m.progress < 0) continue;
      const t = Math.min(1, m.progress);
      const ease = t * (2 - t);
      const arc = Math.sin(ease * Math.PI) * 18;
      m.x = m.x0 + (m.x1 - m.x0) * ease + arc * (m.x1 >= m.x0 ? -0.35 : 0.35);
      m.y = m.y0 + (m.y1 - m.y0) * ease - arc * 0.4;
      if (m.progress >= 1) this.motes.splice(i, 1);
    }
  }
}

// Each part is a reusable Bézier path. Only the joint transforms change per frame.
let parts;
let loading;
let retryAfter = 0;
function forestPaths() {
  if (!parts && !loading && performance.now() >= retryAfter) {
    loading = fetch('./orchard/scenery.json').then(response => {
      if (!response.ok) throw Error(response.status);
      return response.json();
    }).then(data => {
      parts = Object.fromEntries(Object.entries(data).map(([name, layers]) =>
        [name, layers.map(([color, path]) => [color, new Path2D(path)])]));
      loading = null;
    }).catch(() => {
      loading = null;
      retryAfter = performance.now() + 5000;
    });
  }
  return parts;
}

// Use independent seeded passes for each animal. Sampling by time keeps motion
// continuous when a frame is skipped or the scene is temporarily off-screen.
function wildlifeRoll(pass, channel) {
  let bits = Math.imul(pass, 0x9e3779b9) + Math.imul(channel, 0x85ebca6b);
  bits = Math.imul(bits ^ (bits >>> 16), 0x7feb352d);
  bits = Math.imul(bits ^ (bits >>> 15), 0x846ca68b);
  return ((bits ^ (bits >>> 16)) & 0xffffff) / 0x1000000;
}

function meadowWind(seconds, position) {
  // A gust reaches the left meadow first and builds before it subsides.
  const local = seconds - position * 2.6;
  const gust = 0.5 + 0.5 * Math.sin(local * 0.43 + 0.78 * Math.sin(local * 0.19));
  return 0.13 * Math.sin(local * 1.6) + gust * gust * (0.90 + 0.22 * Math.sin(local * 2.4));
}

function drawForestLife(c, w, h, t, seed, band = 0) {
  const shapes = forestPaths();
  if (!shapes) return;
  const part = (name, x, y, sx = 1, sy = sx, angle = 0) => {
    const layers = shapes[name];
    if (!layers) return;
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.scale(sx, sy);
    for (const [color, path] of layers) {
      c.fillStyle = color;
      c.fill(path);
    }
    c.restore();
  };

  if (band === 0) {
    part('ridge', 0, 0, w / 1000, h / 300);
    const unit = h / 300;
    for (let i = 0; i < 36; i++) {
      const x = ((i * 127 + 19) % 101) / 100;
      const y = (0.68 + ((i * 43) % 31) / 100) * h;
      const scale = unit * (0.24 + (i % 5) * 0.065);
      part(i % 9 === 0 ? 'reed' : i % 4 === 1 ? 'flower' : 'grass', w * x, y, scale, scale, 0.22 * meadowWind(t, x) + 0.035 * Math.sin(t * 2.1 + i));
    }
  }
  drawForestBird(c, w, h, t, seed, band, part);
  drawForestDog(c, w, h, t, seed, band, part);
}

function drawForestBird(c, w, h, t, seed, band, part) {
  const perchX = w * 0.125;
  const perchY = h * 0.74;
  const twigScale = h / 325;
  if (band === 1) {
    part("perch", perchX, perchY, twigScale, twigScale);
  }
  const birdTime = t * (0.92 + 0.18 * wildlifeRoll(seed, 3)) + 7 + wildlifeRoll(seed, 6) * 4;
  const trip = Math.floor(birdTime / 31);
  const clock = birdTime - trip * 31;
  const away = smoothstep(5, 10.5, clock) - smoothstep(18, 24, clock);
  const airborne = Math.sin(Math.PI * away);
  const settle = smoothstep(5, 5.6, clock) - smoothstep(10, 10.5, clock) + smoothstep(18, 18.5, clock) - smoothstep(23.4, 24, clock);
  const depth = 1 / (1.22 - 0.32 * away + airborne * 0.48);
  const birdScale = h * 0.00215 * depth;
  const fieldX = w * (0.59 + 0.23 * wildlifeRoll(seed + trip, 4));
  const fieldY = h * (0.74 + 0.045 * wildlifeRoll(seed + trip, 5));
  const birdGround = (1 - away) * 0.74 + away * fieldY / h - airborne * 0.16;
  const birdLayer = birdGround < 0.68 ? 0 : birdGround < 0.76 ? 1 : birdGround < 0.79 ? 2 : 3;
  if (band !== birdLayer) { return; }
  const hopClock = Math.max(0, clock - 11);
  const hops = smoothstep(11, 11.4, clock) - smoothstep(16.4, 17, clock);
  const hop = Math.max(0, Math.sin(hopClock * 4)) * hops;
  const x = (1 - away) * (perchX + 18 * twigScale) + away * fieldX + hop * birdScale * 3;
  const feetY = (1 - away) * (perchY - 58 * twigScale) + away * fieldY - h * (0.28 + 0.18 * wildlifeRoll(seed + trip, 8)) * airborne - hop * birdScale * 8;
  const turn = 1 - 2 * smoothstep(15.6, 16.1, clock) + 2 * smoothstep(28, 28.6, clock);
  const face = turn >= 0 ? Math.max(0.18, turn) : Math.min(-0.18, turn);
  const peck = hops * Math.max(0, -Math.sin(hopClock * 4));
  c.save();
  c.translate(x, feetY);
  c.scale(birdScale * face, birdScale);
  part("talons", 0, -2, 1, 1 - settle * 0.78);
  part("bird", 0, -9, 1, 1, peck * 0.40 - 0.08 * airborne + 0.037 * Math.sin(t * 2.7) * (1 - settle));
  part("foldedWing", -1, -11, 1, Math.max(0.02, 1 - settle));
  const flap = Math.sin(clock * 15) * (1 - 0.93 * smoothstep(0.32, 0.82, airborne) * smoothstep(0.05, 0.55, Math.cos(clock * 1.8)));
  part("birdWing", -2, -13, settle, settle, -0.32 + flap * 0.88);
  c.restore();
}

function drawForestDog(c, w, h, t, seed, band, part) {
  // Smooth approaches meet at rest. The same camera depth sets foot height and size.
  const dogClock = t * (0.92 + 0.14 * wildlifeRoll(seed, 2)) + 4;
  const lap = Math.floor(dogClock / 52);
  const elapsed = dogClock - lap * 52;
  const clock = elapsed + Math.sin(elapsed * Math.PI / 26) * (wildlifeRoll(seed + lap, 12) * 4 - 2);
  const stroll = smoothstep(0, 13, clock);
  const run = smoothstep(14, 20, clock);
  const back = smoothstep(32, 45, clock);
  const rest = smoothstep(21, 23, clock) - smoothstep(30, 32, clock);
  const drink = smoothstep(45.3, 46.5, clock) - smoothstep(49, 50, clock);
  const bend = 0.52 + 0.10 * wildlifeRoll(lap + seed, 5);
  const farX = 0.77 + 0.09 * wildlifeRoll(lap + seed, 7);
  const farZ = 1.85 + 0.30 * wildlifeRoll(lap + seed, 8);
  const depth = 1 / (1 + (farZ - 1) * (run - back) + 0.08 * Math.sin(Math.PI * stroll));
  const scale = h * 0.00262 * depth;
  const ground = 0.49 + 0.435 * depth;
  const layer = ground < 0.68 ? 0 : ground < 0.76 ? 1 : ground < 0.79 ? 2 : 3;
  if (band === 3) {
    part("dish", w * 0.15, h * 0.925, h * 0.00262, h * 0.00262);
  }
  if (layer !== band) { return; }
  const homeX = w * 0.15 + h * 0.00262 * 37;
  const x = homeX + (w * bend - homeX) * stroll + w * (farX - bend) * run + (homeX - w * farX) * back;
  const turn = 1 - 2 * smoothstep(28.5, 30, clock) + 2 * smoothstep(50, 51.2, clock);
  const face = turn >= 0 ? Math.max(0.2, turn) : Math.min(-0.2, turn);
  // Accumulate traveled distance for the gait, then solve each knee from the paw target.
  const nearDistance = (w * bend - homeX) / (h * 0.00262);
  const farDistance = Math.hypot(w * (farX - bend), h * 0.435 * (1 - 1 / farZ)) / (h * 0.00262);
  const returnDistance = Math.hypot(w * farX - homeX, h * 0.435 * (1 - 1 / farZ)) / (h * 0.00262);
  const distance = nearDistance * stroll + farDistance * run + returnDistance * back;
  const moving = Math.min(1, 8 * (stroll * (1 - stroll) + run * (1 - run) + back * (1 - back)));
  const running = 4 * run * (1 - run);
  const phase = distance / 30;
  const bob = -moving * (1.5 + 2 * running) * Math.abs(Math.sin(phase * Math.PI * 2));
  const hip = -16 + rest * 11 + bob;
  const breathe = Math.sin(t * 2.2) * (0.25 + rest * 0.4);
  c.save();
  c.translate(x, ground * h);
  c.scale(face * scale, scale);
  part("shadow", 0, 0, 0.95 + rest * 0.14, 0.8);
  for (let index = 0; index < 4; index++) {
    const front = index === 1 || index === 3;
    const near = index >= 2;
    if (index === 2) {
      part("tail", -21, hip - 5, 0.83, 0.83, Math.sin(t * 3.4) * (0.12 + moving * 0.18) + rest * 0.41);
      part("dog", 0, hip + breathe, 1, 1 - rest * 0.12);
    }
    const anchor = front ? 14.0 : -15.0;
    const offset = index === 0 ? 0.0 : index === 1 ? 0.21 : index === 2 ? 0.51 : 0.73;
    const cycle = phase + offset - Math.floor(phase + offset);
    const stance = 0.61 - 0.10 * running;
    const swing = Math.max(0, (cycle - stance) / (1 - stance));
    const reach = cycle < stance ? 30 * (stance / 2 - cycle) : 30 * stance * (smoothstep(0, 1, swing) - 0.5);
    const pawX = anchor + reach * moving + (near ? 0.0 : 2.0) + rest * (front ? 7.0 : 3.0);
    const pawY = -2 - (near ? 0.0 : 2.0) - Math.sin(Math.PI * swing) * (6 + 4 * running) * moving;
    const dx = pawX - anchor;
    const dy = pawY - hip;
    const length = Math.max(1, Math.hypot(dx, dy));
    const flex = Math.sqrt(Math.max(0, 11.5 * 11.5 - length * length / 4)) * (front ? 1.0 : -1.0);
    const kneeX = (anchor + pawX) / 2 - dy / length * flex;
    const kneeY = (hip + pawY) / 2 + dx / length * flex;
    const leg = near ? "leg" : "legRear";
    part(leg, anchor, hip, 1.05, Math.hypot(kneeX - anchor, kneeY - hip) / 10, Math.atan2(anchor - kneeX, kneeY - hip));
    part(leg, kneeX, kneeY, 0.8, Math.hypot(pawX - kneeX, pawY - kneeY) / 10, Math.atan2(kneeX - pawX, pawY - kneeY));
    part(near ? "paw" : "pawRear", pawX, pawY, 1, 0.83);
  }
  // Alternate between lapping water and lifting a mouthful from the dish.
  const chew = wildlifeRoll(seed + lap, 11) > 0.48 ? 1.0 : 0.0;
  const bite = drink * chew * Math.max(0, Math.sin(t * 3.5));
  const headY = hip - 13 + drink * 15 - bite * 5 + rest * 4 + breathe;
  const tilt = drink * (0.68 - bite * 0.35 + 0.095 * Math.sin(t * 8)) + rest * 0.20 - moving * 0.04;
  part("dogHead", 14, headY, 0.90, 0.90, tilt);
  part("ear", 9, headY - 14, 0.84, 0.84, tilt * 0.4 + moving * Math.sin(phase * 2 * Math.PI - 0.6) * 0.15);
  c.restore();
}

const originalCrown = { spread: 1, reach: 1, leader: 0.54, leafLength: 1, leafWidth: 1, flowerSize: 1, flowerFade: 0.48 };
const speciesCrowns = {
  apple: { ...originalCrown, spread: 1.12, reach: 1.04, leader: 0.51 },
  peach: { spread: 1.47, reach: 1.15, leader: 0.38, leafLength: 1.14, leafWidth: 0.55, flowerSize: 1.18, flowerFade: 0.9 },
  pear: { spread: 0.71, reach: 0.96, leader: 0.77, leafLength: 0.8, leafWidth: 1.13, flowerSize: 0.78, flowerFade: 0.83 },
  orange: { ...originalCrown, spread: 0.98, reach: 0.9, leader: 0.5 },
  cherry: { ...originalCrown, spread: 1.28, reach: 1.06, leader: 0.48 },
  starfruit: { ...originalCrown, spread: 1.16, reach: 1.09, leader: 0.6 },
};

class TreeBlueprint {
  constructor(seed, profile) {
    this.profile = profile;
    this.ptBuf = [0, 0, 0];
    this.branches = [];
    this.leaves = [];
    this.blossoms = [];
    this.greenBuds = [];
    const rand = new Rng(seed);
    this._addBranch(rand, 0, 0, -Math.PI / 2 + (rand.next() - 0.5) * 0.14, 152, 16, 0, 0, 58, -1, 0);
    this.liveBranches = this.branches.map(() => ({ x0: 0, y0: 0, cx: 0, cy: 0, x1: 0, y1: 0, r0: 0, r1: 0, g: 0, sway: 0, depth: 0 }));
  }

  _addBranch(rand, x0, y0, angle, length, thickness, depth, birthE, growSpan, parentIdx, parentT) {
    const bend = (rand.next() - 0.5) * (depth === 0 ? 0.24 : 0.42);
    const endAngle = angle + bend * 0.65 - (angle + Math.PI / 2) * (depth > 0 ? 0.14 : 0);
    const midLen = length * 0.52;
    const b = {
      parentIdx,
      parentT,
      depth,
      x0,
      y0,
      cx: x0 + Math.cos(angle + bend * 0.55) * midLen,
      cy: y0 + Math.sin(angle + bend * 0.55) * midLen,
      x1: x0 + Math.cos(endAngle) * length,
      y1: y0 + Math.sin(endAngle) * length,
      r0: thickness,
      r1: thickness * (depth === 0 ? 0.58 : 0.52),
      birthE,
      growSpan,
      swayPhase: rand.next() * Math.PI * 2,
      swayAmp: (depth + 0.5) * 0.018,
    };
    const idx = this.branches.length;
    this.branches.push(b);

    if (depth === 0) {
      const cotyls = [
        [0.48, -1, 2, 18],
        [0.52, 1, 4, 19],
        [0.78, -1, 12, 22],
        [0.82, 1, 16, 22],
      ];
      for (const c of cotyls) {
        this.leaves.push({
          branchIdx: idx,
          t: c[0],
          angleOffset: c[1] * (0.85 + rand.next() * 0.25),
          size: c[3],
          birthE: c[2],
          layer: 2,
          earlySprout: true,
        });
      }
    }

    if (depth < 3) {
      const childCount = depth === 0 ? 4 : depth === 1 ? 3 : 2;
      for (let i = 0; i < childCount; i++) {
        const frac = depth === 0 ? (0.44 + i * 0.175) : (0.42 + i * (0.52 / Math.max(1, childCount - 1)));
        const clampedFrac = Math.min(0.98, frac);
        evalQuad(b.x0, b.y0, b.cx, b.cy, b.x1, b.y1, clampedFrac, this.ptBuf);
        const px = this.ptBuf[0], py = this.ptBuf[1], pAng = this.ptBuf[2];
        const side = (i % 2 === 0 ? -1 : 1) * (rand.next() > 0.12 ? 1 : -1);
        const spread = (depth === 0 ? 0.56 : 0.50) + rand.next() * 0.30;
        const childAngle = (pAng + side * spread * this.profile.spread) * 0.82 + (-Math.PI / 2) * 0.18;
        const childLen = length * (depth === 0 ? this.profile.reach : 1) * (depth === 0 ? (0.64 - i * 0.06) : (0.66 + rand.next() * 0.12));
        const childThick = Math.max(2.2, (b.r0 + (b.r1 - b.r0) * clampedFrac) * 0.70);
        const childBirth = birthE + growSpan * (0.35 + clampedFrac * 0.55) + depth * 12 + i * 7;
        this._addBranch(rand, px, py, childAngle, childLen, childThick, depth + 1, childBirth, 38 + rand.next() * 18, idx, clampedFrac);
      }
      if (depth === 0) {
        evalQuad(b.x0, b.y0, b.cx, b.cy, b.x1, b.y1, 0.99, this.ptBuf);
        this._addBranch(rand, this.ptBuf[0], this.ptBuf[1], -Math.PI / 2 + (rand.next() - 0.5) * 0.22, length * this.profile.leader, b.r1 * 0.84, 1, 34, 42, idx, 0.99);
      }
    }

    if (depth >= 1) {
      const leafCount = depth === 1 ? 6 : depth === 2 ? 9 : 11;
      for (let i = 0; i < leafCount; i++) {
        const t = Math.min(1, 0.25 + (i / leafCount) * 0.75 + rand.next() * 0.08);
        const side = i % 2 === 0 ? -1 : 1;
        this.leaves.push({
          branchIdx: idx,
          t,
          angleOffset: side * (0.45 + rand.next() * 0.95),
          size: (depth === 3 ? 13 : 16) + rand.next() * 10,
          birthE: Math.min(255, birthE + 10 + t * 42 + rand.next() * 55),
          layer: i % 3,
          earlySprout: false,
        });
      }
    }

    if (depth >= 2 && rand.next() > 0.22) {
      const count = depth === 3 ? 2 : 1;
      for (let k = 0; k < count; k++) {
        const t = 0.55 + rand.next() * 0.43;
        this.blossoms.push({
          branchIdx: idx,
          t,
          offsetX: (rand.next() - 0.5) * 14,
          offsetY: (rand.next() - 0.5) * 12,
          size: 6.5 + rand.next() * 4,
          birthE: 152 + rand.next() * 78,
          secondaryTint: rand.next() > 0.45,
          rot: rand.next() * Math.PI * 2,
        });
        if (rand.next() > 0.46) {
          this.greenBuds.push({
            branchIdx: idx,
            t,
            offsetX: (rand.next() - 0.5) * 10,
            offsetY: 5 + rand.next() * 7,
            size: 4.8 + rand.next() * 2.4,
            birthE: 228 + rand.next() * 46,
          });
        }
      }
    }
  }
}

export class OrchardRenderer {
  constructor(canvas, callbacks = {}) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d');
    this.callbacks = callbacks;
    this.viewMode = 'HERO_STAGE';
    this.homePresentation = false;
    this.mood = 0; // 0=IDLE, 1=PAUSED, 2=BREAK
    this.speaking = false;
    this.physics = new OrchardMicroPhysics();
    this.snapshot = null;
    this.models = new Map();
    this.wildlifeSeed = Math.floor(Math.random() * 65521);
    this.reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
    this.ptBuf = [0, 0, 0];
    this.hitTargets = [];
    this.lastFruitPos = new Map();
    this.knownFallenIds = new Set();
    this.hiddenPickedIds = new Set();
    this.lastBasketX = 0;
    this.lastBasketY = 0;
    this.logicalW = 420;
    this.logicalH = 420;
    this._raf = 0;
    this._lastTime = performance.now();
    this._startTime = this._lastTime;

    this._resizeCanvas();
    this._bindPointer();
    this._loop = this._loop.bind(this);
    this.start();
  }

  _resizeCanvas() {
    const rect = this.canvas.getBoundingClientRect();
    const w = Math.max(260, Math.round(rect.width || this.canvas.width || 420));
    const h = Math.max(260, Math.round(rect.height || this.canvas.height || 420));
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    this.logicalW = w;
    this.logicalH = h;
    if (this.canvas.width !== Math.round(w * dpr) || this.canvas.height !== Math.round(h * dpr)) {
      this.canvas.width = Math.round(w * dpr);
      this.canvas.height = Math.round(h * dpr);
    }
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  _bindPointer() {
    this._onClick = (ev) => {
      const rect = this.canvas.getBoundingClientRect();
      const x = ((ev.clientX - rect.left) / Math.max(1, rect.width)) * this.logicalW;
      const y = ((ev.clientY - rect.top) / Math.max(1, rect.height)) * this.logicalH;
      this._handleTap(x, y);
    };
    this.canvas.addEventListener('click', this._onClick);
  }

  destroy() {
    this.stop();
    if (this._onClick) this.canvas.removeEventListener('click', this._onClick);
  }

  start() {
    if (this._raf) return;
    this._lastTime = performance.now();
    this._raf = requestAnimationFrame(this._loop);
  }

  stop() {
    if (this._raf) {
      cancelAnimationFrame(this._raf);
      this._raf = 0;
    }
  }

  setViewMode(mode) {
    this.viewMode = mode || 'HERO_STAGE';
  }

  setHomePresentation(enabled) {
    this.homePresentation = !!enabled;
  }

  setFocusCompanion(enabled) {
    this.focusCompanion = !!enabled;
  }

  setCelebrationCompanion(enabled) {
    this.celebrationCompanion = !!enabled;
  }

  setMood(mood) {
    this.mood = mood || 0;
  }

  setSpeaking(speaking) {
    this.speaking = !!speaking;
  }

  triggerTap() {
    this.physics.impulseSway(2.8);
  }

  setSnapshot(next) {
    if (!next) return;
    const hadPrior = !!this.snapshot;
    if (!hadPrior) this.models.clear();
    const prevEnergy = this.snapshot && this.snapshot.primaryTree ? Number(this.snapshot.primaryTree.energy || 0) : 0;
    this.snapshot = next;
    const pt = next.primaryTree || (next.trees && next.trees[0]) || { seed: 104729, energy: 0, stage: 1 };
    const present = new Set([pt, ...(next.trees || [])].map(t => t.id ?? 0));
    for (const id of this.models.keys()) if (!present.has(id)) this.models.delete(id);

    const serverIds = new Set((next.fruits || []).map((f) => f.id));
    for (const id of Array.from(this.hiddenPickedIds)) {
      if (!serverIds.has(id)) this.hiddenPickedIds.delete(id);
    }

    const justDropped = new Set(next.justDroppedIds || []);
    for (const f of next.fruits || []) {
      if (f.state === 'FALLEN') {
        const isNewDrop = !this.knownFallenIds.has(f.id) && (hadPrior || justDropped.has(f.id));
        if (isNewDrop) this.playDropAnimation(f.id);
        this.knownFallenIds.add(f.id);
      }
    }

    if (hadPrior && Number(pt.energy || 0) > prevEnergy) {
      this.playEnergyPulse(Math.max(3, Number(pt.energy || 0) - prevEnergy));
    }
  }

  playDropAnimation(fruitId) {
    const f = this._findFruit(fruitId);
    if (!f) return;
    const w = this.logicalW;
    const h = this.logicalH;
    const cx = w * 0.5;
    const haloR = Math.min(w, h) * 0.42;
    const haloCy = h * 0.48;
    const baseY = h * 0.76;
    const pos = this.lastFruitPos.get(fruitId);
    const sx = pos ? pos[0] : (cx + (f.branchX || 0) * haloR * 1.15);
    const sy = pos ? pos[1] : (haloCy + (f.branchY || -0.5) * haloR * 0.85);
    const gx = this._computeFallenX(f, cx, haloR);
    const gy = baseY + haloR * 0.24;
    const r = Math.max(8, haloR * 0.068);
    this.physics.spawnDrop(f, sx, sy, gx, gy, r);
  }

  playPickAnimation(f) {
    const fruitId = f.id;
    const pos = this.lastFruitPos.get(fruitId);
    const w = this.logicalW;
    const h = this.logicalH;
    const haloR = Math.min(w, h) * 0.42;
    const sx = pos ? pos[0] : (w * 0.5 + (f.branchX || 0) * haloR);
    const sy = pos ? pos[1] : h * 0.46;
    const bx = this.lastBasketX > 0 ? this.lastBasketX : (w * 0.5 + haloR * 0.66);
    const by = this.lastBasketY > 0 ? this.lastBasketY : (h * 0.48 + haloR * 0.72);
    const r = Math.max(9, haloR * 0.072);
    this.hiddenPickedIds.add(fruitId);
    this.physics.spawnPick(f, sx, sy, bx, by, r);
  }

  playEnergyPulse(amount) {
    const w = this.logicalW;
    const h = this.logicalH;
    const cx = w * 0.5;
    const haloR = Math.min(w, h) * 0.42;
    const baseY = h * 0.76;
    const count = Math.max(4, Math.min(10, Number(amount || 4) + 2));
    this.physics.spawnEnergyPulse(cx, baseY + haloR * 0.32, cx, baseY - haloR * 0.35, count, '#22c55e');
    const firstFallen = ((this.snapshot && this.snapshot.fruits) || []).find((f) => f.state === 'FALLEN');
    if (firstFallen) {
      const fx = this._computeFallenX(firstFallen, cx, haloR);
      const fy = baseY + haloR * 0.24;
      this.physics.spawnEnergyPulse(cx, baseY + haloR * 0.36, fx, fy, Math.max(3, Math.floor(count / 2)), '#f59e0b');
    }
  }

  _findFruit(fruitId) {
    return ((this.snapshot && this.snapshot.fruits) || []).find((f) => f.id === fruitId) || null;
  }

  _computeFallenX(f, cx, haloR) {
    let norm = (Number(f.groundX != null ? f.groundX : 0.5) - 0.5) * 2;
    if (Math.abs(norm) < 0.22) norm = (f.id % 2 === 0) ? 0.48 : -0.48;
    const clamped = Math.max(-0.74, Math.min(0.74, norm * 1.15));
    return cx + clamped * haloR;
  }

  _handleTap(x, y) {
    let best = null;
    let bestD2 = Infinity;
    for (const t of this.hitTargets) {
      const dx = x - t.x;
      const dy = y - t.y;
      const d2 = dx * dx + dy * dy;
      if (d2 <= t.radius * t.radius && d2 < bestD2) {
        best = t;
        bestD2 = d2;
      }
    }
    if (best) {
      if (best.fruit.state === 'FALLEN') {
        this.physics.spawnBurst(best.x, best.y, '#fbbf24', 6);
        this.physics.impulseSway(1.2);
      }
      if (typeof this.callbacks.onFruitTapped === 'function') {
        this.callbacks.onFruitTapped(best.fruit);
      }
      return;
    }
    this.triggerTap();
    if (typeof this.callbacks.onTreeTapped === 'function') {
      this.callbacks.onTreeTapped((this.snapshot && this.snapshot.primaryTree) || null);
    }
  }

  _loop(now) {
    const dt = Math.max(0.008, Math.min(0.05, (now - this._lastTime) / 1000));
    this._lastTime = now;
    if (this.speaking) {
      this.physics.impulseSway(0.18 * Math.sin(now / 95));
    }
    this.physics.step(dt);
    if (!document.hidden && this.canvas.getClientRects().length) {
      this._draw((now - this._startTime) / 1000);
    }
    this._raf = requestAnimationFrame(this._loop);
  }

  _draw(timeSec) {
    this._resizeCanvas();
    const c = this.ctx;
    const w = this.logicalW;
    const h = this.logicalH;
    c.clearRect(0, 0, w, h);
    this.hitTargets = [];

    if (this.viewMode === 'PANORAMA') {
      this._drawPanorama(c, w, h, this.reducedMotion.matches ? 0 : timeSec);
      return;
    }

    const snap = this.snapshot || {
      primaryTree: { id: 1, energy: 0, stage: 1, species: { petalColor: '#fff1f2', fruitColor: '#e05246', fruitHighlight: '#fda4af', leafTint: '#1b8a5a', fruitShape: 'round' } },
      trees: [],
      fruits: [],
      config: { matureEnergy: 300 },
      summary: { totalPickedFruits: 0 },
    };
    const primary = snap.primaryTree || (snap.trees && snap.trees[0]) || { id: 1, energy: 0, stage: 1 };
    const matureE = Math.max(60, Number((snap.config && snap.config.matureEnergy) || 300));
    const normEnergy = Math.min(300, (Number(primary.energy || 0) * 300) / matureE);

    const cx = w * 0.5;
    const haloR = Math.min(w, h) * (this.homePresentation ? 0.46 : 0.42);
    const haloCy = h * 0.48;
    const baseY = h * (this.homePresentation ? 0.78 : 0.76);

    if (this.celebrationCompanion) {
      const glow = c.createRadialGradient(cx, haloCy, 4, cx, haloCy, haloR);
      glow.addColorStop(0, 'rgba(255, 246, 215, 0.62)');
      glow.addColorStop(1, 'rgba(255, 246, 215, 0)');
      c.fillStyle = glow;
      c.beginPath();
      c.arc(cx, haloCy, haloR, 0, Math.PI * 2);
      c.fill();

      const potScale = Math.min(w / 620, h / 650);
      const revBaseY = h * 0.74;
      const animT = this.reducedMotion.matches ? 5.8 : timeSec;
      const pose = computeDabingCelebrationPose(animT);
      const scarfId = (snap.dabing && snap.dabing.equippedScarf) || 'classic';
      const dx = cx + pose.ox * potScale;
      const dy = revBaseY + pose.oy * potScale;
      const dScale = potScale * 1.92;

      if (pose.behindTree) {
        drawDabingCelebration(c, dx, dy, dScale, pose, animT, scarfId);
      }
      this._drawTree(c, snap, primary, cx, revBaseY, potScale, haloR, normEnergy, animT);
      if (!pose.behindTree) {
        drawDabingCelebration(c, dx, dy, dScale, pose, animT, scarfId);
      }
      this._drawHeroEffects(c, snap, cx, revBaseY, haloCy, haloR, animT);
      return;
    }

    if (this.focusCompanion) {
      const glow = c.createRadialGradient(cx, haloCy, 4, cx, haloCy, haloR);
      if (this.mood === 1) {
        glow.addColorStop(0, 'rgba(255, 231, 175, 0.58)');
        glow.addColorStop(1, 'rgba(255, 231, 175, 0)');
      } else if (this.mood === 2) {
        glow.addColorStop(0, 'rgba(232, 246, 255, 0.58)');
        glow.addColorStop(1, 'rgba(232, 246, 255, 0)');
      } else {
        glow.addColorStop(0, 'rgba(255, 246, 215, 0.57)');
        glow.addColorStop(1, 'rgba(255, 246, 215, 0)');
      }
      c.fillStyle = glow;
      c.beginPath();
      c.arc(cx, haloCy, haloR, 0, Math.PI * 2);
      c.fill();

      const potScale = Math.min(w / 660, h / 680);
      const treeCx = cx - 58 * potScale;
      const compBaseY = h * 0.78;
      const animT = this.reducedMotion.matches ? 0 : timeSec;
      this._drawTree(c, snap, primary, treeCx, compBaseY, potScale, haloR, normEnergy, animT);
      const scarfId = (snap.dabing && snap.dabing.equippedScarf) || 'classic';
      const dabingMode = this.mood === 1 ? 'distracted' : this.mood === 2 ? 'break' : 'sleep';
      drawDabingCompanion(
        c,
        treeCx + 162 * potScale,
        compBaseY + 94 * potScale,
        potScale * 2.02,
        {
          mode: dabingMode,
          timeSec: animT,
          scarfId,
          showShadow: true,
          showZzz: true,
        }
      );
      return;
    }

    if (this.homePresentation) {
      // Soft radial cream glow matching Android OrchardSceneView.setHomePresentation(true)
      const glow = c.createRadialGradient(cx, haloCy, 4, cx, haloCy, haloR);
      glow.addColorStop(0, 'rgba(255, 246, 215, 0.57)');
      glow.addColorStop(1, 'rgba(255, 246, 215, 0)');
      c.fillStyle = glow;
      c.beginPath();
      c.arc(cx, haloCy, haloR, 0, Math.PI * 2);
      c.fill();

      const potScale = Math.min(w / 634, h / 690);
      this._drawTree(c, snap, primary, cx, baseY, potScale, haloR, normEnergy, timeSec);
      this._drawHeroEffects(c, snap, cx, baseY, haloCy, haloR, timeSec);
      return;
    }

    // 1. Zen Ambient Halo
    const grad = c.createRadialGradient(cx - haloR * 0.25, haloCy - haloR * 0.3, 4, cx, haloCy, haloR);
    if (this.mood === 1) {
      grad.addColorStop(0, 'rgba(255, 250, 232, 0.92)');
      grad.addColorStop(1, 'rgba(238, 224, 184, 0.52)');
    } else if (this.mood === 2) {
      grad.addColorStop(0, 'rgba(242, 252, 255, 0.92)');
      grad.addColorStop(1, 'rgba(212, 234, 242, 0.52)');
    } else {
      grad.addColorStop(0, 'rgba(248, 255, 238, 0.94)');
      grad.addColorStop(1, 'rgba(218, 236, 206, 0.55)');
    }
    c.fillStyle = grad;
    c.beginPath();
    c.arc(cx, haloCy, haloR, 0, Math.PI * 2);
    c.fill();

    // 1b. Subtle 2.5D Far-Hill Orchard Silhouettes when diffused trees exist
    if (Array.isArray(snap.trees) && snap.trees.length > 1) {
      this._drawBackgroundOrchard(c, snap.trees, cx, haloCy, haloR, timeSec);
    }

    // Progress Ring
    const rr = haloR + w * 0.01;
    c.strokeStyle = 'rgba(22, 56, 48, 0.08)';
    c.lineWidth = Math.max(2, w * 0.0055);
    c.beginPath();
    c.arc(cx, haloCy, rr, 0, Math.PI * 2);
    c.stroke();

    const frac = clamp01(normEnergy / 300);
    if (frac > 0) {
      c.strokeStyle = primary.stage >= 6 ? '#f59e0b' : '#10b981';
      c.lineCap = 'round';
      c.lineWidth = Math.max(3, w * 0.007);
      c.beginPath();
      c.arc(cx, haloCy, rr, -Math.PI / 2, -Math.PI / 2 + frac * Math.PI * 2);
      c.stroke();
    }

    this._drawTree(c, snap, primary, cx, baseY, w / 880, haloR, normEnergy, timeSec);
    this._drawHeroEffects(c, snap, cx, baseY, haloCy, haloR, timeSec);
  }

  _treeModel(tree, target) {
    const id = tree.id ?? 0;
    const seed = Number(tree.seed || 104729), species = tree.speciesId || 'apple';
    // Lineage is permanent even when a new sapling takes the center slot.
    const crown = Number(tree.parentTreeId) > 0 ? (speciesCrowns[species] || originalCrown) : originalCrown;
    let model = this.models.get(id);
    if (!model || model.seed !== seed || model.shape.profile !== crown) {
      model = { seed, shape: new TreeBlueprint(seed, crown),
        from: target, to: target, since: 0 };
      this.models.set(id, model);
    }
    const now = performance.now();
    const f = this.reducedMotion.matches ? 1 : smoothstep(0, 1200, now - model.since);
    const value = model.from + (model.to - model.from) * f;
    if (target !== model.to) {
      model.from = value;
      model.to = target;
      model.since = now;
    }
    model.energy = crown === originalCrown || this.reducedMotion.matches ? target : value;
    return model;
  }

  _drawTree(c, snap, primary, cx, baseY, potScale, haloR, normEnergy, timeSec, planted = false, meadowBreeze) {
    const model = this._treeModel(primary, normEnergy);
    const shape = model.shape;
    normEnergy = model.energy;
    const sp = primary.species || {};
    // Storybook coaster and smiling ceramic pot
    c.save();
    c.translate(cx, baseY);
    c.scale(potScale, potScale);

    if (!planted) {
      const hideCoaster = this.homePresentation || this.focusCompanion || this.celebrationCompanion || this.viewMode === 'PANORAMA';

      // Shadow
      c.fillStyle = 'rgba(22, 56, 48, 0.11)';
      c.beginPath();
      if (hideCoaster) {
        c.ellipse(0, 94, 114, 19, 0, 0, Math.PI * 2);
        c.fill();
      } else {
        c.ellipse(0, 128, 170, 22, 0, 0, Math.PI * 2);
        c.fill();

        // Blue storybook coaster
        const bkGrad = c.createLinearGradient(0, 74, 0, 128);
        bkGrad.addColorStop(0, '#8cc8e6');
        bkGrad.addColorStop(1, '#5fa3c7');
        c.fillStyle = bkGrad;
        c.beginPath();
        c.roundRect(-148, 76, 296, 50, 18);
        c.fill();
        c.fillStyle = '#f8f0dc';
        c.beginPath();
        c.roundRect(-124, 90, 248, 22, 7);
        c.fill();
        c.fillStyle = '#f2c96b';
        c.beginPath();
        c.roundRect(-96, 76, 18, 50, 4);
        c.fill();
      }

      // Cream ceramic pot
      const potGrad = c.createLinearGradient(-86, 0, 96, 86);
      potGrad.addColorStop(0, '#fdf2df');
      potGrad.addColorStop(1, '#dfb98e');
      c.fillStyle = potGrad;
      c.beginPath();
      c.moveTo(-90, 4);
      c.quadraticCurveTo(-92, 68, -68, 86);
      c.lineTo(68, 86);
      c.quadraticCurveTo(92, 68, 90, 4);
      c.closePath();
      c.fill();

      // Pot rim
      const rimGrad = c.createLinearGradient(-98, -14, 98, 12);
      rimGrad.addColorStop(0, '#fff7e8');
      rimGrad.addColorStop(1, '#e8c79e');
      c.fillStyle = rimGrad;
      c.beginPath();
      c.roundRect(-98, -14, 196, 26, 13);
      c.fill();

      // Smiling pot face
      c.fillStyle = '#5a3f2d';
      c.beginPath();
      c.arc(-26, 44, 4.5, 0, Math.PI * 2);
      c.arc(26, 44, 4.5, 0, Math.PI * 2);
      c.fill();
      c.strokeStyle = '#5a3f2d';
      c.lineWidth = 3.5;
      c.lineCap = 'round';
      c.beginPath();
      if (this.mood === 1) {
        c.moveTo(-7, 52);
        c.quadraticCurveTo(0, 50, 7, 52);
      } else {
        c.moveTo(-10, 49);
        c.quadraticCurveTo(0, 60, 10, 49);
      }
      c.stroke();
      c.fillStyle = 'rgba(244, 152, 126, 0.45)';
      c.beginPath();
      c.ellipse(-42, 51, 9, 5.5, 0, 0, Math.PI * 2);
      c.ellipse(42, 51, 9, 5.5, 0, 0, Math.PI * 2);
      c.fill();

      // Soil mound
      c.fillStyle = '#7e593e';
      c.beginPath();
      c.ellipse(0, -10, 78, 13, 0, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = '#684730';
      c.beginPath();
      c.ellipse(0, -8, 64, 8, 0, 0, Math.PI * 2);
      c.fill();
    }

    // 3. Organic Growing Tree
    const visualE = 24 + normEnergy * (276 / 300);
    const growthOverall = clamp01(visualE / 300);
    const treeZoom = 1.30 - smoothstep(0.05, 0.85, growthOverall) * 0.34;
    const windFactor = this.mood === 1 ? 0.10 : 1.0;
    const baseWind = (meadowBreeze ?? (Math.sin(timeSec * 1.15) * 0.65 + Math.sin(timeSec * 2.4) * 0.35)) * windFactor + this.physics.springAngle * 2.4;
    const treeLocalScale = treeZoom * 1.48;

    c.save();
    const rootOffset = planted ? 0 : -10;
    c.translate(0, rootOffset);
    c.scale(treeLocalScale, treeLocalScale);

    let canopyMinX = -40, canopyMaxX = 40, canopyMinY = -200;
    for (let i = 0; i < shape.branches.length; i++) {
      const b = shape.branches[i];
      const lb = shape.liveBranches[i];
      const g = smoothstep(b.birthE, b.birthE + b.growSpan, visualE);
      if (g <= 0.005) { lb.g = 0; continue; }
      let sx = b.x0, sy = b.y0, pAngleShift = 0;
      if (b.parentIdx >= 0) {
        const pb = shape.liveBranches[b.parentIdx];
        if (pb.g <= 0.005 || pb.g < b.parentT * 0.9) { lb.g = 0; continue; }
        evalQuad(pb.x0, pb.y0, pb.cx, pb.cy, pb.x1, pb.y1, clamp01(b.parentT / Math.max(0.01, pb.g)), this.ptBuf);
        sx = this.ptBuf[0];
        sy = this.ptBuf[1];
        pAngleShift = pb.sway;
      }
      const sway = pAngleShift + baseWind * b.swayAmp * (0.4 + 0.6 * g) + Math.sin(timeSec * 1.6 + b.swayPhase) * 0.012 * windFactor * b.depth;
      const dxC = (b.cx - b.x0) * g, dyC = (b.cy - b.y0) * g;
      const dx1 = (b.x1 - b.x0) * g, dy1 = (b.y1 - b.y0) * g;
      const cosS = Math.cos(sway), sinS = Math.sin(sway);
      const maturityBoost = 0.55 + 0.55 * smoothstep(0, 220, visualE);

      lb.x0 = sx; lb.y0 = sy;
      lb.cx = sx + dxC * cosS - dyC * sinS;
      lb.cy = sy + dxC * sinS + dyC * cosS;
      lb.x1 = sx + dx1 * cosS - dy1 * sinS;
      lb.y1 = sy + dx1 * sinS + dy1 * cosS;
      lb.r0 = b.r0 * g * maturityBoost;
      lb.r1 = b.r1 * g * maturityBoost;
      lb.g = g; lb.sway = sway; lb.depth = b.depth;
      if (lb.depth >= 1) {
        if (lb.x1 < canopyMinX) canopyMinX = lb.x1;
        if (lb.x1 > canopyMaxX) canopyMaxX = lb.x1;
        if (lb.y1 < canopyMinY) canopyMinY = lb.y1;
      }
    }

    const leafTint = sp.leafTint || '#1b8a5a';
    this._drawLeafLayer(c, shape, 0, baseWind, timeSec, visualE, leafTint);

    const woodBlend = smoothstep(28, 118, visualE);
    for (const lb of shape.liveBranches) {
      if (lb.g > 0.005) this._drawTaperedBranch(c, lb, woodBlend);
    }

    this._drawLeafLayer(c, shape, 1, baseWind, timeSec, visualE, leafTint);
    this._drawLeafLayer(c, shape, 2, baseWind, timeSec, visualE, leafTint);

    // Blossoms
    const petalMain = sp.petalColor || '#fff1f2';
    const petalAlt = blendHex(petalMain, '#ffffff', 0.45);
    for (const fl of shape.blossoms) {
      const lb = shape.liveBranches[fl.branchIdx];
      if (!lb || lb.g <= 0.005) continue;
      const bloom = smoothstep(fl.birthE, fl.birthE + 22, visualE);
      if (bloom <= 0.02) continue;
      const fade = 1 - smoothstep(255, 298, visualE) * shape.profile.flowerFade;
      evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, fl.t, this.ptBuf);
      this._drawBlossom(c, this.ptBuf[0] + fl.offsetX, this.ptBuf[1] + fl.offsetY, fl.size * bloom * shape.profile.flowerSize, fl.secondaryTint ? petalAlt : petalMain, fl.rot + lb.sway * 2, fade);
    }

    // Stage 5 green buds
    const hasPrimaryRipe = (snap.fruits || []).some((f) => f.treeId === primary.id && f.state === 'RIPE');
    if (primary.stage === 5 || (primary.stage >= 6 && !hasPrimaryRipe)) {
      for (const gb of shape.greenBuds) {
        const lb = shape.liveBranches[gb.branchIdx];
        if (!lb || lb.g <= 0.005) continue;
        const ripen = smoothstep(gb.birthE, gb.birthE + 24, visualE);
        if (ripen <= 0.04) continue;
        evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, gb.t, this.ptBuf);
        this._drawFruitGlyph(c, this.ptBuf[0] + gb.offsetX, this.ptBuf[1] + gb.offsetY * ripen, gb.size * ripen, '#7ec868', '#d9f99d', 'round', 0);
      }
    }

    // Ambient energy motes
    if (!planted && Number(primary.energy || 0) >= 30 && this.mood !== 1) {
      const moteCount = Math.min(7, Math.max(2, Math.floor(Number(primary.energy || 0) / 40)));
      for (let m = 0; m < moteCount; m++) {
        const ang = timeSec * 0.45 + m * 1.9;
        const mx = Math.cos(ang * 1.1) * (55 + (m % 3) * 26);
        const my = -85 - ((m * 19) % 105) + Math.sin(timeSec * 1.3 + m) * 12;
        const alpha = 0.22 + 0.30 * (0.5 + 0.5 * Math.sin(timeSec * 2 + m * 2.1));
        c.fillStyle = primary.stage >= 6 ? `rgba(245,185,59,${alpha.toFixed(3)})` : `rgba(82,210,145,${alpha.toFixed(3)})`;
        c.beginPath();
        c.arc(mx, my, 2.4 + (m % 2), 0, Math.PI * 2);
        c.fill();
      }
    }

    c.restore(); // treeLocalScale
    c.restore(); // potScale

    if (planted && this.viewMode !== 'PANORAMA') return;
    // Use the same canopy coordinates for rendering and hit testing.
    const totalScale = potScale * treeLocalScale;
    const treeOriginX = cx;
    const treeOriginY = baseY + rootOffset * potScale;
    const canopySpanX = Math.max(120, (canopyMaxX - canopyMinX) * 0.55);
    const canopyTopY = Math.min(-180, canopyMinY);

    for (const f of snap.fruits || []) {
      if (f.treeId !== primary.id || f.state !== 'RIPE' || this.hiddenPickedIds.has(f.id)) continue;
      const swayShift = baseWind * 14;
      const localX = (f.branchX || 0) * canopySpanX * 1.75 + swayShift;
      const localY = (f.branchY || -0.55) * Math.abs(canopyTopY) * 1.15 - 12;
      const sx = treeOriginX + localX * totalScale;
      const sy = treeOriginY + localY * totalScale;
      const r = Math.max(planted ? 5.5 : 9.5, haloR * 0.068);

      const pulse = 0.5 + 0.5 * Math.sin(timeSec * 2.6 + (f.branchSlot || 0) * 1.3);
      c.fillStyle = rgbaOf(f.fruitHighlight || '#fda4af', 0.18 + 0.16 * pulse);
      c.beginPath();
      c.arc(sx, sy, r * (1.42 + 0.14 * pulse), 0, Math.PI * 2);
      c.fill();

      const swayRot = baseWind * 0.09 + Math.sin(timeSec * 2.1 + (f.branchSlot || 0)) * 0.05;
      this._drawFruitGlyph(c, sx, sy, r, f.fruitColor || '#e05246', f.fruitHighlight || '#fda4af', f.fruitShape || 'round', swayRot);
      this.lastFruitPos.set(f.id, [sx, sy]);
      this.hitTargets.push({ fruit: f, x: sx, y: sy, radius: Math.max(24, r * 2.1) });
    }

  }

  _drawHeroEffects(c, snap, cx, baseY, haloCy, haloR, timeSec) {
    // 5. Dormant Ground Fallen Seeds
    const groundY = baseY + haloR * 0.24;
    let fallenIdx = 0;
    for (const f of snap.fruits || []) {
      if (f.state !== 'FALLEN' || this.hiddenPickedIds.has(f.id)) continue;
      if (this.physics.drops.some((d) => d.fruitId === f.id)) continue;
      const gx = this._computeFallenX(f, cx, haloR) + ((fallenIdx % 3) - 1) * 6;
      const gy = groundY + (fallenIdx % 2) * 5;
      const r = Math.max(8.5, haloR * 0.058);
      this._drawFallenSeed(c, f, gx, gy, r, timeSec);
      this.lastFruitPos.set(f.id, [gx, gy]);
      this.hitTargets.push({ fruit: f, x: gx, y: gy, radius: Math.max(24, r * 2.2) });
      fallenIdx++;
    }

    // 6. Subtle Corner Harvest Basket Pill
    const pickedCount = Number((snap.summary && snap.summary.totalPickedFruits) || 0);
    this.lastBasketX = cx + haloR * 0.66;
    this.lastBasketY = haloCy + haloR * 0.72;
    if (pickedCount > 0 || this.physics.picks.length > 0) {
      this._drawCornerBasket(c, this.lastBasketX, this.lastBasketY, pickedCount, haloR);
    }

    // 7. Active Micro-Physics Overlays
    for (const d of this.physics.drops) {
      const distFrac = clamp01(1 - Math.max(0, d.groundY - d.y) / Math.max(60, haloR));
      c.fillStyle = `rgba(22,56,48,${(distFrac * 0.18).toFixed(3)})`;
      c.beginPath();
      c.ellipse(d.x, d.groundY + d.radius * 0.8, d.radius * (0.6 + 0.6 * distFrac), d.radius * 0.26, 0, 0, Math.PI * 2);
      c.fill();
      this._drawFruitGlyph(c, d.x, d.y, d.radius, d.color, d.highlight, d.shape, d.rot);
    }
    for (const p of this.physics.picks) {
      this._drawFruitGlyph(c, p.x, p.y, p.radius * p.scale, p.color, p.highlight, p.shape, p.rot);
    }
    for (const m of this.physics.motes) {
      if (m.progress < 0) continue;
      const alpha = Math.sin(clamp01(m.progress) * Math.PI);
      c.fillStyle = rgbaOf(m.color, alpha * 0.86);
      c.beginPath();
      c.arc(m.x, m.y, m.radius, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = `rgba(255,255,255,${(alpha * 0.42).toFixed(3)})`;
      c.beginPath();
      c.arc(m.x, m.y, m.radius * 1.75, 0, Math.PI * 2);
      c.fill();
    }
    for (const s of this.physics.sparkles) {
      const alpha = clamp01(s.life / Math.max(0.01, s.maxLife));
      c.fillStyle = rgbaOf(s.color, alpha * 0.9);
      c.beginPath();
      c.arc(s.x, s.y, s.size * alpha, 0, Math.PI * 2);
      c.fill();
    }
  }

  _drawPanorama(c, w, h, timeSec) {
    const corner = Math.min(w, h) * 0.09;
    c.save();
    c.beginPath();
    c.roundRect(0, 0, w, h, corner);
    c.clip();

    // 1. Soft sunlit sky gradient
    const sky = c.createLinearGradient(0, 0, 0, h * 0.72);
    sky.addColorStop(0, '#e8f6ee');
    sky.addColorStop(1, '#f8fcf6');
    c.fillStyle = sky;
    c.fillRect(0, 0, w, h);

    // Warm sun glow
    const sunX = w * 0.86, sunY = h * 0.22, sunR = Math.min(w, h) * 0.42;
    const sunGrad = c.createRadialGradient(sunX, sunY, 4, sunX, sunY, sunR);
    sunGrad.addColorStop(0, 'rgba(255, 243, 196, 0.45)');
    sunGrad.addColorStop(1, 'rgba(255, 243, 196, 0)');
    c.fillStyle = sunGrad;
    c.beginPath();
    c.arc(sunX, sunY, sunR, 0, Math.PI * 2);
    c.fill();

    // Floating storybook clouds
    c.fillStyle = 'rgba(255, 255, 255, 0.62)';
    const cShift = Math.sin(timeSec * 0.16) * 10;
    const drawCloud = (x, y, r) => {
      c.beginPath();
      c.arc(x, y, r, 0, Math.PI * 2);
      c.moveTo(x - r * 0.85 + r * 0.72, y + r * 0.18);
      c.arc(x - r * 0.85, y + r * 0.18, r * 0.72, 0, Math.PI * 2);
      c.moveTo(x + r * 0.90 + r * 0.76, y + r * 0.15);
      c.arc(x + r * 0.90, y + r * 0.15, r * 0.76, 0, Math.PI * 2);
      c.fill();
    };
    drawCloud(w * 0.18 + cShift, h * 0.20, h * 0.085);
    drawCloud(w * 0.62 - cShift * 0.7, h * 0.16, h * 0.07);

    // 2. Three 2.5D rolling sage hills
    c.fillStyle = '#d2eadb';
    c.beginPath();
    c.moveTo(0, h * 0.64);
    c.quadraticCurveTo(w * 0.28, h * 0.48, w * 0.56, h * 0.60);
    c.quadraticCurveTo(w * 0.80, h * 0.50, w, h * 0.62);
    c.lineTo(w, h); c.lineTo(0, h); c.closePath();
    c.fill();

    c.fillStyle = '#bce0c8';
    c.beginPath();
    c.moveTo(0, h * 0.73);
    c.quadraticCurveTo(w * 0.24, h * 0.60, w * 0.50, h * 0.71);
    c.quadraticCurveTo(w * 0.78, h * 0.61, w, h * 0.74);
    c.lineTo(w, h); c.lineTo(0, h); c.closePath();
    c.fill();

    const fgGrad = c.createLinearGradient(0, h * 0.74, 0, h);
    fgGrad.addColorStop(0, '#a7d6b7');
    fgGrad.addColorStop(1, '#c7e8d2');
    c.fillStyle = fgGrad;
    c.beginPath();
    c.moveTo(0, h * 0.82);
    c.quadraticCurveTo(w * 0.34, h * 0.74, w * 0.68, h * 0.81);
    c.quadraticCurveTo(w * 0.88, h * 0.77, w, h * 0.83);
    c.lineTo(w, h); c.lineTo(0, h); c.closePath();
    c.fill();

    drawForestLife(c, w, h, timeSec, this.wildlifeSeed);

    // 3. All orchard trees ordered back-to-front
    const snap = this.snapshot || { trees: [], fruits: [] };
    const trees = snap.trees || [];
    for (const layer of [2, 1, 0]) {
      for (const t of trees) {
        if (Number(t.scaleLayer || 0) !== layer || t.isPrimary || t.id === snap.primaryTree?.id) continue;
        const tx = w * (0.08 + clamp01(Number(t.posX != null ? t.posX : 0.5)) * 0.84);
        const ty = h * (layer === 2 ? 0.68 : layer === 1 ? 0.76 : 0.85);
        const depthScale = layer === 2 ? 0.64 : layer === 1 ? 0.82 : 1.04;
        this._drawPanoramaTree(c, t, tx, ty, h * 0.30 * depthScale, timeSec);
      }
      if (layer > 0) drawForestLife(c, w, h, timeSec, this.wildlifeSeed, 3 - layer);
    }

    // Render the same potted primary tree as the home screen, scaled to fit the panorama.
    const primaryScale = Math.min(w / 880, h / 720);
    const primary = snap.primaryTree;
    if (primary) {
      const matureEnergy = Math.max(60, Number(snap.config?.matureEnergy || 300));
      const energy = Math.min(300, Number(primary.energy || 0) * 300 / matureEnergy);
      this._drawTree(c, snap, primary, w * 0.5, h * 0.79, primaryScale,
        primaryScale * 300, energy, timeSec, false, meadowWind(timeSec, 0.5));
    }

    drawForestLife(c, w, h, timeSec, this.wildlifeSeed, 3);

    // 4. Resting FALLEN dormant seeds
    let fi = 0;
    for (const f of snap.fruits || []) {
      if (f.state !== 'FALLEN') continue;
      let fx = w * (0.28 + clamp01(Number(f.groundX != null ? f.groundX : 0.5)) * 0.44) + ((fi % 3) - 1) * 14;
      const fy = h * 0.86 + (fi % 2) * 5;
      if (primary && Math.abs(fx - w * 0.5) < primaryScale * 170) {
        fx = w * 0.5 + (fi % 2 === 0 ? -1 : 1) * (primaryScale * 170 + fi * 8);
      }
      const sr = Math.max(8, h * 0.036);
      this._drawFallenSeed(c, f, fx, fy, sr, timeSec);
      this.hitTargets.push({ fruit: f, x: fx, y: fy, radius: Math.max(24, sr * 2.2) });
      fi++;
    }

    c.strokeStyle = 'rgba(22, 56, 48, 0.12)';
    c.lineWidth = 2;
    c.beginPath();
    c.roundRect(1, 1, w - 2, h - 2, corner);
    c.stroke();
    c.restore();
  }

  _drawPanoramaTree(c, t, tx, ty, unit, timeSec) {
    const sp = t.species || { name: t.speciesName || '果树', petalColor: '#fff1f2', fruitColor: '#e05246', fruitHighlight: '#fda4af', leafTint: '#1b8a5a', fruitShape: 'round' };
    const stage = Math.max(1, Math.min(6, Number(t.stage || 1)));
    const stageScale = 0.42 + (stage / 6) * 0.62;
    const sz = unit * stageScale;

    // Ground shadow
    c.fillStyle = 'rgba(22, 56, 48, 0.14)';
    c.beginPath();
    c.ellipse(tx, ty + sz * 0.03, sz * 0.56, sz * 0.11, 0, 0, Math.PI * 2);
    c.fill();

    const normalized = clamp01((t.energy || 0) / Math.max(60, this.snapshot?.config?.matureEnergy || 300));
    this._drawTree(c, this.snapshot, t, tx, ty, unit / 195, unit * 1.15,
      normalized * 300, timeSec + (t.seed >>> 0) % 31, true, meadowWind(timeSec, 0.08 + clamp01(t.posX ?? 0.5) * 0.84));

    // Label pill beneath trunk
    const tag = `${sp.name || t.speciesName || '果树'} · Lv.${stage}`;
    const fontSize = Math.max(11, Math.round(unit * 0.15));
    c.font = `600 ${fontSize}px "LXGW WenKai", system-ui, sans-serif`;
    const tw = c.measureText(tag).width;
    const pw = tw + 16;
    const ph = Math.max(20, unit * 0.25);
    const py = ty + sz * 0.12;
    c.fillStyle = 'rgba(255,255,255,0.78)';
    c.strokeStyle = 'rgba(22,56,48,0.14)';
    c.lineWidth = 1.2;
    c.beginPath();
    c.roundRect(tx - pw * 0.5, py, pw, ph, ph * 0.5);
    c.fill();
    c.stroke();

    c.fillStyle = '#3b5e4e';
    c.textBaseline = 'middle';
    c.fillText(tag, tx - tw * 0.5, py + ph * 0.5 + 0.5);
  }

  _drawBackgroundOrchard(c, trees, cx, haloCy, haloR, timeSec) {
    c.save();
    c.beginPath();
    c.arc(cx, haloCy, haloR * 0.995, 0, Math.PI * 2);
    c.clip();

    // Rolling storybook sage hills
    c.fillStyle = 'rgba(167, 213, 188, 0.20)';
    c.beginPath();
    c.moveTo(cx - haloR, haloCy + haloR * 0.42);
    c.quadraticCurveTo(cx - haloR * 0.35, haloCy + haloR * 0.18, cx + haloR * 0.2, haloCy + haloR * 0.36);
    c.quadraticCurveTo(cx + haloR * 0.65, haloCy + haloR * 0.24, cx + haloR, haloCy + haloR * 0.44);
    c.lineTo(cx + haloR, haloCy + haloR);
    c.lineTo(cx - haloR, haloCy + haloR);
    c.closePath();
    c.fill();

    c.fillStyle = 'rgba(145, 201, 170, 0.24)';
    c.beginPath();
    c.moveTo(cx - haloR, haloCy + haloR * 0.56);
    c.quadraticCurveTo(cx - haloR * 0.2, haloCy + haloR * 0.40, cx + haloR * 0.35, haloCy + haloR * 0.54);
    c.quadraticCurveTo(cx + haloR * 0.72, haloCy + haloR * 0.46, cx + haloR, haloCy + haloR * 0.60);
    c.lineTo(cx + haloR, haloCy + haloR);
    c.lineTo(cx - haloR, haloCy + haloR);
    c.closePath();
    c.fill();

    for (const layer of [2, 1]) {
      for (const t of trees) {
        if (t.isPrimary || Number(t.scaleLayer) !== layer) continue;
        const tx = cx + (Number(t.posX || 0.5) - 0.5) * haloR * 1.65;
        const ty = haloCy + (Number(t.posY || 0.7) - 0.48) * haloR * 1.55;
        const sz = haloR * (layer === 2 ? 0.14 : 0.21);
        const alpha = layer === 2 ? 0.38 : 0.54;

        c.save();
        c.globalAlpha *= alpha;
        const energy = clamp01((t.energy || 0) / Math.max(60, this.snapshot?.config?.matureEnergy || 300));
        this._drawTree(c, this.snapshot, t, tx, ty, sz / 215, sz, energy * 300, timeSec, true);
        c.restore();
      }
    }
    c.restore();
  }

  _drawFallenSeed(c, f, gx, gy, r, timeSec) {
    c.fillStyle = 'rgba(22, 56, 48, 0.16)';
    c.beginPath();
    c.ellipse(gx, gy + r * 0.75, r * 1.15, r * 0.30, 0, 0, Math.PI * 2);
    c.fill();

    const ringR = r * 1.52;
    c.strokeStyle = 'rgba(22, 56, 48, 0.16)';
    c.lineWidth = Math.max(2, r * 0.22);
    c.beginPath();
    c.arc(gx, gy, ringR, 0, Math.PI * 2);
    c.stroke();

    const spProg = clamp01(Number(f.sproutProgress || 0));
    if (spProg > 0.01) {
      c.strokeStyle = '#10b981';
      c.lineCap = 'round';
      c.beginPath();
      c.arc(gx, gy, ringR, -Math.PI / 2, -Math.PI / 2 + spProg * Math.PI * 2);
      c.stroke();
    }

    this._drawFruitGlyph(c, gx, gy, r, f.fruitColor || '#e05246', f.fruitHighlight || '#fda4af', f.fruitShape || 'round', 0.32);

    if (Number(f.sproutEnergy || 0) > 0) {
      const pulse = 0.75 + 0.25 * Math.sin(timeSec * 3.0 + f.id);
      c.save();
      c.translate(gx, gy - r * 0.85);
      c.fillStyle = '#22c55e';
      c.rotate(-0.38);
      c.beginPath();
      c.ellipse(-r * 0.22 * pulse, -r * 0.12, r * 0.24 * pulse, r * 0.14, 0, 0, Math.PI * 2);
      c.fill();
      c.rotate(0.76);
      c.beginPath();
      c.ellipse(r * 0.22 * pulse, -r * 0.12, r * 0.24 * pulse, r * 0.14, 0, 0, Math.PI * 2);
      c.fill();
      c.restore();
    }
  }

  _drawCornerBasket(c, bx, by, count, haloR) {
    const pop = 1 + this.physics.basketPop * 0.16;
    const pillW = Math.max(66, haloR * 0.36);
    const pillH = Math.max(30, haloR * 0.16);
    c.save();
    c.translate(bx, by);
    c.scale(pop, pop);

    c.fillStyle = 'rgba(255, 251, 242, 0.92)';
    c.strokeStyle = 'rgba(154, 107, 59, 0.26)';
    c.lineWidth = 1.5;
    c.beginPath();
    c.roundRect(-pillW * 0.5, -pillH * 0.5, pillW, pillH, pillH * 0.5);
    c.fill();
    c.stroke();

    const ix = -pillW * 0.21;
    const isz = pillH * 0.28;
    c.strokeStyle = '#8c5a32';
    c.lineWidth = Math.max(1.8, isz * 0.22);
    c.beginPath();
    c.arc(ix, -isz * 0.35, isz * 0.78, Math.PI * 1.05, Math.PI * 1.95);
    c.stroke();

    c.fillStyle = '#c98a4b';
    c.beginPath();
    c.moveTo(ix - isz * 1.05, -isz * 0.15);
    c.lineTo(ix + isz * 1.05, -isz * 0.15);
    c.lineTo(ix + isz * 0.72, isz * 0.92);
    c.lineTo(ix - isz * 0.72, isz * 0.92);
    c.closePath();
    c.fill();

    c.fillStyle = '#e05246';
    c.beginPath();
    c.arc(ix - isz * 0.35, -isz * 0.32, isz * 0.34, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#f59e0b';
    c.beginPath();
    c.arc(ix + isz * 0.32, -isz * 0.28, isz * 0.32, 0, Math.PI * 2);
    c.fill();

    c.fillStyle = '#5c3d22';
    c.font = `600 ${Math.round(pillH * 0.48)}px "LXGW WenKai", system-ui, sans-serif`;
    c.textBaseline = 'middle';
    c.fillText(String(count), ix + isz * 1.45, 0.5);
    c.restore();
  }

  _drawTaperedBranch(c, lb, woodBlend) {
    const steps = 7;
    const lx = [], ly = [], rx = [], ry = [];
    for (let s = 0; s <= steps; s++) {
      const t = s / steps;
      evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, t, this.ptBuf);
      const r = lb.r0 + (lb.r1 - lb.r0) * t;
      const nx = -Math.sin(this.ptBuf[2]), ny = Math.cos(this.ptBuf[2]);
      lx.push(this.ptBuf[0] + nx * r);
      ly.push(this.ptBuf[1] + ny * r);
      rx.push(this.ptBuf[0] - nx * r);
      ry.push(this.ptBuf[1] - ny * r);
    }
    const bFactor = lb.depth === 0 ? woodBlend : woodBlend * 0.72;
    const rC = Math.round(61 + (118 - 61) * bFactor);
    const gC = Math.round(156 + (82 - 156) * bFactor);
    const bC = Math.round(104 + (57 - 104) * bFactor);
    c.fillStyle = `rgb(${rC},${gC},${bC})`;
    c.beginPath();
    c.moveTo(lx[0], ly[0]);
    for (let i = 1; i <= steps; i++) c.lineTo(lx[i], ly[i]);
    for (let i = steps; i >= 0; i--) c.lineTo(rx[i], ry[i]);
    c.closePath();
    c.fill();

    if (lb.depth <= 1 && lb.r0 > 3) {
      c.strokeStyle = 'rgba(255, 248, 226, 0.22)';
      c.lineWidth = Math.max(1, lb.r0 * 0.16);
      c.lineCap = 'round';
      c.beginPath();
      c.moveTo(lx[1], ly[1]);
      for (let i = 2; i < steps; i++) c.lineTo(lx[i], ly[i]);
      c.stroke();
    }
  }

  _drawLeafLayer(c, shape, targetLayer, baseWind, timeSec, visualE, speciesTint) {
    const base = targetLayer === 0 ? '#19724e' : targetLayer === 1 ? '#28a16b' : '#52c284';
    const fillColor = blendHex(base, speciesTint, targetLayer === 1 ? 0.35 : 0.22);
    for (const lf of shape.leaves) {
      if (lf.layer !== targetLayer) continue;
      const lb = shape.liveBranches[lf.branchIdx];
      if (!lb || lb.g <= 0.005) continue;
      const unfurl = smoothstep(lf.birthE, lf.birthE + 10, visualE);
      if (unfurl <= 0.03) continue;
      let alpha = 1;
      if (lf.earlySprout) {
        alpha = 1 - smoothstep(85, 145, visualE);
        if (alpha <= 0.02) continue;
      }
      evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, lf.t, this.ptBuf);
      const flutter = Math.sin(timeSec * 2.6 + lf.birthE) * 0.06 * Math.abs(baseWind + 0.3);
      const ang = this.ptBuf[2] + lf.angleOffset + flutter;
      const sz = lf.size * unfurl;

      c.save();
      c.translate(this.ptBuf[0], this.ptBuf[1]);
      c.rotate(ang);
      if (!lf.earlySprout) c.scale(shape.profile.leafLength, shape.profile.leafWidth);
      c.globalAlpha *= alpha;
      c.fillStyle = fillColor;
      c.beginPath();
      c.moveTo(0, 0);
      c.bezierCurveTo(sz * 0.38, -sz * 0.52, sz * 1.05, -sz * 0.36, sz * 1.42, 0);
      c.bezierCurveTo(sz * 1.05, sz * 0.36, sz * 0.38, sz * 0.52, 0, 0);
      c.fill();

      c.strokeStyle = 'rgba(255,255,255,0.28)';
      c.lineWidth = Math.max(0.8, sz * 0.06);
      c.beginPath();
      c.moveTo(sz * 0.14, 0);
      c.lineTo(sz * 1.08, 0);
      c.stroke();
      c.restore();
    }
  }

  _drawBlossom(c, x, y, r, petalColor, rotRad, alpha) {
    c.save();
    c.translate(x, y);
    c.rotate(rotRad);
    c.globalAlpha *= alpha;
    c.fillStyle = petalColor;
    for (let p = 0; p < 5; p++) {
      c.rotate((Math.PI * 2) / 5);
      c.beginPath();
      c.ellipse(r * 0.65, 0, r * 0.58, r * 0.38, 0, 0, Math.PI * 2);
      c.fill();
    }
    c.fillStyle = '#f6bc3b';
    c.beginPath();
    c.arc(0, 0, r * 0.34, 0, Math.PI * 2);
    c.fill();
    c.restore();
  }

  _drawFruitGlyph(c, x, y, r, color, highlight, shape, rotRad) {
    c.save();
    c.translate(x, y);
    if (rotRad) c.rotate(rotRad);

    if (shape === 'twin') {
      c.strokeStyle = '#5b7c47';
      c.lineWidth = Math.max(1.6, r * 0.18);
      c.lineCap = 'round';
      c.beginPath();
      c.moveTo(-r * 0.55, r * 0.15);
      c.quadraticCurveTo(-r * 0.25, -r * 1.05, 0, -r * 1.25);
      c.quadraticCurveTo(r * 0.32, -r * 0.95, r * 0.58, r * 0.28);
      c.stroke();
      c.fillStyle = color;
      c.beginPath();
      c.arc(-r * 0.55, r * 0.28, r * 0.62, 0, Math.PI * 2);
      c.arc(r * 0.52, r * 0.42, r * 0.60, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.6)';
      c.beginPath();
      c.arc(-r * 0.72, r * 0.08, r * 0.18, 0, Math.PI * 2);
      c.arc(r * 0.35, r * 0.22, r * 0.17, 0, Math.PI * 2);
      c.fill();
    } else if (shape === 'pear') {
      c.strokeStyle = '#6c4d35';
      c.lineWidth = Math.max(1.5, r * 0.16);
      c.beginPath();
      c.moveTo(0, -r * 1.38);
      c.lineTo(0, -r * 0.85);
      c.stroke();
      c.fillStyle = color;
      c.beginPath();
      c.moveTo(0, -r * 0.95);
      c.bezierCurveTo(r * 0.58, -r * 0.90, r * 0.62, -r * 0.22, r * 0.95, r * 0.25);
      c.bezierCurveTo(r * 1.08, r * 0.90, r * 0.48, r * 1.18, 0, r * 1.15);
      c.bezierCurveTo(-r * 0.48, r * 1.18, -r * 1.08, r * 0.90, -r * 0.95, r * 0.25);
      c.bezierCurveTo(-r * 0.62, -r * 0.22, -r * 0.58, -r * 0.90, 0, -r * 0.95);
      c.closePath();
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.58)';
      c.beginPath();
      c.ellipse(-r * 0.32, r * 0.09, r * 0.20, r * 0.27, 0, 0, Math.PI * 2);
      c.fill();
    } else if (shape === 'peach') {
      c.fillStyle = '#2da165';
      c.beginPath();
      c.ellipse(r * 0.42, -r * 0.98, r * 0.36, r * 0.24, -0.3, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = color;
      c.beginPath();
      c.moveTo(0, r * 1.12);
      c.bezierCurveTo(r * 1.15, r * 0.52, r * 1.12, -r * 0.78, r * 0.36, -r * 0.88);
      c.bezierCurveTo(r * 0.10, -r * 0.92, 0, -r * 0.68, 0, -r * 0.68);
      c.bezierCurveTo(0, -r * 0.68, -r * 0.10, -r * 0.92, -r * 0.36, -r * 0.88);
      c.bezierCurveTo(-r * 1.12, -r * 0.78, -r * 1.15, r * 0.52, 0, r * 1.12);
      c.closePath();
      c.fill();
      c.fillStyle = rgbaOf(highlight, 0.55);
      c.beginPath();
      c.ellipse(-r * 0.38, -r * 0.28, r * 0.26, r * 0.22, -0.3, 0, Math.PI * 2);
      c.fill();
    } else if (shape === 'star') {
      c.fillStyle = color;
      c.beginPath();
      for (let i = 0; i < 10; i++) {
        const a = -Math.PI / 2 + (i * Math.PI) / 5;
        const rad = i % 2 === 0 ? r * 1.18 : r * 0.54;
        const px = Math.cos(a) * rad;
        const py = Math.sin(a) * rad;
        if (i === 0) c.moveTo(px, py);
        else c.lineTo(px, py);
      }
      c.closePath();
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.7)';
      c.beginPath();
      c.arc(-r * 0.18, -r * 0.22, r * 0.24, 0, Math.PI * 2);
      c.fill();
    } else {
      c.strokeStyle = '#6c4d35';
      c.lineWidth = Math.max(1.5, r * 0.16);
      c.lineCap = 'round';
      c.beginPath();
      c.moveTo(0, -r * 1.32);
      c.lineTo(0, -r * 0.72);
      c.stroke();
      c.fillStyle = '#2aa468';
      c.beginPath();
      c.ellipse(r * 0.36, -r * 1.03, r * 0.32, r * 0.21, -0.25, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = color;
      c.beginPath();
      c.arc(0, 0, r, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.56)';
      c.beginPath();
      c.ellipse(-r * 0.31, -r * 0.32, r * 0.25, r * 0.18, -0.35, 0, Math.PI * 2);
      c.fill();
    }
    c.restore();
  }
}
