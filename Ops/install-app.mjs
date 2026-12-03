#!/usr/bin/env node
/**
 * XiaoyaLauncher Local App Installer CLI (for developers & external agents)
 *
 * Usage:
 *   node Ops/install-app.mjs <appDir | package.zip | package.xiaoyaapp>
 *   node Ops/install-app.mjs --list
 *   node Ops/install-app.mjs --rollback <appId> [--approve-escalation]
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
import { basename, dirname, extname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { hostCompatibilityIssue, validateAppDirectory } from "./validate-app.mjs";

export const APP_ID_REGEX = /^[a-z0-9][a-z0-9-]{1,62}$/;

export function isValidAppId(appId) {
  return typeof appId === "string" && APP_ID_REGEX.test(appId);
}

export function resolveDirectChild(parentDir, childName) {
  if (typeof childName !== "string" || !childName || childName.includes("/") || childName.includes("\\") || childName === "." || childName === "..") {
    throw new Error(`不合法的目录名：${String(childName)}`);
  }
  const resolvedParent = resolve(parentDir);
  const resolvedChild = resolve(resolvedParent, childName);
  if (dirname(resolvedChild) !== resolvedParent || basename(resolvedChild) !== childName) {
    throw new Error(`路径越界：${childName} 不在受管目录 ${resolvedParent} 的直属子级`);
  }
  return resolvedChild;
}

export function resolveManagedAppPaths(storageRoot, appId) {
  if (!isValidAppId(appId)) {
    throw new Error(`不合法的 appId：${String(appId)}（仅允许小写字母、数字和连字符，长度 2–63）`);
  }
  const root = resolve(storageRoot);
  const installedRoot = join(root, "InstalledApps");
  const rollbackRoot = join(installedRoot, ".rollback");
  const stagingRoot = join(installedRoot, ".staging");
  const policyPath = join(root, "installed-apps-policy.json");
  const targetDir = resolveDirectChild(installedRoot, appId);
  const rollbackDir = resolveDirectChild(rollbackRoot, appId);
  const rollbackAuthPath = resolveDirectChild(rollbackRoot, `${appId}.auth.json`);
  return { root, installedRoot, rollbackRoot, stagingRoot, policyPath, targetDir, rollbackDir, rollbackAuthPath };
}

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

function writeRollbackAuthSnapshot(authPath, snapshot) {
  mkdirSync(dirname(authPath), { recursive: true });
  const tmp = `${authPath}.tmp-${process.pid}-${Date.now()}`;
  writeFileSync(tmp, JSON.stringify(snapshot, null, 2) + "\n", "utf8");
  renameSync(tmp, authPath);
}

function readRollbackAuthSnapshot(authPath, appId) {
  if (!existsSync(authPath)) return null;
  try {
    const parsed = JSON.parse(readFileSync(authPath, "utf8"));
    if (parsed && parsed.schemaVersion === 1 && parsed.appId === appId && parsed.rule && typeof parsed.rule === "object") {
      return parsed;
    }
  } catch {}
  return null;
}

function readManifestSafe(appDir) {
  const mPath = join(appDir, "manifest.json");
  if (!existsSync(mPath)) return null;
  try {
    return JSON.parse(readFileSync(mPath, "utf8"));
  } catch {
    return null;
  }
}

function ruleFromManifest(manifest) {
  return {
    enabled: true,
    allowDesktopWidget: Boolean(manifest?.desktopWidget?.enabled),
    allowedCapabilities: Array.isArray(manifest?.capabilities) ? [...manifest.capabilities] : [],
    allowedConnectOrigins: Array.isArray(manifest?.connectOrigins) ? [...manifest.connectOrigins] : [],
  };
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
  let approveEscalation = false;
  let hostVersion;

  function targetHostVersion(manifest) {
    if (manifest?.minimumHostVersion === undefined) return undefined;
    if (hostVersion !== undefined) return hostVersion;
    const infoPlist = fileURLToPath(new URL("../App/Resources/Info.plist", import.meta.url));
    return execFileSync("/usr/libexec/PlistBuddy", [
      "-c", "Print :CFBundleShortVersionString", infoPlist,
    ], { encoding: "utf8" }).trim();
  }

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    if (arg === "--storage-root" && args[i + 1]) {
      storageRoot = resolve(args[++i]);
    } else if (arg === "--host-version" && args[i + 1]) {
      hostVersion = args[++i];
    } else if (arg === "--list") {
      mode = "list";
    } else if (arg === "--uninstall" && args[i + 1]) {
      mode = "uninstall";
      targetArg = args[++i];
    } else if (arg === "--rollback" && args[i + 1]) {
      mode = "rollback";
      targetArg = args[++i];
    } else if (arg === "--approve-escalation") {
      approveEscalation = true;
    } else if (arg === "-h" || arg === "--help") {
      console.log(
        "用法:\n" +
          "  node Ops/install-app.mjs <appDir | package.zip | package.xiaoyaapp> [--host-version <version>]\n" +
          "  node Ops/install-app.mjs --list\n" +
          "  node Ops/install-app.mjs --rollback <appId> [--approve-escalation] [--host-version <version>]\n" +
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
    let paths;
    try {
      paths = resolveManagedAppPaths(storageRoot, targetArg);
    } catch (err) {
      console.error(`✖ ${err.message}`);
      process.exit(2);
    }
    if (existsSync(paths.targetDir)) rmSync(paths.targetDir, { recursive: true, force: true });
    if (existsSync(paths.rollbackDir)) rmSync(paths.rollbackDir, { recursive: true, force: true });
    if (existsSync(paths.rollbackAuthPath)) rmSync(paths.rollbackAuthPath, { force: true });
    const policy = readInstalledPolicy(paths.policyPath);
    delete policy.apps[targetArg];
    writeInstalledPolicy(paths.policyPath, policy);
    console.log(`✔ 已卸载 ${targetArg}（重启或家长面板重载后生效）。`);
    process.exit(0);
  }

  if (mode === "rollback") {
    if (!targetArg) {
      console.error("请指定要回滚的 appId。");
      process.exit(2);
    }
    let paths;
    try {
      paths = resolveManagedAppPaths(storageRoot, targetArg);
    } catch (err) {
      console.error(`✖ ${err.message}`);
      process.exit(2);
    }
    if (!existsSync(paths.rollbackDir) || !lstatSync(paths.rollbackDir).isDirectory()) {
      console.error(`✖ 未找到 ${targetArg} 的可回滚备份。`);
      process.exit(1);
    }

    const rollbackManifest = readManifestSafe(paths.rollbackDir);
    const compatibilityIssue = hostCompatibilityIssue(
      rollbackManifest?.minimumHostVersion,
      targetHostVersion(rollbackManifest)
    );
    if (compatibilityIssue) {
      console.error("✖ " + compatibilityIssue.message);
      process.exit(1);
    }
    const currentManifest = existsSync(paths.targetDir) ? readManifestSafe(paths.targetDir) : null;
    const policy = readInstalledPolicy(paths.policyPath);
    const currentRule = policy.apps[targetArg] || null;
    const savedSnapshot = readRollbackAuthSnapshot(paths.rollbackAuthPath, targetArg);

    let restoredRule;
    if (savedSnapshot) {
      const mCaps = new Set(Array.isArray(rollbackManifest?.capabilities) ? rollbackManifest.capabilities : (savedSnapshot.rule.allowedCapabilities || []));
      const mOrigins = new Set(Array.isArray(rollbackManifest?.connectOrigins) ? rollbackManifest.connectOrigins : (savedSnapshot.rule.allowedConnectOrigins || []));
      restoredRule = {
        enabled: (currentRule?.enabled ?? true) && (savedSnapshot.rule.enabled ?? true),
        ...(currentRule?.minVersion ?? savedSnapshot.rule.minVersion ? { minVersion: currentRule?.minVersion ?? savedSnapshot.rule.minVersion } : {}),
        allowDesktopWidget: (currentRule?.allowDesktopWidget ?? true) && (savedSnapshot.rule.allowDesktopWidget ?? false),
        allowedCapabilities: (savedSnapshot.rule.allowedCapabilities || []).filter((c) => mCaps.has(c)),
        allowedConnectOrigins: (savedSnapshot.rule.allowedConnectOrigins || []).filter((o) => mOrigins.has(o)),
      };
    } else {
      const rbCaps = Array.isArray(rollbackManifest?.capabilities) ? rollbackManifest.capabilities : [];
      const rbOrigins = Array.isArray(rollbackManifest?.connectOrigins) ? rollbackManifest.connectOrigins : [];
      const curCaps = new Set(Array.isArray(currentRule?.allowedCapabilities) ? currentRule.allowedCapabilities : []);
      const curOrigins = new Set(Array.isArray(currentRule?.allowedConnectOrigins) ? currentRule.allowedConnectOrigins : []);
      const addedCaps = rbCaps.filter((c) => !curCaps.has(c));
      const addedOrigins = rbOrigins.filter((o) => !curOrigins.has(o));
      if ((addedCaps.length > 0 || addedOrigins.length > 0) && !approveEscalation) {
        console.error(
          `✖ 旧版备份 ${targetArg} 缺少授权快照，恢复需要重新审批新增权限（能力：${addedCaps.join("、") || "无"}；外联：${addedOrigins.join("、") || "无"}）。请附加 --approve-escalation 确认。`
        );
        process.exit(3);
      }
      restoredRule = {
        enabled: currentRule?.enabled ?? true,
        ...(currentRule?.minVersion ? { minVersion: currentRule.minVersion } : {}),
        allowDesktopWidget: (currentRule?.allowDesktopWidget ?? true) && Boolean(rollbackManifest?.desktopWidget?.enabled),
        allowedCapabilities: rbCaps,
        allowedConnectOrigins: rbOrigins,
      };
    }

    mkdirSync(paths.stagingRoot, { recursive: true });
    const swapDir = join(paths.stagingRoot, `swap-${targetArg}-${Date.now()}`);
    const hadCurrent = existsSync(paths.targetDir);
    const priorAuthRaw = existsSync(paths.rollbackAuthPath) ? readFileSync(paths.rollbackAuthPath) : null;

    if (hadCurrent) renameSync(paths.targetDir, swapDir);
    try {
      renameSync(paths.rollbackDir, paths.targetDir);
      if (hadCurrent) renameSync(swapDir, paths.rollbackDir);

      if (currentRule || currentManifest) {
        writeRollbackAuthSnapshot(paths.rollbackAuthPath, {
          schemaVersion: 1,
          appId: targetArg,
          version: currentManifest?.version || null,
          rule: currentRule || ruleFromManifest(currentManifest),
        });
      } else if (existsSync(paths.rollbackAuthPath)) {
        rmSync(paths.rollbackAuthPath, { force: true });
      }

      policy.apps[targetArg] = restoredRule;
      writeInstalledPolicy(paths.policyPath, policy);
      console.log(`✔ 已将 ${targetArg} 回滚至上一版本并恢复对应授权快照。`);
      process.exit(0);
    } catch (err) {
      // Revert directory swap and auth snapshot atomically on any failure
      if (existsSync(paths.targetDir) && existsSync(paths.rollbackDir)) {
        const tmpBack = join(paths.stagingRoot, `revert-${targetArg}-${Date.now()}`);
        try {
          renameSync(paths.rollbackDir, tmpBack);
          renameSync(paths.targetDir, paths.rollbackDir);
          renameSync(tmpBack, paths.targetDir);
        } catch {}
      } else if (existsSync(paths.targetDir) && !existsSync(paths.rollbackDir)) {
        try { renameSync(paths.targetDir, paths.rollbackDir); } catch {}
        if (hadCurrent && existsSync(swapDir)) {
          try { renameSync(swapDir, paths.targetDir); } catch {}
        }
      }
      if (priorAuthRaw !== null) {
        try { writeFileSync(paths.rollbackAuthPath, priorAuthRaw); } catch {}
      } else if (existsSync(paths.rollbackAuthPath)) {
        try { rmSync(paths.rollbackAuthPath, { force: true }); } catch {}
      }
      console.error(`✖ 回滚失败，已自动恢复原状：${err.message || err}`);
      process.exit(1);
    }
  }

  if (!targetArg) {
    console.error("请指定要安装的应用目录、.zip 或 .xiaoyaapp 包。");
    process.exit(2);
  }

  let staged;
  try {
    staged = stagePackage(targetArg, stagingRoot);
    const candidateManifest = readManifestSafe(staged.contentDir);
    const validation = validateAppDirectory(staged.contentDir, {
      strictBuilt: true,
      hostVersion: targetHostVersion(candidateManifest),
    });
    if (!validation.ok) {
      console.error(`✖ 合规校验未通过（${validation.appId}）：`);
      for (const err of validation.errors) {
        const loc = err.line ? `${err.file}:${err.line}` : err.file;
        console.error(`  [ERROR][${err.code}] ${loc} — ${err.message}`);
      }
      process.exitCode = 1;
      return;
    }

    const manifest = JSON.parse(readFileSync(join(staged.contentDir, "manifest.json"), "utf8"));
    const paths = resolveManagedAppPaths(storageRoot, manifest.id);
    mkdirSync(paths.installedRoot, { recursive: true });
    mkdirSync(paths.rollbackRoot, { recursive: true });

    const policy = readInstalledPolicy(paths.policyPath);
    const previousRule = policy.apps[manifest.id] || null;
    const isUpdate = existsSync(paths.targetDir);
    const previousManifest = isUpdate ? readManifestSafe(paths.targetDir) : null;
    const priorAuthRaw = existsSync(paths.rollbackAuthPath) ? readFileSync(paths.rollbackAuthPath) : null;
    let priorRbBackup = null;

    if (isUpdate) {
      if (existsSync(paths.rollbackDir)) {
        priorRbBackup = join(paths.stagingRoot, `old-rb-${manifest.id}-${Date.now()}`);
        renameSync(paths.rollbackDir, priorRbBackup);
      }
      renameSync(paths.targetDir, paths.rollbackDir);
    }

    try {
      renameSync(staged.contentDir, paths.targetDir);
      if (isUpdate) {
        writeRollbackAuthSnapshot(paths.rollbackAuthPath, {
          schemaVersion: 1,
          appId: manifest.id,
          version: previousManifest?.version || null,
          rule: previousRule || ruleFromManifest(previousManifest),
        });
      }
      policy.apps[manifest.id] = ruleFromManifest(manifest);
      writeInstalledPolicy(paths.policyPath, policy);
      if (priorRbBackup && existsSync(priorRbBackup)) {
        rmSync(priorRbBackup, { recursive: true, force: true });
      }
    } catch (err) {
      if (isUpdate) {
        if (existsSync(paths.targetDir)) {
          try { renameSync(paths.targetDir, staged.contentDir); } catch {}
        }
        if (existsSync(paths.rollbackDir)) {
          try { renameSync(paths.rollbackDir, paths.targetDir); } catch {}
        }
        if (priorRbBackup && existsSync(priorRbBackup)) {
          try { renameSync(priorRbBackup, paths.rollbackDir); } catch {}
        }
        if (priorAuthRaw !== null) {
          try { writeFileSync(paths.rollbackAuthPath, priorAuthRaw); } catch {}
        } else if (existsSync(paths.rollbackAuthPath)) {
          try { rmSync(paths.rollbackAuthPath, { force: true }); } catch {}
        }
      }
      throw err;
    }

    console.log(
      `✔ ${isUpdate ? "已更新" : "已安装"} ${manifest.name} (${manifest.id}) v${manifest.version} -> ${paths.targetDir}`
    );
  } finally {
    if (staged?.workDir && existsSync(staged.workDir)) {
      rmSync(staged.workDir, { recursive: true, force: true });
    }
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
