import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createFocusOutboxSync } from "../apps/focus-timer/focus-sync.js";
import { createHoldToTalkController } from "../apps/focus-timer/mic-controller.js";
import { lintXiaoyaUISource } from "../../Ops/lint-repo.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = resolve(__dirname, "..", "..");

function makeMemoryStorage() {
  const map = new Map();
  return new Proxy(
    {},
    {
      get(_, prop) {
        if (prop === "getItem") return (k) => (map.has(k) ? map.get(k) : null);
        if (prop === "setItem") return (k, v) => map.set(k, String(v));
        if (prop === "removeItem") return (k) => map.delete(k);
        return map.get(String(prop));
      },
      ownKeys() {
        return Array.from(map.keys());
      },
      getOwnPropertyDescriptor(_, prop) {
        if (map.has(String(prop))) {
          return { enumerable: true, configurable: true, value: map.get(String(prop)) };
        }
        return undefined;
      },
    }
  );
}

// ---------------------------------------------------------------------------
// Finding #1: Focus sync retains records on 503/401 & persists two-step state
// ---------------------------------------------------------------------------
test("focus sync retains record across 503 + restart + 200, handles 401 re-pair, and separates homework writeback step", async () => {
  const storage = makeMemoryStorage();
  const serverSessions = [];
  const serverHomeworkUpdates = [];
  let sessionMode = "503";
  let homeworkMode = "503";

  const requestApi = async (path, opts) => {
    const body = JSON.parse(opts.body);
    if (path === "/api/v1/sessions") {
      if (sessionMode === "503") return { status: 503, ok: false, data: { ok: false, error: "service_unavailable" } };
      if (sessionMode === "401") return { status: 401, ok: false, data: { ok: false, error: "unauthorized" } };
      serverSessions.push(body.id);
      return { status: 200, ok: true, data: { ok: true, starBalance: 12 } };
    }
    if (path.startsWith("/api/v1/homework/items/")) {
      if (homeworkMode === "503") return { status: 503, ok: false, data: { ok: false, error: "temporarily_unavailable" } };
      serverHomeworkUpdates.push(path);
      return { status: 200, ok: true, data: { ok: true } };
    }
    return { status: 404, ok: false, data: { ok: false, error: "not_found" } };
  };

  // Boot #1: Enqueue record and hit HTTP 503
  const pending1 = new Map();
  const outbox1 = createFocusOutboxSync({
    pendingFocus: pending1,
    storage,
    requestApi,
    homeworkPayload: (p) => ({ sessionId: p.id }),
  });

  outbox1.enqueueFocus({
    payload: { id: "sess-1", goal: "数学", total: 600000 },
    homeworkId: "hw-42",
  });
  await outbox1.flushPendingFocus();

  // MUST NOT be deleted on 503
  assert.equal(pending1.size, 1);
  assert.ok(storage.getItem("xiaomi_growth_pending_focus_sess-1"));
  assert.equal(serverSessions.length, 0);

  // Boot #2 (simulated page restart): 401 unauthorized -> still retained
  sessionMode = "401";
  let authNotified = 0;
  const pending2 = new Map();
  const outbox2 = createFocusOutboxSync({
    pendingFocus: pending2,
    storage,
    requestApi,
    homeworkPayload: (p) => ({ sessionId: p.id }),
    onAuthRequired: () => { authNotified += 1; },
  });
  await outbox2.flushPendingFocus();
  assert.equal(authNotified, 1);
  assert.equal(pending2.size, 1);
  assert.ok(storage.getItem("xiaomi_growth_pending_focus_sess-1"));

  // Re-paired: Step 1 (sessions) returns 200, Step 2 (homework) fails with 503
  sessionMode = "200";
  homeworkMode = "503";
  await outbox2.flushPendingFocus();
  assert.equal(serverSessions.length, 1);
  assert.equal(serverHomeworkUpdates.length, 0);
  assert.equal(pending2.size, 1);
  const persistedMid = JSON.parse(storage.getItem("xiaomi_growth_pending_focus_sess-1"));
  assert.equal(persistedMid.sessionSynced, true);
  assert.equal(persistedMid.homeworkSynced, false);

  // Boot #3 (another restart): homework recovers (200) -> session NOT resubmitted, record cleared!
  homeworkMode = "200";
  const pending3 = new Map();
  const outbox3 = createFocusOutboxSync({
    pendingFocus: pending3,
    storage,
    requestApi,
    homeworkPayload: (p) => ({ sessionId: p.id }),
  });
  await outbox3.flushPendingFocus();
  assert.deepEqual(serverSessions, ["sess-1"], "session must only be posted once");
  assert.deepEqual(serverHomeworkUpdates, ["/api/v1/homework/items/hw-42"]);
  assert.equal(pending3.size, 0);
  assert.equal(storage.getItem("xiaomi_growth_pending_focus_sess-1"), null);

  // Permanent 400 rejection retains diagnostic and removes from active queue
  const rejected = [];
  const outbox4 = createFocusOutboxSync({
    pendingFocus: new Map(),
    storage,
    requestApi: async () => ({ status: 400, ok: false, data: { ok: false, error: "invalid_payload" } }),
    homeworkPayload: (p) => p,
    onRejected: (d) => rejected.push(d),
  });
  outbox4.enqueueFocus({ payload: { id: "sess-bad" } });
  await outbox4.flushPendingFocus();
  assert.equal(rejected.length, 1);
  assert.equal(rejected[0].reason, "invalid_payload");
  assert.ok(storage.getItem("xiaomi_growth_rejected_focus_sess-bad"));
});

