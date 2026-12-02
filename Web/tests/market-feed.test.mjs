import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startLocalMarketServer } from "../../Ops/market-feed.mjs";

test("local static market feed builds compliant .xiaoyaapp packages, serves HTTP feed, and verifies SHA-256", async () => {
  const tempOut = mkdtempSync(join(tmpdir(), "xiaoya-market-test-"));
  let handle = null;
  try {
    handle = await startLocalMarketServer({
      host: "127.0.0.1",
      port: 0,
      outDir: tempOut,
    });

    const feedRes = await fetch(handle.feedURL);
    assert.equal(feedRes.status, 200);
    const feed = await feedRes.json();
    assert.equal(feed.schemaVersion, 1);
    assert.ok(Array.isArray(feed.apps) && feed.apps.length >= 1);

    const mentalMath = feed.apps.find((a) => a.id === "mental-math");
    assert.ok(mentalMath, "mental-math sample app should be present in feed");
    assert.equal(mentalMath.supportsDesktopWidget, true);
    assert.ok(mentalMath.sha256 && mentalMath.sha256.length === 64);

    // Download package and verify SHA-256 matches manifest digest
    const pkgRes = await fetch(mentalMath.downloadURL);
    assert.equal(pkgRes.status, 200);
    const pkgBuf = Buffer.from(await pkgRes.arrayBuffer());
    assert.equal(pkgBuf.length, mentalMath.sizeBytes);
    const actualSha = createHash("sha256").update(pkgBuf).digest("hex");
    assert.equal(actualSha, mentalMath.sha256);

    // Alias /apps-feed.json also works
    const aliasRes = await fetch(`http://127.0.0.1:${handle.port}/apps-feed.json`);
    assert.equal(aliasRes.status, 200);

    // Path traversal / non-.xiaoyaapp requests are rejected
    const badRes = await fetch(`http://127.0.0.1:${handle.port}/packages/..%2Fmarket-feed.json`);
    assert.ok(badRes.status === 403 || badRes.status === 404);
  } finally {
    if (handle?.server) {
      await new Promise((r) => handle.server.close(r));
    }
    rmSync(tempOut, { recursive: true, force: true });
  }
});
