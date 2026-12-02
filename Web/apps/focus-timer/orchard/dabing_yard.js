/**
 * 2.5D Dabing Yard Interactive Courtyard Renderer
 * Shared ES module served at /orchard/dabing_yard.js and mounted directly inside
 * the Speaker client's "小米的小森林 -> 我的小森林" tab.
 */

import {
  DABING_SCARF_STYLES,
  getDabingScarfStyle,
  getDabingPalette,
  drawKnitMarks,
  drawKnitTassels,
  drawKnitEye,
  drawDabingCompanion,
} from './dabing_sprite.js';

export { DABING_SCARF_STYLES };

export const DABING_TREE_KINDS = [
  { id: 'apple', name: '青红苹果树', fruitName: '脆甜苹果', emoji: '🍎', snackName: '苹果脆片', petalColor: '#fff1f2', fruitColor: '#e05246', fruitHighlight: '#fda4af', leafTint: '#1b8a5a', fruitShape: 'round', rare: false },
  { id: 'peach', name: '春日蜜桃树', fruitName: '水蜜桃', emoji: '🍑', snackName: '蜜桃饼干', petalColor: '#fbcfe8', fruitColor: '#f472b6', fruitHighlight: '#fce7f3', leafTint: '#209464', fruitShape: 'peach', rare: false },
  { id: 'orange', name: '阳光甜橙树', fruitName: '阳光甜橙', emoji: '🍊', snackName: '甜橙软糖', petalColor: '#ffffff', fruitColor: '#f59e0b', fruitHighlight: '#fde68a', leafTint: '#15803d', fruitShape: 'round', rare: false },
  { id: 'pear', name: '清露雪梨树', fruitName: '清露雪梨', emoji: '🍐', snackName: '雪梨润喉糖', petalColor: '#f8fafc', fruitColor: '#eab308', fruitHighlight: '#fef08a', leafTint: '#229963', fruitShape: 'pear', rare: false },
  { id: 'cherry', name: '红霞樱桃树', fruitName: '红霞樱桃', emoji: '🍒', snackName: '樱桃果酱饼', petalColor: '#fecdd3', fruitColor: '#be123c', fruitHighlight: '#fda4af', leafTint: '#198754', fruitShape: 'twin', rare: false },
  { id: 'starfruit', name: '星光果树', fruitName: '稀有星光果', emoji: '⭐', snackName: '星光脆酥', petalColor: '#fef3c7', fruitColor: '#eab308', fruitHighlight: '#fffbeb', leafTint: '#0f766e', fruitShape: 'star', rare: true },
];

const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v);
const clamp01 = (v) => clamp(v, 0, 1);