// ---------------------------------------------------------------------------
// Finding #9: Hold-to-talk mic race safety
// ---------------------------------------------------------------------------
test("hold-to-talk stops tracks and never starts recording if released before getUserMedia resolves", async () => {
  let resolveGUM;
  let stoppedCount = 0;
  let audioCtxCreated = 0;
  let recognizedCount = 0;
  const recordingStates = [];

  const fakeStream = {
    getTracks: () => [{ stop: () => { stoppedCount += 1; } }],
  };

  const mic = createHoldToTalkController({
    getUserMedia: () => new Promise((r) => { resolveGUM = r; }),
    createAudioContext: () => {
      audioCtxCreated += 1;
      return {
        sampleRate: 16000,
        destination: {},
        createMediaStreamSource: () => ({ connect() {}, disconnect() {} }),
        createScriptProcessor: () => ({ connect() {}, disconnect() {}, onaudioprocess: null }),
        close: async () => {},
      };
    },
    encodeWavBase64: () => "UklGRg==",
    onRecordingStateChange: (rec) => recordingStates.push(rec),
    onRecognizeAudio: async () => { recognizedCount += 1; },
  });

  // Press, then release BEFORE getUserMedia resolves
  const startPromise = mic.startPress();
  await mic.endPress({ cancel: false });
  resolveGUM(fakeStream);
  await startPromise;

  assert.equal(stoppedCount, 1, "late-resolved mic track must be stopped immediately");
  assert.equal(audioCtxCreated, 0, "AudioContext must not be created after release");
  assert.equal(recognizedCount, 0, "must not send audio");
  assert.equal(mic.isRecording(), false);
  assert.ok(!recordingStates.includes(true));
});

test("hold-to-talk handles normal hold, rapid double press, cancel/suspend, and mid-init error cleanup", async () => {
  const streams = [];
  const makeStream = () => {
    const s = { stopped: false, getTracks: () => [{ stop: () => { s.stopped = true; } }] };
    streams.push(s);
    return s;
  };

  let recognized = [];
  let ctxClosed = 0;
  let lastProcessor = null;

  const mic = createHoldToTalkController({
    getUserMedia: async () => makeStream(),
    createAudioContext: () => ({
      sampleRate: 16000,
      destination: {},
      createMediaStreamSource: () => ({ connect() {}, disconnect() {} }),
      createScriptProcessor: () => {
        lastProcessor = { connect() {}, disconnect() {}, onaudioprocess: null };
        return lastProcessor;
      },
      close: async () => { ctxClosed += 1; },
    }),
    encodeWavBase64: (chunks) => `wav:${chunks.length}`,
    onRecognizeAudio: async (wav) => { recognized.push(wav); },
  });

  // 1. Normal hold -> collect chunk -> release -> sends audio & cleans up
  await mic.startPress();
  assert.equal(mic.isRecording(), true);
  lastProcessor.onaudioprocess({ inputBuffer: { getChannelData: () => new Float32Array([0.1, 0.2]) } });
  await mic.endPress({ cancel: false });
  assert.equal(mic.isRecording(), false);
  assert.equal(streams[0].stopped, true);
  assert.equal(ctxClosed, 1);
  assert.deepEqual(recognized, ["wav:1"]);

  // 2. Cancel/suspend while holding -> stops tracks, does NOT send audio
  await mic.startPress();
  lastProcessor.onaudioprocess({ inputBuffer: { getChannelData: () => new Float32Array([0.3]) } });
  await mic.cancel();
  assert.equal(streams[1].stopped, true);
  assert.deepEqual(recognized, ["wav:1"]);

  // 3. Mid-init error cleans up already-acquired stream
  let errCaught = null;
  const badStream = makeStream();
  const failingMic = createHoldToTalkController({
    getUserMedia: async () => badStream,
    createAudioContext: () => { throw new Error("audio_ctx_failed"); },
    encodeWavBase64: () => "",
    onError: (e) => { errCaught = e; },
  });
  await failingMic.startPress();
  assert.equal(badStream.stopped, true);
  assert.equal(failingMic.isRecording(), false);
  assert.equal(errCaught?.message, "audio_ctx_failed");
});

