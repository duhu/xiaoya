/**
 * High-Detail Reusable Dabing (大饼) Knitted-Plush Puppy Sprite Module.
 * Faithfully modeled after real-life knitted plush Dabing:
 *  - Warm heather-grey crochet coat (#C8C5C3) with interlocking knit V-stitch rows
 *  - Glacier-blue knitted patches (#A5C9D3) on inner teardrop ears, front chest, rump & tail pom-tip
 *  - Flared chunky bell-bottom legs with big plush ivory-white knitted boots (#F7F4EE)
 *  - Upright cylindrical knitted neck & curved saddle-back torso
 *  - Big protruding ivory-white knitted muzzle, cocoa-brown oval felt nose, stitched smile & eyebrows
 *  - Glossy dark espresso glass safety-eyes with dual catchlights
 *  - Signature knotted 2-tail scarf (short fluttering tail + long draping tail) with grey yarn tassels
 */

export const DABING_SCARF_STYLES = [
  { id: 'classic', name: '原版灰蓝', speciesId: null, main: '#5C7C93', dark: '#425D70', light: '#7FA1B8', sparkle: false },
  { id: 'apple', name: '苹果红', speciesId: 'apple', main: '#D9534F', dark: '#A53532', light: '#F07D79', sparkle: false },
  { id: 'peach', name: '蜜桃粉', speciesId: 'peach', main: '#E484A8', dark: '#B75B7D', light: '#F6B2CB', sparkle: false },
  { id: 'orange', name: '甜橙橘', speciesId: 'orange', main: '#E69238', dark: '#B3691A', light: '#F6B66C', sparkle: false },
  { id: 'pear', name: '雪梨黄', speciesId: 'pear', main: '#D4B038', dark: '#9E7E1B', light: '#EAD06E', sparkle: false },
  { id: 'cherry', name: '樱桃红', speciesId: 'cherry', main: '#A8284B', dark: '#771530', light: '#CE4E71', sparkle: false },
  { id: 'starfruit', name: '星光金', speciesId: 'starfruit', main: '#DFAD2C', dark: '#A37912', light: '#FFE382', sparkle: true },
];

export const FOCUS_COMPANION_WHISPERS = [
  '大饼在树下安心睡着，陪你专心长大',
  '大饼轻轻抬头看着你，深呼吸拉回来哦',
  '大饼乖乖趴着，等你回来继续',
];

export function getDabingScarfStyle(scarfId) {
  return DABING_SCARF_STYLES.find((s) => s.id === scarfId) || DABING_SCARF_STYLES[0];
}

export function getDabingPalette(scarfId) {
  const scf = getDabingScarfStyle(scarfId);
  return {
    greyLight: '#DCD9D6',
    greyMain: '#C8C5C3',
    greyDark: '#ABA7A4',
    greyStroke: '#6E6966',
    knitMark: 'rgba(98, 92, 88, 0.21)',
    whiteMain: '#F7F4EE',
    whiteShade: '#E6E1D8',
    whiteKnit: 'rgba(166, 158, 146, 0.23)',
    blueSoft: '#A5C9D3',
    blueShade: '#88B1BD',
    blueKnit: 'rgba(78, 120, 132, 0.22)',
    scarfMain: scf.main,
    scarfDark: scf.dark,
    scarfLight: scf.light,
    scarfSparkle: !!scf.sparkle,
    tassel: '#AAA8AA',
    tasselDark: '#878486',
    brown: '#8A624B',
    eye: '#24140D',
    eyeRim: '#5B3520',
    blush: 'rgba(244, 152, 126, 0.24)',
  };
}

/**
 * Draw interlocking crochet/knit V-stitch rows clipped inside the current canvas clip region.
 */
export function drawKnitMarks(c, cx, cy, rx, ry, step, color) {
  if (step < 2.2) return;
  const dx = step * 1.05;
  const dy = step * 0.86;
  c.save();
  c.strokeStyle = color;
  c.lineWidth = Math.max(0.72, step * 0.145);
  c.lineCap = 'round';
  c.lineJoin = 'round';
  let row = 0;
  for (let y = -ry; y <= ry; y += dy) {
    const offset = (row % 2) * (dx * 0.5);
    row++;
    for (let x = -rx - dx; x <= rx + dx; x += dx) {
      const px = x + offset;
      if ((px * px) / (rx * rx + 1) + (y * y) / (ry * ry + 1) <= 1.08) {
        c.beginPath();
        c.moveTo(cx + px - step * 0.24, cy + y - step * 0.14);
        c.lineTo(cx + px, cy + y + step * 0.18);
        c.lineTo(cx + px + step * 0.24, cy + y - step * 0.14);
        c.stroke();
      }
    }
  }
  c.restore();
}

/**
 * Draw plush multi-strand grey yarn tassels matching the reference photo's scarf fringe.
 */
export function drawKnitTassels(c, x, y, width, len, sway, C) {
  c.save();
  c.translate(x, y);
  c.rotate(sway);
  const strands = 6;
  c.lineCap = 'round';
  for (let i = 0; i < strands; i++) {
    const t = (i / (strands - 1)) - 0.5;
    c.strokeStyle = i % 2 === 0 ? C.tassel : C.tasselDark;
    c.lineWidth = Math.max(1.0, width * 0.145);
    c.beginPath();
    c.moveTo(t * width * 0.88, 0);
    c.quadraticCurveTo(
      t * width * 1.06 + sway * 5,
      len * 0.52,
      t * width * 1.24 + sway * 9 + (i % 2 === 0 ? 0.5 : -0.5),
      len * (0.90 + (i % 3) * 0.06)
    );
    c.stroke();
  }
  c.restore();
}

/**
 * Draw Dabing's glossy espresso glass safety-eye (or sleeping / happy / half-squint expression).
 */
