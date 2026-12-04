import assert from "node:assert/strict";
import { test } from "node:test";
import { timerSnapshot } from "../launcher/timer-widget.js";

test("desktop timer uses timestamps for both modes and stops at zero", () => {
  const timer = { mode: "countdown", minutes: 1, elapsedMs: 10_000, startedAt: 1_000 };
  assert.equal(timerSnapshot(timer, 4_200).text, "00:47");
  assert.equal(timerSnapshot({ ...timer, startedAt: null }, 4_200).text, "00:50");
  assert.deepEqual(timerSnapshot(timer, 65_000), {
    text: "00:00", elapsed: 60_000, finished: true, running: false,
  });
  assert.deepEqual(timerSnapshot({ ...timer, mode: "stopwatch", elapsedMs: 3_600_000 }, 64_400), {
    text: "1:01:03", elapsed: 3_663_400, finished: false, running: true,
  });
});