// ---------------------------------------------------------------------------
// Findings #4 & #7: CLI install-app.mjs strict appId validation + rollback auth
// ---------------------------------------------------------------------------
function makeMinimalAppDir(root, id, version, capabilities = []) {
  const dir = join(root, `${id}-${version}`);
  mkdirSync(dir, { recursive: true });
  writeFileSync(
    join(dir, "manifest.json"),
    JSON.stringify({
      schemaVersion: 1,
      id,
      name: `App ${version}`,
      version,
      type: "web",
      category: "training",
      icon: "icon.svg",
      entry: { kind: "bundled", path: "index.html" },
      capabilities,
      offline: "bundled",
    })
  );
  writeFileSync(join(dir, "icon.svg"), "<svg xmlns='http://www.w3.org/2000/svg'></svg>");
  writeFileSync(join(dir, "index.html"), "<!doctype html><html><body>ok</body></html>");
  return dir;
}

test("CLI install-app.mjs rejects traversal/invalid appIds and preserves rollback auth snapshots", () => {
  const work = mkdtempSync(join(tmpdir(), "xiaoya-cli-reg-"));
  const storageRoot = join(work, "storage");
  const sentinelFile = join(storageRoot, "keep-me.txt");
  const cli = join(REPO_ROOT, "Ops", "install-app.mjs");

  try {
    mkdirSync(storageRoot, { recursive: true });
    writeFileSync(sentinelFile, "precious");

    const v1Dir = makeMinimalAppDir(work, "math-quiz", "1.0.0", ["app.storage.rw"]);
    const v2Dir = makeMinimalAppDir(work, "math-quiz", "2.0.0", []);

    // Install v1 (with app.storage.rw)
    execFileSync(process.execPath, [cli, "--storage-root", storageRoot, v1Dir], { stdio: "pipe" });
    let policy = JSON.parse(readFileSync(join(storageRoot, "installed-apps-policy.json"), "utf8"));
    assert.deepEqual(policy.apps["math-quiz"].allowedCapabilities, ["app.storage.rw"]);

    // Upgrade to v2 (empty capabilities) -> saves v1 rollback auth snapshot
    execFileSync(process.execPath, [cli, "--storage-root", storageRoot, v2Dir], { stdio: "pipe" });
    policy = JSON.parse(readFileSync(join(storageRoot, "installed-apps-policy.json"), "utf8"));
    assert.deepEqual(policy.apps["math-quiz"].allowedCapabilities, []);
    assert.ok(existsSync(join(storageRoot, "InstalledApps", ".rollback", "math-quiz.auth.json")));

    // Finding #4: Reject invalid/traversal appIds on both --uninstall and --rollback
    for (const badId of ["..", "../keep-me.txt", ".", "math-quiz/sub", "Bad_ID"]) {
      for (const flag of ["--uninstall", "--rollback"]) {
        const res = spawnSync(process.execPath, [cli, "--storage-root", storageRoot, flag, badId], {
          encoding: "utf8",
        });
        assert.notEqual(res.status, 0, `${flag} ${badId} must fail`);
      }
    }
    assert.equal(readFileSync(sentinelFile, "utf8"), "precious");
    assert.ok(existsSync(join(storageRoot, "InstalledApps", "math-quiz", "manifest.json")));

    // Finding #7: Rollback restores v1 manifest AND v1 authorization snapshot!
    execFileSync(process.execPath, [cli, "--storage-root", storageRoot, "--rollback", "math-quiz"], { stdio: "pipe" });
    const restoredManifest = JSON.parse(
      readFileSync(join(storageRoot, "InstalledApps", "math-quiz", "manifest.json"), "utf8")
    );
    assert.equal(restoredManifest.version, "1.0.0");
    policy = JSON.parse(readFileSync(join(storageRoot, "installed-apps-policy.json"), "utf8"));
    assert.deepEqual(policy.apps["math-quiz"].allowedCapabilities, ["app.storage.rw"]);

    // Legacy rollback without .auth.json requiring extra capabilities requires --approve-escalation
    rmSync(join(storageRoot, "InstalledApps", ".rollback", "math-quiz.auth.json"));
    // Rollback to v2 (no extra caps) succeeds, then remove auth again and try rolling back to v1 (needs app.storage.rw)
    execFileSync(process.execPath, [cli, "--storage-root", storageRoot, "--rollback", "math-quiz"], { stdio: "pipe" });
    rmSync(join(storageRoot, "InstalledApps", ".rollback", "math-quiz.auth.json"));
    const blocked = spawnSync(process.execPath, [cli, "--storage-root", storageRoot, "--rollback", "math-quiz"], {
      encoding: "utf8",
    });
    assert.equal(blocked.status, 3);
    // Approving escalation succeeds
    execFileSync(
      process.execPath,
      [cli, "--storage-root", storageRoot, "--rollback", "math-quiz", "--approve-escalation"],
      { stdio: "pipe" }
    );
    policy = JSON.parse(readFileSync(join(storageRoot, "installed-apps-policy.json"), "utf8"));
    assert.deepEqual(policy.apps["math-quiz"].allowedCapabilities, ["app.storage.rw"]);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
});

// ---------------------------------------------------------------------------
// Finding #8: Release uninstall .command passes --uninstall and propagates status
// ---------------------------------------------------------------------------
test("package-release.sh builds drag-and-drop DMG and release-sign.mjs signs & verifies Ed25519 manifests", () => {
  const pkgScript = readFileSync(join(REPO_ROOT, "Ops", "package-release.sh"), "utf8");
  assert.ok(pkgScript.includes('ln -s /Applications "$STAGE_DIR/Applications"'), "DMG must include Applications drag-and-drop symlink");
  assert.ok(pkgScript.includes("Ops/release-sign.mjs"), "package-release.sh must generate launcher-release.json via release-sign.mjs");
  assert.ok(!pkgScript.includes("点我一键安装并设置家长PIN.command"), "DMG should no longer require terminal .command installer scripts");

  const signScript = join(REPO_ROOT, "Ops", "release-sign.mjs");
  const work = mkdtempSync(join(tmpdir(), "xiaoya-release-sign-"));
  try {
    const keyPath = join(work, "release.pem");
    const zipPath = join(work, "XiaoyaLauncher-1.0.4-universal.zip");
    const manifestPath = join(work, "launcher-release.json");
    writeFileSync(zipPath, Buffer.from("synthetic-universal-zip-payload"));

    const keygen = spawnSync(process.execPath, [signScript, "keygen", "--out", keyPath], { encoding: "utf8" });
    assert.equal(keygen.status, 0, keygen.stderr);
    const originalPem = readFileSync(keyPath, "utf8");
    const pubMatch = keygen.stdout.match(/XIAOYA_UPDATE_PUBLIC_KEY=([A-Za-z0-9+/=]+)/);
    assert.ok(pubMatch, "keygen must output base64 public key");
    const pubKey = pubMatch[1];

    // Overwriting an existing signing key must be refused unless --force-overwrite is passed
    const overwriteAttempt = spawnSync(process.execPath, [signScript, "keygen", "--out", keyPath], { encoding: "utf8" });
    assert.notEqual(overwriteAttempt.status, 0, "keygen must refuse to overwrite an existing signing key");
    assert.equal(readFileSync(keyPath, "utf8"), originalPem, "existing signing key bytes must remain intact");

    const signed = spawnSync(
      process.execPath,
      [signScript, "sign", "--zip", zipPath, "--version", "1.0.4", "--build", "5", "--key", keyPath, "--out", manifestPath],
      { encoding: "utf8" }
    );
    assert.equal(signed.status, 0, signed.stderr);

    const verified = spawnSync(
      process.execPath,
      [signScript, "verify", "--manifest", manifestPath, "--pubkey", pubKey],
      { encoding: "utf8" }
    );
    assert.equal(verified.status, 0, verified.stderr);

    // Tampering with byteSize must break Ed25519 verification
    const tampered = JSON.parse(readFileSync(manifestPath, "utf8"));
    tampered.byteSize += 1;
    writeFileSync(manifestPath, JSON.stringify(tampered));
    const badVerify = spawnSync(
      process.execPath,
      [signScript, "verify", "--manifest", manifestPath, "--pubkey", pubKey],
      { encoding: "utf8" }
    );
    assert.notEqual(badVerify.status, 0);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
});

test("release_flow.py rehearses SQLite migration integrity and FK checks before switching current symlink", () => {
  const src = readFileSync(join(REPO_ROOT, "Ops", "release_flow.py"), "utf8");
  const migratePos = src.indexOf("database.migrate(db_path)");
  const integrityPos = src.indexOf("PRAGMA integrity_check");
  const fkPos = src.indexOf("PRAGMA foreign_key_check");
  const symlinkPos = src.indexOf('ln -sfn "releases/${COMMIT}" "${PLATFORM_ROOT}/current"');
  assert.ok(migratePos > 0, "release_flow.py must rehearse database.migrate(db_path)");
  assert.ok(integrityPos > migratePos, "release_flow.py must run PRAGMA integrity_check after migrate");
  assert.ok(fkPos > migratePos, "release_flow.py must run PRAGMA foreign_key_check after migrate");
  assert.ok(symlinkPos > fkPos && symlinkPos > integrityPos, "migration rehearsal must finish before switching current symlink");
});

test("lintXiaoyaUISource enforces E14 (icon container <= 28pt) and E15 (card outside ScrollView)", () => {
  const rel = "Packages/XiaoyaUI/Sources/XiaoyaUI/SampleCardView.swift";

  // E14: rejects 30x30 and 44x44 icon containers wrapping Image(systemName:)
  const e14Thirty = lintXiaoyaUISource(
    rel,
    `ZStack {\n  Circle().fill(.blue)\n  Image(systemName: "book")\n}\n.frame(width: 30, height: 30)`
  );
  assert.ok(e14Thirty.some((v) => v.includes("E14-xiaoyaui-icon-container-max-28")), "30x30 icon container must fail E14");

  const e14Medallion = lintXiaoyaUISource(
    rel,
    `Image(systemName: "star.fill")\n  .frame(width: 44, height: 44)`
  );
  assert.ok(e14Medallion.some((v) => v.includes("E14-xiaoyaui-icon-container-max-28")), "44x44 medallion must fail E14");

  // E14: allows 28x28 and explicit opt-out comment
  const e14Allowed28 = lintXiaoyaUISource(
    rel,
    `ZStack {\n  Image(systemName: "book")\n}\n.frame(width: 28, height: 28)`
  );
  assert.equal(e14Allowed28.length, 0, "28x28 icon container must pass E14");

  const e14OptOut = lintXiaoyaUISource(
    rel,
    `Image(systemName: "book")\n  .frame(width: 40, height: 40) // lint:allow-large-icon`
  );
  assert.equal(e14OptOut.length, 0, "explicit lint:allow-large-icon must pass E14");

  // E15: rejects .xiaoyaPaperCard placed inside ScrollView
  const e15Bad = lintXiaoyaUISource(
    rel,
    `ScrollView {\n  VStack {\n    Text("hi")\n  }\n  .xiaoyaPaperCard(cornerRadius: 18, padding: 12)\n}`
  );
  assert.ok(e15Bad.some((v) => v.includes("E15-xiaoyaui-card-outside-scrollview")), ".xiaoyaPaperCard inside ScrollView must fail E15");

  // E15: allows .xiaoyaPaperCard wrapping ScrollView and explicit opt-out
  const e15Good = lintXiaoyaUISource(
    rel,
    `ScrollView {\n  VStack {\n    Text("hi")\n  }\n}\n.xiaoyaPaperCard(cornerRadius: 18, padding: 0)`
  );
  assert.equal(e15Good.length, 0, ".xiaoyaPaperCard outside ScrollView must pass E15");

  const e15OptOut = lintXiaoyaUISource(
    rel,
    `ScrollView {\n  VStack { Text("hi") }.xiaoyaPaperCard(cornerRadius: 18, padding: 12) // lint:allow-card-in-scroll\n}`
  );
  assert.equal(e15OptOut.length, 0, "explicit lint:allow-card-in-scroll must pass E15");
});
