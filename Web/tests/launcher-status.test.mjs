import assert from "node:assert/strict";
import { test } from "node:test";
import { describeConnection } from "../launcher/status.js";

test("distinguishes each backend state and retains queued progress", () => {
  assert.equal(describeConnection({ backendState: "online", pendingSyncCount: 0 }).label, "家庭服务在线");
  assert.equal(describeConnection({ backendState: "offline", pendingSyncCount: 0 }).label, "离线模式");
  assert.equal(describeConnection({ backendState: "auth_required", pendingSyncCount: 2 }).label, "需家长重新绑定 · 待同步 2");
  assert.equal(describeConnection({ backendState: "degraded", pendingSyncCount: 0 }).label, "家庭服务暂不稳定");
  assert.equal(describeConnection({ online: true }).className, "status-pill");
});
