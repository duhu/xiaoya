import test from "node:test";
import assert from "node:assert/strict";
import {
  applyCareAction,
  applyGentleCareDecay,
  applyOrchardPetSync,
  computeBondInfo,
  createInitialPetProfile,
  formatLocalDateKey,
  performDailyCheckIn,
  stepPatrolWalk,
} from "../launcher/dabing-pet-engine.js";

test("daily check-in tracks consecutive streaks, idempotency, and level-up", () => {
  const day1 = new Date(2026, 4, 10, 9, 0, 0);
  const day2 = new Date(2026, 4, 11, 9, 0, 0);
  const day4 = new Date(2026, 4, 13, 9, 0, 0);

  const profile = createInitialPetProfile({ bondXp: 12 }, day1);

  const first = performDailyCheckIn(profile, day1);
  assert.equal(first.alreadyCheckedIn, false);
  assert.equal(first.streakDays, 1);
  assert.equal(first.rewardXp, 15);
  assert.equal(first.leveledUp, true); // 12 -> 27 crosses 25 XP -> Lv.2
  assert.equal(first.bond.level, 2);
  assert.equal(profile.lastCheckInDate, formatLocalDateKey(day1));

  // Same-day check-in is idempotent
  const dup = performDailyCheckIn(profile, day1);
  assert.equal(dup.alreadyCheckedIn, true);
  assert.equal(dup.rewardXp, 0);
  assert.equal(dup.streakDays, 1);

  // Next consecutive day increments streak and grants streak bonus
  const second = performDailyCheckIn(profile, day2);
  assert.equal(second.alreadyCheckedIn, false);
  assert.equal(second.streakDays, 2);
  assert.equal(second.rewardXp, 17);

  // Missing a day resets streak back to 1
  const broken = performDailyCheckIn(profile, day4);
  assert.equal(broken.alreadyCheckedIn, false);
  assert.equal(broken.streakDays, 1);
  assert.equal(broken.rewardXp, 15);
});

test("care actions update hydration, fluff, energy, mood, and XP within bounds", () => {
  const profile = createInitialPetProfile({
    mood: 60,
    energy: 40,
    hydration: 50,
    fluff: 45,
    bondXp: 20,
  });

  applyCareAction(profile, "drink");
  assert.equal(profile.hydration, 76);
  assert.equal(profile.energy, 48);
  assert.equal(profile.mood, 65);
  assert.equal(profile.bondXp, 23);

  const groomRes = applyCareAction(profile, "groom");
  assert.equal(profile.fluff, 73);
  assert.equal(groomRes.leveledUp, true); // 23 + 3 = 26 -> Lv.2
  assert.equal(groomRes.bond.title, "针织好友");

  applyCareAction(profile, "patrol");
  assert.equal(profile.energy, 45);
  assert.ok(profile.mood > 65);

  applyCareAction(profile, "snack");
  assert.equal(profile.energy, 59);

  applyCareAction(profile, "play");
  assert.ok(profile.mood <= 100);
});

test("gentle care decay respects 5-minute threshold and child-friendly floors", () => {
  const start = 1_700_000_000_000;
  const profile = createInitialPetProfile({
    mood: 80,
    hydration: 80,
    fluff: 80,
    lastCareTickMs: start,
  });

  assert.equal(applyGentleCareDecay(profile, start + 2 * 60_000), false);
  assert.equal(profile.hydration, 80);

  // Simulate 24 hours away: meters decay gently and never hit 0
  assert.equal(applyGentleCareDecay(profile, start + 24 * 60 * 60_000), true);
  assert.equal(profile.hydration, 25);
  assert.equal(profile.fluff, 25);
  assert.ok(profile.mood >= 30);
});

test("orchard petSync updates scarf and deduplicates focus completion celebration", () => {
  const profile = createInitialPetProfile({ scarfId: "classic", bondXp: 10 });

  const firstSync = applyOrchardPetSync(profile, {
    scarfId: "peach",
    unlockedScarves: ["classic", "apple", "peach"],
    completedSessionsCount: 1,
  });
  assert.equal(firstSync.scarfChanged, true);
  assert.equal(firstSync.focusCelebrated, true);
  assert.equal(profile.scarfId, "peach");
  assert.equal(profile.orchardScarfId, "peach");
  assert.deepEqual(profile.orchardUnlockedScarves, ["classic", "apple", "peach"]);
  assert.equal(profile.bondXp, 20); // +10 XP for focus completion

  // Repeating identical snapshot does not re-trigger celebration or override user manual choice
  profile.scarfId = "starfruit";
  const repeatSync = applyOrchardPetSync(profile, {
    scarfId: "peach",
    unlockedScarves: ["classic", "apple", "peach"],
    completedSessionsCount: 1,
  });
  assert.equal(repeatSync.scarfChanged, false);
  assert.equal(repeatSync.focusCelebrated, false);
  assert.equal(profile.scarfId, "starfruit");
  assert.equal(profile.bondXp, 20);

  // Completing another session triggers celebration once more
  const nextSession = applyOrchardPetSync(profile, {
    scarfId: "peach",
    unlockedScarves: ["classic", "apple", "peach"],
    completedSessionsCount: 2,
  });
  assert.equal(nextSession.focusCelebrated, true);
  assert.equal(profile.bondXp, 30);
  assert.equal(computeBondInfo(profile.bondXp).level, 2);
});

test("stepPatrolWalk advances smoothly, faces movement direction, and clamps to viewport", () => {
  const right = stepPatrolWalk(200, 400, 100, 0.5, 16, 800);
  assert.equal(right.x, 250);
  assert.equal(right.facingLeft, false);
  assert.equal(right.arrived, false);

  const left = stepPatrolWalk(250, 100, 100, 0.5, 16, 800);
  assert.equal(left.x, 200);
  assert.equal(left.facingLeft, true);
  assert.equal(left.arrived, false);

  const arrived = stepPatrolWalk(102, 100, 100, 0.1, 16, 800);
  assert.equal(arrived.x, 100);
  assert.equal(arrived.arrived, true);

  const clamped = stepPatrolWalk(20, -50, 100, 1, 16, 800);
  assert.equal(clamped.x, 16);
  assert.equal(clamped.arrived, true);
});
