import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const repoRoot = resolve(import.meta.dirname, "..");
const webRoot = join(repoRoot, "Web");
const workRoot = mkdtempSync(join(tmpdir(), "xiaoya-external-app-"));
const kit = join(workRoot, "kit");
const packages = join(workRoot, "packages");
const node = process.execPath;

try {
  execFileSync(node, [join(webRoot, "scripts", "build-app-dev-kit.mjs"), kit], { stdio: "inherit" });

  // Check package resolution from a project that has no repository-relative imports.
  writeFileSync(join(workRoot, "package.json"), '{"type":"module","private":true}\n');
  const [sdkArchive] = JSON.parse(execFileSync("npm", [
    "pack", "--offline", "--ignore-scripts", "--json", join(kit, "sdk"),
  ], { cwd: workRoot, encoding: "utf8" }));
  execFileSync("npm", [
    "install", "--offline", "--ignore-scripts", "--no-audit", "--no-fund", "--no-package-lock",
    join(workRoot, sdkArchive.filename),
  ], { cwd: workRoot, stdio: "inherit" });
  writeFileSync(join(workRoot, "consumer.ts"), [
    'import { appReady, getAppDocument, saveAppDocument, type AppSummaryInput } from "@xiaoya/bridge-sdk";',
    'const summary: AppSummaryInput = { title: "test" };',
    'void [appReady, getAppDocument, saveAppDocument, summary];',
  ].join("\n"));
  execFileSync(join(webRoot, "node_modules", ".bin", "tsc"), [
    "--noEmit", "--strict", "--target", "ES2022", "--module", "nodenext", "consumer.ts",
  ], { cwd: workRoot, stdio: "inherit" });
  execFileSync(node, ["--input-type=module", "-e", [
    'import { appReady } from "@xiaoya/bridge-sdk";',
    'globalThis.window = { webkit: { messageHandlers: { xiaoyaBridge: { postMessage: async ({v, method}) => ({ok:true, result:{v, method}}) } } } };',
    'const reply = await appReady();',
    'if (reply.v !== 2 || reply.method !== "app.ready") process.exitCode = 1;',
  ].join("\n")], { cwd: workRoot, stdio: "inherit" });

  const validator = join(kit, "tools", "validate-app.mjs");
  const packager = join(kit, "tools", "package-app.mjs");
  const suffix = randomUUID().slice(0, 8);
  for (const role of ["alpha", "beta"]) {
    const id = "external-" + role + "-" + suffix;
    const app = join(workRoot, id);
    cpSync(join(kit, "starter"), app, { recursive: true });
    const manifestPath = join(app, "manifest.json");
    const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
    manifest.id = id;
    writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + "\n");
    const incompatible = spawnSync(node, [validator, app, "--host-version", "0.9"], {
      cwd: workRoot, encoding: "utf8",
    });
    assert.equal(incompatible.status, 1);
    assert.match(incompatible.stdout, /HOST_VERSION_UNSUPPORTED/);
    execFileSync(node, [validator, app, "--host-version", "1.0"], { cwd: workRoot, stdio: "inherit" });
    execFileSync(node, [packager, app, packages], { cwd: workRoot, stdio: "inherit" });
    const legacyInstall = spawnSync(node, [
      join(repoRoot, "Ops", "install-app.mjs"),
      join(packages, id + "-" + manifest.version + ".xiaoyaapp"),
      "--storage-root", join(workRoot, "cli-host"),
      "--host-version", "0.9",
    ], { cwd: workRoot, encoding: "utf8" });
    assert.equal(legacyInstall.status, 1);
    assert.match(legacyInstall.stderr, /HOST_VERSION_UNSUPPORTED/);
  }

  execFileSync("swift", ["test", "--filter", "externalAppHandoff"], {
    cwd: repoRoot,
    env: { ...process.env, XIAOYA_EXTERNAL_APP_PACKAGES: packages },
    stdio: "inherit",
  });
} finally {
  rmSync(workRoot, { recursive: true, force: true });
}
