#!/usr/bin/env node
/**
 * XiaoyaLauncher Local Static App Market Builder & Server
 *
 * Usage:
 *   node Ops/market-feed.mjs build [--base-url http://127.0.0.1:8788] [--out build/local-market]
 *   node Ops/market-feed.mjs serve [--host 127.0.0.1] [--port 8788] [--out build/local-market]
 *
 * Produces:
 *   <out>/market-feed.json            (AppMarketFeedDocument schemaVersion 1)
 *   <out>/packages/<id>-<ver>.xiaoyaapp
 */

import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import http from "node:http";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { validateAppDirectory } from "./validate-app.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = resolve(__dirname, "..");

const APP_CATALOG_METADATA = {
  "mental-math": {
    summary: "专为小学生设计的口算速算小工具，支持 20/100 以内加减与九九乘法，可常驻桌面实时练习并同步每日达标进度。",
    author: "小芽官方示例",
  },
  "demo-reader": {
    summary: "护眼绘本与分级阅读示例应用，支持章节进度持久化与桌面阅读摘要卡片。",
    author: "小芽官方示例",
  },
  "demo-hello": {
    summary: "小芽标准热身演示应用，展示任务上下文读取、离线进度回写与 Bridge v2 集成。",
    author: "小芽官方示例",
  },
};

function discoverDefaultAppDirs() {
  const candidates = [];
  const samplesRoot = join(REPO_ROOT, "Ops", "market-samples");
  if (existsSync(samplesRoot)) {
    for (const entry of readdirSync(samplesRoot, { withFileTypes: true })) {
      if (entry.isDirectory() && !entry.name.startsWith(".")) {
        candidates.push(join(samplesRoot, entry.name));
      }
    }
  }

  for (const id of ["demo-reader", "demo-hello"]) {
    const builtDir = join(REPO_ROOT, "Web", "dist", "Apps", id);
    const bundledDir = join(REPO_ROOT, "App", "Resources", "BundledWeb", "Apps", id);
    if (existsSync(join(builtDir, "manifest.json"))) {
      candidates.push(builtDir);
    } else if (existsSync(join(bundledDir, "manifest.json"))) {
      candidates.push(bundledDir);
    }
  }

  return candidates;
}

function sha256File(filePath) {
  const buf = readFileSync(filePath);
  return {
    sha256: createHash("sha256").update(buf).digest("hex"),
    sizeBytes: buf.length,
  };
}

export function buildLocalMarket({
  outDir = join(REPO_ROOT, "build", "local-market"),
  baseUrl = "http://127.0.0.1:8788",
  marketName = "小芽本机测试应用市场",
  appDirs = null,
} = {}) {
  const normalizedBase = baseUrl.replace(/\/+$/, "");
  const resolvedOut = resolve(outDir);
  const packagesDir = join(resolvedOut, "packages");
  mkdirSync(packagesDir, { recursive: true });

  const sources = appDirs && appDirs.length > 0 ? appDirs.map((d) => resolve(d)) : discoverDefaultAppDirs();
  if (sources.length === 0) {
    throw new Error("未找到任何可打包的应用目录。");
  }

  const seenIds = new Set();
  const items = [];

  for (const appDir of sources) {
    const report = validateAppDirectory(appDir);
    if (!report.ok) {
      const detail = report.errors.map((e) => `  - ${e}`).join("\n");
      throw new Error(`应用未通过合规校验 (${appDir}):\n${detail}`);
    }

    const manifest = JSON.parse(readFileSync(join(appDir, "manifest.json"), "utf8"));
    if (seenIds.has(manifest.id)) continue;
    seenIds.add(manifest.id);

    const pkgFileName = `${manifest.id}-${manifest.version}.xiaoyaapp`;
    const pkgPath = join(packagesDir, pkgFileName);
    if (existsSync(pkgPath)) rmSync(pkgPath, { force: true });

    // Package with ditto so macOS InstalledAppManager unzips cleanly
    execFileSync("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", appDir, pkgPath], {
      stdio: "pipe",
    });

    const { sha256, sizeBytes } = sha256File(pkgPath);
    const meta = APP_CATALOG_METADATA[manifest.id] || {};
    items.push({
      id: manifest.id,
      name: manifest.name,
      version: manifest.version,
      category: manifest.category || "training",
      summary: meta.summary || `${manifest.name}（${manifest.id} v${manifest.version}）`,
      author: meta.author || "外部开发者 / Agent",
      downloadURL: `${normalizedBase}/packages/${encodeURIComponent(pkgFileName)}`,
      sha256,
      capabilities: Array.isArray(manifest.capabilities) ? manifest.capabilities : [],
      supportsDesktopWidget: Boolean(manifest.desktopWidget?.enabled),
      connectOrigins: Array.isArray(manifest.connectOrigins) ? manifest.connectOrigins : [],
      sizeBytes,
    });
  }

  const feedDoc = {
    schemaVersion: 1,
    marketName,
    updatedAt: new Date().toISOString(),
    apps: items,
  };

  const feedPath = join(resolvedOut, "market-feed.json");
  writeFileSync(feedPath, JSON.stringify(feedDoc, null, 2) + "\n", "utf8");
  return { outDir: resolvedOut, feedPath, packagesDir, feedDoc };
}

