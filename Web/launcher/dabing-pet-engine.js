export const PET_TITLES = [
  "暖心小伴",
  "针织好友",
  "贴心大饼",
  "伴学小队长",
  "森林挚友",
  "星光守护犬",
];

export const DEFAULT_UNLOCKED_SCARVES = ["classic", "apple", "peach", "orange", "pear", "cherry", "starfruit"];

export function clampMeter(v, lo = 0, hi = 100) {
  const n = Number(v);
  if (!Number.isFinite(n)) return lo;
  return Math.max(lo, Math.min(hi, n));
}

export function formatLocalDateKey(date = new Date()) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, "0");
  const d = String(date.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function previousDateKey(date = new Date()) {
  const prev = new Date(date.getTime());
  prev.setDate(prev.getDate() - 1);
  return formatLocalDateKey(prev);
}

export function computeBondInfo(bondXp) {
  const xp = Math.max(0, Math.floor(Number(bondXp) || 0));
  const level = 1 + Math.floor(xp / 25);
  const progressInLevel = xp % 25;
  const title = PET_TITLES[Math.min(PET_TITLES.length - 1, level - 1)];
  return { level, xp, progressInLevel, nextLevelXp: 25, title };
}

export function createInitialPetProfile(saved = {}, now = new Date()) {
  const unlocked = Array.isArray(saved.orchardUnlockedScarves)
    ? saved.orchardUnlockedScarves.filter((s) => typeof s === "string")
    : [];
  return {
    visible: saved.visible !== false,
    scarfId: typeof saved.scarfId === "string" ? saved.scarfId : "classic",
    orchardScarfId: typeof saved.orchardScarfId === "string" ? saved.orchardScarfId : null,
    orchardUnlockedScarves: unlocked,
    mood: clampMeter(saved.mood ?? 86, 20, 100),
    energy: clampMeter(saved.energy ?? 82, 20, 100),
    hydration: clampMeter(saved.hydration ?? 78, 20, 100),
    fluff: clampMeter(saved.fluff ?? 84, 20, 100),
    bondXp: Math.max(0, Math.floor(Number(saved.bondXp) || 12)),
    streakDays: Math.max(0, Math.floor(Number(saved.streakDays) || 0)),
    lastCheckInDate: typeof saved.lastCheckInDate === "string" ? saved.lastCheckInDate : null,
    lastCareTickMs: typeof saved.lastCareTickMs === "number" ? saved.lastCareTickMs : now.getTime(),
    completedFocusObserved: Math.max(0, Math.floor(Number(saved.completedFocusObserved) || 0)),
    posX: typeof saved.posX === "number" ? saved.posX : null,
    posY: typeof saved.posY === "number" ? saved.posY : null,
    flipX: Boolean(saved.flipX),
  };
}

/**
 * Gentle time-based care decay (never goes below 25 so the pet always feels warm and child-friendly).
 */
export function applyGentleCareDecay(profile, nowMs) {
  const prevMs = Number(profile.lastCareTickMs || nowMs);
  const elapsedMinutes = Math.max(0, (nowMs - prevMs) / 60_000);
  if (elapsedMinutes < 5) return false;

  const steps = Math.min(24, elapsedMinutes / 30);
  profile.hydration = clampMeter(profile.hydration - steps * 3.5, 25, 100);
  profile.fluff = clampMeter(profile.fluff - steps * 2.5, 25, 100);
  profile.mood = clampMeter(profile.mood - steps * 1.5, 30, 100);
  profile.lastCareTickMs = nowMs;
  return true;
}

export function performDailyCheckIn(profile, now = new Date()) {
  const todayKey = formatLocalDateKey(now);
  if (profile.lastCheckInDate === todayKey) {
    return {
      alreadyCheckedIn: true,
      streakDays: profile.streakDays,
      rewardXp: 0,
      leveledUp: false,
      bond: computeBondInfo(profile.bondXp),
    };
  }

  const prevLevel = computeBondInfo(profile.bondXp).level;
  const yesterdayKey = previousDateKey(now);
  if (profile.lastCheckInDate === yesterdayKey) {
    profile.streakDays += 1;
  } else {
    profile.streakDays = 1;
  }
  profile.lastCheckInDate = todayKey;

  const bonus = Math.min(10, Math.max(0, (profile.streakDays - 1) * 2));
  const rewardXp = 15 + bonus;
  profile.bondXp += rewardXp;
  profile.mood = clampMeter(profile.mood + 14, 0, 100);
  profile.energy = clampMeter(profile.energy + 10, 0, 100);
  const bond = computeBondInfo(profile.bondXp);

  return {
    alreadyCheckedIn: false,
    streakDays: profile.streakDays,
    rewardXp,
    leveledUp: bond.level > prevLevel,
    bond,
  };
}

export function applyCareAction(profile, action) {
  const prevLevel = computeBondInfo(profile.bondXp).level;
  switch (action) {
    case "pet":
      profile.mood = clampMeter(profile.mood + 6, 0, 100);
      profile.bondXp += 2;
      break;
    case "drink":
      profile.hydration = clampMeter(profile.hydration + 26, 0, 100);
      profile.energy = clampMeter(profile.energy + 8, 0, 100);
      profile.mood = clampMeter(profile.mood + 5, 0, 100);
      profile.bondXp += 3;
      break;
    case "groom":
      profile.fluff = clampMeter(profile.fluff + 28, 0, 100);
      profile.mood = clampMeter(profile.mood + 10, 0, 100);
      profile.bondXp += 3;
      break;
    case "snack":
      profile.mood = clampMeter(profile.mood + 7, 0, 100);
      profile.energy = clampMeter(profile.energy + 14, 0, 100);
      profile.bondXp += 3;
      break;
    case "play":
      profile.mood = clampMeter(profile.mood + 8, 0, 100);
      profile.energy = clampMeter(profile.energy - 4, 20, 100);
      profile.bondXp += 3;
      break;
    case "patrol":
      profile.mood = clampMeter(profile.mood + 5, 0, 100);
      profile.energy = clampMeter(profile.energy - 3, 20, 100);
      profile.bondXp += 2;
      break;
    case "focus_complete":
      profile.mood = clampMeter(profile.mood + 15, 0, 100);
      profile.energy = clampMeter(profile.energy + 6, 0, 100);
      profile.bondXp += 10;
      break;
    default:
      break;
  }
  const bond = computeBondInfo(profile.bondXp);
  return { leveledUp: bond.level > prevLevel, bond };
}

/**
 * Applies synced orchard scarf / session reward snapshot emitted by focus-timer (小米成长).
 */
export function applyOrchardPetSync(profile, petSync) {
  if (!petSync || typeof petSync !== "object") {
    return { scarfChanged: false, focusCelebrated: false };
  }
  let scarfChanged = false;
  let focusCelebrated = false;

  if (Array.isArray(petSync.unlockedScarves)) {
    profile.orchardUnlockedScarves = petSync.unlockedScarves.filter((s) => typeof s === "string");
  }
  if (typeof petSync.scarfId === "string" && petSync.scarfId.trim()) {
    const nextScarf = petSync.scarfId.trim();
    if (profile.orchardScarfId !== nextScarf) {
      profile.orchardScarfId = nextScarf;
      profile.scarfId = nextScarf;
      scarfChanged = true;
    }
  }
  const completedCount = Math.max(0, Math.floor(Number(petSync.completedSessionsCount) || 0));
  if (completedCount > profile.completedFocusObserved) {
    profile.completedFocusObserved = completedCount;
    applyCareAction(profile, "focus_complete");
    focusCelebrated = true;
  }
  return { scarfChanged, focusCelebrated };
}

export function stepPatrolWalk(posX, targetX, velocityPxPerSec, dt, minX, maxX) {
  const dx = targetX - posX;
  const dist = Math.abs(dx);
  const step = Math.max(0, velocityPxPerSec * dt);
  if (dist <= step + 2) {
    return {
      x: clampMeter(targetX, minX, maxX),
      arrived: true,
      facingLeft: dx < 0,
    };
  }
  const dir = dx >= 0 ? 1 : -1;
  const nextX = clampMeter(posX + dir * step, minX, maxX);
  return {
    x: nextX,
    arrived: nextX === minX || nextX === maxX,
    facingLeft: dir < 0,
  };
}