export function drawKnitEye(c, x, y, r, C, state = {}) {
  if (state.happy) {
    c.beginPath();
    c.arc(x, y + r * 0.42, r * 1.18, Math.PI * 1.14, Math.PI * 1.86);
    c.strokeStyle = C.eye;
    c.lineWidth = Math.max(1.5, r * 0.46);
    c.lineCap = 'round';
    c.stroke();
  } else if (state.sleeping) {
    c.beginPath();
    c.arc(x, y - r * 0.14, r * 1.18, Math.PI * 0.15, Math.PI * 0.85);
    c.strokeStyle = C.eye;
    c.lineWidth = Math.max(1.5, r * 0.44);
    c.lineCap = 'round';
    c.stroke();
  } else if (state.halfSquint) {
    c.beginPath();
    c.arc(x, y + r * 0.18, r * 1.08, Math.PI * 1.08, Math.PI * 1.92);
    c.strokeStyle = C.eye;
    c.lineWidth = Math.max(1.4, r * 0.40);
    c.lineCap = 'round';
    c.stroke();
    c.beginPath();
    c.arc(x, y + r * 0.18, r * 0.36, 0, Math.PI * 2);
    c.fillStyle = C.eye;
    c.fill();
  } else if (state.blinking) {
    c.beginPath();
    c.moveTo(x - r, y);
    c.lineTo(x + r, y);
    c.strokeStyle = C.eye;
    c.lineWidth = Math.max(1.3, r * 0.42);
    c.lineCap = 'round';
    c.stroke();
  } else {
    c.beginPath();
    c.arc(x, y, r * 1.08, 0, Math.PI * 2);
    c.fillStyle = C.eyeRim;
    c.fill();

    c.beginPath();
    c.arc(x, y, r * 0.88, 0, Math.PI * 2);
    c.fillStyle = C.eye;
    c.fill();

    c.beginPath();
    c.arc(x - r * 0.30, y - r * 0.32, r * 0.35, 0, Math.PI * 2);
    c.fillStyle = '#ffffff';
    c.fill();

    c.beginPath();
    c.arc(x + r * 0.30, y + r * 0.28, r * 0.16, 0, Math.PI * 2);
    c.fillStyle = 'rgba(255, 255, 255, 0.55)';
    c.fill();
  }
}

/**
 * Helper to fill, clip-decorate, and cleanly stroke a Path2D without path clobbering.
 */
function fillClipStroke(c, shapePath, fillStyle, strokeStyle, strokeWidth, decorateFn) {
  c.fillStyle = fillStyle;
  c.fill(shapePath);
  if (decorateFn) {
    c.save();
    c.clip(shapePath);
    decorateFn();
    c.restore();
  }
  c.strokeStyle = strokeStyle;
  c.lineWidth = strokeWidth;
  c.lineJoin = 'round';
  c.stroke(shapePath);
}

/**
 * Draw real Dabing's chunky flared bell-bottom leg with big plush ivory-white knitted boot.
 */
function drawFlaredKnitLeg(c, x, y, w, h, angle, C, isBack = false) {
  c.save();
  c.translate(x, y);
  c.rotate(angle);

  const upperMain = isBack ? C.greyDark : C.greyMain;
  const pawMain = isBack ? C.whiteShade : C.whiteMain;
  const topW = w * 0.42;
  const midW = w * 0.56;
  const botW = w * 0.66;
  const strokeW = Math.max(1.1, w * 0.072);

  const legPath = new Path2D();
  legPath.moveTo(-topW, h * 0.02);
  legPath.quadraticCurveTo(0, -h * 0.08, topW, h * 0.02);
  legPath.quadraticCurveTo(midW * 1.02, h * 0.48, botW, h * 0.72);
  legPath.quadraticCurveTo(botW * 1.04, h * 1.02, 0, h * 1.03);
  legPath.quadraticCurveTo(-botW * 1.04, h * 1.02, -botW, h * 0.72);
  legPath.quadraticCurveTo(-midW * 1.02, h * 0.48, -topW, h * 0.02);
  legPath.closePath();

  const legGrad = c.createLinearGradient(-botW, 0, botW, h);
  legGrad.addColorStop(0, isBack ? C.greyDark : C.greyLight);
  legGrad.addColorStop(0.55, upperMain);
  legGrad.addColorStop(1, C.greyDark);

  fillClipStroke(c, legPath, legGrad, C.greyStroke, strokeW, () => {
    drawKnitMarks(c, 0, h * 0.30, botW, h * 0.35, Math.max(2.6, w * 0.24), C.knitMark);

    c.beginPath();
    c.moveTo(-botW * 1.25, h * 0.56);
    c.quadraticCurveTo(0, h * 0.64, botW * 1.25, h * 0.56);
    c.lineTo(botW * 1.25, h * 1.15);
    c.lineTo(-botW * 1.25, h * 1.15);
    c.closePath();
    const bootGrad = c.createLinearGradient(-botW, h * 0.56, botW, h * 1.05);
    bootGrad.addColorStop(0, pawMain);
    bootGrad.addColorStop(1, C.whiteShade);
    c.fillStyle = bootGrad;
    c.fill();
    drawKnitMarks(c, 0, h * 0.82, botW, h * 0.28, Math.max(2.6, w * 0.24), C.whiteKnit);

    c.beginPath();
    c.moveTo(-botW * 1.05, h * 0.56);
    c.quadraticCurveTo(0, h * 0.64, botW * 1.05, h * 0.56);
    c.strokeStyle = 'rgba(130, 122, 116, 0.36)';
    c.lineWidth = Math.max(0.85, w * 0.055);
    c.stroke();
  });

  c.restore();
}

/**
 * Draw real Dabing's signature long two-layer teardrop ear (heather-grey outer fold + wide glacier-blue inner).
 */
function drawFoldedEar(c, x, y, s, rot, dir, C, strokeW) {
  c.save();
  c.translate(x, y);
  c.rotate(rot);
  if (dir < 0) c.scale(-1, 1);

  const innerPath = new Path2D();
  innerPath.moveTo(0, 0);
  innerPath.bezierCurveTo(s * 0.24, s * 0.14, s * 0.34, s * 0.56, s * 0.16, s * 0.78);
  innerPath.bezierCurveTo(-s * 0.02, s * 0.88, -s * 0.16, s * 0.66, -s * 0.12, s * 0.34);
  innerPath.quadraticCurveTo(-s * 0.09, s * 0.12, -s * 0.02, 0);
  innerPath.closePath();

  const earGrad = c.createLinearGradient(-s * 0.12, 0, s * 0.32, s * 0.80);
  earGrad.addColorStop(0, C.blueSoft);
  earGrad.addColorStop(1, C.blueShade);

  fillClipStroke(c, innerPath, earGrad, C.greyStroke, strokeW * 0.90, () => {
    drawKnitMarks(c, s * 0.08, s * 0.44, s * 0.28, s * 0.42, Math.max(2.4, s * 0.145), C.blueKnit);
  });

  const foldPath = new Path2D();
  foldPath.moveTo(-s * 0.02, -s * 0.03);
  foldPath.bezierCurveTo(s * 0.14, s * 0.04, s * 0.32, s * 0.36, s * 0.22, s * 0.72);
  foldPath.bezierCurveTo(s * 0.36, s * 0.52, s * 0.34, s * 0.14, s * 0.10, -s * 0.05);
  foldPath.closePath();

  fillClipStroke(c, foldPath, C.greyMain, C.greyStroke, strokeW * 0.86, () => {
    drawKnitMarks(c, s * 0.20, s * 0.32, s * 0.18, s * 0.38, Math.max(2.4, s * 0.145), C.knitMark);
  });

  c.restore();
}