export function startLocalMarketServer({
  host = "127.0.0.1",
  port = 8788,
  outDir = join(REPO_ROOT, "build", "local-market"),
  marketName = "小芽本机测试应用市场",
  appDirs = null,
} = {}) {
  let built = null;
  let activeBaseUrl = `http://${host}:${port}`;

  const server = http.createServer((req, res) => {
    if (!built) {
      res.writeHead(503, { "Content-Type": "text/plain; charset=utf-8" });
      res.end("Market initializing");
      return;
    }
    const reqUrl = new URL(req.url || "/", activeBaseUrl);
    const pathname = decodeURIComponent(reqUrl.pathname);

    if (req.method !== "GET" && req.method !== "HEAD") {
      res.writeHead(405, { "Content-Type": "text/plain; charset=utf-8" });
      res.end("Method Not Allowed");
      return;
    }

    if (pathname === "/market-feed.json" || pathname === "/apps-feed.json") {
      const data = readFileSync(built.feedPath);
      res.writeHead(200, {
        "Content-Type": "application/json; charset=utf-8",
        "Content-Length": data.length,
        "Cache-Control": "no-store",
      });
      res.end(req.method === "HEAD" ? undefined : data);
      return;
    }

    if (pathname.startsWith("/packages/")) {
      const name = basename(pathname.slice("/packages/".length));
      if (!name || name.includes("..") || !name.endsWith(".xiaoyaapp")) {
        res.writeHead(403, { "Content-Type": "text/plain; charset=utf-8" });
        res.end("Forbidden");
        return;
      }
      const target = join(built.packagesDir, name);
      if (!existsSync(target) || !statSync(target).isFile()) {
        res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
        res.end("Not Found");
        return;
      }
      const data = readFileSync(target);
      res.writeHead(200, {
        "Content-Type": "application/octet-stream",
        "Content-Length": data.length,
        "Content-Disposition": `attachment; filename="${name}"`,
        "Cache-Control": "no-store",
      });
      res.end(req.method === "HEAD" ? undefined : data);
      return;
    }

    if (pathname === "/") {
      const lines = built.feedDoc.apps
        .map((a) => `<li><strong>${a.name}</strong> (<code>${a.id}</code> v${a.version}) — <a href="/packages/${encodeURIComponent(`${a.id}-${a.version}.xiaoyaapp`)}">下载 .xiaoyaapp</a></li>`)
        .join("\n");
      const html = `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><title>${built.feedDoc.marketName}</title></head><body style="font-family:-apple-system,sans-serif;padding:28px;color:#15352d;"><h2>${built.feedDoc.marketName}</h2><p>在家长中心 →「应用市场」→「配置在线 / 局域网源」填入：<code>${activeBaseUrl}/market-feed.json</code></p><ul>${lines}</ul></body></html>`;
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(req.method === "HEAD" ? undefined : html);
      return;
    }

    res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
    res.end("Not Found");
  });

  return new Promise((resolvePromise, rejectPromise) => {
    server.once("error", rejectPromise);
    server.listen(port, host, () => {
      try {
        const addr = server.address();
        const actualPort = typeof addr === "object" && addr ? addr.port : port;
        activeBaseUrl = `http://${host}:${actualPort}`;
        built = buildLocalMarket({ outDir, baseUrl: activeBaseUrl, marketName, appDirs });
        resolvePromise({ server, host, port: actualPort, feedURL: `${activeBaseUrl}/market-feed.json`, built });
      } catch (err) {
        server.close(() => rejectPromise(err));
      }
    });
  });
}

function parseArgs(argv) {
  const opts = {
    command: argv[0] || "build",
    host: "127.0.0.1",
    port: 8788,
    baseUrl: null,
    outDir: join(REPO_ROOT, "build", "local-market"),
    appDirs: [],
  };
  for (let i = 1; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === "--host" && argv[i + 1]) opts.host = argv[++i];
    else if (a === "--port" && argv[i + 1]) opts.port = Number(argv[++i]) || 8788;
    else if (a === "--base-url" && argv[i + 1]) opts.baseUrl = argv[++i];
    else if (a === "--out" && argv[i + 1]) opts.outDir = resolve(argv[++i]);
    else if (a === "--app" && argv[i + 1]) opts.appDirs.push(resolve(argv[++i]));
  }
  return opts;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.command === "serve") {
    startLocalMarketServer({
      host: opts.host,
      port: opts.port,
      outDir: opts.outDir,
      appDirs: opts.appDirs.length > 0 ? opts.appDirs : null,
    })
      .then(({ feedURL, built }) => {
        console.log(`✔ 本地静态应用市场已启动：${feedURL}`);
        console.log(`  共收录 ${built.feedDoc.apps.length} 款合规应用：${built.feedDoc.apps.map((a) => `${a.name}(${a.id} v${a.version})`).join("、")}`);
      })
      .catch((err) => {
        console.error("启动本地应用市场失败:", err.message || err);
        process.exit(1);
      });
  } else {
    const baseUrl = opts.baseUrl || `http://${opts.host}:${opts.port}`;
    try {
      const built = buildLocalMarket({
        outDir: opts.outDir,
        baseUrl,
        appDirs: opts.appDirs.length > 0 ? opts.appDirs : null,
      });
      console.log(`✔ 已生成静态应用市场清单：${built.feedPath}`);
      for (const app of built.feedDoc.apps) {
        console.log(`  - ${app.name} (${app.id} v${app.version}) · ${(app.sizeBytes / 1024).toFixed(1)} KB · sha256=${app.sha256.slice(0, 12)}…`);
      }
    } catch (err) {
      console.error("构建本地应用市场失败:", err.message || err);
      process.exit(1);
    }
  }
}
