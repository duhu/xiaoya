#!/usr/bin/env node
/**
 * XiaoyaLauncher Local App Installer CLI (for developers & external agents)
 *
 * Usage:
 *   node Ops/install-app.mjs <appDir | package.zip | package.xiaoyaapp>
 *   node Ops/install-app.mjs --list
 *   node Ops/install-app.mjs --rollback <appId>
 *   node Ops/install-app.mjs --uninstall <appId>
 *
 * Optional:
 *   --storage-root <dir>   Override default ~/Library/Application Support/XiaoyaLauncher
 */

import { execFileSync } from "node:child_process";
import {
  cpSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import { extname, join, resolve } from "node:path";
import { validateAppDirectory } from "./validate-app.mjs";

function defaultStorageRoot() {
  return join(homedir(), "Library", "Application Support", "XiaoyaLauncher");
}

function readInstalledPolicy(policyPath) {
  if (!existsSync(policyPath)) {
    return { schemaVersion: 1, apps: {} };
  }
  try {
    const parsed = JSON.parse(readFileSync(policyPath, "utf8"));
    if (parsed && typeof parsed === "object" && parsed.apps && typeof parsed.apps === "object") {
      return { schemaVersion: 1, apps: parsed.apps };
    }
  } catch {}
  return { schemaVersion: 1, apps: {} };
}

function writeInstalledPolicy(policyPath, policy) {
  const dir = resolve(policyPath, "..");
  mkdirSync(dir, { recursive: true });
  const tmp = `${policyPath}.tmp-${process.pid}-${Date.now()}`;
  writeFileSync(tmp, JSON.stringify(policy, null, 2) + "\n", "utf8");
  renameSync(tmp, policyPath);
}

function unwrapExtractedRoot(unpackedDir) {
  if (existsSync(join(unpackedDir, "manifest.json"))) return unpackedDir;
  const entries = readdirSync(unpackedDir, { withFileTypes: true }).filter(
    (e) => e.isDirectory() && !e.name.startsWith(".") && e.name !== "__MACOSX"
  );
  if (entries.length === 1 && existsSync(join(unpackedDir, entries[0].name, "manifest.json"))) {
    return join(unpackedDir, entries[0].name);
  }
  return unpackedDir;
}

function stagePackage(sourcePath, stagingParent) {
  const resolved = resolve(sourcePath);
  if (!existsSync(resolved)) {
    throw new Error(`路径不存在：${resolved}`);
  }
  mkdirSync(stagingParent, { recursive: true });
  const workDir = mkdtempSync(join(stagingParent, "cli-stage-"));
  const stat = lstatSync(resolved);

  let contentDir;
  if (stat.isDirectory()) {
    contentDir = join(workDir, "app");
    cpSync(resolved, contentDir, { recursive: true });
  } else {
    const ext = extname(resolved).toLowerCase();
    if (ext !== ".zip" && ext !== ".xiaoyaapp") {
      rmSync(workDir, { recursive: true, force: true });
      throw new Error("仅支持目录、.zip 或 .xiaoyaapp 应用包。");
    }
    const unpacked = join(workDir, "unpacked");
    mkdirSync(unpacked, { recursive: true });
    execFileSync("/usr/bin/ditto", ["-xk", resolved, unpacked], { stdio: "pipe" });
    contentDir = unwrapExtractedRoot(unpacked);
  }

  return { workDir, contentDir };
}

function main() {
  const args = process.argv.slice(2);
  let storageRoot = defaultStorageRoot();
  let mode = "install";
  let targetArg = null;

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    if (arg === "--storage-root" && args[i + 1]) {
      storageRoot = resolve(args[++i]);
    } else if (arg === "--list") {
      mode = "list";
    } else if (arg === "--uninstall" && args[i + 1]) {
      mode = "uninstall";
      targetArg = args[++i];
    } else if (arg === "--rollback" && args[i + 1]) {
      mode = "rollback";
      targetArg = args[++i];
    } else if (arg === "-h" || arg === "--help") {
      console.log(
        "用法:\n" +
          "  node Ops/install-app.mjs <appDir | package.zip | package.xiaoyaapp>\n" +
          "  node Ops/install-app.mjs --list\n" +
          "  node Ops/install-app.mjs --rollback <appId>\n" +
          "  node Ops/install-app.mjs --uninstall <appId>"
      );
      process.exit(0);
    } else if (!targetArg) {
      targetArg = arg;
    }
  }

  const installedRoot = join(storageRoot, "InstalledApps");
  const rollbackRoot = join(installedRoot, ".rollback");
  const stagingRoot = join(installedRoot, ".staging");
  const policyPath = join(storageRoot, "installed-apps-policy.json");

  if (mode === "list") {
    if (!existsSync(installedRoot)) {
      console.log("暂无通过本地安装的应用。");
      process.exit(0);
    }
    const dirs = readdirSync(installedRoot, { withFileTypes: true }).filter(
      (e) => e.isDirectory() && !e.name.startsWith(".")
    );
    if (dirs.length === 0) {
      console.log("暂无通过本地安装的应用。");
      process.exit(0);
    }
    for (const d of dirs.sort((a, b) => a.name.localeCompare(b.name))) {
      const mPath = join(installedRoot, d.name, "manifest.json");
      let summary = d.name;
      if (existsSync(mPath)) {
        try {
          const m = JSON.parse(readFileSync(mPath, "utf8"));
          summary = `${m.name} (${m.id}) · v${m.version}`;
        } catch {}
      }
      const rb = existsSync(join(rollbackRoot, d.name)) ? " [可回滚]" : "";
      console.log(`- ${summary}${rb}`);
    }
    process.exit(0);
  }

  if (mode === "uninstall") {
    if (!targetArg) {
      console.error("请指定要卸载的 appId。");
      process.exit(2);
    }
    const targetDir = join(installedRoot, targetArg);
    const rbDir = join(rollbackRoot, targetArg);
    if (existsSync(targetDir)) rmSync(targetDir, { recursive: true, force: true });
    if (existsSync(rbDir)) rmSync(rbDir, { recursive: true, force: true });
    const policy = readInstalledPolicy(policyPath);
    delete policy.apps[targetArg];
    writeInstalledPolicy(policyPath, policy);
    console.log(`✔ 已卸载 ${targetArg}（重启或家长面板重载后生效）。`);
    process.exit(0);
  }

  if (mode === "rollback") {
    if (!targetArg) {
      console.error("请指定要回滚的 appId。");
      process.exit(2);
    }
    const targetDir = join(installedRoot, targetArg);
    const rbDir = join(rollbackRoot, targetArg);
    if (!existsSync(rbDir)) {
      console.error(`✖ 未找到 ${targetArg} 的可回滚备份。`);
      process.exit(1);
    }
    mkdirSync(stagingRoot, { recursive: true });
    const swapDir = join(stagingRoot, `swap-${targetArg}-${Date.now()}`);
    if (existsSync(targetDir)) renameSync(targetDir, swapDir);
    renameSync(rbDir, targetDir);
    if (existsSync(swapDir)) renameSync(swapDir, rbDir);
    console.log(`✔ 已将 ${targetArg} 回滚至上一版本。`);
    process.exit(0);
  }

  if (!targetArg) {
    console.error("请指定要安装的应用目录、.zip 或 .xiaoyaapp 包。");
    process.exit(2);
  }

  let staged;
  try {
    staged = stagePackage(targetArg, stagingRoot);
    const validation = validateAppDirectory(staged.contentDir, { strictBuilt: true });
    if (!validation.ok) {
      console.error(`✖ 合规校验未通过（${validation.appId}）：`);
      for (const err of validation.errors) {
        const loc = err.line ? `${err.file}:${err.line}` : err.file;
        console.error(`  [ERROR][${err.code}] ${loc} — ${err.message}`);
      }
      process.exit(1);
    }

    const manifest = JSON.parse(readFileSync(join(staged.contentDir, "manifest.json"), "utf8"));
    const appId = manifest.id;
    mkdirSync(installedRoot, { recursive: true });
    mkdirSync(rollbackRoot, { recursive: true });

    const destDir = join(installedRoot, appId);
    const rbDir = join(rollbackRoot, appId);
    const isUpdate = existsSync(destDir);
    if (isUpdate) {
      if (existsSync(rbDir)) rmSync(rbDir, { recursive: true, force: true });
      renameSync(destDir, rbDir);
    }
    renameSync(staged.contentDir, destDir);

    const policy = readInstalledPolicy(policyPath);
    policy.apps[appId] = {
      enabled: true,
      allowDesktopWidget: Boolean(manifest.desktopWidget?.enabled),
      allowedCapabilities: Array.isArray(manifest.capabilities) ? manifest.capabilities : [],
      allowedConnectOrigins: Array.isArray(manifest.connectOrigins) ? manifest.connectOrigins : [],
    };
    writeInstalledPolicy(policyPath, policy);

    console.log(
      `✔ ${isUpdate ? "已更新" : "已安装"} ${manifest.name} (${appId}) v${manifest.version} -> ${destDir}`
    );
  } finally {
    if (staged?.workDir && existsSync(staged.workDir)) {
      rmSync(staged.workDir, { recursive: true, force: true });
    }
  }
}

main();