/**
 * Draw real Dabing's signature knotted 2-tail velvet/knit scarf:
 *  - Smooth contoured neck wrap
 *  - Rounded front-side knot
 *  - One short angled fluttering tail + grey yarn tassels
 *  - One LONG draping vertical tail hanging down + grey yarn tassels
 */
function drawTwoTailScarf(c, x, y, s, C, sway, longLen, shortLen, strokeW, t = 0, longAngle = 0) {
  c.save();
  c.translate(x, y);

  // 1. Long draping scarf tail
  c.save();
  c.translate(s * 0.22, s * 0.08);
  c.rotate(longAngle + sway * 0.55);
  const longPath = new Path2D();
  longPath.moveTo(-s * 0.13, 0);
  longPath.quadraticCurveTo(-s * 0.08, longLen * 0.5, -s * 0.16, longLen);
  longPath.lineTo(s * 0.12, longLen * 0.98);
  longPath.quadraticCurveTo(s * 0.14, longLen * 0.48, s * 0.11, 0);
  longPath.closePath();
  const longGrad = c.createLinearGradient(-s * 0.14, 0, s * 0.14, longLen);
  longGrad.addColorStop(0, C.scarfMain);
  longGrad.addColorStop(0.55, C.scarfDark);
  longGrad.addColorStop(1, C.scarfMain);
  fillClipStroke(c, longPath, longGrad, C.greyStroke, strokeW * 0.84, () => {
    c.beginPath();
    c.moveTo(-s * 0.02, s * 0.12);
    c.quadraticCurveTo(s * 0.03, longLen * 0.5, -s * 0.03, longLen * 0.88);
    c.strokeStyle = C.scarfLight;
    c.lineWidth = Math.max(1.0, s * 0.055);
    c.lineCap = 'round';
    c.stroke();
  });
  drawKnitTassels(c, -s * 0.02, longLen * 0.99, s * 0.28, s * 0.26, sway * 0.4, C);
  c.restore();

  // 2. Short angled fluttering tail
  c.save();
  c.translate(s * 0.28, s * 0.04);
  c.rotate(-0.56 + longAngle * 0.4 + sway * 1.05);
  const shortPath = new Path2D();
  shortPath.moveTo(-s * 0.09, -s * 0.03);
  shortPath.quadraticCurveTo(s * 0.04, shortLen * 0.45, s * 0.12, shortLen);
  shortPath.lineTo(-s * 0.12, shortLen * 0.96);
  shortPath.quadraticCurveTo(-s * 0.12, shortLen * 0.46, -s * 0.14, s * 0.03);
  shortPath.closePath();
  fillClipStroke(c, shortPath, C.scarfMain, C.greyStroke, strokeW * 0.82, null);
  drawKnitTassels(c, 0, shortLen * 0.98, s * 0.24, s * 0.22, sway * 0.7, C);
  c.restore();

  // 3. Soft contoured neck wrap collar
  const wrapPath = new Path2D();
  wrapPath.moveTo(-s * 0.44, -s * 0.18);
  wrapPath.quadraticCurveTo(0, -s * 0.06, s * 0.42, -s * 0.14);
  wrapPath.quadraticCurveTo(s * 0.50, s * 0.02, s * 0.40, s * 0.18);
  wrapPath.quadraticCurveTo(0, s * 0.28, -s * 0.44, s * 0.14);
  wrapPath.quadraticCurveTo(-s * 0.52, -s * 0.02, -s * 0.44, -s * 0.18);
  wrapPath.closePath();
  const wrapGrad = c.createLinearGradient(-s * 0.44, -s * 0.18, s * 0.44, s * 0.24);
  wrapGrad.addColorStop(0, C.scarfLight);
  wrapGrad.addColorStop(0.45, C.scarfMain);
  wrapGrad.addColorStop(1, C.scarfDark);
  fillClipStroke(c, wrapPath, wrapGrad, C.greyStroke, strokeW * 0.88, () => {
    c.beginPath();
    c.moveTo(-s * 0.34, -s * 0.02);
    c.quadraticCurveTo(0, s * 0.10, s * 0.28, s * 0.03);
    c.strokeStyle = C.scarfDark;
    c.lineWidth = Math.max(1.0, s * 0.045);
    c.lineCap = 'round';
    c.stroke();
  });

  // 4. Tidy knotted tie puff at front-right
  const knotPath = new Path2D();
  knotPath.ellipse(s * 0.26, s * 0.06, s * 0.15, s * 0.13, -0.2, 0, Math.PI * 2);
  fillClipStroke(c, knotPath, C.scarfMain, C.greyStroke, strokeW * 0.84, null);

  if (C.scarfSparkle) {
    const spA = 0.55 + 0.45 * Math.sin(t * 3.4);
    c.fillStyle = `rgba(255, 251, 224, ${spA.toFixed(3)})`;
    c.beginPath();
    c.arc(-s * 0.14, s * 0.02, s * 0.052, 0, Math.PI * 2);
    c.arc(s * 0.14, s * 0.08, s * 0.040, 0, Math.PI * 2);
    c.fill();
  }

  c.restore();
}

/**
 * Draw Dabing curled cozily under the tree (Focus Companion) or napping in the yard.
 */
