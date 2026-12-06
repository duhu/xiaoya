import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { validateAppDirectory } from "../../Ops/validate-app.mjs";

const repoRoot = resolve(import.meta.dirname, "../..");

function makeMinimalValidApp(dir, overrides = {}) {
  const manifest = {
    schemaVersion: 1,
    id: "sample-app",
    name: "示例学习工具",
    version: "1.0.0",
    type: "web",
    category: "training",
    icon: "icon.svg",
    entry: { kind: "bundled", path: "index.html" },
    capabilities: ["app.storage.rw"],
    offline: "bundled",
    desktopWidget: {
      enabled: true,
      minColSpan: 4,
      minRowSpan: 3,
      defaultColSpan: 5,
      defaultRowSpan: 4,
    },
    connectOrigins: ["http://127.0.0.1:8090"],
    ...overrides,
  };
  writeFileSync(join(dir, "manifest.json"), JSON.stringify(manifest, null, 2));
  writeFileSync(join(dir, "icon.svg"), "<svg xmlns='http://www.w3.org/2000/svg'></svg>");
  writeFileSync(
    join(dir, "index.html"),
    `<!DOCTYPE html><html><head><link rel="stylesheet" href="./style.css"></head><body><script type="module" src="./main.js"></script></body></html>`
  );
  writeFileSync(join(dir, "style.css"), "html,body{margin:0;width:100%;height:100%;}");
  writeFileSync(join(dir, "main.js"), "console.log('ready');");
}

test("all real bundled apps in Web/apps pass compliance validator", () => {
  for (const appId of ["demo-hello", "demo-reader", "focus-timer"]) {
    const res = validateAppDirectory(join(repoRoot, "Web", "apps", appId));
    assert.equal(res.ok, true, `${appId} failed: ${JSON.stringify(res.errors)}`);
  }
});

test("validator accepts app window settings and rejects invalid fields", (t) => {
  const appDir = mkdtempSync(join(tmpdir(), "xiaoya-val-window-"));
  t.after(() => rmSync(appDir, { recursive: true, force: true }));
  const window = {
    defaultSize: "compact", defaultWidth: 700, defaultHeight: 510,
    minWidth: 360, minHeight: 300, resizable: false,
    titleBarStyle: "immersive", confirmOnClose: "whenActive",
  };

  makeMinimalValidApp(appDir, { window });
  const valid = validateAppDirectory(appDir);
  assert.equal(valid.ok, true, JSON.stringify(valid.errors));

  makeMinimalValidApp(appDir, {
    window: { ...window, defaultWidth: 2401, resizable: "false", unknown: true },
  });
  const invalid = validateAppDirectory(appDir);
  assert.equal(invalid.ok, false);
  const errors = invalid.errors.filter((entry) => entry.code === "INVALID_WINDOW_SPEC");
  assert.equal(errors.length, 3);
  for (const field of ["defaultWidth", "resizable", "unknown"]) {
    assert.ok(errors.some((entry) => entry.message.includes(field)));
  }
});

test("validator catches inline scripts, inline events, CDN links, bad origins, unknown keys, and symlink escapes", () => {
  const work = mkdtempSync(join(tmpdir(), "xiaoya-val-"));
  const appDir = join(work, "sample-app");
  const outsideFile = join(work, "secret.js");
  mkdirSync(appDir, { recursive: true });
  writeFileSync(outsideFile, "alert(1)");

  try {
    makeMinimalValidApp(appDir, {
      unknownField: true,
      connectOrigins: ["http://127.0.0.1:8090/api"],
    });
    writeFileSync(
      join(appDir, "index.html"),
      `<!DOCTYPE html><html><head>
        <link rel="stylesheet" href="https://cdn.example.com/app.css">
      </head><body>
        <button onclick="doWork()">Go</button>
        <script>console.log("inline!");</script>
      </body></html>`
    );
    writeFileSync(join(appDir, "style.css"), `@import "https://cdn.example.com/font.css";`);
    writeFileSync(join(appDir, "bad.exe"), "nope");
    symlinkSync(outsideFile, join(appDir, "escape.js"));

    const res = validateAppDirectory(appDir, { strictBuilt: true });
    assert.equal(res.ok, false);
    const codes = new Set(res.errors.map((e) => e.code));
    assert.ok(codes.has("UNKNOWN_MANIFEST_KEY"));
    assert.ok(codes.has("INVALID_CONNECT_ORIGIN"));
    assert.ok(codes.has("CSP_EXTERNAL_LINK"));
    assert.ok(codes.has("CSP_INLINE_EVENT_HANDLER"));
    assert.ok(codes.has("CSP_INLINE_SCRIPT"));
    assert.ok(codes.has("CSP_EXTERNAL_CSS_IMPORT"));
    assert.ok(codes.has("DISALLOWED_FILE_EXTENSION"));
    assert.ok(codes.has("SYMLINK_ESCAPE"));
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
});