function smoothstep(a, b, x) {
  const t = clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

function parseHexRgb(hex, fb = [27, 138, 90]) {
  if (!hex || typeof hex !== 'string') return fb;
  const c = hex.trim().replace(/^#/, '');
  if (c.length === 6) {
    const n = parseInt(c, 16);
    if (!Number.isNaN(n)) return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
  }
  return fb;
}

function blendHex(h1, h2, t) {
  const f = clamp01(t);
  const a = parseHexRgb(h1);
  const b = parseHexRgb(h2);
  return `rgb(${Math.round(a[0] + (b[0] - a[0]) * f)},${Math.round(a[1] + (b[1] - a[1]) * f)},${Math.round(a[2] + (b[2] - a[2]) * f)})`;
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
  out[2] = Math.atan2(2 * mt * (cy - y0) + 2 * t * (y1 - cy), 2 * mt * (cx - x0) + 2 * t * (x1 - cx));
}

function meadowWind(seconds, normX) {
  const local = seconds - normX * 2.6;
  const gust = 0.5 + 0.5 * Math.sin(local * 0.43 + 0.78 * Math.sin(local * 0.19));
  return 0.13 * Math.sin(local * 1.6) + gust * gust * (0.85 + 0.20 * Math.sin(local * 2.4));
}

const WORLD_W = 2200;
const WORLD_H = 960;
const GROUND_MIN_Y = 445;
const GROUND_MAX_Y = 885;
const GROUND_MIN_X = 110;
const GROUND_MAX_X = 2090;

const TREE_SLOTS = [
  { slot: 0, wx: 1120, wy: 655, potted: true, scale: 0.64 },
  { slot: 1, wx: 1580, wy: 565, potted: false, scale: 0.68 },
  { slot: 2, wx: 1855, wy: 555, potted: false, scale: 0.67 },
  { slot: 3, wx: 1965, wy: 715, potted: false, scale: 0.72 },
  { slot: 4, wx: 1625, wy: 755, potted: false, scale: 0.70 },
  { slot: 5, wx: 1315, wy: 515, potted: false, scale: 0.65 },
  { slot: 6, wx: 875, wy: 545, potted: false, scale: 0.65 },
  { slot: 7, wx: 195, wy: 520, potted: false, scale: 0.64 },
  { slot: 8, wx: 1365, wy: 805, potted: false, scale: 0.71 },
];

const FRUIT_BRANCH_SLOTS = [
  [-0.30, -0.56], [0.27, -0.60], [-0.10, -0.76],
  [0.08, -0.48], [-0.42, -0.68], [0.38, -0.72],
];

const STATIC_COLLIDERS = [
  { id: 'doghouse', x: 345, y: 525, rx: 88, ry: 40 },
  { id: 'dish', x: 255, y: 745, rx: 36, ry: 18 },
  { id: 'basket', x: 455, y: 795, rx: 32, ry: 16 },
  { id: 'table', x: 635, y: 765, rx: 56, ry: 26 },
  { id: 'div_top_1', x: 770, y: 475, rx: 22, ry: 34 },
  { id: 'div_top_2', x: 770, y: 545, rx: 22, ry: 34 },
  { id: 'div_bot_1', x: 770, y: 805, rx: 22, ry: 34 },
  { id: 'div_bot_2', x: 770, y: 865, rx: 22, ry: 30 },
  { id: 'bench', x: 960, y: 495, rx: 66, ry: 24 },
  { id: 'birdbath', x: 1755, y: 785, rx: 34, ry: 18 },
];

const LANDMARKS = {
  dishEatSpot: { x: 315, y: 748 },
  cushionSpot: { x: 525, y: 615 },
  doghouseDoor: { x: 345, y: 572 },
  plazaCenter: { x: 1120, y: 665 },
  yardCenter: { x: 470, y: 650 },
  orchardCenter: { x: 1760, y: 645 },
};

const originalCrown = { spread: 1, reach: 1, leader: 0.54, leafLength: 1, leafWidth: 1, flowerSize: 1, flowerFade: 0.48 };
const speciesCrowns = {
  apple: { ...originalCrown, spread: 1.14, reach: 1.05, leader: 0.51 },
  peach: { spread: 1.46, reach: 1.14, leader: 0.38, leafLength: 1.14, leafWidth: 0.55, flowerSize: 1.18, flowerFade: 0.88 },
  orange: { ...originalCrown, spread: 0.98, reach: 0.92, leader: 0.50 },
  pear: { spread: 0.72, reach: 0.96, leader: 0.77, leafLength: 0.8, leafWidth: 1.13, flowerSize: 0.78, flowerFade: 0.82 },
  cherry: { ...originalCrown, spread: 1.28, reach: 1.06, leader: 0.48 },
  starfruit: { ...originalCrown, spread: 1.16, reach: 1.08, leader: 0.60 },
};

class TreeBlueprint {
  constructor(seed, profile) {
    this.profile = profile;
    this.ptBuf = [0, 0, 0];
    this.branches = [];
    this.leaves = [];
    this.blossoms = [];
    const rand = new Rng(seed);
    this._addBranch(rand, 0, 0, -Math.PI / 2 + (rand.next() - 0.5) * 0.14, 152, 16, 0, 0, 58, -1, 0);
    this.liveBranches = this.branches.map(() => ({ x0: 0, y0: 0, cx: 0, cy: 0, x1: 0, y1: 0, r0: 0, r1: 0, g: 0, sway: 0, depth: 0 }));
  }

  _addBranch(rand, x0, y0, angle, length, thickness, depth, birthE, growSpan, parentIdx, parentT) {
    const bend = (rand.next() - 0.5) * (depth === 0 ? 0.24 : 0.42);
    const endAngle = angle + bend * 0.65 - (angle + Math.PI / 2) * (depth > 0 ? 0.14 : 0);
    const midLen = length * 0.52;
    const b = {
      parentIdx, parentT, depth, x0, y0,
      cx: x0 + Math.cos(angle + bend * 0.55) * midLen,
      cy: y0 + Math.sin(angle + bend * 0.55) * midLen,
      x1: x0 + Math.cos(endAngle) * length,
      y1: y0 + Math.sin(endAngle) * length,
      r0: thickness,
      r1: thickness * (depth === 0 ? 0.58 : 0.52),
      birthE, growSpan,
      swayPhase: rand.next() * Math.PI * 2,
      swayAmp: (depth + 0.5) * 0.018,
    };
    const idx = this.branches.length;
    this.branches.push(b);

    if (depth === 0) {
      for (const c of [[0.48, -1, 2, 18], [0.52, 1, 4, 19], [0.78, -1, 12, 22], [0.82, 1, 16, 22]]) {
        this.leaves.push({ branchIdx: idx, t: c[0], angleOffset: c[1] * (0.85 + rand.next() * 0.25), size: c[3], birthE: c[2], layer: 2, earlySprout: true });
      }
    }
    if (depth < 3) {
      const childCount = depth === 0 ? 4 : depth === 1 ? 3 : 2;
      for (let i = 0; i < childCount; i++) {
        const frac = Math.min(0.98, depth === 0 ? (0.44 + i * 0.175) : (0.42 + i * (0.52 / Math.max(1, childCount - 1))));
        evalQuad(b.x0, b.y0, b.cx, b.cy, b.x1, b.y1, frac, this.ptBuf);
        const px = this.ptBuf[0];
        const py = this.ptBuf[1];
        const pAng = this.ptBuf[2];
        const side = (i % 2 === 0 ? -1 : 1) * (rand.next() > 0.12 ? 1 : -1);
        const spread = (depth === 0 ? 0.56 : 0.50) + rand.next() * 0.30;
        const childAngle = (pAng + side * spread * this.profile.spread) * 0.82 + (-Math.PI / 2) * 0.18;
        const childLen = length * (depth === 0 ? this.profile.reach : 1) * (depth === 0 ? (0.64 - i * 0.06) : (0.66 + rand.next() * 0.12));
        const childThick = Math.max(2.2, (b.r0 + (b.r1 - b.r0) * frac) * 0.70);
        const childBirth = birthE + growSpan * (0.35 + frac * 0.55) + depth * 12 + i * 7;
        this._addBranch(rand, px, py, childAngle, childLen, childThick, depth + 1, childBirth, 38 + rand.next() * 18, idx, frac);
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
        this.leaves.push({ branchIdx: idx, t, angleOffset: side * (0.45 + rand.next() * 0.95), size: (depth === 3 ? 13 : 16) + rand.next() * 10, birthE: Math.min(255, birthE + 10 + t * 42 + rand.next() * 55), layer: i % 3, earlySprout: false });
      }
    }
    if (depth >= 2 && rand.next() > 0.22) {
      const count = depth === 3 ? 2 : 1;
      for (let k = 0; k < count; k++) {
        const t = 0.55 + rand.next() * 0.43;
        this.blossoms.push({ branchIdx: idx, t, offsetX: (rand.next() - 0.5) * 14, offsetY: (rand.next() - 0.5) * 12, size: 6.5 + rand.next() * 4, birthE: 152 + rand.next() * 78, secondaryTint: rand.next() > 0.45, rot: rand.next() * Math.PI * 2 });
      }
    }
  }
}

function depthScale(wy) {
  return 0.82 + smoothstep(GROUND_MIN_Y, GROUND_MAX_Y, wy) * 0.26;
}

export class DabingYardRenderer {
  constructor(canvas, callbacks = {}) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d');
    this.callbacks = callbacks;
    this._destroyed = false;
    this._rafId = 0;

    this.rules = {
      matureEnergy: 300,
      sproutEnergyCost: 20,
      maxTrees: 9,
    };

    this.orchardTrees = [
      { id: 1, parentTreeId: null, speciesId: 'apple', seed: 104729, energy: 0, stage: 1, stageName: '破土嫩芽', slot: 0, isPrimary: true },
    ];
    this.orchardFruits = [];
    this.equippedScarfId = 'classic';
    this.treeModels = new Map();

    this.viewW = 1060;
    this.viewH = 340;
    this.cam = {
      x: 760,
      y: 635,
      zoom: 0.88,
      targetZoom: 0.88,
      vx: 0,
      vy: 0,
      followPet: true,
      targetX: null,
      targetY: null,
    };

    this.dog = {
      x: 540, y: 675, z: 0, vz: 0, vx: 0, vy: 0, radius: 26,
      viewMode: 'side', flipX: 1, state: 'roam', autoRoam: true,
      target: null, roamTimer: 2.2, walkCycle: 0, tailPhase: 0, breathPhase: 0,
      blinkTimer: 2.8, isBlinking: false, happyTimer: 0, eatTimer: 0,
      scarfSway: 0, scarfVel: 0, earSwing: 0, earVel: 0, stepDustTimer: 0,
      starTrailTimer: 0,
    };

    this.ball = { active: false, x: 720, y: 690, z: 0, vx: 0, vy: 0, vz: 0, spin: 0 };
    this.bird = {
      x: 1755, y: 785, z: 46, state: 'perch', timer: 3.5,
      startX: 1755, startY: 785, startZ: 46,
      targetX: 1755, targetY: 785, targetZ: 46, progress: 0, flip: -1,
    };

    this.particles = [];
    this.ripples = [];
    this.flyingPicks = [];
    this.fruitHitTargets = [];
    this.seedHitTargets = [];
    this.keys = {};
    this.pointerState = { down: false, dragging: false, startX: 0, startY: 0, lastX: 0, lastY: 0, lastT: 0 };

    const floraRng = new Rng(202611);
    this.meadowTufts = [];
    for (let i = 0; i < 82; i++) {
      const wx = 90 + floraRng.next() * (WORLD_W - 180);
      const wy = GROUND_MIN_Y + 8 + floraRng.next() * (GROUND_MAX_Y - GROUND_MIN_Y - 12);
      if (Math.hypot((wx - 1120) / 170, (wy - 665) / 95) < 1) continue;
      this.meadowTufts.push({
        wx, wy,
        kind: i % 8 === 0 ? 'flower' : (i % 6 === 0 ? 'clover' : 'grass'),
        size: 0.75 + floraRng.next() * 0.55,
        phase: floraRng.next() * Math.PI * 2,
      });
    }

    this.sound = {
      enabled: true,
      ctx: null,
      init() {
        if (!this.ctx) {
          const AC = window.AudioContext || window.webkitAudioContext;
          if (AC) this.ctx = new AC();
        }
        if (this.ctx && this.ctx.state === 'suspended') this.ctx.resume().catch(() => {});
      },
      tone(f0, f1, dur, type = 'sine', vol = 0.05) {
        if (!this.enabled) return;
        this.init();
        if (!this.ctx) return;
        const now = this.ctx.currentTime;
        const osc = this.ctx.createOscillator();
        const g = this.ctx.createGain();
        osc.type = type;
        osc.frequency.setValueAtTime(f0, now);
        osc.frequency.exponentialRampToValueAtTime(Math.max(40, f1), now + dur);
        g.gain.setValueAtTime(0.001, now);
        g.gain.linearRampToValueAtTime(vol, now + 0.015);
        g.gain.exponentialRampToValueAtTime(0.0001, now + dur);
        osc.connect(g);
        g.connect(this.ctx.destination);
        osc.start(now);
        osc.stop(now + dur + 0.02);
      },
      bark() {
        this.tone(420, 620, 0.08, 'triangle', 0.06);
        setTimeout(() => this.tone(560, 390, 0.09, 'triangle', 0.045), 85);
      },
      pet() {
        this.tone(520, 740, 0.11, 'sine', 0.05);
        setTimeout(() => this.tone(680, 880, 0.13, 'sine', 0.04), 95);
      },
      jump() { this.tone(270, 520, 0.15, 'sine', 0.048); },
      bounce() { this.tone(290, 165, 0.08, 'sine', 0.038); },
      pick() {
        this.tone(580, 860, 0.11, 'sine', 0.05);
        setTimeout(() => this.tone(860, 1080, 0.12, 'sine', 0.038), 80);
      },
      munch() {
        this.tone(240, 165, 0.06, 'triangle', 0.045);
        setTimeout(() => this.tone(275, 180, 0.06, 'triangle', 0.045), 110);
      },
    };

    this._bindEvents();
    this._startTime = performance.now();
    this._lastTime = this._startTime;
    this._tick = this._tick.bind(this);
    this._rafId = requestAnimationFrame(this._tick);
  }

  setSoundEnabled(on) {
    this.sound.enabled = Boolean(on);
  }

  setSnapshot(snap) {
    if (!snap || !Array.isArray(snap.trees)) return;
    const cfg = snap.config || {};
    if (cfg.matureEnergy) this.rules.matureEnergy = Number(cfg.matureEnergy);
    if (cfg.sproutEnergyCost) this.rules.sproutEnergyCost = Number(cfg.sproutEnergyCost);
    if (cfg.maxTrees) this.rules.maxTrees = Number(cfg.maxTrees);

    this.orchardTrees = snap.trees.map((t) => ({
      id: Number(t.id),
      parentTreeId: t.parentTreeId,
      speciesId: String(t.speciesId || 'apple'),
      speciesName: String(t.speciesName || ''),
      seed: Number(t.seed || 104729),
      energy: Number(t.energy || 0),
      stage: Number(t.stage || 1),
      stageName: String(t.stageName || '破土嫩芽'),
      slot: Number(t.slotIndex || 0),
      isPrimary: Boolean(t.isPrimary),
    }));
    if (!this.orchardTrees.length) {
      this.orchardTrees = [{ id: 1, parentTreeId: null, speciesId: 'apple', seed: 104729, energy: 0, stage: 1, stageName: '破土嫩芽', slot: 0, isPrimary: true }];
    }

    const treeById = new Map(this.orchardTrees.map((t) => [t.id, t]));
    this.orchardFruits = (snap.fruits || []).map((f) => {
      const slot = Number(f.branchSlot || 0) % FRUIT_BRANCH_SLOTS.length;
      const [fbx, fby] = FRUIT_BRANCH_SLOTS[slot];
      const pt = treeById.get(Number(f.treeId)) || this.orchardTrees[0];
      const g = this._seedGroundCoords(f, pt);
      const sp = DABING_TREE_KINDS.find((k) => k.id === f.speciesId) || DABING_TREE_KINDS[0];
      return {
        ...f,
        id: Number(f.id),
        treeId: Number(f.treeId),
        speciesId: String(f.speciesId || 'apple'),
        fruitName: f.fruitName || sp.fruitName,
        branchSlot: slot,
        branchX: typeof f.branchX === 'number' ? f.branchX : fbx,
        branchY: typeof f.branchY === 'number' ? f.branchY : fby,
        state: String(f.state || 'RIPE'),
        sproutEnergy: Number(f.sproutEnergy || 0),
        sproutNeeded: Number(f.sproutNeeded || 0),
        droppedAt: Number(f.droppedAt || 0),
        groundX: g.x,
        groundY: g.y,
      };
    });

    if (snap.dabing && snap.dabing.equippedScarf) {
      this.equippedScarfId = String(snap.dabing.equippedScarf);
    }
  }

  playPickAnimation(fruit) {
    if (!fruit) return;
    const sp = DABING_TREE_KINDS.find((k) => k.id === fruit.speciesId) || DABING_TREE_KINDS[0];
    const hit = this.fruitHitTargets.find((ft) => ft.fruit.id === Number(fruit.id));
    const tree = this.orchardTrees.find((t) => t.id === Number(fruit.treeId)) || this.orchardTrees[0];
    if (tree) this._getTreeModel(tree).swayVel += 2.2;
    const wx = hit ? hit.wx : this._getTreePos(tree).wx;
    const wy = hit ? hit.wy : (this._getTreePos(tree).wy - 120);
    this.flyingPicks.push({
      x0: wx, y0: wy,
      cx: (wx + this.dog.x) * 0.5, cy: Math.min(wy, this.dog.y) - 110,
      x1: this.dog.x, y1: this.dog.y - 30,
      x: wx, y: wy, p: 0, sp,
    });
    this._spawnParticles(wx, wy, 0, 'star', 6, sp.fruitHighlight);
    this.dog.happyTimer = 1.4;
    this.sound.pick();
    this._emitStatus(`看到摘了 ${sp.fruitName} 好开心`);
  }

  playEnergyPulse(gained = 3) {
    this.dog.happyTimer = 1.6;
    if (this.dog.z <= 1 && this.dog.state !== 'sit') this.dog.vz = 155;
    this._spawnParticles(this.dog.x, this.dog.y, 70, 'star', Math.min(10, 4 + gained), '#ffe484');
    const primary = this.orchardTrees.find((t) => t.isPrimary) || this.orchardTrees[0];
    if (primary) {
      const pos = this._getTreePos(primary);
      this._getTreeModel(primary).swayVel += 1.6;
      this._spawnParticles(pos.wx, pos.wy - 80, 20, 'star', 6, '#ffe484');
    }
    this.sound.pick();
  }

  reactToScarf(scarfId) {
    const style = DABING_SCARF_STYLES.find((s) => s.id === scarfId) || DABING_SCARF_STYLES[0];
    this.equippedScarfId = style.id;
    this.dog.happyTimer = 1.6;
    if (this.dog.z <= 1) this.dog.vz = 150;
    this._spawnParticles(this.dog.x, this.dog.y, 70, style.sparkle ? 'star' : 'heart', 6, style.light);
    this.sound.pick();
    this._emitStatus(`戴上了「${style.name}」围巾`);
  }

  reactToSnack(speciesId) {
    const sp = DABING_TREE_KINDS.find((k) => k.id === speciesId) || DABING_TREE_KINDS[0];
    this.dog.happyTimer = 2.4;
    this.cam.followPet = true;
    this._emitFollow();
    this.sound.munch();
    this._spawnParticles(this.dog.x, this.dog.y, 48, 'crumb', 7, sp.fruitColor);
    this._spawnParticles(this.dog.x, this.dog.y, 78, sp.rare ? 'star' : 'heart', sp.rare ? 8 : 5, sp.fruitHighlight);

    if (speciesId === 'peach') {
      this.tossBall();
      this._emitStatus('吃了蜜桃饼干，兴奋追球中');
    } else if (speciesId === 'pear') {
      this.sendDogToBed();
      this._emitStatus('吃了雪梨糖，惬意去软垫打盹');
    } else if (speciesId === 'orange' || speciesId === 'starfruit') {
      this.triggerDogJump();
      this._emitStatus(speciesId === 'starfruit' ? '吃了星光酥，闪闪发光蹦高高' : '吃了甜橙软糖，活力蹦高高');
    } else if (speciesId === 'cherry') {
      this.dog.state = 'sit';
      this.dog.viewMode = 'front';
      this._emitSit();
      this._emitStatus('吃了樱桃果酱饼，粘着你撒娇');
    } else {
      this._emitStatus('吃了苹果脆片，摇着尾巴转圈');
    }
  }

  jumpToZone(zone) {
    this.cam.followPet = false;
    if (zone === 'yard') {
      this.cam.targetX = LANDMARKS.yardCenter.x;
      this.cam.targetY = 600;
    } else if (zone === 'plaza') {
      this.cam.targetX = LANDMARKS.plazaCenter.x;
      this.cam.targetY = 600;
    } else {
      this.cam.targetX = LANDMARKS.orchardCenter.x;
      this.cam.targetY = 600;
    }
    this._emitFollow();
  }

  toggleFollowPet() {
    this.cam.followPet = !this.cam.followPet;
    this.cam.targetX = null;
    this.cam.targetY = null;
    this._emitFollow();
    return this.cam.followPet;
  }

  zoomBy(factor) {
    this.cam.targetZoom = clamp(this.cam.targetZoom * factor, 0.72, 1.38);
  }

  toggleAutoRoam() {
    this.dog.autoRoam = !this.dog.autoRoam;
    if (!this.dog.autoRoam) this._emitStatus('等待你的指令');
    if (this.callbacks.onAutoRoamChange) this.callbacks.onAutoRoamChange(this.dog.autoRoam);
    return this.dog.autoRoam;
  }

  tossBall() {
    const ball = this.ball;
    const dog = this.dog;
    ball.active = true;
    ball.x = dog.x + (dog.flipX >= 0 ? 30 : -30);
    ball.y = dog.y;
    ball.z = 55;
    let tx = clamp(dog.x + (Math.random() > 0.5 ? 1 : -1) * (220 + Math.random() * 240), 180, 2000);
    let ty = clamp(510 + Math.random() * 310, GROUND_MIN_Y + 30, GROUND_MAX_Y - 30);
    if (this._isPointBlocked(tx, ty, 30)) {
      tx = 1120;
      ty = 740;
    }
    ball.vx = (tx - ball.x) * 1.05;
    ball.vy = (ty - ball.y) * 1.05;
    ball.vz = 175;
    dog.state = 'chase';
    dog.target = null;
    this.cam.followPet = true;
    this._emitFollow();
    this._emitSit();
    this.sound.bark();
    this._emitStatus('追球玩耍中');
  }

  sendDogToDish() {
    this.dog.homeSleep = false;
    this.dog.target = { x: LANDMARKS.dishEatSpot.x, y: LANDMARKS.dishEatSpot.y, action: 'eat' };
    this.dog.state = 'walk';
    this.cam.followPet = true;
    this._emitFollow();
    this._emitSit();
    this.sound.bounce();
    this._emitStatus('跑去碗边吃饭啦');
  }

  sendDogToBed() {
    this.dog.homeSleep = false;
    this.dog.target = { x: LANDMARKS.cushionSpot.x, y: LANDMARKS.cushionSpot.y, action: 'nap' };
    this.dog.state = 'walk';
    this.cam.followPet = true;
    this._emitFollow();
    this._emitSit();
    this.sound.tone(400, 480, 0.08, 'sine', 0.04);
    this._emitStatus('去软垫休息一会儿');
  }

  sendDogHomeToSleep() {
    this.cam.followPet = true;
    this._emitFollow();
    if (this.dog.homeSleep) {
      this._spawnParticles(345, 490, 2, 'heart', 4);
      this._emitStatus('在「大饼家」呼呼大睡 Zzz');
      return;
    }
    this.dog.target = { x: LANDMARKS.doghouseDoor.x, y: LANDMARKS.doghouseDoor.y, action: 'home' };
    this.dog.state = 'walk';
    this._emitSit();
    this.sound.tone(360, 420, 0.09, 'sine', 0.04);
    this._emitStatus('跑回「大饼家」睡觉啦');
  }

  triggerDogJump() {
    const dog = this.dog;
    if (dog.z <= 1) {
      if (dog.state === 'sit') {
        dog.state = 'roam';
        this._emitSit();
      }
      dog.vz = 270;
      dog.earVel += 12;
      dog.scarfVel -= 10;
      this._spawnParticles(dog.x, dog.y, 4, 'dust', 6);
      this.sound.jump();
      this._emitStatus('开心蹦跶');
    }
  }

  toggleDogSit() {
    if (this.dog.state === 'sit') {
      this.dog.state = 'roam';
      this.dog.vz = 175;
      this.dog.happyTimer = 0.85;
      this.dog.earVel += 8;
      this._spawnParticles(this.dog.x, this.dog.y, 4, 'dust', 6);
      this._emitStatus('精神抖擞地站起来啦');
    } else {
      this.dog.state = 'sit';
      this.dog.target = null;
      this.dog.vx = 0;
      this.dog.vy = 0;
      this.dog.viewMode = 'side';
      this.dog.happyTimer = 0.7;
      this._spawnParticles(this.dog.x, this.dog.y, 64, 'heart', 2);
      this.sound.tone(440, 520, 0.09, 'sine', 0.045);
      this._emitStatus('乖巧坐下');
    }
    this._emitSit();
    return this.dog.state === 'sit';
  }

  destroy() {
    this._destroyed = true;
    if (this._rafId) cancelAnimationFrame(this._rafId);
    this.canvas.removeEventListener('pointerdown', this._onPointerDown);
    this.canvas.removeEventListener('pointermove', this._onPointerMove);
    this.canvas.removeEventListener('pointerup', this._onPointerUp);
    this.canvas.removeEventListener('wheel', this._onWheel);
    window.removeEventListener('keydown', this._onKeyDown);
    window.removeEventListener('keyup', this._onKeyUp);
  }

  _emitStatus(txt) {
    if (this.callbacks.onStatusChange) this.callbacks.onStatusChange(txt);
  }

  _emitFollow() {
    if (this.callbacks.onFollowChange) this.callbacks.onFollowChange(this.cam.followPet);
  }

  _emitSit() {
    if (this.callbacks.onSitChange) this.callbacks.onSitChange(this.dog.state === 'sit');
  }

  _getTreePos(tree) {
    return TREE_SLOTS[Number(tree?.slot || 0) % TREE_SLOTS.length] || TREE_SLOTS[0];
  }

  _treeStage(energy, treeObj = null) {
    if (treeObj && Number(treeObj.stage) >= 1) return Number(treeObj.stage);
    const scale = Math.max(60, this.rules.matureEnergy) / 300;
    return 1 + [30, 80, 150, 230, 300].filter((lv) => energy >= Math.round(lv * scale)).length;
  }

  _seedGroundCoords(f, parentTree) {
    const pos = this._getTreePos(parentTree || this.orchardTrees[0] || { slot: 0 });
    const hash = ((Number(f.id || 1) * 2654435761) >>> 0) % 1000;
    const side = hash % 2 === 0 ? 1 : -1;
    const dx = side * (56 + (hash % 36));
    const dy = 26 + ((hash >> 3) % 24);
    return {
      x: clamp(pos.wx + dx, GROUND_MIN_X + 20, GROUND_MAX_X - 20),
      y: clamp(pos.wy + dy, GROUND_MIN_Y + 30, GROUND_MAX_Y - 25),
    };
  }

  _getTreeModel(tree) {
    let m = this.treeModels.get(tree.id);
    if (!m) {
      const profile = speciesCrowns[tree.speciesId] || originalCrown;
      m = { shape: new TreeBlueprint(tree.seed, profile), displayE: Math.min(300, tree.energy), sway: 0, swayVel: 0 };
      this.treeModels.set(tree.id, m);
    }
    return m;
  }

  _getAllColliders() {
    const list = STATIC_COLLIDERS.slice();
    for (const t of this.orchardTrees) {
      const pos = this._getTreePos(t);
      list.push({
        id: 'tree_' + t.id,
        x: pos.wx,
        y: pos.wy,
        rx: pos.potted ? 64 : 42,
        ry: pos.potted ? 28 : 20,
      });
    }
    return list;
  }

  _isPointBlocked(x, y, pad = 18) {
    for (const col of this._getAllColliders()) {
      const nx = (x - col.x) / (col.rx + pad);
      const ny = (y - col.y) / (col.ry + pad * 0.65);
      if (nx * nx + ny * ny < 1) return true;
    }
    return false;
  }

  _resolveCollisions(ent, pad = 20) {
    const cols = this._getAllColliders();
    for (let iter = 0; iter < 3; iter++) {
      for (const col of cols) {
        const erx = col.rx + pad;
        const ery = col.ry + pad * 0.65;
        const dx = ent.x - col.x;
        const dy = ent.y - col.y;
        const nx = dx / erx;
        const ny = dy / ery;
        const d2 = nx * nx + ny * ny;
        if (d2 < 1 && d2 > 0.00001) {
          const d = Math.sqrt(d2);
          const push = (1 - d) + 0.015;
          ent.x += (nx / d) * push * erx;
          ent.y += (ny / d) * push * ery;
        } else if (d2 <= 0.00001) {
          ent.y += ery;
        }
      }
      ent.x = clamp(ent.x, GROUND_MIN_X, GROUND_MAX_X);
      ent.y = clamp(ent.y, GROUND_MIN_Y, GROUND_MAX_Y);
    }
  }

  _computeSteeredVelocity(x, y, tx, ty, speed) {
    const dx = tx - x;
    const dy = ty - y;
    const dist = Math.hypot(dx, dy) || 1;
    let dirX = dx / dist;
    let dirY = dy / dist;
    for (const col of this._getAllColliders()) {
      const erx = col.rx + 42;
      const ery = col.ry + 28;
      const ox = x - col.x;
      const oy = y - col.y;
      const nd = Math.hypot(ox / erx, oy / ery);
      if (nd < 1.35 && ((col.x - x) * dirX + (col.y - y) * dirY > 0)) {
        const tx1 = -oy / ery;
        const ty1 = ox / erx;
        const tx2 = oy / ery;
        const ty2 = -ox / erx;
        const side = (tx1 * dirX + ty1 * dirY) >= (tx2 * dirX + ty2 * dirY) ? 1 : -1;
        const weight = clamp01((1.35 - nd) / 0.65) * 1.45;
        dirX += (side > 0 ? tx1 : tx2) * weight;
        dirY += (side > 0 ? ty1 : ty2) * weight;
      }
    }
    const nLen = Math.hypot(dirX, dirY) || 1;
    return { vx: (dirX / nLen) * speed, vy: (dirY / nLen) * speed };
  }

  _spawnParticles(wx, wy, wz, type, count = 5, color = null) {
    for (let i = 0; i < count; i++) {
      const ang = Math.random() * Math.PI * 2;
      this.particles.push({
        x: wx + (Math.random() - 0.5) * 18,
        y: wy + (Math.random() - 0.5) * 10,
        z: wz + Math.random() * 14,
        vx: Math.cos(ang) * (20 + Math.random() * 36),
        vy: Math.sin(ang) * 14,
        vz: type === 'heart' || type === 'star' ? 42 + Math.random() * 28 : 26 + Math.random() * 34,
        life: 0,
        maxLife: type === 'heart' || type === 'star' ? 1.15 + Math.random() * 0.45 : 0.48 + Math.random() * 0.25,
        type,
        color,
        size: type === 'heart' || type === 'star' ? 8 + Math.random() * 4 : 3.2 + Math.random() * 2.5,
      });
    }
  }

  _clampCamera() {
    const cam = this.cam;
    const halfW = (this.viewW * 0.5) / cam.zoom;
    const halfH = (this.viewH * 0.5) / cam.zoom;
    cam.x = halfW * 2 >= WORLD_W ? WORLD_W * 0.5 : clamp(cam.x, halfW, WORLD_W - halfW);
    const minCamY = Math.min(WORLD_H * 0.5, 220 + halfH);
    const maxCamY = Math.max(WORLD_H * 0.5, WORLD_H - halfH);
    cam.y = clamp(cam.y, minCamY, maxCamY);
  }

  _worldToScreen(wx, wy) {
    return {
      x: (wx - this.cam.x) * this.cam.zoom + this.viewW * 0.5,
      y: (wy - this.cam.y) * this.cam.zoom + this.viewH * 0.5,
    };
  }

  _screenToWorld(sx, sy) {
    return {
      x: (sx - this.viewW * 0.5) / this.cam.zoom + this.cam.x,
      y: (sy - this.viewH * 0.5) / this.cam.zoom + this.cam.y,
    };
  }

  _getActiveScarf() {
    return getDabingScarfStyle(this.equippedScarfId);
  }

  _getDogPalette() {
    return getDabingPalette(this.equippedScarfId);
  }

  _updateBird(dt) {
    const bird = this.bird;
    bird.timer -= dt;
    if (bird.state === 'fly') {
      bird.progress += dt * 0.45;
      const t = clamp01(bird.progress);
      const ease = t * t * (3 - 2 * t);
      bird.x = bird.startX + (bird.targetX - bird.startX) * ease;
      bird.y = bird.startY + (bird.targetY - bird.startY) * ease;
      bird.z = bird.startZ + (bird.targetZ - bird.startZ) * ease + Math.sin(t * Math.PI) * 140;
      if (t >= 1) {
        bird.state = bird.targetZ > 10 ? 'perch' : 'hop';
        bird.timer = 3.0 + Math.random() * 3.5;
      }
    } else if (bird.timer <= 0) {
      bird.startX = bird.x;
      bird.startY = bird.y;
      bird.startZ = bird.z;
      bird.progress = 0;
      bird.state = 'fly';
      if (bird.z > 10) {
        bird.targetX = 1280 + Math.random() * 620;
        bird.targetY = 660 + Math.random() * 140;
        bird.targetZ = 0;
      } else if (Math.random() < 0.55) {
        bird.targetX = 1755;
        bird.targetY = 785;
        bird.targetZ = 46;
      } else {
        bird.targetX = 1580;
        bird.targetY = 565;
        bird.targetZ = 145;
      }
      bird.flip = bird.targetX >= bird.startX ? 1 : -1;
    }
  }

  _updateDog(dt, timeSec) {
    const dog = this.dog;
    const ball = this.ball;
    dog.breathPhase += dt * 2.5;
    dog.blinkTimer -= dt;
    if (dog.blinkTimer <= 0) {
      dog.isBlinking = !dog.isBlinking;
      dog.blinkTimer = dog.isBlinking ? 0.13 : (2.3 + Math.random() * 3.0);
    }
    if (dog.happyTimer > 0) dog.happyTimer = Math.max(0, dog.happyTimer - dt);
    if (dog.stepDustTimer > 0) dog.stepDustTimer -= dt;

    if (this._getActiveScarf().sparkle) {
      dog.starTrailTimer -= dt;
      if (dog.starTrailTimer <= 0) {
        dog.starTrailTimer = 0.35;
        this._spawnParticles(dog.x, dog.y, 44, 'star', 1, '#ffe484');
      }
    }

    if (ball.active) {
      ball.x += ball.vx * dt;
      ball.y += ball.vy * dt;
      ball.vz -= 620 * dt;
      ball.z += ball.vz * dt;
      ball.spin += Math.hypot(ball.vx, ball.vy) * dt * 0.06;
      if (ball.z <= 0) {
        ball.z = 0;
        if (Math.abs(ball.vz) > 45) {
          ball.vz = -ball.vz * 0.56;
          this.sound.bounce();
        } else {
          ball.vz = 0;
        }
        ball.vx *= Math.pow(0.24, dt);
        ball.vy *= Math.pow(0.24, dt);
      }
      this._resolveCollisions(ball, 14);
    }

    let kx = 0;
    let ky = 0;
    if (this.keys.KeyA || this.keys.ArrowLeft) kx -= 1;
    if (this.keys.KeyD || this.keys.ArrowRight) kx += 1;
    if (this.keys.KeyW || this.keys.ArrowUp) ky -= 1;
    if (this.keys.KeyS || this.keys.ArrowDown) ky += 1;

    let desiredVx = 0;
    let desiredVy = 0;
    const walkSpd = 185;
    const runSpd = 255;

    if (kx !== 0 || ky !== 0) {
      dog.target = null;
      if (dog.state === 'sit') {
        dog.state = 'walk';
        this._emitSit();
      } else {
        dog.state = 'walk';
      }
      const len = Math.hypot(kx, ky) || 1;
      desiredVx = (kx / len) * walkSpd;
      desiredVy = (ky / len) * (walkSpd * 0.72);
      this._emitStatus('在院子里自由奔跑');
    } else if (dog.state === 'eat') {
      dog.eatTimer -= dt;
      dog.viewMode = 'side';
      dog.flipX = -1;
      if (Math.random() < dt * 3.0) this._spawnParticles(260, 745, 16, 'crumb', 1);
      if (dog.eatTimer <= 0) {
        dog.state = 'roam';
        dog.happyTimer = 1.2;
        this._spawnParticles(dog.x, dog.y, 70, 'heart', 4);
        this._emitStatus('吃饱啦，心情大好');
        dog.roamTimer = 1.8;
      }
    } else if (dog.state === 'chase' && ball.active) {
      const dist = Math.hypot(ball.x - dog.x, ball.y - dog.y);
      if (dist < 42 && ball.z < 36) {
        const ang = Math.random() * Math.PI * 2;
        ball.vx = Math.cos(ang) * 260;
        ball.vy = Math.sin(ang) * 140;
        ball.vz = 140;
        dog.happyTimer = 0.85;
        this._spawnParticles(ball.x, ball.y, 12, 'dust', 5);
        this.sound.bark();
        if (Math.random() < 0.45) {
          dog.state = 'roam';
          dog.roamTimer = 2.0;
          this._emitStatus('玩球真开心');
        }
      } else {
        const st = this._computeSteeredVelocity(dog.x, dog.y, ball.x, ball.y, runSpd);
        desiredVx = st.vx;
        desiredVy = st.vy;
      }
    } else if (dog.target) {
      const dist = Math.hypot(dog.target.x - dog.x, dog.target.y - dog.y);
      if (dist < 18) {
        const action = dog.target.action;
        dog.target = null;
        if (action === 'eat') {
          dog.state = 'eat';
          dog.eatTimer = 2.6;
          dog.viewMode = 'side';
          dog.flipX = -1;
          this.sound.munch();
          this._emitStatus('在碗边香喷喷吃饭');
        } else if (action === 'nap') {
          dog.state = 'sit';
          dog.viewMode = 'front';
          dog.roamTimer = 4.5;
          this._emitSit();
          this._emitStatus('在软垫上乖巧休息');
        } else if (action === 'home') {
          dog.state = 'sit';
          dog.homeSleep = true;
          dog.x = 345;
          dog.y = 532;
          dog.viewMode = 'front';
          this._emitSit();
          this._emitStatus('回「大饼家」呼呼大睡啦 Zzz');
        } else {
          dog.state = 'roam';
          dog.roamTimer = 2.2 + Math.random() * 2.0;
          this._emitStatus('停下看看院子风景');
        }
      } else {
        const spd = dist > 110 ? walkSpd : Math.max(85, dist * 1.6);
        const st = this._computeSteeredVelocity(dog.x, dog.y, dog.target.x, dog.target.y, spd);
        desiredVx = st.vx;
        desiredVy = st.vy;
      }
    } else if (dog.homeSleep) {
      desiredVx = 0;
      desiredVy = 0;
      if (Math.random() < dt * 1.2) {
        this._spawnParticles(356, 488, 1, 'sparkle', 3);
      }
    } else if (dog.autoRoam) {
      dog.roamTimer -= dt;
      if (dog.roamTimer <= 0) {
        if (dog.state === 'sit') {
          dog.state = 'roam';
          dog.roamTimer = 1.0;
          this._emitSit();
        } else {
          const r = Math.random();
          if (r < 0.18) {
            dog.target = { x: LANDMARKS.dishEatSpot.x, y: LANDMARKS.dishEatSpot.y, action: 'eat' };
            dog.state = 'walk';
            this._emitStatus('走回大饼家碗边进食');
          } else if (r < 0.34) {
            dog.target = { x: LANDMARKS.cushionSpot.x, y: LANDMARKS.cushionSpot.y, action: 'nap' };
            dog.state = 'walk';
            this._emitStatus('去软垫小窝打个盹');
          } else {
            let tx = 220 + Math.random() * 1760;
            let ty = GROUND_MIN_Y + 40 + Math.random() * (GROUND_MAX_Y - GROUND_MIN_Y - 80);
            for (let tries = 0; tries < 8 && this._isPointBlocked(tx, ty, 32); tries++) {
              tx = 220 + Math.random() * 1760;
              ty = GROUND_MIN_Y + 40 + Math.random() * (GROUND_MAX_Y - GROUND_MIN_Y - 80);
            }
            dog.target = { x: tx, y: ty };
            dog.state = 'walk';
            if (tx < 760) this._emitStatus('在大饼小院溜达');
            else if (tx < 1420) this._emitStatus('绕着盆栽广场散步');
            else this._emitStatus('跑去阳光果坡探险');
          }
        }
      }
    }

    dog.vx += (desiredVx - dog.vx) * Math.min(1, dt * 9);
    dog.vy += (desiredVy - dog.vy) * Math.min(1, dt * 9);
    dog.x += dog.vx * dt;
    dog.y += dog.vy * dt;
    this._resolveCollisions(dog, dog.radius);

    if (dog.z > 0 || dog.vz > 0) {
      dog.vz -= 780 * dt;
      dog.z += dog.vz * dt;
      if (dog.z <= 0) {
        dog.z = 0;
        dog.vz = 0;
        dog.earVel -= 9;
        dog.scarfVel += 8;
        this._spawnParticles(dog.x, dog.y, 4, 'dust', 5);
      }
    }

    const spd = Math.hypot(dog.vx, dog.vy);
    if (spd > 14) {
      dog.walkCycle += dt * (5.5 + spd * 0.032);
      const ang = Math.atan2(dog.vy, Math.abs(dog.vx));
      if (Math.abs(dog.vx) > 6) dog.flipX = dog.vx >= 0 ? 1 : -1;
      if (ang > 1.16) dog.viewMode = 'front';
      else if (ang >= 0.28) dog.viewMode = 'diag_front';
      else if (ang > -0.28) dog.viewMode = 'side';
      else if (ang >= -1.16) dog.viewMode = 'diag_back';
      else dog.viewMode = 'back';

      if (dog.z <= 2 && dog.stepDustTimer <= 0) {
        dog.stepDustTimer = 0.28;
        this._spawnParticles(dog.x, dog.y, 2, 'dust', 1);
      }
    } else {
      dog.walkCycle += (Math.round(dog.walkCycle / Math.PI) * Math.PI - dog.walkCycle) * Math.min(1, dt * 8);
    }

    const tailSpd = dog.happyTimer > 0 ? 15 : (spd > 20 ? 9.5 : 4.2);
    dog.tailPhase += dt * tailSpd;
    const breeze = meadowWind(timeSec, dog.x / WORLD_W) * 0.14;
    const scarfTarget = -(spd / 240) * 0.30 - (dog.vz / 400) * 0.25 + breeze * dog.flipX;
    dog.scarfVel += (scarfTarget - dog.scarfSway) * 32 * dt;
    dog.scarfVel *= Math.pow(0.08, dt);
    dog.scarfSway += dog.scarfVel * dt;

    const earTarget = Math.sin(dog.walkCycle * 2) * (spd > 20 ? 0.13 : 0) - (dog.vz / 400) * 0.22;
    dog.earVel += (earTarget - dog.earSwing) * 38 * dt;
    dog.earVel *= Math.pow(0.07, dt);
    dog.earSwing += dog.earVel * dt;

    for (let i = this.flyingPicks.length - 1; i >= 0; i--) {
      const fp = this.flyingPicks[i];
      fp.p += dt * 1.9;
      if (fp.p >= 1) {
        this.flyingPicks.splice(i, 1);
        continue;
      }
      const t = fp.p;
      const e = t * t * (3 - 2 * t);
      const mt = 1 - e;
      fp.x = mt * mt * fp.x0 + 2 * mt * e * fp.cx + e * e * fp.x1;
      fp.y = mt * mt * fp.y0 + 2 * mt * e * fp.cy + e * e * fp.y1;
    }

    for (let i = this.particles.length - 1; i >= 0; i--) {
      const p = this.particles[i];
      p.life += dt;
      if (p.life >= p.maxLife) {
        this.particles.splice(i, 1);
        continue;
      }
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.z += p.vz * dt;
      if (p.type === 'crumb') p.vz -= 260 * dt;
      if (p.z < 0) p.z = 0;
    }

    for (let i = this.ripples.length - 1; i >= 0; i--) {
      this.ripples[i].life += dt;
      if (this.ripples[i].life >= this.ripples[i].maxLife) this.ripples.splice(i, 1);
    }
  }

  // =========================================================================
  // Dabing Knitted Dog Rendering (All 5 Poses: Side, Front, Back, Diag Front, Diag Back)
  // =========================================================================
  _drawKnitMarks(c, cx, cy, rx, ry, step, color) {
    drawKnitMarks(c, cx, cy, rx, ry, step, color);
  }

  _drawKnitLeg(c, x, y, w, h, angle, C, isBack = false) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    const upperColor = isBack ? C.greyDark : C.greyMain;
    const pawColor = isBack ? C.whiteShade : C.whiteMain;
    const topW = w * 0.48;
    const botW = w * 0.64;

    c.beginPath();
    c.moveTo(-topW, h * 0.06);
    c.quadraticCurveTo(-topW, -h * 0.06, 0, -h * 0.06);
    c.quadraticCurveTo(topW, -h * 0.06, topW, h * 0.06);
    c.lineTo(botW, h * 0.72);
    c.quadraticCurveTo(botW * 1.04, h * 1.02, 0, h * 1.02);
    c.quadraticCurveTo(-botW * 1.04, h * 1.02, -botW, h * 0.72);
    c.closePath();
    c.fillStyle = upperColor;
    c.fill();

    c.save();
    c.clip();
    c.beginPath();
    c.moveTo(-botW * 1.2, h * 0.58);
    c.quadraticCurveTo(0, h * 0.66, botW * 1.2, h * 0.58);
    c.lineTo(botW * 1.2, h * 1.15);
    c.lineTo(-botW * 1.2, h * 1.15);
    c.closePath();
    c.fillStyle = pawColor;
    c.fill();
    c.beginPath();
    c.moveTo(-botW, h * 0.58);
    c.quadraticCurveTo(0, h * 0.66, botW, h * 0.58);
    c.strokeStyle = 'rgba(130, 124, 120, 0.32)';
    c.lineWidth = Math.max(0.85, w * 0.06);
    c.stroke();
    c.restore();

    c.strokeStyle = C.greyStroke;
    c.lineWidth = Math.max(1.2, w * 0.082);
    c.stroke();
    c.restore();
  }

  _drawKnitTassels(c, x, y, width, len, sway, C) {
    drawKnitTassels(c, x, y, width, len, sway, C);
  }

  _drawKnitEye(c, x, y, r, C) {
    drawKnitEye(c, x, y, r, C, {
      happy: this.dog.happyTimer > 0,
      blinking: this.dog.isBlinking,
    });
  }

  _drawKnittedDog(c) {
    const dog = this.dog;
    const sc = depthScale(dog.y);
    if (dog.homeSleep) {
      drawDabingCompanion(c, dog.x, dog.y + 4, 0.92 * sc, {
        mode: 'sleep',
        timeSec: this.timeSec,
        scarfId: this.equippedScarfId,
        showShadow: true,
        showZzz: true,
      });
      return;
    }
    const C = this._getDogPalette();
    const s = 44 * sc;
    const spd = Math.hypot(dog.vx, dog.vy);
    const isMoving = spd > 14;
    const isSitting = dog.state === 'sit';
    const bounce = isMoving ? Math.abs(Math.sin(dog.walkCycle)) * s * 0.09 : Math.sin(dog.breathPhase) * s * 0.025;
    const eatDip = dog.state === 'eat' ? (Math.sin(this.timeSec * 13.5) * s * 0.16 + s * 0.62) : 0;

    const sh = Math.max(0.42, 1 - dog.z * 0.004);
    const shRot = dog.viewMode === 'diag_front' ? dog.flipX * 0.22 : (dog.viewMode === 'diag_back' ? -dog.flipX * 0.22 : 0);
    const shRx = dog.viewMode === 'side' ? 1.04 : (dog.viewMode === 'diag_front' || dog.viewMode === 'diag_back' ? 0.94 : 0.80);

    c.save();
    c.beginPath();
    c.ellipse(dog.x, dog.y + s * 0.04, s * shRx * sh, s * 0.32 * sh, shRot, 0, Math.PI * 2);
    c.fillStyle = `rgba(34, 70, 54, ${(0.22 * sh).toFixed(3)})`;
    c.fill();
    c.restore();

    c.save();
    c.translate(dog.x, dog.y - dog.z * sc - bounce);
    if (dog.viewMode === 'front') {
      this._drawDogFrontPose(c, s, C, isMoving, isSitting);
    } else if (dog.viewMode === 'back') {
      this._drawDogBackPose(c, s, C, isMoving);
    } else if (dog.viewMode === 'diag_front') {
      c.scale(dog.flipX, 1);
      this._drawDogDiagFrontPose(c, s, C, isMoving, isSitting);
    } else if (dog.viewMode === 'diag_back') {
      c.scale(dog.flipX, 1);
      this._drawDogDiagBackPose(c, s, C, isMoving);
    } else {
      c.scale(dog.flipX, 1);
      this._drawDogSidePose(c, s, C, isMoving, isSitting, eatDip);
    }
    c.restore();
  }

  _drawDogSidePose(c, s, C, isMoving, isSitting, eatDip) {
    const dog = this.dog;
    const swing = isMoving ? Math.sin(dog.walkCycle) * 0.42 : 0;
    const strokeW = Math.max(1.3, s * 0.055);
    const bodyY = isSitting ? -s * 0.76 : -s * 0.88;

    if (!isSitting) {
      this._drawKnitLeg(c, -s * 0.48, bodyY + s * 0.18, s * 0.33, s * 0.74, -swing * 0.9 + 0.18, C, true);
      this._drawKnitLeg(c, s * 0.36, bodyY + s * 0.18, s * 0.33, s * 0.74, swing * 0.9 - 0.05, C, true);
    }

    const tailWag = Math.sin(dog.tailPhase) * 0.24;
    c.save();
    c.translate(-s * 0.78, bodyY - s * 0.16);
    c.rotate(-0.55 + tailWag);
    c.beginPath();
    c.roundRect(-s * 0.36, -s * 0.10, s * 0.40, s * 0.20, s * 0.10);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.ellipse(-s * 0.36, 0, s * 0.17, s * 0.13, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.stroke();
    c.restore();

    c.save();
    c.beginPath();
    c.ellipse(-s * 0.08, bodyY, s * 0.78, s * 0.46, isSitting ? -0.35 : -0.05, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    c.beginPath();
    c.ellipse(-s * 0.74, bodyY - s * 0.15, s * 0.26, s * 0.28, -0.3, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.beginPath();
    c.ellipse(s * 0.56, bodyY + s * 0.08, s * 0.26, s * 0.34, 0.25, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    this._drawKnitMarks(c, -s * 0.08, bodyY, s * 0.72, s * 0.40, s * 0.17, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    c.beginPath();
    c.roundRect(s * 0.18, bodyY - s * 0.74 + eatDip * 0.55, s * 0.44, s * 0.58, s * 0.2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    if (isSitting) {
      this._drawKnitLeg(c, -s * 0.42, bodyY + s * 0.24, s * 0.38, s * 0.56, -1.15, C, false);
      this._drawKnitLeg(c, s * 0.32, bodyY + s * 0.06, s * 0.36, s * 0.74, -0.08, C, false);
    } else {
      this._drawKnitLeg(c, -s * 0.54, bodyY + s * 0.16, s * 0.37, s * 0.78, swing + 0.16, C, false);
      this._drawKnitLeg(c, s * 0.22, bodyY + s * 0.16, s * 0.37, s * 0.78, -swing - 0.04, C, false);
    }

    const scarfY = bodyY - s * 0.34 + eatDip * 0.4;
    c.save();
    c.save();
    c.translate(s * 0.58, scarfY + s * 0.06);
    c.rotate(dog.scarfSway * 1.1);
    c.beginPath();
    c.moveTo(-s * 0.09, 0);
    c.quadraticCurveTo(s * 0.02, s * 0.45, -s * 0.02, s * 0.85);
    c.lineTo(s * 0.14, s * 0.85);
    c.quadraticCurveTo(s * 0.16, s * 0.42, s * 0.09, 0);
    c.closePath();
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    this._drawKnitTassels(c, s * 0.06, s * 0.85, s * 0.18, s * 0.22, dog.scarfSway * 0.8, C);
    c.restore();

    c.save();
    c.translate(s * 0.62, scarfY + s * 0.04);
    c.rotate(-0.55 + dog.scarfSway * 1.4);
    c.beginPath();
    c.roundRect(-s * 0.06, 0, s * 0.14, s * 0.36, s * 0.06);
    c.fillStyle = C.scarfLight;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    this._drawKnitTassels(c, s * 0.01, s * 0.35, s * 0.15, s * 0.20, dog.scarfSway, C);
    c.restore();

    c.beginPath();
    c.moveTo(s * 0.12, scarfY - s * 0.12);
    c.quadraticCurveTo(s * 0.40, scarfY + s * 0.08, s * 0.68, scarfY - s * 0.02);
    c.lineTo(s * 0.66, scarfY + s * 0.17);
    c.quadraticCurveTo(s * 0.38, scarfY + s * 0.25, s * 0.10, scarfY + s * 0.06);
    c.closePath();
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.85;
    c.stroke();
    c.beginPath();
    c.ellipse(s * 0.62, scarfY + s * 0.07, s * 0.13, s * 0.11, 0.2, 0, Math.PI * 2);
    c.fillStyle = C.scarfLight;
    c.fill();
    c.stroke();
    c.restore();

    const headX = s * 0.44 + (eatDip > 0 ? s * 0.16 : 0);
    const headY = bodyY - s * 0.82 + eatDip;
    c.save();
    c.translate(headX, headY);
    c.rotate((eatDip > 0 ? 0.45 : 0) + (isMoving ? Math.sin(dog.walkCycle * 2) * 0.03 : 0));

    c.beginPath();
    c.ellipse(0, 0, s * 0.44, s * 0.43, -0.1, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, 0, 0, s * 0.40, s * 0.38, s * 0.16, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    c.beginPath();
    c.ellipse(s * 0.36, s * 0.13, s * 0.30, s * 0.27, 0.15, 0, Math.PI * 2);
    c.fillStyle = C.whiteMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, s * 0.36, s * 0.13, s * 0.26, s * 0.22, s * 0.14, C.whiteKnit);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    c.beginPath();
    c.ellipse(s * 0.56, s * 0.01, s * 0.075, s * 0.06, 0.3, 0, Math.PI * 2);
    c.fillStyle = C.brown;
    c.fill();
    c.beginPath();
    c.moveTo(s * 0.58, s * 0.07);
    c.quadraticCurveTo(s * 0.62, s * 0.18, s * 0.56, s * 0.23);
    c.moveTo(s * 0.38, s * 0.19);
    c.quadraticCurveTo(s * 0.50, s * 0.26, s * 0.60, s * 0.20);
    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.3, s * 0.042);
    c.lineCap = 'round';
    c.stroke();

    this._drawKnitEye(c, s * 0.22, -s * 0.12, s * 0.068, C);
    if (!dog.isBlinking && dog.happyTimer <= 0) {
      c.beginPath();
      c.arc(s * 0.36, -s * 0.23, s * 0.042, 0, Math.PI * 2);
      c.fillStyle = C.eye;
      c.fill();
    }
    c.beginPath();
    c.arc(s * 0.02, -s * 0.22, s * 0.11, -Math.PI * 0.85, -Math.PI * 0.25);
    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.2, s * 0.036);
    c.stroke();

    c.save();
    c.translate(-s * 0.24, -s * 0.16);
    c.rotate(0.28 + dog.earSwing);
    c.beginPath();
    c.moveTo(0, 0);
    c.bezierCurveTo(s * 0.08, s * 0.35, -s * 0.02, s * 0.72, -s * 0.18, s * 0.74);
    c.bezierCurveTo(-s * 0.34, s * 0.74, -s * 0.28, s * 0.32, -s * 0.08, 0);
    c.closePath();
    c.fillStyle = C.blueSoft;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.moveTo(-s * 0.02, -s * 0.02);
    c.bezierCurveTo(-s * 0.18, s * 0.20, -s * 0.34, s * 0.56, -s * 0.24, s * 0.72);
    c.bezierCurveTo(-s * 0.38, s * 0.66, -s * 0.36, s * 0.26, -s * 0.12, -s * 0.04);
    c.closePath();
    c.fillStyle = C.greyMain;
    c.fill();
    c.stroke();
    c.restore();

    c.restore();
  }

  _drawDogFrontPose(c, s, C, isMoving, isSitting) {
    const dog = this.dog;
    const swing = isMoving ? Math.sin(dog.walkCycle) * 0.16 : 0;
    const strokeW = Math.max(1.3, s * 0.055);
    const bodyY = isSitting ? -s * 0.72 : -s * 0.84;

    const tailWag = Math.sin(dog.tailPhase) * 0.28;
    c.save();
    c.translate(-s * 0.52, bodyY - s * 0.36);
    c.rotate(-0.4 + tailWag);
    c.beginPath();
    c.ellipse(-s * 0.12, 0, s * 0.16, s * 0.12, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    this._drawKnitLeg(c, -s * 0.52, bodyY + s * 0.04, s * 0.32, s * 0.68, 0.22 - swing, C, true);
    this._drawKnitLeg(c, s * 0.52, bodyY + s * 0.04, s * 0.32, s * 0.68, -0.22 + swing, C, true);

    c.beginPath();
    c.ellipse(0, bodyY, s * 0.56, s * 0.52, 0, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    c.beginPath();
    c.ellipse(0, bodyY + s * 0.12, s * 0.32, s * 0.34, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    this._drawKnitMarks(c, 0, bodyY, s * 0.50, s * 0.45, s * 0.17, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    const legLiftL = isMoving ? Math.max(0, Math.sin(dog.walkCycle)) * s * 0.14 : 0;
    const legLiftR = isMoving ? Math.max(0, -Math.sin(dog.walkCycle)) * s * 0.14 : 0;
    this._drawKnitLeg(c, -s * 0.34, bodyY + s * 0.14 - legLiftL, s * 0.37, s * 0.72, 0.08, C, false);
    this._drawKnitLeg(c, s * 0.34, bodyY + s * 0.14 - legLiftR, s * 0.37, s * 0.72, -0.08, C, false);

    const scarfY = bodyY - s * 0.34;
    c.save();
    c.save();
    c.translate(s * 0.26, scarfY + s * 0.06);
    c.rotate(dog.scarfSway * 0.7);
    c.beginPath();
    c.roundRect(-s * 0.09, 0, s * 0.18, s * 0.80, s * 0.06);
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    this._drawKnitTassels(c, 0, s * 0.79, s * 0.18, s * 0.22, dog.scarfSway * 0.6, C);
    c.restore();

    c.save();
    c.translate(s * 0.34, scarfY + s * 0.02);
    c.rotate(-0.62 + dog.scarfSway);
    c.beginPath();
    c.roundRect(-s * 0.07, 0, s * 0.14, s * 0.38, s * 0.06);
    c.fillStyle = C.scarfLight;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    this._drawKnitTassels(c, 0, s * 0.37, s * 0.15, s * 0.20, dog.scarfSway, C);
    c.restore();

    c.beginPath();
    c.moveTo(-s * 0.40, scarfY - s * 0.05);
    c.quadraticCurveTo(0, scarfY + s * 0.16, s * 0.40, scarfY - s * 0.05);
    c.lineTo(s * 0.38, scarfY + s * 0.14);
    c.quadraticCurveTo(0, scarfY + s * 0.30, -s * 0.38, scarfY + s * 0.14);
    c.closePath();
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.85;
    c.stroke();
    c.beginPath();
    c.ellipse(s * 0.30, scarfY + s * 0.06, s * 0.12, s * 0.10, 0.15, 0, Math.PI * 2);
    c.fillStyle = C.scarfLight;
    c.fill();
    c.stroke();
    c.restore();

    const headY = bodyY - s * 0.78;
    c.save();
    c.translate(0, headY);
    c.rotate(Math.sin(dog.breathPhase * 0.6) * 0.025);

    for (const dir of [-1, 1]) {
      c.save();
      c.translate(dir * s * 0.42, -s * 0.16);
      c.rotate(dir * (-0.34 - dog.earSwing * 0.7));
      c.beginPath();
      c.moveTo(0, 0);
      c.bezierCurveTo(dir * s * 0.12, s * 0.30, dir * s * 0.30, s * 0.62, dir * s * 0.14, s * 0.72);
      c.bezierCurveTo(dir * -0.02 * s, s * 0.76, dir * -0.08 * s, s * 0.36, 0, 0);
      c.closePath();
      c.fillStyle = C.blueSoft;
      c.fill();
      c.strokeStyle = C.greyStroke;
      c.lineWidth = strokeW;
      c.stroke();
      c.beginPath();
      c.moveTo(0, -s * 0.02);
      c.bezierCurveTo(dir * s * 0.24, s * 0.20, dir * s * 0.38, s * 0.52, dir * s * 0.24, s * 0.68);
      c.bezierCurveTo(dir * s * 0.32, s * 0.48, dir * s * 0.16, s * 0.20, dir * -0.03 * s, s * 0.02);
      c.closePath();
      c.fillStyle = C.greyMain;
      c.fill();
      c.stroke();
      c.restore();
    }

    c.beginPath();
    c.ellipse(0, -s * 0.04, s * 0.48, s * 0.46, 0, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, 0, -s * 0.04, s * 0.42, s * 0.40, s * 0.16, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    c.beginPath();
    c.ellipse(0, s * 0.18, s * 0.38, s * 0.29, 0, 0, Math.PI * 2);
    c.fillStyle = C.whiteMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, 0, s * 0.18, s * 0.34, s * 0.25, s * 0.14, C.whiteKnit);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    this._drawKnitEye(c, -s * 0.19, -s * 0.15, s * 0.065, C);
    this._drawKnitEye(c, s * 0.19, -s * 0.15, s * 0.065, C);

    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.2, s * 0.035);
    c.lineCap = 'round';
    c.beginPath();
    c.arc(-s * 0.23, -s * 0.24, s * 0.10, -Math.PI * 0.85, -Math.PI * 0.25);
    c.stroke();
    c.beginPath();
    c.arc(s * 0.23, -s * 0.24, s * 0.10, -Math.PI * 0.75, -Math.PI * 0.15);
    c.stroke();

    c.beginPath();
    c.ellipse(0, s * 0.07, s * 0.088, s * 0.068, 0, 0, Math.PI * 2);
    c.fillStyle = C.brown;
    c.fill();
    c.beginPath();
    c.moveTo(0, s * 0.13);
    c.lineTo(0, s * 0.27);
    c.moveTo(-s * 0.22, s * 0.20);
    c.quadraticCurveTo(0, s * 0.36, s * 0.22, s * 0.20);
    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.4, s * 0.044);
    c.stroke();

    if (dog.happyTimer > 0) {
      c.fillStyle = 'rgba(235, 145, 145, 0.38)';
      c.beginPath();
      c.ellipse(-s * 0.28, s * 0.14, s * 0.08, s * 0.05, 0, 0, Math.PI * 2);
      c.ellipse(s * 0.28, s * 0.14, s * 0.08, s * 0.05, 0, 0, Math.PI * 2);
      c.fill();
    }
    c.restore();
  }

  _drawDogBackPose(c, s, C, isMoving) {
    const dog = this.dog;
    const strokeW = Math.max(1.3, s * 0.055);
    const bodyY = -s * 0.84;
    const legLiftL = isMoving ? Math.max(0, Math.sin(dog.walkCycle)) * s * 0.14 : 0;
    const legLiftR = isMoving ? Math.max(0, -Math.sin(dog.walkCycle)) * s * 0.14 : 0;

    this._drawKnitLeg(c, -s * 0.44, bodyY + s * 0.04, s * 0.30, s * 0.66, 0.12, C, true);
    this._drawKnitLeg(c, s * 0.44, bodyY + s * 0.04, s * 0.30, s * 0.66, -0.12, C, true);

    const headY = bodyY - s * 0.74;
    c.save();
    c.translate(0, headY);
    for (const dir of [-1, 1]) {
      c.save();
      c.translate(dir * s * 0.42, -s * 0.10);
      c.rotate(dir * (-0.30 - dog.earSwing * 0.6));
      c.beginPath();
      c.ellipse(dir * s * 0.08, s * 0.36, s * 0.15, s * 0.38, dir * 0.15, 0, Math.PI * 2);
      c.fillStyle = C.greyMain;
      c.fill();
      c.strokeStyle = C.greyStroke;
      c.lineWidth = strokeW;
      c.stroke();
      c.restore();
    }
    c.beginPath();
    c.ellipse(0, 0, s * 0.46, s * 0.44, 0, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.roundRect(-s * 0.34, s * 0.30, s * 0.68, s * 0.18, s * 0.08);
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    c.restore();

    c.beginPath();
    c.ellipse(0, bodyY, s * 0.56, s * 0.50, 0, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    c.beginPath();
    c.ellipse(0, bodyY - s * 0.24, s * 0.28, s * 0.24, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    this._drawKnitMarks(c, 0, bodyY, s * 0.50, s * 0.42, s * 0.17, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    this._drawKnitLeg(c, -s * 0.32, bodyY + s * 0.16 - legLiftL, s * 0.36, s * 0.70, 0.06, C, false);
    this._drawKnitLeg(c, s * 0.32, bodyY + s * 0.16 - legLiftR, s * 0.36, s * 0.70, -0.06, C, false);

    const tailWag = Math.sin(dog.tailPhase) * 0.45;
    c.save();
    c.translate(0, bodyY - s * 0.24);
    c.rotate(tailWag);
    c.beginPath();
    c.roundRect(-s * 0.09, -s * 0.36, s * 0.18, s * 0.38, s * 0.09);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.ellipse(0, -s * 0.36, s * 0.14, s * 0.12, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.stroke();
    c.restore();
  }

  _drawDogDiagFrontPose(c, s, C, isMoving, isSitting) {
    const dog = this.dog;
    const swing = isMoving ? Math.sin(dog.walkCycle) * 0.34 : 0;
    const liftA = isMoving ? Math.max(0, Math.sin(dog.walkCycle)) * s * 0.11 : 0;
    const liftB = isMoving ? Math.max(0, -Math.sin(dog.walkCycle)) * s * 0.11 : 0;
    const strokeW = Math.max(1.3, s * 0.055);
    const bodyY = isSitting ? -s * 0.74 : -s * 0.86;

    const tailWag = Math.sin(dog.tailPhase) * 0.28;
    c.save();
    c.translate(-s * 0.62, bodyY - s * 0.24);
    c.rotate(-0.62 + tailWag);
    c.beginPath();
    c.roundRect(-s * 0.30, -s * 0.09, s * 0.34, s * 0.18, s * 0.09);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.ellipse(-s * 0.30, 0, s * 0.15, s * 0.12, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.stroke();
    c.restore();

    this._drawKnitLeg(c, -s * 0.46, bodyY + s * 0.06 - liftB * 0.7, s * 0.31, s * 0.68, -swing * 0.8 + 0.18, C, true);
    this._drawKnitLeg(c, s * 0.42, bodyY + s * 0.12 - liftA * 0.7, s * 0.32, s * 0.70, swing * 0.8 - 0.10, C, true);

    c.save();
    c.beginPath();
    c.ellipse(-s * 0.04, bodyY, s * 0.66, s * 0.48, 0.10, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    c.beginPath();
    c.ellipse(-s * 0.60, bodyY - s * 0.16, s * 0.22, s * 0.24, -0.25, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.beginPath();
    c.ellipse(s * 0.34, bodyY + s * 0.12, s * 0.31, s * 0.34, 0.15, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    this._drawKnitMarks(c, -s * 0.04, bodyY, s * 0.60, s * 0.42, s * 0.17, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    this._drawKnitLeg(c, -s * 0.34, bodyY + s * 0.18 - liftA, s * 0.35, s * 0.74, swing * 0.9 + 0.12, C, false);
    this._drawKnitLeg(c, s * 0.16, bodyY + s * 0.24 - liftB, s * 0.37, s * 0.74, -swing * 0.9 - 0.04, C, false);

    const scarfY = bodyY - s * 0.34;
    c.save();
    c.save();
    c.translate(s * 0.40, scarfY + s * 0.08);
    c.rotate(dog.scarfSway * 0.9);
    c.beginPath();
    c.roundRect(-s * 0.08, 0, s * 0.17, s * 0.80, s * 0.06);
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    this._drawKnitTassels(c, 0, s * 0.79, s * 0.17, s * 0.21, dog.scarfSway * 0.7, C);
    c.restore();

    c.save();
    c.translate(s * 0.46, scarfY + s * 0.04);
    c.rotate(-0.62 + dog.scarfSway * 1.2);
    c.beginPath();
    c.roundRect(-s * 0.06, 0, s * 0.13, s * 0.36, s * 0.06);
    c.fillStyle = C.scarfLight;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    this._drawKnitTassels(c, 0, s * 0.35, s * 0.14, s * 0.19, dog.scarfSway, C);
    c.restore();

    c.beginPath();
    c.moveTo(-s * 0.14, scarfY - s * 0.09);
    c.quadraticCurveTo(s * 0.22, scarfY + s * 0.14, s * 0.56, scarfY - s * 0.03);
    c.lineTo(s * 0.54, scarfY + s * 0.16);
    c.quadraticCurveTo(s * 0.20, scarfY + s * 0.29, -s * 0.14, scarfY + s * 0.09);
    c.closePath();
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.85;
    c.stroke();
    c.beginPath();
    c.ellipse(s * 0.44, scarfY + s * 0.08, s * 0.12, s * 0.10, 0.2, 0, Math.PI * 2);
    c.fillStyle = C.scarfLight;
    c.fill();
    c.stroke();
    c.restore();

    const headX = s * 0.24;
    const headY = bodyY - s * 0.80;
    c.save();
    c.translate(headX, headY);
    c.rotate(isMoving ? Math.sin(dog.walkCycle * 2) * 0.035 : 0);

    c.save();
    c.translate(s * 0.34, -s * 0.18);
    c.rotate(-0.28 - dog.earSwing * 0.6);
    c.beginPath();
    c.ellipse(s * 0.12, s * 0.32, s * 0.14, s * 0.34, -0.18, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    c.beginPath();
    c.ellipse(0, -s * 0.02, s * 0.46, s * 0.45, 0.04, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, 0, -s * 0.02, s * 0.41, s * 0.39, s * 0.16, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    c.beginPath();
    c.ellipse(s * 0.20, s * 0.17, s * 0.34, s * 0.28, 0.10, 0, Math.PI * 2);
    c.fillStyle = C.whiteMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, s * 0.20, s * 0.17, s * 0.30, s * 0.24, s * 0.14, C.whiteKnit);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    this._drawKnitEye(c, s * 0.04, -s * 0.13, s * 0.066, C);
    this._drawKnitEye(c, s * 0.32, -s * 0.15, s * 0.056, C);
    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.2, s * 0.035);
    c.lineCap = 'round';
    c.beginPath();
    c.arc(-s * 0.02, -s * 0.23, s * 0.10, -Math.PI * 0.85, -Math.PI * 0.25);
    c.stroke();
    c.beginPath();
    c.arc(s * 0.31, -s * 0.24, s * 0.08, -Math.PI * 0.78, -Math.PI * 0.20);
    c.stroke();

    c.beginPath();
    c.ellipse(s * 0.30, s * 0.05, s * 0.082, s * 0.064, 0.15, 0, Math.PI * 2);
    c.fillStyle = C.brown;
    c.fill();
    c.beginPath();
    c.moveTo(s * 0.30, s * 0.11);
    c.quadraticCurveTo(s * 0.32, s * 0.21, s * 0.29, s * 0.25);
    c.moveTo(s * 0.10, s * 0.19);
    c.quadraticCurveTo(s * 0.29, s * 0.33, s * 0.44, s * 0.18);
    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.3, s * 0.043);
    c.stroke();

    c.save();
    c.translate(-s * 0.32, -s * 0.16);
    c.rotate(0.32 + dog.earSwing);
    c.beginPath();
    c.moveTo(0, 0);
    c.bezierCurveTo(s * 0.06, s * 0.34, -s * 0.06, s * 0.72, -s * 0.22, s * 0.74);
    c.bezierCurveTo(-s * 0.36, s * 0.72, -s * 0.30, s * 0.32, -s * 0.10, 0);
    c.closePath();
    c.fillStyle = C.blueSoft;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.moveTo(-s * 0.02, -s * 0.02);
    c.bezierCurveTo(-s * 0.20, s * 0.20, -s * 0.36, s * 0.56, -s * 0.26, s * 0.72);
    c.bezierCurveTo(-s * 0.40, s * 0.64, -s * 0.38, s * 0.26, -s * 0.14, -s * 0.04);
    c.closePath();
    c.fillStyle = C.greyMain;
    c.fill();
    c.stroke();
    c.restore();

    c.restore();
  }

  _drawDogDiagBackPose(c, s, C, isMoving) {
    const dog = this.dog;
    const swing = isMoving ? Math.sin(dog.walkCycle) * 0.34 : 0;
    const liftA = isMoving ? Math.max(0, Math.sin(dog.walkCycle)) * s * 0.11 : 0;
    const liftB = isMoving ? Math.max(0, -Math.sin(dog.walkCycle)) * s * 0.11 : 0;
    const strokeW = Math.max(1.3, s * 0.055);
    const bodyY = -s * 0.86;

    this._drawKnitLeg(c, s * 0.34, bodyY + s * 0.02 - liftB * 0.7, s * 0.30, s * 0.66, -swing * 0.8 - 0.12, C, true);
    this._drawKnitLeg(c, s * 0.12, bodyY + s * 0.10 - liftA * 0.7, s * 0.32, s * 0.68, swing * 0.8 - 0.04, C, true);

    const headX = s * 0.28;
    const headY = bodyY - s * 0.78;
    c.save();
    c.translate(headX, headY);
    c.rotate(isMoving ? Math.sin(dog.walkCycle * 2) * 0.03 : 0);

    c.beginPath();
    c.ellipse(s * 0.34, s * 0.10, s * 0.18, s * 0.20, 0.1, 0, Math.PI * 2);
    c.fillStyle = C.whiteMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    c.save();
    c.translate(s * 0.24, -s * 0.14);
    c.rotate(-0.24 - dog.earSwing * 0.5);
    c.beginPath();
    c.ellipse(s * 0.10, s * 0.32, s * 0.13, s * 0.34, -0.14, 0, Math.PI * 2);
    c.fillStyle = C.greyDark;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    c.beginPath();
    c.ellipse(0, 0, s * 0.44, s * 0.43, -0.06, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    this._drawKnitMarks(c, 0, 0, s * 0.39, s * 0.37, s * 0.16, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();

    c.save();
    c.translate(-s * 0.26, -s * 0.12);
    c.rotate(0.28 + dog.earSwing);
    c.beginPath();
    c.ellipse(-s * 0.08, s * 0.34, s * 0.16, s * 0.37, 0.14, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    c.beginPath();
    c.moveTo(-s * 0.30, s * 0.30);
    c.quadraticCurveTo(0, s * 0.44, s * 0.34, s * 0.30);
    c.lineTo(s * 0.32, s * 0.46);
    c.quadraticCurveTo(0, s * 0.58, -s * 0.30, s * 0.46);
    c.closePath();
    c.fillStyle = C.scarfMain;
    c.fill();
    c.strokeStyle = C.scarfDark;
    c.lineWidth = strokeW * 0.8;
    c.stroke();
    c.restore();

    c.save();
    c.beginPath();
    c.ellipse(-s * 0.04, bodyY, s * 0.65, s * 0.48, -0.12, 0, Math.PI * 2);
    c.fillStyle = C.greyMain;
    c.fill();
    c.save();
    c.clip();
    c.beginPath();
    c.ellipse(-s * 0.34, bodyY - s * 0.12, s * 0.30, s * 0.28, -0.2, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    this._drawKnitMarks(c, -s * 0.04, bodyY, s * 0.58, s * 0.42, s * 0.17, C.knitMark);
    c.restore();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.restore();

    this._drawKnitLeg(c, -s * 0.46, bodyY + s * 0.14 - liftA, s * 0.35, s * 0.72, swing * 0.85 + 0.14, C, false);
    this._drawKnitLeg(c, -s * 0.14, bodyY + s * 0.22 - liftB, s * 0.36, s * 0.72, -swing * 0.85 + 0.04, C, false);

    const tailWag = Math.sin(dog.tailPhase) * 0.36;
    c.save();
    c.translate(-s * 0.36, bodyY - s * 0.18);
    c.rotate(-0.45 + tailWag);
    c.beginPath();
    c.roundRect(-s * 0.12, -s * 0.34, s * 0.20, s * 0.38, s * 0.10);
    c.fillStyle = C.greyMain;
    c.fill();
    c.strokeStyle = C.greyStroke;
    c.lineWidth = strokeW;
    c.stroke();
    c.beginPath();
    c.ellipse(-s * 0.02, -s * 0.34, s * 0.15, s * 0.12, 0, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    c.stroke();
    c.restore();
  }

  // =========================================================================
  // Props, Fruits, Fallen Seeds & Trees
  // =========================================================================
  _drawDoghouse(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.18)';
    c.beginPath();
    c.ellipse(6, 12, 102, 34, 0, 0, Math.PI * 2);
    c.fill();

    c.fillStyle = '#e7c99f';
    c.strokeStyle = '#9c7852';
    c.lineWidth = 2.4;
    c.beginPath();
    c.roundRect(-78, -96, 156, 104, 8);
    c.fill();
    c.stroke();
    c.fillStyle = '#d4b183';
    c.beginPath();
    c.roundRect(44, -96, 34, 104, [0, 8, 8, 0]);
    c.fill();
    c.stroke();

    c.strokeStyle = 'rgba(156, 120, 82, 0.35)';
    c.lineWidth = 1.5;
    for (let py = -72; py <= -12; py += 20) {
      c.beginPath();
      c.moveTo(-76, py);
      c.lineTo(44, py);
      c.stroke();
    }

    c.fillStyle = '#47362b';
    c.beginPath();
    c.moveTo(-36, 8);
    c.lineTo(-36, -42);
    c.arc(0, -42, 36, Math.PI, 0);
    c.lineTo(36, 8);
    c.closePath();
    c.fill();
    c.fillStyle = '#6f5542';
    c.beginPath();
    c.ellipse(0, 6, 32, 8, 0, 0, Math.PI * 2);
    c.fill();

    c.fillStyle = '#5c7c93';
    c.strokeStyle = '#3f5a6e';
    c.lineWidth = 2.6;
    c.beginPath();
    c.moveTo(-98, -86);
    c.lineTo(-6, -158);
    c.lineTo(94, -86);
    c.lineTo(74, -76);
    c.lineTo(-6, -134);
    c.lineTo(-82, -76);
    c.closePath();
    c.fill();
    c.stroke();

    c.fillStyle = '#f2dec0';
    c.beginPath();
    c.moveTo(-74, -84);
    c.lineTo(-6, -138);
    c.lineTo(44, -84);
    c.closePath();
    c.fill();

    c.fillStyle = '#fff9ee';
    c.strokeStyle = '#9c7852';
    c.lineWidth = 1.6;
    c.beginPath();
    c.roundRect(-27, -107, 54, 18, 9);
    c.fill();
    c.stroke();
    c.fillStyle = '#5d422d';
    c.font = '700 11px system-ui, "PingFang SC", sans-serif';
    c.textAlign = 'center';
    c.textBaseline = 'middle';
    c.fillText('大饼家', 0, -98);
    c.restore();
  }

  _drawCushion(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.14)';
    c.beginPath();
    c.ellipse(0, 6, 62, 27, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#7b9db0';
    c.strokeStyle = '#527085';
    c.lineWidth = 2;
    c.beginPath();
    c.ellipse(0, -2, 56, 24, 0, 0, Math.PI * 2);
    c.fill();
    c.stroke();
    c.fillStyle = '#f9f6ef';
    c.beginPath();
    c.ellipse(0, -4, 42, 17, 0, 0, Math.PI * 2);
    c.fill();
    c.restore();
  }

  _drawFoodDish(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.15)';
    c.beginPath();
    c.ellipse(0, 5, 42, 16, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#c89b6e';
    c.strokeStyle = '#8b6543';
    c.lineWidth = 1.6;
    c.beginPath();
    c.roundRect(-36, -12, 72, 18, 6);
    c.fill();
    c.stroke();
    c.fillStyle = '#5c7c93';
    c.beginPath();
    c.ellipse(-16, -10, 15, 7, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#8c6249';
    for (let i = -1; i <= 1; i++) {
      c.beginPath();
      c.arc(-16 + i * 4.5, -11 + (i % 2) * 1.5, 3, 0, Math.PI * 2);
      c.fill();
    }
    c.fillStyle = '#5c7c93';
    c.beginPath();
    c.ellipse(16, -10, 15, 7, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#9dd8e6';
    c.beginPath();
    c.ellipse(16, -10, 11.5, 4.8, 0, 0, Math.PI * 2);
    c.fill();
    c.restore();
  }

  _drawSideTable(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.16)';
    c.beginPath();
    c.ellipse(4, 6, 56, 24, 0, 0, Math.PI * 2);
    c.fill();
    c.strokeStyle = '#b96d3c';
    c.lineWidth = 7;
    c.lineCap = 'round';
    for (const [lx, ly] of [[-34, -8], [34, -8], [0, 12]]) {
      c.beginPath();
      c.moveTo(lx, ly - 44);
      c.lineTo(lx, ly);
      c.stroke();
    }
    c.fillStyle = '#b66837';
    c.beginPath();
    c.ellipse(0, -42, 54, 24, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#d3834c';
    c.beginPath();
    c.ellipse(0, -47, 54, 24, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = 'rgba(246, 250, 252, 0.88)';
    c.beginPath();
    c.ellipse(0, -47, 46, 19.5, 0, 0, Math.PI * 2);
    c.fill();
    c.save();
    c.clip();
    c.strokeStyle = 'rgba(170, 140, 110, 0.28)';
    c.lineWidth = 1.2;
    for (let rx = -55; rx <= 55; rx += 7) {
      c.beginPath();
      c.moveTo(rx - 14, -70);
      c.lineTo(rx + 14, -20);
      c.stroke();
    }
    c.restore();
    c.restore();
  }

  _drawToyBasket(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.15)';
    c.beginPath();
    c.ellipse(0, 4, 30, 13, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#f7ebd4';
    c.strokeStyle = '#b59a74';
    c.lineWidth = 1.5;
    c.beginPath();
    c.roundRect(-14, -32, 22, 9, 4);
    c.fill();
    c.stroke();
    c.fillStyle = '#d4a36a';
    c.strokeStyle = '#996d3c';
    c.lineWidth = 1.8;
    c.beginPath();
    c.moveTo(-26, -20);
    c.lineTo(-20, 4);
    c.quadraticCurveTo(0, 12, 20, 4);
    c.lineTo(26, -20);
    c.closePath();
    c.fill();
    c.stroke();
    c.beginPath();
    c.ellipse(0, -20, 26, 9, 0, 0, Math.PI * 2);
    c.fillStyle = '#b88750';
    c.fill();
    c.stroke();
    c.restore();
  }

  _drawGardenBench(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.16)';
    c.beginPath();
    c.ellipse(0, 8, 72, 20, 0, 0, Math.PI * 2);
    c.fill();
    c.strokeStyle = '#485b54';
    c.lineWidth = 5;
    c.lineCap = 'round';
    for (const lx of [-50, 50]) {
      c.beginPath();
      c.moveTo(lx, -44);
      c.lineTo(lx, 6);
      c.stroke();
    }
    c.fillStyle = '#d8a672';
    c.strokeStyle = '#8e653d';
    c.lineWidth = 1.8;
    c.beginPath();
    c.roundRect(-64, -50, 128, 16, 4);
    c.fill();
    c.stroke();
    c.fillStyle = '#e5b886';
    c.beginPath();
    c.roundRect(-68, -26, 136, 16, 4);
    c.fill();
    c.stroke();
    c.restore();
  }

  _drawBirdbath(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.16)';
    c.beginPath();
    c.ellipse(0, 6, 32, 13, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#d7dad4';
    c.strokeStyle = '#8f9891';
    c.lineWidth = 1.8;
    c.beginPath();
    c.roundRect(-10, -44, 20, 48, 6);
    c.fill();
    c.stroke();
    c.beginPath();
    c.ellipse(0, 2, 22, 9, 0, 0, Math.PI * 2);
    c.fill();
    c.stroke();
    c.beginPath();
    c.ellipse(0, -44, 34, 14, 0, 0, Math.PI * 2);
    c.fill();
    c.stroke();
    c.fillStyle = '#a3d9e6';
    c.beginPath();
    c.ellipse(0, -45, 27, 10, 0, 0, Math.PI * 2);
    c.fill();
    c.restore();
  }

  _drawFencePost(c, x, y) {
    const sc = depthScale(y);
    c.save();
    c.translate(x, y);
    c.scale(sc, sc);
    c.fillStyle = 'rgba(32, 68, 52, 0.12)';
    c.beginPath();
    c.ellipse(0, 3, 14, 6, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#f2eadc';
    c.strokeStyle = '#b4a58c';
    c.lineWidth = 1.6;
    c.beginPath();
    c.moveTo(-9, 2);
    c.lineTo(-9, -46);
    c.lineTo(0, -56);
    c.lineTo(9, -46);
    c.lineTo(9, 2);
    c.closePath();
    c.fill();
    c.stroke();
    c.restore();
  }

  _drawBirdEntity(c, timeSec) {
    const bird = this.bird;
    const sc = depthScale(bird.y);
    const bx = bird.x;
    const by = bird.y - bird.z * sc;
    const hop = bird.state === 'hop' ? Math.abs(Math.sin(timeSec * 6)) * 6 : 0;
    const sh = clamp01(1 - bird.z / 220);
    c.save();
    c.fillStyle = `rgba(28, 64, 48, ${(0.18 * sh).toFixed(3)})`;
    c.beginPath();
    c.ellipse(bird.x, bird.y + 2, 12 * sc * sh, 4 * sc * sh, 0, 0, Math.PI * 2);
    c.fill();
    c.restore();

    c.save();
    c.translate(bx, by - hop);
    c.scale(bird.flip * sc * 0.9, sc * 0.9);
    c.fillStyle = '#7ba6ad';
    c.beginPath();
    c.ellipse(0, -10, 14, 10, -0.1, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#ffe9bd';
    c.beginPath();
    c.ellipse(3, -8, 9, 7, 0, 0, Math.PI * 2);
    c.fill();
    c.save();
    c.translate(-2, -12);
    c.rotate(bird.state === 'fly' ? Math.sin(timeSec * 22) * 0.85 : -0.1);
    c.fillStyle = '#56788a';
    c.beginPath();
    c.ellipse(-6, -2, 11, 5, -0.2, 0, Math.PI * 2);
    c.fill();
    c.restore();
    c.fillStyle = '#e79676';
    c.beginPath();
    c.moveTo(12, -12);
    c.lineTo(20, -10);
    c.lineTo(12, -7);
    c.closePath();
    c.fill();
    c.fillStyle = '#253136';
    c.beginPath();
    c.arc(8, -13, 2.2, 0, Math.PI * 2);
    c.fill();
    c.restore();
  }

  _drawFruitShape(c, x, y, r, color, highlight, shape) {
    c.save();
    c.translate(x, y);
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
      c.moveTo(0, -r * 1.35);
      c.lineTo(0, -r * 0.85);
      c.stroke();
      c.fillStyle = color;
      c.beginPath();
      c.moveTo(0, -r * 0.95);
      c.bezierCurveTo(r * 0.58, -r * 0.9, r * 0.62, -r * 0.22, r * 0.95, r * 0.25);
      c.bezierCurveTo(r * 1.08, r * 0.9, r * 0.48, r * 1.18, 0, r * 1.15);
      c.bezierCurveTo(-r * 0.48, r * 1.18, -r * 1.08, r * 0.9, -r * 0.95, r * 0.25);
      c.bezierCurveTo(-r * 0.62, -r * 0.22, -r * 0.58, -r * 0.9, 0, -r * 0.95);
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.58)';
      c.beginPath();
      c.ellipse(-r * 0.3, r * 0.08, r * 0.2, r * 0.26, 0, 0, Math.PI * 2);
      c.fill();
    } else if (shape === 'peach') {
      c.fillStyle = '#2da165';
      c.beginPath();
      c.ellipse(r * 0.42, -r * 0.98, r * 0.36, r * 0.24, -0.3, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = color;
      c.beginPath();
      c.moveTo(0, r * 1.1);
      c.bezierCurveTo(r * 1.15, r * 0.5, r * 1.1, -r * 0.78, r * 0.35, -r * 0.88);
      c.bezierCurveTo(r * 0.1, -r * 0.9, 0, -r * 0.68, 0, -r * 0.68);
      c.bezierCurveTo(0, -r * 0.68, -r * 0.1, -r * 0.9, -r * 0.35, -r * 0.88);
      c.bezierCurveTo(-r * 1.1, -r * 0.78, -r * 1.15, r * 0.5, 0, r * 1.1);
      c.fill();
      c.fillStyle = rgbaOf(highlight, 0.55);
      c.beginPath();
      c.ellipse(-r * 0.36, -r * 0.26, r * 0.26, r * 0.20, -0.3, 0, Math.PI * 2);
      c.fill();
    } else if (shape === 'star') {
      c.fillStyle = color;
      c.beginPath();
      for (let i = 0; i < 10; i++) {
        const a = -Math.PI / 2 + (i * Math.PI) / 5;
        const rad = i % 2 === 0 ? r * 1.2 : r * 0.54;
        if (i === 0) c.moveTo(Math.cos(a) * rad, Math.sin(a) * rad);
        else c.lineTo(Math.cos(a) * rad, Math.sin(a) * rad);
      }
      c.closePath();
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.72)';
      c.beginPath();
      c.arc(-r * 0.18, -r * 0.2, r * 0.24, 0, Math.PI * 2);
      c.fill();
    } else {
      c.strokeStyle = '#6c4d35';
      c.lineWidth = Math.max(1.5, r * 0.16);
      c.lineCap = 'round';
      c.beginPath();
      c.moveTo(0, -r * 1.3);
      c.lineTo(0, -r * 0.7);
      c.stroke();
      c.fillStyle = '#2aa468';
      c.beginPath();
      c.ellipse(r * 0.36, -r * 1.0, r * 0.32, r * 0.20, -0.25, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = color;
      c.beginPath();
      c.arc(0, 0, r, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = 'rgba(255,255,255,0.56)';
      c.beginPath();
      c.ellipse(-r * 0.3, -r * 0.3, r * 0.24, r * 0.18, -0.35, 0, Math.PI * 2);
      c.fill();
    }
    c.restore();
  }

  _drawFallenSeed(c, f, timeSec) {
    const sp = DABING_TREE_KINDS.find((k) => k.id === f.speciesId) || DABING_TREE_KINDS[0];
    const sc = depthScale(f.groundY);
    const r = 11 * sc;
    c.save();
    c.fillStyle = 'rgba(22, 56, 48, 0.18)';
    c.beginPath();
    c.ellipse(f.groundX, f.groundY + r * 0.7, r * 1.25, r * 0.36, 0, 0, Math.PI * 2);
    c.fill();

    const ringR = r * 1.55;
    c.strokeStyle = 'rgba(22, 56, 48, 0.18)';
    c.lineWidth = 3;
    c.beginPath();
    c.arc(f.groundX, f.groundY, ringR, 0, Math.PI * 2);
    c.stroke();
    const prog = clamp01(f.sproutEnergy / Math.max(1, this.rules.sproutEnergyCost));
    if (prog > 0.01) {
      c.strokeStyle = '#10b981';
      c.lineCap = 'round';
      c.beginPath();
      c.arc(f.groundX, f.groundY, ringR, -Math.PI / 2, -Math.PI / 2 + prog * Math.PI * 2);
      c.stroke();
    }
    this._drawFruitShape(c, f.groundX, f.groundY, r, sp.fruitColor, sp.fruitHighlight, sp.fruitShape);

    if (f.sproutEnergy > 0) {
      const pulse = 0.8 + 0.2 * Math.sin(timeSec * 3.2 + f.id);
      c.save();
      c.translate(f.groundX, f.groundY - r * 0.9);
      c.fillStyle = '#22c55e';
      c.rotate(-0.38);
      c.beginPath();
      c.ellipse(-r * 0.24 * pulse, -r * 0.12, r * 0.26 * pulse, r * 0.14, 0, 0, Math.PI * 2);
      c.fill();
      c.rotate(0.76);
      c.beginPath();
      c.ellipse(r * 0.24 * pulse, -r * 0.12, r * 0.26 * pulse, r * 0.14, 0, 0, Math.PI * 2);
      c.fill();
      c.restore();
    }
    c.fillStyle = '#264d3e';
    c.font = '600 10.5px system-ui, sans-serif';
    c.textAlign = 'center';
    c.fillText(`${f.sproutEnergy}/${this.rules.sproutEnergyCost}`, f.groundX, f.groundY + ringR + 12);
    c.restore();

    this.seedHitTargets.push({ fruit: f, wx: f.groundX, wy: f.groundY, r: ringR + 8 });
  }

  _drawWorldTree(c, tree, timeSec) {
    const sp = DABING_TREE_KINDS.find((k) => k.id === tree.speciesId) || DABING_TREE_KINDS[0];
    const pos = this._getTreePos(tree);
    const model = this._getTreeModel(tree);
    const shape = model.shape;
    const sc = depthScale(pos.wy) * pos.scale;
    const visualE = 24 + Math.min(300, model.displayE) * (276 / 300);
    const growthOverall = clamp01(visualE / 300);
    const treeZoom = 1.30 - smoothstep(0.05, 0.85, growthOverall) * 0.34;
    const baseWind = meadowWind(timeSec, pos.wx / WORLD_W) + model.sway * 2.2;
    const treeLocalScale = treeZoom * 1.48;
    const ptBuf = [0, 0, 0];

    c.save();
    c.translate(pos.wx, pos.wy);
    c.scale(sc, sc);

    c.fillStyle = 'rgba(26, 62, 48, 0.16)';
    c.beginPath();
    c.ellipse(0, pos.potted ? 22 : 8, pos.potted ? 112 : 122, pos.potted ? 34 : 36, 0, 0, Math.PI * 2);
    c.fill();

    if (pos.potted) {
      c.save();
      c.translate(0, -68);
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
      const rimGrad = c.createLinearGradient(-98, -14, 98, 12);
      rimGrad.addColorStop(0, '#fff7e8');
      rimGrad.addColorStop(1, '#e8c79e');
      c.fillStyle = rimGrad;
      c.beginPath();
      c.roundRect(-98, -14, 196, 26, 13);
      c.fill();
      c.fillStyle = '#5a3f2d';
      c.beginPath();
      c.arc(-26, 44, 4.5, 0, Math.PI * 2);
      c.arc(26, 44, 4.5, 0, Math.PI * 2);
      c.fill();
      c.strokeStyle = '#5a3f2d';
      c.lineWidth = 3.5;
      c.lineCap = 'round';
      c.beginPath();
      c.moveTo(-10, 49);
      c.quadraticCurveTo(0, 60, 10, 49);
      c.stroke();
      c.fillStyle = 'rgba(244, 152, 126, 0.45)';
      c.beginPath();
      c.ellipse(-42, 51, 9, 5.5, 0, 0, Math.PI * 2);
      c.ellipse(42, 51, 9, 5.5, 0, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = '#7e593e';
      c.beginPath();
      c.ellipse(0, -10, 78, 13, 0, 0, Math.PI * 2);
      c.fill();
      c.restore();
    } else {
      c.fillStyle = '#b98b5b';
      c.strokeStyle = '#86603b';
      c.lineWidth = 2.5;
      c.beginPath();
      c.ellipse(0, 2, 62, 23, 0, 0, Math.PI * 2);
      c.fill();
      c.stroke();
      c.fillStyle = '#7b583d';
      c.beginPath();
      c.ellipse(0, 0, 50, 17, 0, 0, Math.PI * 2);
      c.fill();
    }

    const rootY = pos.potted ? -78 : -2;
    c.save();
    c.translate(0, rootY);
    c.scale(treeLocalScale, treeLocalScale);

    let canopyMinX = -40;
    let canopyMaxX = 40;
    let canopyMinY = -200;
    for (let i = 0; i < shape.branches.length; i++) {
      const b = shape.branches[i];
      const lb = shape.liveBranches[i];
      const g = smoothstep(b.birthE, b.birthE + b.growSpan, visualE);
      if (g <= 0.005) {
        lb.g = 0;
        continue;
      }
      let sx = b.x0;
      let sy = b.y0;
      let pAngleShift = 0;
      if (b.parentIdx >= 0) {
        const pb = shape.liveBranches[b.parentIdx];
        if (pb.g <= 0.005 || pb.g < b.parentT * 0.9) {
          lb.g = 0;
          continue;
        }
        evalQuad(pb.x0, pb.y0, pb.cx, pb.cy, pb.x1, pb.y1, clamp01(b.parentT / Math.max(0.01, pb.g)), ptBuf);
        sx = ptBuf[0];
        sy = ptBuf[1];
        pAngleShift = pb.sway;
      }
      const sway = pAngleShift + baseWind * b.swayAmp * (0.4 + 0.6 * g) + Math.sin(timeSec * 1.6 + b.swayPhase) * 0.012 * b.depth;
      const dxC = (b.cx - b.x0) * g;
      const dyC = (b.cy - b.y0) * g;
      const dx1 = (b.x1 - b.x0) * g;
      const dy1 = (b.y1 - b.y0) * g;
      const cosS = Math.cos(sway);
      const sinS = Math.sin(sway);
      const maturityBoost = 0.55 + 0.55 * smoothstep(0, 220, visualE);

      lb.x0 = sx;
      lb.y0 = sy;
      lb.cx = sx + dxC * cosS - dyC * sinS;
      lb.cy = sy + dxC * sinS + dyC * cosS;
      lb.x1 = sx + dx1 * cosS - dy1 * sinS;
      lb.y1 = sy + dx1 * sinS + dy1 * cosS;
      lb.r0 = b.r0 * g * maturityBoost;
      lb.r1 = b.r1 * g * maturityBoost;
      lb.g = g;
      lb.sway = sway;
      lb.depth = b.depth;
      if (lb.depth >= 1) {
        if (lb.x1 < canopyMinX) canopyMinX = lb.x1;
        if (lb.x1 > canopyMaxX) canopyMaxX = lb.x1;
        if (lb.y1 < canopyMinY) canopyMinY = lb.y1;
      }
    }

    const drawLeaves = (layer) => {
      const base = layer === 0 ? '#19724e' : layer === 1 ? '#28a16b' : '#52c284';
      const fill = blendHex(base, sp.leafTint, layer === 1 ? 0.35 : 0.22);
      for (const lf of shape.leaves) {
        if (lf.layer !== layer) continue;
        const lb = shape.liveBranches[lf.branchIdx];
        if (!lb || lb.g <= 0.005) continue;
        const unfurl = smoothstep(lf.birthE, lf.birthE + 10, visualE);
        if (unfurl <= 0.03) continue;
        let alpha = 1;
        if (lf.earlySprout) {
          alpha = 1 - smoothstep(85, 145, visualE);
          if (alpha <= 0.02) continue;
        }
        evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, lf.t, ptBuf);
        const ang = ptBuf[2] + lf.angleOffset + Math.sin(timeSec * 2.6 + lf.birthE) * 0.06 * Math.abs(baseWind + 0.3);
        const sz = lf.size * unfurl;
        c.save();
        c.translate(ptBuf[0], ptBuf[1]);
        c.rotate(ang);
        if (!lf.earlySprout) c.scale(shape.profile.leafLength, shape.profile.leafWidth);
        c.globalAlpha *= alpha;
        c.fillStyle = fill;
        c.beginPath();
        c.moveTo(0, 0);
        c.bezierCurveTo(sz * 0.38, -sz * 0.52, sz * 1.05, -sz * 0.36, sz * 1.42, 0);
        c.bezierCurveTo(sz * 1.05, sz * 0.36, sz * 0.38, sz * 0.52, 0, 0);
        c.fill();
        c.restore();
      }
    };

    drawLeaves(0);
    const woodBlend = smoothstep(28, 118, visualE);
    for (const lb of shape.liveBranches) {
      if (lb.g <= 0.005) continue;
      const steps = 6;
      const lx = [];
      const ly = [];
      const rx = [];
      const ry = [];
      for (let s = 0; s <= steps; s++) {
        const t = s / steps;
        evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, t, ptBuf);
        const r = lb.r0 + (lb.r1 - lb.r0) * t;
        const nx = -Math.sin(ptBuf[2]);
        const ny = Math.cos(ptBuf[2]);
        lx.push(ptBuf[0] + nx * r);
        ly.push(ptBuf[1] + ny * r);
        rx.push(ptBuf[0] - nx * r);
        ry.push(ptBuf[1] - ny * r);
      }
      const bf = lb.depth === 0 ? woodBlend : woodBlend * 0.72;
      c.fillStyle = `rgb(${Math.round(61 + 57 * bf)},${Math.round(156 - 74 * bf)},${Math.round(104 - 47 * bf)})`;
      c.beginPath();
      c.moveTo(lx[0], ly[0]);
      for (let i = 1; i <= steps; i++) c.lineTo(lx[i], ly[i]);
      for (let i = steps; i >= 0; i--) c.lineTo(rx[i], ry[i]);
      c.closePath();
      c.fill();
    }
    drawLeaves(1);
    drawLeaves(2);

    const petalAlt = blendHex(sp.petalColor, '#ffffff', 0.45);
    for (const fl of shape.blossoms) {
      const lb = shape.liveBranches[fl.branchIdx];
      if (!lb || lb.g <= 0.005) continue;
      const bloom = smoothstep(fl.birthE, fl.birthE + 22, visualE);
      if (bloom <= 0.02) continue;
      const fade = 1 - smoothstep(255, 298, visualE) * shape.profile.flowerFade;
      evalQuad(lb.x0, lb.y0, lb.cx, lb.cy, lb.x1, lb.y1, fl.t, ptBuf);
      const r = fl.size * bloom * shape.profile.flowerSize;
      c.save();
      c.translate(ptBuf[0] + fl.offsetX, ptBuf[1] + fl.offsetY);
      c.rotate(fl.rot + lb.sway * 2);
      c.globalAlpha *= fade;
      c.fillStyle = fl.secondaryTint ? petalAlt : sp.petalColor;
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

    const canopySpanX = Math.max(115, (canopyMaxX - canopyMinX) * 0.55);
    const canopyTopY = Math.min(-175, canopyMinY);
    const ripeFruits = this.orchardFruits.filter((f) => f.treeId === tree.id && f.state === 'RIPE');
    for (const f of ripeFruits) {
      const lx = f.branchX * canopySpanX * 1.65 + baseWind * 12;
      const ly = f.branchY * Math.abs(canopyTopY) * 1.1 - 10;
      const fr = 13;
      const pulse = 0.5 + 0.5 * Math.sin(timeSec * 2.6 + f.branchSlot * 1.4);
      c.fillStyle = rgbaOf(sp.fruitHighlight, 0.24 + 0.16 * pulse);
      c.beginPath();
      c.arc(lx, ly, fr * (1.48 + 0.15 * pulse), 0, Math.PI * 2);
      c.fill();
      this._drawFruitShape(c, lx, ly, fr, sp.fruitColor, sp.fruitHighlight, sp.fruitShape);

      const wx = pos.wx + lx * treeLocalScale * sc;
      const wy = pos.wy + (rootY + ly * treeLocalScale) * sc;
      this.fruitHitTargets.push({ fruit: f, tree, wx, wy, r: 24, sp });
    }

    c.restore();

    const tag = `${sp.emoji} ${sp.name.slice(0, 4)} Lv.${this._treeStage(tree.energy, tree)}`;
    c.font = '600 14px system-ui, "PingFang SC", sans-serif';
    const tw = c.measureText(tag).width;
    const pw = tw + 18;
    const ph = 24;
    const py = pos.potted ? 22 : 16;
    c.fillStyle = 'rgba(255, 253, 246, 0.86)';
    c.strokeStyle = 'rgba(22, 56, 48, 0.16)';
    c.lineWidth = 1.4;
    c.beginPath();
    c.roundRect(-pw * 0.5, py, pw, ph, 12);
    c.fill();
    c.stroke();
    c.fillStyle = '#2d5142';
    c.textAlign = 'center';
    c.textBaseline = 'middle';
    c.fillText(tag, 0, py + ph * 0.5 + 0.5);

    c.restore();
  }

  _drawParallaxBackdrop(c, timeSec) {
    const viewW = this.viewW;
    const viewH = this.viewH;
    const cam = this.cam;
    const sky = c.createLinearGradient(0, 0, 0, viewH * 0.62);
    sky.addColorStop(0, '#dff2ea');
    sky.addColorStop(1, '#f7fbf4');
    c.fillStyle = sky;
    c.fillRect(0, 0, viewW, viewH);

    const sunX = viewW * 0.82 - (cam.x - WORLD_W * 0.5) * 0.08;
    const sunY = viewH * 0.18;
    const sunG = c.createRadialGradient(sunX, sunY, 8, sunX, sunY, 210);
    sunG.addColorStop(0, 'rgba(255, 244, 198, 0.55)');
    sunG.addColorStop(1, 'rgba(255, 244, 198, 0)');
    c.fillStyle = sunG;
    c.beginPath();
    c.arc(sunX, sunY, 210, 0, Math.PI * 2);
    c.fill();

    c.fillStyle = 'rgba(255, 255, 255, 0.72)';
    const cloudShift = -cam.x * 0.16 + Math.sin(timeSec * 0.12) * 18;
    const drawCloud = (cx, cy, r) => {
      c.beginPath();
      c.arc(cx, cy, r, 0, Math.PI * 2);
      c.arc(cx - r * 0.85, cy + r * 0.2, r * 0.7, 0, Math.PI * 2);
      c.arc(cx + r * 0.9, cy + r * 0.18, r * 0.75, 0, Math.PI * 2);
      c.fill();
    };
    drawCloud(260 + cloudShift, viewH * 0.17, 34);
    drawCloud(680 + cloudShift, viewH * 0.13, 28);
    drawCloud(1080 + cloudShift, viewH * 0.19, 36);

    const fenceScreenY = this._worldToScreen(cam.x, 420).y;
    const pFar = -cam.x * 0.25;
    c.fillStyle = '#cbe0d2';
    c.beginPath();
    c.moveTo(0, viewH);
    for (let sx = -100; sx <= viewW + 200; sx += 180) {
      const wx = sx - pFar;
      c.lineTo(sx, fenceScreenY - (68 + Math.sin(wx * 0.0042) * 32 + Math.cos(wx * 0.009) * 16));
    }
    c.lineTo(viewW + 200, viewH);
    c.closePath();
    c.fill();

    const pMid = -cam.x * 0.52;
    c.fillStyle = '#b4d3bf';
    c.beginPath();
    c.moveTo(0, viewH);
    for (let sx = -80; sx <= viewW + 160; sx += 52) {
      const wx = sx - pMid;
      const bump = 28 + Math.abs(Math.sin(wx * 0.015)) * 28 + Math.sin(wx * 0.005) * 14;
      c.arc(sx, fenceScreenY - bump * 0.65, 34, Math.PI, 0);
    }
    c.lineTo(viewW + 160, viewH);
    c.closePath();
    c.fill();
  }

  _drawCourtyardGround(c, timeSec) {
    const gGrad = c.createLinearGradient(0, 415, 0, WORLD_H);
    gGrad.addColorStop(0, '#b5dbb9');
    gGrad.addColorStop(0.45, '#a8d4ae');
    gGrad.addColorStop(1, '#c3e4c7');
    c.fillStyle = gGrad;
    c.fillRect(0, 415, WORLD_W, WORLD_H - 415);

    c.fillStyle = 'rgba(232, 247, 214, 0.24)';
    c.beginPath();
    c.ellipse(470, 660, 320, 155, 0, 0, Math.PI * 2);
    c.fill();
    c.beginPath();
    c.ellipse(1740, 630, 340, 175, -0.04, 0, Math.PI * 2);
    c.fill();

    c.save();
    c.fillStyle = '#97c69f';
    c.beginPath();
    c.roundRect(1425, 445, 680, 415, 42);
    c.fill();
    c.fillStyle = '#aed8b2';
    c.beginPath();
    c.roundRect(1425, 435, 680, 405, 42);
    c.fill();
    c.fillStyle = '#c89b6e';
    c.strokeStyle = '#8b6543';
    c.lineWidth = 1.6;
    c.beginPath();
    c.roundRect(1404, 628, 22, 84, 5);
    c.fill();
    c.stroke();
    c.fillStyle = '#d9ae80';
    c.beginPath();
    c.roundRect(1422, 632, 22, 76, 5);
    c.fill();
    c.stroke();
    c.restore();

    const usedSlots = new Set(this.orchardTrees.map((t) => t.slot));
    for (const sl of TREE_SLOTS) {
      if (usedSlots.has(sl.slot) || sl.potted) continue;
      c.save();
      c.strokeStyle = 'rgba(134, 96, 59, 0.35)';
      c.fillStyle = 'rgba(154, 120, 84, 0.16)';
      c.setLineDash([5, 5]);
      c.lineWidth = 1.6;
      c.beginPath();
      c.ellipse(sl.wx, sl.wy, 34, 14, 0, 0, Math.PI * 2);
      c.fill();
      c.stroke();
      c.restore();
    }

    c.save();
    c.fillStyle = 'rgba(30, 68, 52, 0.14)';
    c.fillRect(60, 426, WORLD_W - 120, 10);
    c.fillStyle = '#e7decb';
    c.strokeStyle = '#b4a58c';
    c.lineWidth = 1.4;
    c.fillRect(70, 392, WORLD_W - 140, 7);
    c.strokeRect(70, 392, WORLD_W - 140, 7);
    c.fillRect(70, 412, WORLD_W - 140, 7);
    c.strokeRect(70, 412, WORLD_W - 140, 7);
    for (let fx = 80; fx <= WORLD_W - 80; fx += 34) {
      c.fillStyle = '#f3ece0';
      c.beginPath();
      c.moveTo(fx - 7, 428);
      c.lineTo(fx - 7, 384);
      c.lineTo(fx, 376);
      c.lineTo(fx + 7, 384);
      c.lineTo(fx + 7, 428);
      c.closePath();
      c.fill();
      c.stroke();
    }
    c.restore();

    c.save();
    c.fillStyle = '#e8dfc9';
    c.strokeStyle = '#c9bda2';
    c.lineWidth = 3;
    c.beginPath();
    c.ellipse(1120, 665, 195, 108, 0, 0, Math.PI * 2);
    c.fill();
    c.stroke();
    c.fillStyle = '#f2ebd9';
    c.beginPath();
    c.ellipse(1120, 665, 165, 88, 0, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#dfd4bc';
    for (let i = 0; i < 18; i++) {
      const a = (i / 18) * Math.PI * 2;
      c.beginPath();
      c.ellipse(1120 + Math.cos(a) * 180, 665 + Math.sin(a) * 98, 12, 7, a * 0.2, 0, Math.PI * 2);
      c.fill();
    }
    c.restore();

    const pathStones = [
      [350, 610, 28, 15], [415, 645, 26, 14], [485, 678, 30, 15], [560, 682, 26, 14],
      [635, 672, 28, 14], [710, 668, 30, 15], [785, 666, 28, 14], [860, 666, 30, 15],
      [1345, 668, 28, 14], [1480, 670, 28, 14], [1555, 658, 26, 13], [1630, 675, 28, 14],
      [1710, 695, 26, 13], [1790, 682, 28, 14],
    ];
    c.save();
    for (const [sx, sy, rx, ry] of pathStones) {
      c.fillStyle = 'rgba(70, 96, 74, 0.14)';
      c.beginPath();
      c.ellipse(sx, sy + 3, rx, ry, 0, 0, Math.PI * 2);
      c.fill();
      c.fillStyle = '#efe7d4';
      c.strokeStyle = '#cabfa7';
      c.lineWidth = 1.4;
      c.beginPath();
      c.ellipse(sx, sy, rx, ry, 0, 0, Math.PI * 2);
      c.fill();
      c.stroke();
    }
    c.restore();

    c.strokeStyle = '#b4a58c';
    c.fillStyle = '#eae1cf';
    c.lineWidth = 1.4;
    c.fillRect(766, 440, 8, 125);
    c.strokeRect(766, 440, 8, 125);
    c.fillRect(766, 780, 8, 105);
    c.strokeRect(766, 780, 8, 105);

    for (const t of this.meadowTufts) {
      const sway = meadowWind(timeSec, t.wx / WORLD_W) * 0.25 + Math.sin(timeSec * 2.1 + t.phase) * 0.05;
      c.save();
      c.translate(t.wx, t.wy);
      c.rotate(sway);
      c.scale(t.size, t.size);
      if (t.kind === 'flower') {
        c.strokeStyle = '#5f8f69';
        c.lineWidth = 1.6;
        c.beginPath();
        c.moveTo(0, 0);
        c.quadraticCurveTo(2, -7, 3, -12);
        c.stroke();
        c.fillStyle = '#fff6d8';
        c.beginPath();
        c.arc(3, -13, 4.2, 0, Math.PI * 2);
        c.fill();
        c.fillStyle = '#e5b24c';
        c.beginPath();
        c.arc(3, -13, 1.8, 0, Math.PI * 2);
        c.fill();
      } else {
        c.fillStyle = t.kind === 'clover' ? '#8cc088' : '#74a87c';
        c.beginPath();
        c.moveTo(0, 0);
        c.quadraticCurveTo(-4, -8, -7, -11);
        c.quadraticCurveTo(-1, -7, 1, -2);
        c.quadraticCurveTo(3, -11, 6, -15);
        c.quadraticCurveTo(5, -7, 4, 0);
        c.closePath();
        c.fill();
      }
      c.restore();
    }

    for (const rp of this.ripples) {
      const p = rp.life / rp.maxLife;
      const sc = depthScale(rp.y);
      c.save();
      c.beginPath();
      c.ellipse(rp.x, rp.y, (12 + p * 34) * sc, (5 + p * 14) * sc, 0, 0, Math.PI * 2);
      c.strokeStyle = `rgba(92, 124, 147, ${(1 - p) * 0.8})`;
      c.lineWidth = 2.2;
      c.stroke();
      c.restore();
    }
  }

  _drawMinimap(c) {
    // Bottom-right above the floating star dock so bottom-left stays open for in-scene HUD & scarf drawer
    const mw = 136;
    const mh = 42;
    const mx = this.viewW - mw - 14;
    const my = this.viewH - mh - 54;
    c.save();
    c.fillStyle = 'rgba(255, 253, 246, 0.86)';
    c.strokeStyle = 'rgba(130, 158, 140, 0.55)';
    c.lineWidth = 1.4;
    c.beginPath();
    c.roundRect(mx, my, mw, mh, 11);
    c.fill();
    c.stroke();

    c.fillStyle = 'rgba(167, 204, 214, 0.25)';
    c.fillRect(mx + 4, my + 14, mw * 0.33, mh - 18);
    c.fillStyle = 'rgba(232, 223, 201, 0.45)';
    c.fillRect(mx + 4 + mw * 0.33, my + 14, mw * 0.30, mh - 18);
    c.fillStyle = 'rgba(168, 212, 174, 0.38)';
    c.fillRect(mx + 4 + mw * 0.63, my + 14, mw * 0.32, mh - 18);

    const toMx = (wx) => mx + 4 + (wx / WORLD_W) * (mw - 8);
    const toMy = (wy) => my + 4 + (wy / WORLD_H) * (mh - 8);

    for (const t of this.orchardTrees) {
      const pos = this._getTreePos(t);
      c.fillStyle = t.isPrimary ? '#d96b93' : '#20664e';
      c.beginPath();
      c.arc(toMx(pos.wx), toMy(pos.wy), 3.1, 0, Math.PI * 2);
      c.fill();
    }
    c.fillStyle = this._getActiveScarf().main;
    c.beginPath();
    c.arc(toMx(this.dog.x), toMy(this.dog.y), 4.0, 0, Math.PI * 2);
    c.fill();
    c.strokeStyle = '#ffffff';
    c.lineWidth = 1.2;
    c.stroke();

    const vx0 = toMx(this.cam.x - (this.viewW * 0.5) / this.cam.zoom);
    const vx1 = toMx(this.cam.x + (this.viewW * 0.5) / this.cam.zoom);
    const vy0 = toMy(this.cam.y - (this.viewH * 0.5) / this.cam.zoom);
    const vy1 = toMy(this.cam.y + (this.viewH * 0.5) / this.cam.zoom);
    c.strokeStyle = '#dc9a46';
    c.lineWidth = 1.5;
    c.strokeRect(
      clamp(vx0, mx + 2, mx + mw - 4),
      clamp(vy0, my + 2, my + mh - 4),
      Math.max(8, Math.min(mw - 4, vx1 - vx0)),
      Math.max(8, Math.min(mh - 4, vy1 - vy0))
    );
    c.restore();
  }

  _resizeCanvas() {
    const cw = this.canvas.clientWidth;
    const ch = this.canvas.clientHeight;
    if (cw < 10 || ch < 10) return false;
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    this.viewW = Math.round(cw);
    this.viewH = Math.round(ch);
    const targetW = Math.round(this.viewW * dpr);
    const targetH = Math.round(this.viewH * dpr);
    if (this.canvas.width !== targetW || this.canvas.height !== targetH) {
      this.canvas.width = targetW;
      this.canvas.height = targetH;
    }
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this._clampCamera();
    return true;
  }

  _tick(now) {
    if (this._destroyed) return;
    const dt = clamp((now - this._lastTime) / 1000, 0.004, 0.05);
    this._lastTime = now;
    const timeSec = (now - this._startTime) / 1000;

    if (!this._resizeCanvas()) {
      this._rafId = requestAnimationFrame(this._tick);
      return;
    }

    for (const t of this.orchardTrees) {
      const m = this._getTreeModel(t);
      m.displayE += (Math.min(300, t.energy) - m.displayE) * Math.min(1, dt * 6);
      const acc = -40 * m.sway - 6.0 * m.swayVel;
      m.swayVel += acc * dt;
      m.sway += m.swayVel * dt;
    }

    this._updateDog(dt, timeSec);
    this._updateBird(dt);

    const cam = this.cam;
    cam.zoom += (cam.targetZoom - cam.zoom) * Math.min(1, dt * 10);
    if (cam.followPet) {
      cam.x += (this.dog.x - cam.x) * Math.min(1, dt * 4.5);
      cam.y += ((this.dog.y - 68) - cam.y) * Math.min(1, dt * 4.5);
      cam.vx = 0;
      cam.vy = 0;
    } else if (cam.targetX !== null) {
      cam.x += (cam.targetX - cam.x) * Math.min(1, dt * 6.5);
      cam.y += (cam.targetY - cam.y) * Math.min(1, dt * 6.5);
      if (Math.hypot(cam.targetX - cam.x, cam.targetY - cam.y) < 3) {
        cam.targetX = null;
        cam.targetY = null;
      }
    } else if (!this.pointerState.down) {
      cam.x += cam.vx * dt;
      cam.y += cam.vy * dt;
      cam.vx *= Math.pow(0.05, dt);
      cam.vy *= Math.pow(0.05, dt);
    }
    this._clampCamera();

    const ctx = this.ctx;
    ctx.clearRect(0, 0, this.viewW, this.viewH);
    this.fruitHitTargets.length = 0;
    this.seedHitTargets.length = 0;

    this._drawParallaxBackdrop(ctx, timeSec);

    ctx.save();
    ctx.translate(this.viewW * 0.5, this.viewH * 0.5);
    ctx.scale(cam.zoom, cam.zoom);
    ctx.translate(-cam.x, -cam.y);

    this._drawCourtyardGround(ctx, timeSec);
    this._drawCushion(ctx, LANDMARKS.cushionSpot.x, LANDMARKS.cushionSpot.y);

    const queue = [
      { footY: 525, draw: () => this._drawDoghouse(ctx, 345, 525) },
      { footY: 745, draw: () => this._drawFoodDish(ctx, 255, 745) },
      { footY: 795, draw: () => this._drawToyBasket(ctx, 455, 795) },
      { footY: 765, draw: () => this._drawSideTable(ctx, 635, 765) },
      { footY: 475, draw: () => this._drawFencePost(ctx, 770, 475) },
      { footY: 545, draw: () => this._drawFencePost(ctx, 770, 545) },
      { footY: 805, draw: () => this._drawFencePost(ctx, 770, 805) },
      { footY: 865, draw: () => this._drawFencePost(ctx, 770, 865) },
      { footY: 495, draw: () => this._drawGardenBench(ctx, 960, 495) },
      { footY: 785, draw: () => this._drawBirdbath(ctx, 1755, 785) },
      { footY: this.dog.y, draw: () => this._drawKnittedDog(ctx) },
      { footY: this.bird.state === 'fly' ? 9999 : this.bird.y + 1, draw: () => this._drawBirdEntity(ctx, timeSec) },
    ];

    for (const t of this.orchardTrees) {
      const pos = this._getTreePos(t);
      queue.push({ footY: pos.wy, draw: () => this._drawWorldTree(ctx, t, timeSec) });
    }

    for (const f of this.orchardFruits) {
      if (f.state === 'FALLEN') {
        queue.push({ footY: f.groundY, draw: () => this._drawFallenSeed(ctx, f, timeSec) });
      }
    }

    if (this.ball.active) {
      const ball = this.ball;
      queue.push({
        footY: ball.y,
        draw: () => {
          const sc = depthScale(ball.y);
          const r = 12 * sc;
          const sh = clamp01(1 - ball.z / 180);
          ctx.save();
          ctx.fillStyle = `rgba(28, 64, 48, ${(0.20 * sh).toFixed(3)})`;
          ctx.beginPath();
          ctx.ellipse(ball.x, ball.y + 2, r * 1.1 * sh, r * 0.45 * sh, 0, 0, Math.PI * 2);
          ctx.fill();
          ctx.translate(ball.x, ball.y - ball.z * sc - r * 0.7);
          ctx.rotate(ball.spin);
          ctx.fillStyle = '#f2b866';
          ctx.strokeStyle = '#c48332';
          ctx.lineWidth = 1.6;
          ctx.beginPath();
          ctx.arc(0, 0, r, 0, Math.PI * 2);
          ctx.fill();
          ctx.stroke();
          ctx.strokeStyle = '#fff5e4';
          ctx.lineWidth = 2;
          ctx.beginPath();
          ctx.arc(0, 0, r * 0.7, -0.5, 1.4);
          ctx.stroke();
          ctx.restore();
        },
      });
    }

    queue.sort((a, b) => a.footY - b.footY);
    for (const item of queue) item.draw();

    for (const fp of this.flyingPicks) {
      this._drawFruitShape(ctx, fp.x, fp.y, 13 * (1 - fp.p * 0.25), fp.sp.fruitColor, fp.sp.fruitHighlight, fp.sp.fruitShape);
    }

    for (const p of this.particles) {
      const alpha = clamp01(1 - p.life / p.maxLife);
      const sc = depthScale(p.y);
      const py = p.y - p.z * sc;
      ctx.save();
      ctx.globalAlpha = alpha;
      if (p.type === 'heart') {
        ctx.translate(p.x, py);
        const sz = p.size * sc;
        ctx.fillStyle = '#e87d8a';
        ctx.beginPath();
        ctx.moveTo(0, sz * 0.3);
        ctx.bezierCurveTo(-sz * 0.6, -sz * 0.3, -sz * 0.7, sz * 0.4, 0, sz * 0.85);
        ctx.bezierCurveTo(sz * 0.7, sz * 0.4, sz * 0.6, -sz * 0.3, 0, sz * 0.3);
        ctx.fill();
      } else if (p.type === 'star') {
        ctx.translate(p.x, py);
        const sz = p.size * 0.75 * sc;
        ctx.fillStyle = p.color || '#ffe484';
        ctx.beginPath();
        for (let i = 0; i < 10; i++) {
          const a = -Math.PI / 2 + (i * Math.PI) / 5;
          const rad = i % 2 === 0 ? sz : sz * 0.45;
          if (i === 0) ctx.moveTo(Math.cos(a) * rad, Math.sin(a) * rad);
          else ctx.lineTo(Math.cos(a) * rad, Math.sin(a) * rad);
        }
        ctx.closePath();
        ctx.fill();
      } else if (p.type === 'crumb') {
        ctx.fillStyle = p.color || '#c88c4b';
        ctx.beginPath();
        ctx.arc(p.x, py, p.size * 0.75 * sc, 0, Math.PI * 2);
        ctx.fill();
      } else {
        ctx.fillStyle = p.color || 'rgba(236, 242, 230, 0.85)';
        ctx.beginPath();
        ctx.arc(p.x, py, p.size * sc, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.restore();
    }

    ctx.restore();
    this._drawMinimap(ctx);
    this._rafId = requestAnimationFrame(this._tick);
  }

  _eventToLogicalCanvas(e) {
    const rect = this.canvas.getBoundingClientRect();
    const scaleX = this.viewW / (rect.width || this.viewW);
    const scaleY = this.viewH / (rect.height || this.viewH);
    return {
      x: (e.clientX - rect.left) * scaleX,
      y: (e.clientY - rect.top) * scaleY,
      scaleX,
      scaleY,
    };
  }

  _bindEvents() {
    this._onPointerDown = (e) => {
      try { this.canvas.setPointerCapture(e.pointerId); } catch (_) {}
      const pt = this._eventToLogicalCanvas(e);
      this.pointerState.down = true;
      this.pointerState.dragging = false;
      this.pointerState.startX = this.pointerState.lastX = pt.x;
      this.pointerState.startY = this.pointerState.lastY = pt.y;
      this.pointerState.lastT = performance.now();
      this.cam.vx = 0;
      this.cam.vy = 0;
      this.cam.targetX = null;
      this.cam.targetY = null;
    };

    this._onPointerMove = (e) => {
      if (!this.pointerState.down) return;
      const pt = this._eventToLogicalCanvas(e);
      const dx = pt.x - this.pointerState.lastX;
      const dy = pt.y - this.pointerState.lastY;
      if (!this.pointerState.dragging && Math.hypot(pt.x - this.pointerState.startX, pt.y - this.pointerState.startY) >= 6) {
        this.pointerState.dragging = true;
        this.cam.followPet = false;
        this._emitFollow();
        this.canvas.classList.add('dragging');
      }
      if (this.pointerState.dragging) {
        const now = performance.now();
        const dt = Math.max(0.008, (now - this.pointerState.lastT) / 1000);
        this.cam.x -= dx / this.cam.zoom;
        this.cam.y -= dy / this.cam.zoom;
        this.cam.vx = (-dx / this.cam.zoom) / dt * 0.45;
        this.cam.vy = (-dy / this.cam.zoom) / dt * 0.45;
        this._clampCamera();
        this.pointerState.lastX = pt.x;
        this.pointerState.lastY = pt.y;
        this.pointerState.lastT = now;
      }
    };

    this._onPointerUp = (e) => {
      if (!this.pointerState.down) return;
      const wasDrag = this.pointerState.dragging;
      this.pointerState.down = false;
      this.pointerState.dragging = false;
      this.canvas.classList.remove('dragging');
      if (wasDrag) return;

      const pt = this._eventToLogicalCanvas(e);
      const wpt = this._screenToWorld(pt.x, pt.y);

      // 1. Tap Dabing
      const sc = depthScale(this.dog.y);
      if (Math.hypot(wpt.x - this.dog.x, wpt.y - (this.dog.y - this.dog.z * sc - 42 * sc)) <= 56 * sc) {
        this.dog.happyTimer = 1.8;
        if (this.dog.z <= 1 && this.dog.state !== 'sit') this.dog.vz = 165;
        this._spawnParticles(this.dog.x, this.dog.y, 75, 'heart', 6);
        this.sound.pet();
        this._emitStatus('被摸摸好开心');
        if (this.callbacks.onDabingPetted) this.callbacks.onDabingPetted();
        return;
      }

      // 2. Tap Ripe Fruit
      for (const ft of this.fruitHitTargets) {
        if (Math.hypot(wpt.x - ft.wx, wpt.y - ft.wy) <= ft.r + 10) {
          if (this.callbacks.onFruitTapped) this.callbacks.onFruitTapped(ft.fruit);
          return;
        }
      }

      // 3. Tap Fallen Seed
      for (const st of this.seedHitTargets) {
        if (Math.hypot(wpt.x - st.wx, wpt.y - st.wy) <= st.r + 8) {
          if (this.callbacks.onSeedTapped) this.callbacks.onSeedTapped(st.fruit);
          else if (this.callbacks.onFruitTapped) this.callbacks.onFruitTapped(st.fruit);
          return;
        }
      }

      // 4. Tap Food Dish or Soft Cushion
      if (Math.hypot(wpt.x - 255, wpt.y - 745) <= 46) {
        this.sendDogToDish();
        return;
      }
      if (Math.hypot(wpt.x - LANDMARKS.cushionSpot.x, wpt.y - LANDMARKS.cushionSpot.y) <= 56) {
        this.sendDogToBed();
        return;
      }

      // 5. Tap Courtyard Ground -> move Dabing
      if (wpt.y >= GROUND_MIN_Y - 15 && wpt.y <= GROUND_MAX_Y + 25) {
        const tx = clamp(wpt.x, GROUND_MIN_X, GROUND_MAX_X);
        const ty = clamp(wpt.y, GROUND_MIN_Y, GROUND_MAX_Y);
        this.dog.target = { x: tx, y: ty };
        if (this.dog.state === 'sit') this._emitSit();
        this.dog.state = 'walk';
        this.ripples.push({ x: tx, y: ty, life: 0, maxLife: 0.65 });
        this.sound.tone(360, 470, 0.06, 'sine', 0.035);
        this._emitStatus('小跑去你点的位置');
      }
    };

    this._onWheel = (e) => {
      e.preventDefault();
      this.zoomBy(e.deltaY < 0 ? 1.1 : 0.91);
    };

    this._onKeyDown = (e) => {
      if (this.canvas.clientWidth < 10) return;
      if (document.activeElement && ['INPUT', 'SELECT', 'TEXTAREA'].includes(document.activeElement.tagName)) return;
      this.keys[e.code] = true;
      if (e.code === 'Space') {
        e.preventDefault();
        this.triggerDogJump();
      }
    };

    this._onKeyUp = (e) => {
      this.keys[e.code] = false;
    };

    this.canvas.addEventListener('pointerdown', this._onPointerDown);
    this.canvas.addEventListener('pointermove', this._onPointerMove);
    this.canvas.addEventListener('pointerup', this._onPointerUp);
    this.canvas.addEventListener('wheel', this._onWheel, { passive: false });
    window.addEventListener('keydown', this._onKeyDown);
    window.addEventListener('keyup', this._onKeyUp);
  }
}