export function drawDabingCompanion(c, x, y, scale = 1, opts = {}) {
  const mode = opts.mode || 'sleep';
  const t = Number(opts.timeSec || 0);
  const C = getDabingPalette(opts.scarfId || 'classic');
  const s = 44 * scale;
  const strokeW = Math.max(1.25, s * 0.048);

  const isSleep = mode === 'sleep';
  const isDistracted = mode === 'distracted';
  const isBreak = mode === 'break';

  const breatheRate = isSleep ? 1.35 : isBreak ? 1.75 : 2.15;
  const breatheAmp = isSleep ? 0.038 : 0.025;
  const breathe = Math.sin(t * breatheRate) * s * breatheAmp;
  const blinkPhase = t % 4.6;
  const isBlinking = isDistracted && blinkPhase > 4.44;

  c.save();
  c.translate(x, y);
  if (opts.flipX) c.scale(-1, 1);

  // 1. Soft ground shadow
  if (opts.showShadow !== false) {
    c.beginPath();
    c.ellipse(0, s * 0.06, s * 1.24, s * 0.28, 0, 0, Math.PI * 2);
    c.fillStyle = 'rgba(22, 56, 48, 0.14)';
    c.fill();
  }

  // 2. Curved knitted tail with signature glacier-blue pom-tip tucked along right hip
  const tailSway = isDistracted ? Math.sin(t * 2.8) * 0.16 : Math.sin(t * 1.0) * 0.05;
  c.save();
  c.translate(s * 0.86, -s * 0.24 - breathe * 0.4);
  c.rotate(0.22 + tailSway);
  const tailPath = new Path2D();
  tailPath.ellipse(s * 0.14, -s * 0.10, s * 0.30, s * 0.14, -0.35, 0, Math.PI * 2);
  fillClipStroke(c, tailPath, C.greyDark, C.greyStroke, strokeW * 0.90, () => {
    c.beginPath();
    c.arc(s * 0.34, -s * 0.18, s * 0.17, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    drawKnitMarks(c, s * 0.14, -s * 0.10, s * 0.28, s * 0.14, Math.max(2.3, s * 0.14), C.knitMark);
  });
  c.restore();

  // 3. Curled plush knitted torso with signature glacier-blue rump & chest patches
  const bodyY = -s * 0.37 - breathe * 0.5;
  const bodyRy = s * 0.45 + breathe * 0.45;
  const bodyPath = new Path2D();
  bodyPath.ellipse(s * 0.05, bodyY, s * 0.96, bodyRy, -0.04, 0, Math.PI * 2);
  const bodyGrad = c.createLinearGradient(-s * 0.8, bodyY - bodyRy, s * 0.8, bodyY + bodyRy);
  bodyGrad.addColorStop(0, C.greyLight);
  bodyGrad.addColorStop(0.55, C.greyMain);
  bodyGrad.addColorStop(1, C.greyDark);

  fillClipStroke(c, bodyPath, bodyGrad, C.greyStroke, strokeW, () => {
    // Glacier-blue rump patch at tail base
    c.beginPath();
    c.ellipse(s * 0.82, bodyY - bodyRy * 0.18, s * 0.34, bodyRy * 0.62, 0.28, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    // Glacier-blue chest patch near front shoulder
    c.beginPath();
    c.ellipse(-s * 0.56, bodyY + bodyRy * 0.22, s * 0.30, bodyRy * 0.52, -0.22, 0, Math.PI * 2);
    c.fillStyle = C.blueSoft;
    c.fill();
    drawKnitMarks(c, s * 0.05, bodyY, s * 0.90, bodyRy * 0.94, Math.max(2.5, s * 0.155), C.knitMark);
    c.beginPath();
    c.ellipse(s * 0.08, bodyY + bodyRy * 0.78, s * 0.95, bodyRy * 0.44, 0, 0, Math.PI * 2);
    c.fillStyle = 'rgba(98, 92, 88, 0.12)';
    c.fill();
  });

  // Back tucked big plush ivory-white knitted boot peeking near hip
  const backPaw = new Path2D();
  backPaw.ellipse(s * 0.44, -s * 0.03, s * 0.28, s * 0.16, 0.08, 0, Math.PI * 2);
  fillClipStroke(c, backPaw, C.whiteShade, C.greyStroke, strokeW * 0.88, () => {
    drawKnitMarks(c, s * 0.44, -s * 0.03, s * 0.25, s * 0.14, Math.max(2.4, s * 0.15), C.whiteKnit);
  });

  // 4. Chunky tucked front ivory-white knitted boots (pillow for chin during sleep)
  for (const [px, py, rot] of [[-s * 0.82, -s * 0.04, -0.06], [-s * 0.34, -s * 0.01, 0.05]]) {
    const pawPath = new Path2D();
    pawPath.ellipse(px, py, s * 0.30, s * 0.16, rot, 0, Math.PI * 2);
    const pGrad = c.createLinearGradient(px, py - s * 0.14, px, py + s * 0.16);
    pGrad.addColorStop(0, C.whiteMain);
    pGrad.addColorStop(1, C.whiteShade);
    fillClipStroke(c, pawPath, pGrad, C.greyStroke, strokeW * 0.90, () => {
      drawKnitMarks(c, px, py, s * 0.26, s * 0.14, Math.max(2.4, s * 0.15), C.whiteKnit);
    });
  }

  // 5. Signature knotted 2-tail fruit-dyed scarf draped softly along front shoulder (stays neatly above ground!)
  const scarfSway = Math.sin(t * 1.4) * 0.035;
  c.save();
  c.translate(-s * 0.30, -s * 0.38 - breathe * 0.45);
  c.rotate(-0.18);
  drawTwoTailScarf(c, 0, 0, s * 0.82, C, scarfSway, s * 0.30, s * 0.20, strokeW, t, -0.35);
  c.restore();

  // 6. Authentic Real-Dabing Head
  const headX = isDistracted ? -s * 0.56 : -s * 0.62;
  const headY = isDistracted
    ? -s * 0.72 - breathe * 0.35
    : isBreak
      ? -s * 0.54 - breathe * 0.45
      : -s * 0.45 - breathe * 0.55;
  const headTilt = isDistracted
    ? 0.09 + Math.sin(t * 1.4) * 0.025
    : isBreak
      ? -0.02
      : -0.08 + Math.sin(t * 1.35) * 0.015;

  c.save();
  c.translate(headX, headY);
  c.rotate(headTilt);

  if (isDistracted) {
    drawFoldedEar(c, -s * 0.34, -s * 0.08, s * 0.78, 0.24, -1, C, strokeW);
  }

  const headPath = new Path2D();
  headPath.ellipse(0, -s * 0.02, s * 0.46, s * 0.44, 0, 0, Math.PI * 2);
  const headGrad = c.createRadialGradient(-s * 0.12, -s * 0.18, s * 0.05, 0, 0, s * 0.48);
  headGrad.addColorStop(0, C.greyLight);
  headGrad.addColorStop(0.65, C.greyMain);
  headGrad.addColorStop(1, C.greyDark);
  fillClipStroke(c, headPath, headGrad, C.greyStroke, strokeW, () => {
    drawKnitMarks(c, 0, -s * 0.03, s * 0.44, s * 0.42, Math.max(2.4, s * 0.145), C.knitMark);
  });

  // BIG protruding creamy-white knitted muzzle
  const muzzleX = isDistracted ? -s * 0.14 : -s * 0.22;
  const muzzleY = s * 0.16;
  const muzzlePath = new Path2D();
  muzzlePath.ellipse(muzzleX, muzzleY, s * 0.34, s * 0.25, -0.08, 0, Math.PI * 2);
  const muzGrad = c.createRadialGradient(muzzleX - s * 0.08, muzzleY - s * 0.08, s * 0.03, muzzleX, muzzleY, s * 0.36);
  muzGrad.addColorStop(0, '#FFFFFF');
  muzGrad.addColorStop(0.65, C.whiteMain);
  muzGrad.addColorStop(1, C.whiteShade);
  fillClipStroke(c, muzzlePath, muzGrad, C.greyStroke, strokeW * 0.86, () => {
    drawKnitMarks(c, muzzleX, muzzleY, s * 0.32, s * 0.23, Math.max(2.3, s * 0.135), C.whiteKnit);
  });

  // Cocoa-brown oval felt nose + stitched vertical thread & wide sweet smile
  const noseX = isDistracted ? -s * 0.18 : -s * 0.32;
  const noseY = s * 0.07;
  c.beginPath();
  c.ellipse(noseX, noseY, s * 0.090, s * 0.068, -0.08, 0, Math.PI * 2);
  c.fillStyle = C.brown;
  c.fill();

  c.strokeStyle = C.brown;
  c.lineWidth = Math.max(1.25, s * 0.038);
  c.lineCap = 'round';
  c.beginPath();
  c.moveTo(noseX, noseY + s * 0.062);
  c.quadraticCurveTo(noseX + s * 0.01, noseY + s * 0.14, noseX + s * 0.01, noseY + s * 0.18);
  c.moveTo(noseX - s * 0.12, noseY + s * 0.14);
  c.quadraticCurveTo(noseX + s * 0.02, noseY + s * 0.25, noseX + s * 0.16, noseY + s * 0.14);
  c.stroke();

  // Delicate stitched cocoa eyebrow arcs
  c.strokeStyle = C.brown;
  c.lineWidth = Math.max(1.2, s * 0.034);
  if (isDistracted) {
    c.beginPath();
    c.arc(-s * 0.26, -s * 0.20, s * 0.095, -Math.PI * 0.82, -Math.PI * 0.28);
    c.stroke();
    c.beginPath();
    c.arc(s * 0.06, -s * 0.21, s * 0.095, -Math.PI * 0.72, -Math.PI * 0.18);
    c.stroke();
  } else {
    c.beginPath();
    c.arc(-s * 0.12, -s * 0.20, s * 0.105, -Math.PI * 0.78, -Math.PI * 0.22);
    c.stroke();
  }

  c.beginPath();
  c.ellipse(-s * 0.02, s * 0.11, s * 0.085, s * 0.050, 0, 0, Math.PI * 2);
  c.fillStyle = C.blush;
  c.fill();

  if (isDistracted) {
    drawKnitEye(c, -s * 0.25, -s * 0.11, s * 0.068, C, { blinking: isBlinking });
    drawKnitEye(c, s * 0.04, -s * 0.12, s * 0.072, C, { blinking: isBlinking });
  } else if (isBreak) {
    drawKnitEye(c, -s * 0.18, -s * 0.09, s * 0.074, C, { halfSquint: true });
  } else {
    drawKnitEye(c, -s * 0.18, -s * 0.07, s * 0.080, C, { sleeping: true });
  }

  const earRot = isDistracted ? -0.18 : isBreak ? -0.04 : 0.08;
  drawFoldedEar(c, s * 0.27, -s * 0.14, s * 0.86, earRot, 1, C, strokeW);

  c.restore(); // end head

  // 7. Subtle slow-floating "z" breath cue in peaceful Focus Sleep mode
  if (isSleep && opts.showZzz !== false) {
    c.save();
    if (opts.flipX) c.scale(-1, 1);
    const zBaseX = opts.flipX ? s * 0.56 : -s * 0.74;
    const zBaseY = -s * 0.90;
    for (let i = 0; i < 2; i++) {
      const cycle = ((t * 0.26 + i * 0.5) % 1);
      const alpha = Math.sin(cycle * Math.PI) * 0.42;
      if (alpha <= 0.02) continue;
      const zx = zBaseX + Math.sin(cycle * Math.PI * 1.4 + i) * s * 0.10 + (opts.flipX ? 1 : -1) * cycle * s * 0.14;
      const zy = zBaseY - cycle * s * 0.58;
      const fontSize = Math.max(9, Math.round(s * (0.24 + cycle * 0.14)));
      c.font = `600 ${fontSize}px "PingFang SC", "Hiragino Sans GB", sans-serif`;
      c.fillStyle = `rgba(92, 124, 147, ${alpha.toFixed(3)})`;
      c.textAlign = 'center';
      c.textBaseline = 'middle';
      c.fillText('z', zx, zy);
    }
    c.restore();
  }

  c.restore();
}

/**
 * Compute Dabing's 2.5D orbit & cheer pose around the potted tree for the Review Celebration screen.
 */
export function computeDabingCelebrationPose(timeSec = 0) {
  const t = Number(timeSec || 0);
  const cycleSec = 7.2;
  const u = ((t % cycleSec) + cycleSec) % cycleSec / cycleSec;
  const startTheta = 0.38;
  let theta = startTheta;
  let cheering = false;
  let cheerProgress = 0;
  let walking = true;
  let faceX = 0;
  let faceY = 1;
  let jumpZ = 0;

  if (u < 0.72) {
    const w = u / 0.72;
    theta = startTheta + w * Math.PI * 2;
    faceX = -Math.sin(theta) * 158;
    faceY = Math.cos(theta) * 42;
    jumpZ = Math.abs(Math.sin(t * 11.5)) * 6;
  } else {
    cheering = true;
    walking = false;
    cheerProgress = (u - 0.72) / 0.28;
    theta = startTheta;
    faceX = -0.15;
    faceY = 1.0;
    jumpZ = Math.abs(Math.sin(cheerProgress * Math.PI * 3)) * 28;
  }

  const sinT = Math.sin(theta);
  return {
    ox: Math.cos(theta) * 158,
    oy: 78 + sinT * 40,
    behindTree: sinT < -0.05,
    depthScale: 0.94 + 0.14 * sinT,
    cheering,
    cheerProgress,
    walking,
    faceX,
    faceY,
    jumpZ,
  };
}

function drawCheerSparkles(c, s, cheerProgress, t) {
  const specks = [
    { dx: -30, dy: -82, color: '#f59e0b', kind: 'star', phase: 0.0 },
    { dx: 30, dy: -86, color: '#f472b6', kind: 'heart', phase: 0.33 },
    { dx: 0, dy: -94, color: '#10b981', kind: 'star', phase: 0.62 },
  ];
  for (const sp of specks) {
    const p = (cheerProgress * 1.4 + sp.phase) % 1;
    const alpha = Math.sin(p * Math.PI) * 0.92;
    if (alpha <= 0.05) continue;
    const px = (sp.dx + Math.sin(t * 6 + sp.phase * 6) * 4) * s;
    const py = (sp.dy - p * 20) * s;
    const r = (4.6 + Math.sin(p * Math.PI) * 2.2) * s;
    c.save();
    c.globalAlpha = alpha;
    c.fillStyle = sp.color;
    if (sp.kind === 'heart') {
      c.beginPath();
      c.arc(px - r * 0.45, py - r * 0.15, r * 0.58, 0, Math.PI * 2);
      c.arc(px + r * 0.45, py - r * 0.15, r * 0.58, 0, Math.PI * 2);
      c.moveTo(px - r * 0.95, py + r * 0.05);
      c.lineTo(px, py + r * 1.05);
      c.lineTo(px + r * 0.95, py + r * 0.05);
      c.fill();
    } else {
      c.beginPath();
      for (let i = 0; i < 8; i++) {
        const ang = (i * Math.PI) / 4;
        const rad = i % 2 === 0 ? r : r * 0.42;
        if (i === 0) c.moveTo(px + Math.cos(ang) * rad, py + Math.sin(ang) * rad);
        else c.lineTo(px + Math.cos(ang) * rad, py + Math.sin(ang) * rad);
      }
      c.closePath();
      c.fill();
    }
    c.restore();
  }
}

/**
 * Draw real-life high-detail standing / walking / cheering Dabing (Review celebration & hero preview).
 */
export function drawDabingCelebration(c, x, y, scale, pose, timeSec = 0, scarfId = 'classic') {
  const C = getDabingPalette(scarfId);
  const s = scale * (pose.depthScale || 1);
  const t = Number(timeSec || 0);
  const walkCycle = t * 11.5;
  const wag = Math.sin(t * (pose.cheering ? 20 : 10)) * 0.30;
  const scarfSway = Math.sin(t * (pose.cheering ? 12 : pose.walking ? 8 : 2.6)) * (pose.cheering ? 0.16 : pose.walking ? 0.11 : 0.04);
  const strokeW = Math.max(1.15, 1.55 * s);
  const happyEyes = pose.happyEyes !== undefined ? !!pose.happyEyes : true;

  c.save();
  c.translate(x, y);

  // Soft ground shadow
  const shScale = Math.max(0.62, 1 - (pose.jumpZ || 0) * 0.01);
  c.beginPath();
  c.ellipse(0, 4 * s, 38 * s * shScale, 11 * s * shScale, 0, 0, Math.PI * 2);
  c.fillStyle = 'rgba(22, 56, 48, 0.16)';
  c.fill();

  c.translate(0, -(pose.jumpZ || 0) * s);

  const ax = Math.abs(pose.faceX || 0);
  const ay = Math.abs(pose.faceY || 0);
  const flipX = (pose.faceX || 0) < 0;
  const view = pose.viewOverride
    || (pose.cheering
      ? 'front'
      : ay > ax * 1.6
        ? ((pose.faceY || 0) >= 0 ? 'front' : 'back')
        : ax > ay * 1.35
          ? 'side'
          : ((pose.faceY || 0) >= 0 ? 'diag_front' : 'diag_back'));

  c.save();
  if (flipX && view !== 'front' && view !== 'back') c.scale(-1, 1);

  if (view === 'side') {
    const swing = pose.walking ? Math.sin(walkCycle) * 0.36 : 0;

    // Far pair of chunky flared legs with big ivory boots
    drawFlaredKnitLeg(c, -21 * s, -28 * s, 18 * s, 32 * s, -swing * 0.85 + 0.18, C, true);
    drawFlaredKnitLeg(c, 15 * s, -28 * s, 18 * s, 32 * s, swing * 0.85 - 0.06, C, true);

    // Curved knitted tail with signature glacier-blue pom-tip!
    c.save();
    c.translate(-32 * s, -44 * s);
    c.rotate(-0.42 + wag);
    const tailPath = new Path2D();
    tailPath.moveTo(0, -4 * s);
    tailPath.quadraticCurveTo(-14 * s, -10 * s, -22 * s, -3 * s);
    tailPath.quadraticCurveTo(-24 * s, 5 * s, -12 * s, 6 * s);
    tailPath.quadraticCurveTo(-3 * s, 5 * s, 2 * s, 3 * s);
    tailPath.closePath();
    fillClipStroke(c, tailPath, C.greyMain, C.greyStroke, strokeW * 0.88, () => {
      c.beginPath();
      c.arc(-18 * s, -1 * s, 8.5 * s, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft;
      c.fill();
      drawKnitMarks(c, -11 * s, -1 * s, 14 * s, 8 * s, Math.max(2.2, 4.4 * s), C.knitMark);
    });
    c.restore();

    // Authentic curved saddle-back knitted torso + upright cylindrical neck!
    const torsoPath = new Path2D();
    torsoPath.moveTo(-31 * s, -44 * s);
    torsoPath.quadraticCurveTo(-10 * s, -37 * s, 6 * s, -46 * s);
    torsoPath.quadraticCurveTo(9 * s, -58 * s, 10 * s, -66 * s);
    torsoPath.lineTo(27 * s, -65 * s);
    torsoPath.quadraticCurveTo(30 * s, -52 * s, 30 * s, -37 * s);
    torsoPath.quadraticCurveTo(28 * s, -20 * s, 12 * s, -19 * s);
    torsoPath.quadraticCurveTo(-12 * s, -18 * s, -26 * s, -23 * s);
    torsoPath.quadraticCurveTo(-37 * s, -31 * s, -31 * s, -44 * s);
    torsoPath.closePath();

    const torsoGrad = c.createLinearGradient(-34 * s, -64 * s, 30 * s, -18 * s);
    torsoGrad.addColorStop(0, C.greyLight);
    torsoGrad.addColorStop(0.55, C.greyMain);
    torsoGrad.addColorStop(1, C.greyDark);

    fillClipStroke(c, torsoPath, torsoGrad, C.greyStroke, strokeW, () => {
      c.beginPath();
      c.ellipse(-28 * s, -40 * s, 11 * s, 13 * s, -0.32, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft;
      c.fill();
      c.beginPath();
      c.ellipse(24 * s, -33 * s, 11 * s, 14 * s, 0.25, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft;
      c.fill();
      drawKnitMarks(c, 0, -40 * s, 36 * s, 28 * s, Math.max(2.4, 5.2 * s), C.knitMark);
    });

    // Near pair of chunky flared legs with big plush ivory-white boots!
    drawFlaredKnitLeg(c, -23 * s, -27 * s, 19.5 * s, 33 * s, swing + 0.16, C, false);
    drawFlaredKnitLeg(c, 10 * s, -27 * s, 19.5 * s, 33 * s, -swing - 0.04, C, false);

    // Signature knotted 2-tail scarf around upright neck
    drawTwoTailScarf(c, 19 * s, -54 * s, 28 * s, C, scarfSway, 46 * s, 22 * s, strokeW, t);

    // Upright Real-Dabing Head
    c.save();
    c.translate(22 * s, -73 * s);
    c.rotate(-0.08 + (pose.walking ? Math.sin(walkCycle * 2) * 0.03 : 0));

    const headPath = new Path2D();
    headPath.ellipse(0, -1 * s, 19.5 * s, 19 * s, -0.05, 0, Math.PI * 2);
    const hGrad = c.createRadialGradient(-5 * s, -8 * s, 2 * s, 0, 0, 21 * s);
    hGrad.addColorStop(0, C.greyLight);
    hGrad.addColorStop(0.65, C.greyMain);
    hGrad.addColorStop(1, C.greyDark);
    fillClipStroke(c, headPath, hGrad, C.greyStroke, strokeW, () => {
      drawKnitMarks(c, 0, -2 * s, 19 * s, 18 * s, Math.max(2.3, 4.9 * s), C.knitMark);
    });

    const muzPath = new Path2D();
    muzPath.ellipse(15.5 * s, 5 * s, 14.5 * s, 12.2 * s, 0.12, 0, Math.PI * 2);
    const mGrad = c.createRadialGradient(12 * s, 1 * s, 1 * s, 15 * s, 5 * s, 15 * s);
    mGrad.addColorStop(0, '#FFFFFF');
    mGrad.addColorStop(0.65, C.whiteMain);
    mGrad.addColorStop(1, C.whiteShade);
    fillClipStroke(c, muzPath, mGrad, C.greyStroke, strokeW * 0.88, () => {
      drawKnitMarks(c, 15 * s, 5 * s, 14 * s, 11 * s, Math.max(2.2, 4.6 * s), C.whiteKnit);
    });

    c.beginPath();
    c.ellipse(24 * s, 0.5 * s, 4.0 * s, 3.1 * s, 0.15, 0, Math.PI * 2);
    c.fillStyle = C.brown;
    c.fill();

    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.2, 1.55 * s);
    c.lineCap = 'round';
    c.beginPath();
    c.moveTo(24 * s, 3.5 * s);
    c.quadraticCurveTo(25 * s, 7.5 * s, 23 * s, 9.5 * s);
    c.moveTo(14 * s, 8.2 * s);
    c.quadraticCurveTo(22 * s, 14 * s, 28.5 * s, 7.2 * s);
    c.stroke();

    drawKnitEye(c, 8.5 * s, -6.5 * s, 3.3 * s, C, { happy: happyEyes });
    drawKnitEye(c, 18.5 * s, -8.5 * s, 2.5 * s, C, { happy: happyEyes });

    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.1, 1.4 * s);
    c.beginPath();
    c.arc(2.5 * s, -10.5 * s, 5.2 * s, -Math.PI * 0.92, -Math.PI * 0.35);
    c.stroke();

    drawFoldedEar(c, -10.5 * s, -8 * s, 38 * s, 0.24 + (pose.walking ? Math.sin(walkCycle) * 0.08 : 0), -1, C, strokeW);

    c.restore();
  } else if (view === 'back' || view === 'diag_back') {
    const diag = view === 'diag_back';
    const shift = diag ? 8 * s : 0;
    const swing = pose.walking ? Math.sin(walkCycle) * 0.24 : 0;
    const bw = diag ? 25 * s : 22 * s;

    drawFlaredKnitLeg(c, -14 * s, -26 * s, 17 * s, 30 * s, swing * 0.4, C, true);
    drawFlaredKnitLeg(c, 12 * s, -26 * s, 17 * s, 30 * s, -swing * 0.4, C, true);

    const bPath = new Path2D();
    bPath.roundRect(-bw, -54 * s, bw * 2, 37 * s, 18 * s);
    fillClipStroke(c, bPath, C.greyMain, C.greyStroke, strokeW, () => {
      c.beginPath();
      c.ellipse(-shift * 0.3, -34 * s, 15 * s, 13 * s, 0, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft;
      c.fill();
      drawKnitMarks(c, 0, -35 * s, bw, 18 * s, Math.max(2.4, 5.2 * s), C.knitMark);
    });

    const scfPath = new Path2D();
    scfPath.roundRect(-17 * s + shift * 0.3, -57 * s, 34 * s, 12 * s, 6 * s);
    fillClipStroke(c, scfPath, C.scarfMain, C.greyStroke, strokeW * 0.85, null);

    const hx = shift * 0.7, hy = -73 * s;
    const bhPath = new Path2D();
    bhPath.arc(hx, hy, 19.5 * s, 0, Math.PI * 2);
    fillClipStroke(c, bhPath, C.greyMain, C.greyStroke, strokeW, () => {
      drawKnitMarks(c, hx, hy, 19 * s, 19 * s, Math.max(2.3, 5.0 * s), C.knitMark);
    });

    drawFoldedEar(c, hx - 16 * s, hy - 5 * s, 35 * s, 0.22, -1, C, strokeW);
    drawFoldedEar(c, hx + 16 * s, hy - 5 * s, 35 * s, -0.22, 1, C, strokeW);

    c.save();
    c.translate(-shift * 0.4, -30 * s);
    c.rotate(wag);
    const btPath = new Path2D();
    btPath.roundRect(-6 * s, -16 * s, 12 * s, 19 * s, 6 * s);
    fillClipStroke(c, btPath, C.greyDark, C.greyStroke, strokeW * 0.82, () => {
      c.beginPath(); c.arc(0, -13 * s, 7 * s, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft; c.fill();
    });
    c.restore();
  } else {
    const diag = view === 'diag_front';
    const shift = diag ? 9 * s : 0;
    const swing = pose.walking ? Math.sin(walkCycle) * 0.26 : 0;
    const cheerWave = pose.cheering ? Math.sin(t * 16) * 0.42 : 0;
    const bw = diag ? 25 * s : 22 * s;

    c.save();
    c.translate(-shift * 1.1 + (pose.cheering ? 19 * s : -14 * s), -36 * s);
    c.rotate((pose.cheering ? 0.55 : -0.45) + wag * 1.2);
    const ftPath = new Path2D();
    ftPath.roundRect(-5.5 * s, -18 * s, 11 * s, 20 * s, 5.5 * s);
    fillClipStroke(c, ftPath, C.greyDark, C.greyStroke, strokeW * 0.80, () => {
      c.beginPath(); c.arc(0, -15 * s, 6.5 * s, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft; c.fill();
    });
    c.restore();

    if (pose.cheering) {
      drawFlaredKnitLeg(c, -13 * s, -24 * s, 17 * s, 28 * s, 0.10, C, true);
      drawFlaredKnitLeg(c, 13 * s, -24 * s, 17 * s, 28 * s, -0.10, C, true);
    } else {
      drawFlaredKnitLeg(c, -14 * s - shift * 0.3, -26 * s, 18 * s, 30 * s, swing * 0.4 + 0.08, C, false);
      drawFlaredKnitLeg(c, 12 * s + shift * 0.3, -26 * s, 18 * s, 30 * s, -swing * 0.4 - 0.08, C, false);
    }

    const torsoPath = new Path2D();
    torsoPath.roundRect(-bw, -54 * s, bw * 2, 37 * s, 18 * s);
    const fTorsoGrad = c.createLinearGradient(-bw, -54 * s, bw, -17 * s);
    fTorsoGrad.addColorStop(0, C.greyLight);
    fTorsoGrad.addColorStop(0.6, C.greyMain);
    fTorsoGrad.addColorStop(1, C.greyDark);
    fillClipStroke(c, torsoPath, fTorsoGrad, C.greyStroke, strokeW, () => {
      c.beginPath();
      c.ellipse(shift * 0.55, -34 * s, 13.5 * s, 14.5 * s, 0, 0, Math.PI * 2);
      c.fillStyle = C.blueSoft;
      c.fill();
      drawKnitMarks(c, 0, -35 * s, bw, 18 * s, Math.max(2.4, 5.2 * s), C.knitMark);
    });

    if (pose.cheering) {
      for (const side of [-1, 1]) {
        c.save();
        c.translate(side * 20 * s, -41 * s);
        c.rotate(side * (-2.18 + cheerWave));
        drawFlaredKnitLeg(c, 0, 0, 15.5 * s, 26 * s, 0, C, false);
        c.restore();
      }
    }

    drawTwoTailScarf(c, shift * 0.4, -52 * s, 28 * s, C, scarfSway, 40 * s, 20 * s, strokeW, t);

    const hx = shift * 0.8, hy = -73 * s;
    const earLift = pose.cheering ? 0.24 : 0.04;
    drawFoldedEar(c, hx - 18 * s, hy - 5 * s, 37 * s, 0.16 + earLift, -1, C, strokeW);
    drawFoldedEar(c, hx + 18 * s, hy - 5 * s, 37 * s, -0.16 - earLift, 1, C, strokeW);

    const fhPath = new Path2D();
    fhPath.ellipse(hx, hy - 1 * s, 20 * s, 19.5 * s, 0, 0, Math.PI * 2);
    const fhGrad = c.createRadialGradient(hx - 5 * s, hy - 8 * s, 2 * s, hx, hy, 22 * s);
    fhGrad.addColorStop(0, C.greyLight);
    fhGrad.addColorStop(0.65, C.greyMain);
    fhGrad.addColorStop(1, C.greyDark);
    fillClipStroke(c, fhPath, fhGrad, C.greyStroke, strokeW, () => {
      drawKnitMarks(c, hx, hy - 1 * s, 19.5 * s, 19 * s, Math.max(2.3, 4.9 * s), C.knitMark);
    });

    const mx = hx + shift * 0.42;
    const my = hy + 7 * s;
    const fmPath = new Path2D();
    fmPath.ellipse(mx, my, 15 * s, 11.5 * s, 0, 0, Math.PI * 2);
    const fmGrad = c.createRadialGradient(mx - 3 * s, my - 3 * s, 1 * s, mx, my, 16 * s);
    fmGrad.addColorStop(0, '#FFFFFF');
    fmGrad.addColorStop(0.65, C.whiteMain);
    fmGrad.addColorStop(1, C.whiteShade);
    fillClipStroke(c, fmPath, fmGrad, C.greyStroke, strokeW * 0.86, () => {
      drawKnitMarks(c, mx, my, 14 * s, 10.5 * s, Math.max(2.2, 4.6 * s), C.whiteKnit);
    });

    const nx = mx + shift * 0.08;
    const ny = my - 4.2 * s;
    c.beginPath();
    c.ellipse(nx, ny, 4.0 * s, 3.1 * s, 0, 0, Math.PI * 2);
    c.fillStyle = C.brown;
    c.fill();

    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.2, 1.55 * s);
    c.lineCap = 'round';
    c.beginPath();
    c.moveTo(nx, ny + 3.0 * s);
    c.lineTo(nx, ny + 8.5 * s);
    c.moveTo(nx - 6.8 * s, ny + 6.8 * s);
    c.quadraticCurveTo(nx, ny + 12.2 * s, nx + 6.8 * s, ny + 6.8 * s);
    c.stroke();

    c.fillStyle = C.blush;
    c.beginPath();
    c.ellipse(hx - 11 * s + shift * 0.2, hy + 4 * s, 3.8 * s, 2.3 * s, 0, 0, Math.PI * 2);
    c.ellipse(hx + 11 * s + shift * 0.2, hy + 4 * s, 3.8 * s, 2.3 * s, 0, 0, Math.PI * 2);
    c.fill();

    drawKnitEye(c, hx - 7.5 * s + shift * 0.35, hy - 5.5 * s, 3.2 * s, C, { happy: happyEyes });
    drawKnitEye(c, hx + 7.5 * s + shift * 0.35, hy - 5.5 * s, 3.2 * s, C, { happy: happyEyes });

    c.strokeStyle = C.brown;
    c.lineWidth = Math.max(1.1, 1.4 * s);
    c.beginPath();
    c.arc(hx - 11.5 * s + shift * 0.25, hy - 9.5 * s, 4.8 * s, -Math.PI * 0.85, -Math.PI * 0.30);
    c.stroke();
    c.beginPath();
    c.arc(hx + 11.5 * s + shift * 0.25, hy - 9.5 * s, 4.8 * s, -Math.PI * 0.70, -Math.PI * 0.15);
    c.stroke();
  }

  c.restore();

  if (pose.cheering) {
    drawCheerSparkles(c, s, pose.cheerProgress || 0, t);
  }
  c.restore();
}
