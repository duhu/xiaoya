#!/usr/bin/env node

import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync } from "node:fs";
import { basename, dirname, isAbsolute, join, relative, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { validateAppDirectory } from "./validate-app.mjs";

export function writeAppArchive(appDir, packagePath) {
  const workDir = mkdtempSync(join(dirname(packagePath), ".xiaoya-package-"));
  try {
    const staged = join(workDir, basename(packagePath));
    execFileSync("/usr/bin/ditto", ["-c", "-k", "--norsrc", "--keepParent", appDir, staged]);
    renameSync(staged, packagePath);
  } finally {
    rmSync(workDir, { recursive: true, force: true });
  }
}

function main() {
  const [inputDir, outputDir, ...extra] = process.argv.slice(2);
  if (!inputDir || !outputDir || extra.length) {
    console.error("用法: node package-app.mjs <构建产物目录> <应用包输出目录>");
    process.exitCode = 2;
    return;
  }

  const report = validateAppDirectory(inputDir, { strictBuilt: true });
  if (!report.ok) {
    for (const issue of report.errors) {
      console.error("[" + issue.code + "] " + issue.file + " " + issue.message);
    }
    process.exitCode = 1;
    return;
  }

  const source = realpathSync(inputDir);
  const manifest = JSON.parse(readFileSync(join(source, "manifest.json"), "utf8"));
  if (manifest.type !== "web" || manifest.entry.kind !== "bundled") {
    throw new Error("应用包仅支持 type=web 且 entry.kind=bundled 的受控 Web 应用。");
  }
  mkdirSync(outputDir, { recursive: true });
  const destination = realpathSync(outputDir);
  const outputLocation = relative(source, destination);
  if (!isAbsolute(outputLocation) && outputLocation !== ".." && !outputLocation.startsWith(".." + sep)) {
    throw new Error("应用包输出目录必须位于构建产物目录之外。");
  }

  const archive = join(destination, manifest.id + "-" + manifest.version + ".xiaoyaapp");
  writeAppArchive(source, archive);
  console.log(archive);
}

if (process.argv[1] && existsSync(process.argv[1])
    && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  try {
    main();
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
