#!/usr/bin/env node
/**
 * XiaoyaLauncher Bundled App Compliance Validator
 *
 * Usage:
 *   node Ops/validate-app.mjs Web/apps/focus-timer
 *   node Ops/validate-app.mjs --all           # validates Web/apps/*
 *   node Ops/validate-app.mjs --built         # validates Web/dist/Apps/*
 *   node Ops/validate-app.mjs --all --json    # machine-readable JSON output
 */

import { existsSync, lstatSync, readdirSync, readFileSync, realpathSync } from "node:fs";
import { basename, extname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const ALLOWED_MANIFEST_KEYS = new Set([
  "schemaVersion",
  "id",
  "name",
  "version",
  "minimumHostVersion",
  "type",
  "category",
  "icon",
  "entry",
  "capabilities",
  "offline",
  "desktopWidget",
  "window",
  "connectOrigins",
]);

const REQUIRED_MANIFEST_KEYS = [
  "schemaVersion",
  "id",
  "name",
  "version",
  "type",
  "category",
  "icon",
  "entry",
  "capabilities",
  "offline",
];

const ALLOWED_CATEGORIES = new Set(["core", "textbook", "training", "creative", "ai", "reference"]);
const ALLOWED_OFFLINE = new Set(["bundled", "cached", "onlineOnly"]);
const ALLOWED_CAPABILITIES = new Set([
  "learning.context.read",
  "learning.progress.write",
  "learning.task.complete",
  "app.storage.rw",
  "app.summary.publish",
  "growth.emit",
  "media.audio.output",
  "media.mic.capture",
  "media.camera.capture",
  "native.camera.vision",
  "native.speech.input",
]);
const ALLOWED_WIDGET_KEYS = new Set([
  "enabled",
  "entryPath",
  "minColSpan",
  "minRowSpan",
  "defaultColSpan",
  "defaultRowSpan",
]);
const ALLOWED_STATIC_EXTENSIONS = new Set([
  "html",
  "htm",
  "js",
  "mjs",
  "css",
  "json",
  "svg",
  "png",
  "webp",
  "jpg",
  "jpeg",
  "woff2",
  "ttf",
  "wasm",
  "pdf",
  "mp4",
  "mp3",
  "wav",
]);
const DEV_SOURCE_EXTENSIONS = new Set(["ts", "tsx", "jsx", "scss", "less", "map"]);

const ID_RE = /^[a-z0-9][a-z0-9-]{1,62}$/;
const SEMVER_RE =
  /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$/;
const HOST_VERSION_RE = /^(0|[1-9][0-9]*)(?:\.(0|[1-9][0-9]*)){0,2}$/;

function parseHostVersion(value, minimumComponents) {
  if (typeof value !== "string" || value.trim() !== value || !HOST_VERSION_RE.test(value)) return null;
  const components = value.split(".").map(BigInt);
  if (components.length < minimumComponents || components.some((part) => part > 9223372036854775807n)) return null;
  while (components.length < 3) components.push(0n);
  return components;
}

export function hostCompatibilityIssue(minimum, current) {
  if (minimum === undefined) return null;
  const required = parseHostVersion(minimum, 3);
  if (!required) {
    return {
      code: "INVALID_MINIMUM_HOST_VERSION",
      file: "manifest.json",
      message: "minimumHostVersion 必须为三段正式版本号，例如 1.0.0。",
    };
  }
  if (current === undefined) return null;

  const target = parseHostVersion(current, 1);
  const difference = target?.findIndex((component, index) => component !== required[index]);
  if (!target || (difference >= 0 && target[difference] < required[difference])) {
    return {
      code: "HOST_VERSION_UNSUPPORTED",
      file: "manifest.json",
      message: "应用需要小芽 " + minimum + " 或更新版本，当前宿主为 " + current + "。",
    };
  }
  return null;
}
const ICON_PATH_RE = /^(?!\/)(?!.*\.\.)[A-Za-z0-9._/-]+\.(png|svg|webp)$/;
const ENTRY_HTML_RE = /^(?!\/)(?!.*\.\.)[A-Za-z0-9._/-]+\.html?$/;
const CONNECT_ORIGIN_RE = /^(https?|wss?):\/\/[^/@?#]+$/;
const HTTPS_ORIGIN_RE = /^https:\/\/[^/@?#]+$/;

function lineNumberAt(text, index) {
  let line = 1;
  for (let i = 0; i < index && i < text.length; i += 1) {
    if (text.charCodeAt(i) === 10) line += 1;
  }
  return line;
}

function stripHtmlCommentsPreservingLines(html) {
  return html.replace(/<!--[\s\S]*?-->/g, (match) => match.replace(/[^\n]/g, " "));
}

function stripCssCommentsPreservingLines(css) {
  return css.replace(/\/\*[\s\S]*?\*\//g, (match) => match.replace(/[^\n]/g, " "));
}

function isInsideRoot(rootReal, candidateReal) {
  const rel = relative(rootReal, candidateReal);
  return rel === "" || (!rel.startsWith("..") && !rel.startsWith(sep) && rel !== "..");
}

function walkFiles(dir, rootReal, out, issues) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === ".DS_Store" || entry.name === "node_modules") continue;
    const full = join(dir, entry.name);
    const stat = lstatSync(full);
    if (stat.isSymbolicLink()) {
      let targetReal;
      try {
        targetReal = realpathSync(full);
      } catch {
        issues.errors.push({
          code: "BROKEN_SYMLINK",
          file: relative(rootReal, full),
          message: "检测到损坏的符号链接，请移除或替换为真实文件。",
        });
        continue;
      }
      if (!isInsideRoot(rootReal, targetReal)) {
        issues.errors.push({
          code: "SYMLINK_ESCAPE",
          file: relative(rootReal, full),
          message: "禁止指向应用目录外部的符号链接（会被宿主 PathSanitizer 拦截）。",
        });
        continue;
      }
    }
    if (entry.isDirectory()) {
      walkFiles(full, rootReal, out, issues);
    } else if (entry.isFile()) {
      out.push(full);
    }
  }
}

function checkRelativeFileExists(appDir, rootReal, relPath, fieldName, issues) {
  const full = resolve(appDir, relPath);
  if (!existsSync(full)) {
    issues.errors.push({
      code: "MISSING_DECLARED_FILE",
      file: "manifest.json",
      message: `${fieldName} 指向的文件 "${relPath}" 不存在。`,
    });
    return;
  }
  const real = realpathSync(full);
  if (!isInsideRoot(rootReal, real)) {
    issues.errors.push({
      code: "PATH_ESCAPE",
      file: "manifest.json",
      message: `${fieldName} 指向的路径 "${relPath}" 越出应用根目录。`,
    });
  }
}

function validateWindowSpec(window, issues) {
  const addError = (message) => {
    issues.errors.push({ code: "INVALID_WINDOW_SPEC", file: "manifest.json", message });
  };
  if (!window || typeof window !== "object" || Array.isArray(window)) {
    addError("window 必须为对象。");
    return;
  }

  const dimensions = new Map([
    ["defaultWidth", [360, 2400]],
    ["defaultHeight", [300, 1600]],
    ["minWidth", [360, 1400]],
    ["minHeight", [300, 1000]],
  ]);
  const choices = new Map([
    ["defaultSize", ["compact", "standard", "large", "maximized"]],
    ["titleBarStyle", ["standard", "immersive"]],
    ["confirmOnClose", ["never", "whenActive"]],
  ]);
  for (const [key, value] of Object.entries(window)) {
    if (dimensions.has(key)) {
      const [min, max] = dimensions.get(key);
      if (!Number.isInteger(value) || value < min || value > max) {
        addError(`window.${key} 必须为 ${min}..${max} 之间的整数。`);
      }
    } else if (choices.has(key)) {
      const allowed = choices.get(key);
      if (!allowed.includes(value)) addError(`window.${key} 必须为 ${allowed.join("、")} 之一。`);
    } else if (key === "resizable") {
      if (typeof value !== "boolean") addError("window.resizable 必须为布尔值。");
    } else {
      addError(`window 不允许未知字段 "${key}"。`);
    }
  }
}

function validateManifest(appDir, rootReal, issues) {
  const manifestPath = join(appDir, "manifest.json");
  if (!existsSync(manifestPath)) {
    issues.errors.push({
      code: "MISSING_MANIFEST",
      file: "manifest.json",
      message: "缺少必填文件 manifest.json。",
    });
    return null;
  }

  let manifest;
  try {
    manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
  } catch (err) {
    issues.errors.push({
      code: "INVALID_JSON",
      file: "manifest.json",
      message: `manifest.json 不是合法 JSON：${err.message}`,
    });
    return null;
  }

  if (!manifest || typeof manifest !== "object" || Array.isArray(manifest)) {
    issues.errors.push({
      code: "INVALID_MANIFEST_TYPE",
      file: "manifest.json",
      message: "manifest.json 根节点必须是 JSON 对象。",
    });
    return null;
  }

  for (const key of Object.keys(manifest)) {
    if (!ALLOWED_MANIFEST_KEYS.has(key)) {
      issues.errors.push({
        code: "UNKNOWN_MANIFEST_KEY",
        file: "manifest.json",
        message: `存在不允许的未知字段 "${key}"（schema 设了 additionalProperties: false）。`,
      });
    }
  }

  for (const req of REQUIRED_MANIFEST_KEYS) {
    if (!(req in manifest)) {
      issues.errors.push({
        code: "MISSING_MANIFEST_FIELD",
        file: "manifest.json",
        message: `缺少必填字段 "${req}"。`,
      });
    }
  }

  if (manifest.schemaVersion !== 1) {
    issues.errors.push({
      code: "INVALID_SCHEMA_VERSION",
      file: "manifest.json",
      message: `schemaVersion 必须为整数 1，当前为 ${JSON.stringify(manifest.schemaVersion)}。`,
    });
  }

  if (typeof manifest.id !== "string" || !ID_RE.test(manifest.id)) {
    issues.errors.push({
      code: "INVALID_APP_ID",
      file: "manifest.json",
      message: `id 必须匹配 ^[a-z0-9][a-z0-9-]{1,62}$，当前为 ${JSON.stringify(manifest.id)}。`,
    });
  } else if (basename(appDir) !== manifest.id) {
    issues.warnings.push({
      code: "DIR_NAME_MISMATCH",
      file: "manifest.json",
      message: `目录名 "${basename(appDir)}" 与 manifest.id "${manifest.id}" 不一致，建议保持同名。`,
    });
  }

  if (typeof manifest.name !== "string" || manifest.name.trim().length < 1 || manifest.name.length > 40) {
    issues.errors.push({
      code: "INVALID_NAME",
      file: "manifest.json",
      message: "name 必须为 1–40 个字符的非空字符串。",
    });
  }

  if (typeof manifest.version !== "string" || !SEMVER_RE.test(manifest.version)) {
    issues.errors.push({
      code: "INVALID_VERSION",
      file: "manifest.json",
      message: `version 必须符合 SemVer（如 "1.0.0"），当前为 ${JSON.stringify(manifest.version)}。`,
    });
  }

  if (manifest.type !== "web" && manifest.type !== "native") {
    issues.errors.push({
      code: "INVALID_TYPE",
      file: "manifest.json",
      message: `type 必须为 "web" 或 "native"，当前为 ${JSON.stringify(manifest.type)}。`,
    });
  }

  if (typeof manifest.category !== "string" || !ALLOWED_CATEGORIES.has(manifest.category)) {
    issues.errors.push({
      code: "INVALID_CATEGORY",
      file: "manifest.json",
      message: `category 必须为 ${Array.from(ALLOWED_CATEGORIES).join(" | ")} 之一。`,
    });
  }

  if (typeof manifest.icon !== "string" || !ICON_PATH_RE.test(manifest.icon)) {
    issues.errors.push({
      code: "INVALID_ICON_PATH",
      file: "manifest.json",
      message: `icon 必须为相对路径且后缀为 .svg / .png / .webp，当前为 ${JSON.stringify(manifest.icon)}。`,
    });
  } else {
    checkRelativeFileExists(appDir, rootReal, manifest.icon, "icon", issues);
  }

  if (!manifest.entry || typeof manifest.entry !== "object" || Array.isArray(manifest.entry)) {
    issues.errors.push({
      code: "INVALID_ENTRY",
      file: "manifest.json",
      message: "entry 必须为对象。",
    });
  } else if (manifest.entry.kind === "bundled") {
    const allowedEntryKeys = new Set(["kind", "path"]);
    for (const k of Object.keys(manifest.entry)) {
      if (!allowedEntryKeys.has(k)) {
        issues.errors.push({
          code: "UNKNOWN_ENTRY_KEY",
          file: "manifest.json",
          message: `entry(bundled) 不允许未知字段 "${k}"。`,
        });
      }
    }
    if (typeof manifest.entry.path !== "string" || !ENTRY_HTML_RE.test(manifest.entry.path)) {
      issues.errors.push({
        code: "INVALID_ENTRY_PATH",
        file: "manifest.json",
        message: `entry.path 必须为相对 .html/.htm 路径，当前为 ${JSON.stringify(manifest.entry.path)}。`,
      });
    } else {
      checkRelativeFileExists(appDir, rootReal, manifest.entry.path, "entry.path", issues);
    }
  } else if (manifest.entry.kind === "https") {
    if (typeof manifest.entry.url !== "string" || !manifest.entry.url.startsWith("https://")) {
      issues.errors.push({
        code: "INVALID_HTTPS_URL",
        file: "manifest.json",
        message: "entry(https).url 必须以 https:// 开头。",
      });
    }
    if (!Array.isArray(manifest.entry.allowedOrigins) || manifest.entry.allowedOrigins.length === 0) {
      issues.errors.push({
        code: "INVALID_ALLOWED_ORIGINS",
        file: "manifest.json",
        message: "entry(https).allowedOrigins 必须为非空数组。",
      });
    } else {
      for (const origin of manifest.entry.allowedOrigins) {
        if (typeof origin !== "string" || !HTTPS_ORIGIN_RE.test(origin)) {
          issues.errors.push({
            code: "INVALID_HTTPS_ORIGIN",
            file: "manifest.json",
            message: `allowedOrigins 项 "${origin}" 必须为纯 https://host[:port] Origin。`,
          });
        }
      }
    }
  } else if (manifest.entry.kind !== "native") {
    issues.errors.push({
      code: "INVALID_ENTRY_KIND",
      file: "manifest.json",
      message: `entry.kind 必须为 "bundled" | "https" | "native"。`,
    });
  }

  if (!Array.isArray(manifest.capabilities)) {
    issues.errors.push({
      code: "INVALID_CAPABILITIES",
      file: "manifest.json",
      message: "capabilities 必须为数组。",
    });
  } else {
    const seen = new Set();
    for (const cap of manifest.capabilities) {
      if (typeof cap !== "string" || !ALLOWED_CAPABILITIES.has(cap)) {
        issues.errors.push({
          code: "UNKNOWN_CAPABILITY",
          file: "manifest.json",
          message: `未知能力声明 "${cap}"。允许值：${Array.from(ALLOWED_CAPABILITIES).join(", ")}。`,
        });
      } else if (seen.has(cap)) {
        issues.errors.push({
          code: "DUPLICATE_CAPABILITY",
          file: "manifest.json",
          message: `capabilities 存在重复项 "${cap}"。`,
        });
      }
      seen.add(cap);
    }
  }

  if (typeof manifest.offline !== "string" || !ALLOWED_OFFLINE.has(manifest.offline)) {
    issues.errors.push({
      code: "INVALID_OFFLINE",
      file: "manifest.json",
      message: `offline 必须为 "bundled" | "cached" | "onlineOnly"。`,
    });
  }

  if ("desktopWidget" in manifest) {
    const dw = manifest.desktopWidget;
    if (!dw || typeof dw !== "object" || Array.isArray(dw)) {
      issues.errors.push({
        code: "INVALID_DESKTOP_WIDGET",
        file: "manifest.json",
        message: "desktopWidget 必须为对象。",
      });
    } else {
      for (const k of Object.keys(dw)) {
        if (!ALLOWED_WIDGET_KEYS.has(k)) {
          issues.errors.push({
            code: "UNKNOWN_WIDGET_KEY",
            file: "manifest.json",
            message: `desktopWidget 不允许未知字段 "${k}"。`,
          });
        }
      }
      if ("enabled" in dw && typeof dw.enabled !== "boolean") {
        issues.errors.push({
          code: "INVALID_WIDGET_ENABLED",
          file: "manifest.json",
          message: "desktopWidget.enabled 必须为布尔值。",
        });
      }
      if ("entryPath" in dw) {
        if (typeof dw.entryPath !== "string" || !ENTRY_HTML_RE.test(dw.entryPath)) {
          issues.errors.push({
            code: "INVALID_WIDGET_ENTRY_PATH",
            file: "manifest.json",
            message: "desktopWidget.entryPath 必须为相对 .html/.htm 路径。",
          });
        } else {
          checkRelativeFileExists(appDir, rootReal, dw.entryPath, "desktopWidget.entryPath", issues);
        }
      }
      const minCol = dw.minColSpan ?? 3;
      const minRow = dw.minRowSpan ?? 3;
      const defCol = dw.defaultColSpan ?? 4;
      const defRow = dw.defaultRowSpan ?? 4;
      const checkIntRange = (name, val, lo, hi) => {
        if (!Number.isInteger(val) || val < lo || val > hi) {
          issues.errors.push({
            code: "INVALID_WIDGET_SPAN",
            file: "manifest.json",
            message: `desktopWidget.${name} 必须为 ${lo}..${hi} 之间的整数，当前为 ${JSON.stringify(val)}。`,
          });
        }
      };
      if ("minColSpan" in dw) checkIntRange("minColSpan", minCol, 3, 10);
      if ("defaultColSpan" in dw) checkIntRange("defaultColSpan", defCol, 3, 10);
      if ("minRowSpan" in dw) checkIntRange("minRowSpan", minRow, 2, 8);
      if ("defaultRowSpan" in dw) checkIntRange("defaultRowSpan", defRow, 2, 8);
      if (Number.isInteger(minRow) && minRow < 3 && dw.enabled) {
        issues.warnings.push({
          code: "WIDGET_MIN_ROW_CLAMPED",
          file: "manifest.json",
          message: "desktopWidget.minRowSpan < 3；宿主 live-app 目录最小行高为 3，建议设为 3 以上。",
        });
      }
      if (Number.isInteger(minCol) && Number.isInteger(defCol) && defCol < minCol) {
        issues.errors.push({
          code: "INVALID_WIDGET_DEFAULT_COL",
          file: "manifest.json",
          message: `desktopWidget.defaultColSpan (${defCol}) 不能小于 minColSpan (${minCol})。`,
        });
      }
      if (Number.isInteger(minRow) && Number.isInteger(defRow) && defRow < minRow) {
        issues.errors.push({
          code: "INVALID_WIDGET_DEFAULT_ROW",
          file: "manifest.json",
          message: `desktopWidget.defaultRowSpan (${defRow}) 不能小于 minRowSpan (${minRow})。`,
        });
      }
    }
  }

  if ("window" in manifest) validateWindowSpec(manifest.window, issues);

  if ("connectOrigins" in manifest) {
    if (!Array.isArray(manifest.connectOrigins)) {
      issues.errors.push({
        code: "INVALID_CONNECT_ORIGINS",
        file: "manifest.json",
        message: "connectOrigins 必须为字符串数组。",
      });
    } else {
      const seen = new Set();
      for (const origin of manifest.connectOrigins) {
        if (typeof origin !== "string" || !CONNECT_ORIGIN_RE.test(origin)) {
          issues.errors.push({
            code: "INVALID_CONNECT_ORIGIN",
            file: "manifest.json",
            message: `connectOrigins 项 "${origin}" 不合法：只允许 scheme://host[:port]，禁止末尾 /、路径或查询串。`,
          });
        } else if (seen.has(origin)) {
          issues.errors.push({
            code: "DUPLICATE_CONNECT_ORIGIN",
            file: "manifest.json",
            message: `connectOrigins 存在重复项 "${origin}"。`,
          });
        }
        seen.add(origin);
      }
    }
  }

  return manifest;
}

function validateHtmlFile(filePath, relPath, issues) {
  const raw = readFileSync(filePath, "utf8");
  const html = stripHtmlCommentsPreservingLines(raw);

  // 1. Disallow non-empty inline executable <script> tags
  const scriptRe = /<script\b([^>]*)>([\s\S]*?)<\/script>/gi;
  let m;
  while ((m = scriptRe.exec(html)) !== null) {
    const attrs = m[1] || "";
    const body = (m[2] || "").trim();
    const hasSrc = /\bsrc\s*=/i.test(attrs);
    const isJsonData = /\btype\s*=\s*["']application\/(ld\+)?json["']/i.test(attrs);
    if (!hasSrc && !isJsonData && body.length > 0) {
      issues.errors.push({
        code: "CSP_INLINE_SCRIPT",
        file: relPath,
        line: lineNumberAt(html, m.index),
        message: "检测到内联 <script> 代码块，会被严格 CSP (script-src 'self') 拦截；请拆分为外部 JS 文件并用 src 引入。",
      });
    }
    const extSrcMatch = attrs.match(/\bsrc\s*=\s*["']\s*(https?:\/\/[^"']+)["']/i);
    if (extSrcMatch) {
      issues.errors.push({
        code: "CSP_EXTERNAL_SCRIPT",
        file: relPath,
        line: lineNumberAt(html, m.index),
        message: `禁止加载外部脚本 "${extSrcMatch[1]}"（会被 CSP script-src 'self' 拦截）；请随包内置。`,
      });
    }
  }

  // 2. Disallow inline DOM event handlers (onclick=, onload=, etc.) inside open tags
  const tagRe = /<[a-zA-Z][a-zA-Z0-9-]*\b([^>]*?)>/g;
  while ((m = tagRe.exec(html)) !== null) {
    const attrs = m[1] || "";
    const handlerMatch = attrs.match(/\s(on[a-z]{2,})\s*=/i);
    if (handlerMatch) {
      issues.errors.push({
        code: "CSP_INLINE_EVENT_HANDLER",
        file: relPath,
        line: lineNumberAt(html, m.index),
        message: `检测到内联事件属性 "${handlerMatch[1]}="，会被严格 CSP 拦截；请改用 addEventListener 绑定。`,
      });
    }
    const jsUrlMatch = attrs.match(/\b(?:href|src)\s*=\s*["']\s*javascript:/i);
    if (jsUrlMatch) {
      issues.errors.push({
        code: "CSP_JAVASCRIPT_URL",
        file: relPath,
        line: lineNumberAt(html, m.index),
        message: "禁止使用 javascript: 伪协议链接。",
      });
    }
  }

  // 3. Disallow external stylesheet / font CDN links
  const linkRe = /<link\b([^>]*?)>/gi;
  while ((m = linkRe.exec(html)) !== null) {
    const attrs = m[1] || "";
    const extHref = attrs.match(/\bhref\s*=\s*["']\s*(https?:\/\/[^"']+)["']/i);
    if (extHref) {
      issues.errors.push({
        code: "CSP_EXTERNAL_LINK",
        file: relPath,
        line: lineNumberAt(html, m.index),
        message: `禁止引用外部资源链接 "${extHref[1]}"（离线与 CSP 均不可用）；请随包内置。`,
      });
    }
  }
}

function validateCssFile(filePath, relPath, issues) {
  const raw = readFileSync(filePath, "utf8");
  const css = stripCssCommentsPreservingLines(raw);

  const extImportRe = /@import\s+(?:url\(\s*)?["']?(https?:\/\/[^"')\s]+)/gi;
  let m;
  while ((m = extImportRe.exec(css)) !== null) {
    issues.errors.push({
      code: "CSP_EXTERNAL_CSS_IMPORT",
      file: relPath,
      line: lineNumberAt(css, m.index),
      message: `禁止通过 @import 引用外部样式 "${m[1]}"，请随包内置。`,
    });
  }

  const extUrlRe = /url\(\s*["']?(https?:\/\/[^"')\s]+)/gi;
  while ((m = extUrlRe.exec(css)) !== null) {
    issues.errors.push({
      code: "CSP_EXTERNAL_CSS_URL",
      file: relPath,
      line: lineNumberAt(css, m.index),
      message: `CSS url() 禁止引用外网资源 "${m[1]}"（会被 font-src/img-src 'self' 拦截），请随包内置。`,
    });
  }
}

export function validateAppDirectory(inputDir, options = {}) {
  const appDir = resolve(inputDir);
  const issues = {
    appDir,
    appId: basename(appDir),
    ok: true,
    errors: [],
    warnings: [],
  };

  if (!existsSync(appDir) || !lstatSync(appDir).isDirectory()) {
    issues.errors.push({
      code: "NOT_A_DIRECTORY",
      file: ".",
      message: `路径不存在或不是目录：${appDir}`,
    });
    issues.ok = false;
    return issues;
  }

  const rootReal = realpathSync(appDir);
  const manifest = validateManifest(appDir, rootReal, issues);
  if (manifest?.id) issues.appId = manifest.id;
  const compatibilityIssue = hostCompatibilityIssue(manifest?.minimumHostVersion, options.hostVersion);
  if (compatibilityIssue) issues.errors.push(compatibilityIssue);

  const files = [];
  walkFiles(appDir, rootReal, files, issues);

  for (const file of files) {
    const relPath = relative(rootReal, file);
    const ext = extname(file).slice(1).toLowerCase();

    if (manifest?.entry?.kind === "bundled") {
      if (!ALLOWED_STATIC_EXTENSIONS.has(ext)) {
        if (!options.strictBuilt && DEV_SOURCE_EXTENSIONS.has(ext)) {
          issues.warnings.push({
            code: "DEV_SOURCE_EXTENSION",
            file: relPath,
            message: `源文件扩展名 ".${ext}" 需经 Vite 构建为 .js/.css 后才能随包部署。`,
          });
        } else {
          issues.errors.push({
            code: "DISALLOWED_FILE_EXTENSION",
            file: relPath,
            message: `扩展名 ".${ext || "(无)"}" 不在宿主 SchemeAssetServer 白名单内（会被拒绝加载）。`,
          });
        }
      }
    }

    if (ext === "html" || ext === "htm") {
      validateHtmlFile(file, relPath, issues);
    } else if (ext === "css") {
      validateCssFile(file, relPath, issues);
    }
  }

  // Optional advisory policy check when running inside the Xiaoya repo
  if (options.policyPath && existsSync(options.policyPath) && manifest?.id) {
    try {
      const policy = JSON.parse(readFileSync(options.policyPath, "utf8"));
      const rule = policy?.apps?.[manifest.id];
      if (!rule) {
        issues.warnings.push({
          code: "NOT_IN_DEFAULT_POLICY",
          file: "manifest.json",
          message: `DefaultPolicy.json 中尚未配置 "${manifest.id}"；接入宿主时需补充策略规则。`,
        });
      } else if (manifest.desktopWidget?.enabled && !rule.allowDesktopWidget) {
        issues.warnings.push({
          code: "POLICY_WIDGET_DISABLED",
          file: "manifest.json",
          message: `manifest 开启了 desktopWidget，但 DefaultPolicy.json 中 allowDesktopWidget 未启用。`,
        });
      }
    } catch {
      // Ignore malformed optional policy file
    }
  }

  issues.ok = issues.errors.length === 0;
  return issues;
}

function runCli() {
  const args = process.argv.slice(2);
  const scriptDir = resolve(fileURLToPath(import.meta.url), "..");
  const repoRoot = resolve(scriptDir, "..");
  const defaultPolicyPath = join(repoRoot, "App", "Resources", "DefaultPolicy.json");

  let jsonOutput = false;
  let scanAll = false;
  let scanBuilt = false;
  let hostVersion;
  const targetDirs = [];

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    if (arg === "--json") jsonOutput = true;
    else if (arg === "--all") scanAll = true;
    else if (arg === "--built") scanBuilt = true;
    else if (arg === "--host-version" && args[i + 1]) hostVersion = args[++i];
    else if (arg === "-h" || arg === "--help") {
      console.log(
        "用法: node validate-app.mjs <appDir...> | --all | --built [--json] [--host-version <version>]"
      );
      process.exit(0);
    } else {
      targetDirs.push(arg);
    }
  }

  if (scanAll) {
    const appsRoot = join(repoRoot, "Web", "apps");
    if (existsSync(appsRoot)) {
      for (const entry of readdirSync(appsRoot, { withFileTypes: true })) {
        if (entry.isDirectory()) targetDirs.push(join(appsRoot, entry.name));
      }
    }
  }

  if (scanBuilt) {
    const builtRoot = join(repoRoot, "Web", "dist", "Apps");
    if (existsSync(builtRoot)) {
      for (const entry of readdirSync(builtRoot, { withFileTypes: true })) {
        if (entry.isDirectory()) targetDirs.push(join(builtRoot, entry.name));
      }
    }
  }

  if (targetDirs.length === 0) {
    console.error("请指定待校验的应用目录，或使用 --all / --built。");
    process.exit(2);
  }

  const results = targetDirs.map((dir) =>
    validateAppDirectory(dir, {
      strictBuilt: scanBuilt,
      hostVersion,
      policyPath: existsSync(defaultPolicyPath) ? defaultPolicyPath : null,
    })
  );

  const allPassed = results.every((r) => r.ok);

  if (jsonOutput) {
    console.log(JSON.stringify({ ok: allPassed, results }, null, 2));
  } else {
    for (const r of results) {
      const icon = r.ok ? "✔" : "✖";
      console.log(`${icon} ${r.appId} (${r.appDir})`);
      for (const err of r.errors) {
        const loc = err.line ? `${err.file}:${err.line}` : err.file;
        console.log(`  [ERROR][${err.code}] ${loc} — ${err.message}`);
      }
      for (const warn of r.warnings) {
        const loc = warn.line ? `${warn.file}:${warn.line}` : warn.file;
        console.log(`  [WARN][${warn.code}] ${loc} — ${warn.message}`);
      }
    }
    const passCount = results.filter((r) => r.ok).length;
    console.log(`\n校验完成：${passCount}/${results.length} 个应用通过合规门禁。`);
  }

  process.exit(allPassed ? 0 : 1);
}

const isMain = process.argv[1] && existsSync(process.argv[1])
  && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url));
if (isMain) {
  runCli();
}
