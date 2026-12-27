#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";

const repoRoot = resolve(dirname(new URL(import.meta.url).pathname), "..");
const violations = [];

function addViolation(rule, file, line, message) {
  const loc = line ? `${file}:${line}` : file;
  violations.push(`[${rule}] ${loc} — ${message}`);
}

function walkSwift(dir) {
  const out = [];
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name.startsWith(".") || entry.name === "build") continue;
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walkSwift(full));
    else if (entry.isFile() && entry.name.endsWith(".swift")) out.push(full);
  }
  return out;
}

function stripLineComment(line) {
  let inString = false;
  let escaped = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (ch === "\\" && inString) {
      escaped = true;
      continue;
    }
    if (ch === '"') {
      inString = !inString;
      continue;
    }
    if (!inString && ch === "/" && line[i + 1] === "/") {
      return line.slice(0, i);
    }
  }
  return line;
}

// Color emoji blocks (excludes monochrome geometric dingbats like ♥ U+2665, ✦ U+2726, ❖ U+2756)
const COLOR_EMOJI_RE = /[\u{1F300}-\u{1FAFF}\u{23E9}-\u{23F3}\u{2600}-\u{2664}\u{2666}-\u{26FF}\u{2702}-\u{2725}\u{2727}-\u{2755}\u{2757}-\u{27BF}\u{FE0F}]/u;
const FONT_SIZE_RE = /\.font\(\.(?:system|custom)\([^)]*size:\s*([0-9]+(?:\.[0-9]+)?)/g;

const EMOJI_DATA_ALLOWLIST = new Set([
  "App/Sources/Host/LittleForest/LittleForestModels.swift", // legacy wire schema field (never rendered directly; UI uses XiaoyaFruitGlyph/XiaoyaOutfitGlyph)
  "App/Sources/Host/DabingPet/NativeDabingPetController.swift", // snack lookup map keyed by legacy wire emoji
]);

const AVCAPTURE_ALLOWLIST = new Set([
  "App/Sources/Host/FocusCompanion.swift",
  "App/Sources/Host/FocusCompanionPreviewCard.swift",
]);

const ICON_FRAME_RE = /\.frame\(\s*width:\s*([0-9]+(?:\.[0-9]+)?)\s*,\s*height:\s*([0-9]+(?:\.[0-9]+)?)\s*(?:,|\))/g;

export function lintXiaoyaUISource(rel, text) {
  const out = [];
  if (
    !rel.startsWith("Packages/XiaoyaUI/Sources/") ||
    rel.endsWith("XiaoyaDesignSystem.swift") ||
    rel.endsWith("XiaoyaMotionSystem.swift")
  ) {
    return out;
  }

  const lines = text.split(/\r?\n/);
  const codeLines = lines.map(stripLineComment);
  const scrollDepthStack = [];

  for (let idx = 0; idx < lines.length; idx++) {
    const raw = lines[idx];
    const code = codeLines[idx];
    const lineNo = idx + 1;

    // E14: Icon container <= 28x28pt restraint ceiling
    if (!raw.includes("lint:allow-large-icon")) {
      ICON_FRAME_RE.lastIndex = 0;
      let match;
      while ((match = ICON_FRAME_RE.exec(code)) !== null) {
        const w = Number(match[1]);
        const h = Number(match[2]);
        if (Math.max(w, h) > 28 && Math.min(w, h) >= 24 && Math.abs(w - h) <= 8) {
          const winStart = Math.max(0, idx - 8);
          const winEnd = Math.min(codeLines.length - 1, idx + 8);
          let hasSystemImage = false;
          for (let j = winStart; j <= winEnd; j++) {
            if (codeLines[j].includes("Image(systemName:")) {
              hasSystemImage = true;
              break;
            }
          }
          if (hasSystemImage) {
            out.push(
              `[E14-xiaoyaui-icon-container-max-28] ${rel}:${lineNo} — Icon container ${w}x${h}pt exceeds 28pt restraint ceiling (keep header/row icon containers <= 28x28pt)`
            );
          }
        }
      }
    }

    // E15: Keep .xiaoyaPaperCard outside ScrollView so borders/shadows stay stationary
    if (
      scrollDepthStack.length > 0 &&
      code.includes(".xiaoyaPaperCard(") &&
      !raw.includes("lint:allow-card-in-scroll")
    ) {
      out.push(
        `[E15-xiaoyaui-card-outside-scrollview] ${rel}:${lineNo} — Wrap ScrollView inside .xiaoyaPaperCard(...) instead of placing .xiaoyaPaperCard inside ScrollView so card borders/shadows remain stationary`
      );
    }

    // Track ScrollView brace blocks line-by-line
    if (/\bScrollView\b[^{]*\{/.test(code)) {
      const openCount = (code.match(/\{/g) || []).length;
      const closeCount = (code.match(/\}/g) || []).length;
      const delta = openCount - closeCount;
      for (let i = 0; i < scrollDepthStack.length; i++) scrollDepthStack[i] += openCount - closeCount;
      if (delta > 0) scrollDepthStack.push(delta);
    } else if (scrollDepthStack.length > 0) {
      const openCount = (code.match(/\{/g) || []).length;
      const closeCount = (code.match(/\}/g) || []).length;
      const net = openCount - closeCount;
      if (net !== 0) {
        for (let i = 0; i < scrollDepthStack.length; i++) scrollDepthStack[i] += net;
      }
    }
    while (scrollDepthStack.length > 0 && scrollDepthStack[scrollDepthStack.length - 1] <= 0) {
      scrollDepthStack.pop();
    }
  }

  return out;
}

const invokedDirectly = process.argv[1] && resolve(process.argv[1]) === resolve(new URL(import.meta.url).pathname);

if (invokedDirectly) {
  runRepoLint();
}

function runRepoLint() {
const swiftFiles = [
  ...walkSwift(join(repoRoot, "App", "Sources")),
  ...walkSwift(join(repoRoot, "Packages", "XiaoyaUI", "Sources")),
];

for (const file of swiftFiles) {
  const rel = relative(repoRoot, file).replaceAll("\\", "/");
  const text = readFileSync(file, "utf8");
  const lines = text.split(/\r?\n/);
  const hasMainActor = /@MainActor\b/.test(text);

  let inNonisolatedFunc = false;
  let nonisolatedBraceDepth = 0;

  for (let idx = 0; idx < lines.length; idx++) {
    const raw = lines[idx];
    const lineNo = idx + 1;
    const code = stripLineComment(raw);

    // Track nonisolated function scopes for E5
    if (/\bnonisolated\b/.test(code) && /\bfunc\b/.test(code)) {
      inNonisolatedFunc = true;
      nonisolatedBraceDepth = 0;
    }
    if (inNonisolatedFunc) {
      for (const ch of code) {
        if (ch === "{") nonisolatedBraceDepth++;
        else if (ch === "}") {
          nonisolatedBraceDepth--;
          if (nonisolatedBraceDepth <= 0) {
            inNonisolatedFunc = false;
            nonisolatedBraceDepth = 0;
          }
        }
      }
    }

    // E1: Zero native color Emoji in Swift UI source
    if (
      !EMOJI_DATA_ALLOWLIST.has(rel) &&
      !rel.endsWith("XiaoyaDesignSystem.swift") &&
      COLOR_EMOJI_RE.test(code)
    ) {
      addViolation("E1-no-emoji", rel, lineNo, `Native color emoji forbidden in UI source: ${code.trim().slice(0, 90)}`);
    }

    // E2: Child eye-care font floor >= 13pt
    if (!raw.includes("lint:allow-print-font")) {
      FONT_SIZE_RE.lastIndex = 0;
      let match;
      while ((match = FONT_SIZE_RE.exec(code)) !== null) {
        const sz = Number(match[1]);
        if (sz < 13) {
          addViolation("E2-font-floor", rel, lineNo, `Font size ${sz}pt is below 13pt eye-care floor`);
        }
      }
    }

    // E3: Unified desk capture (no duplicate AVCaptureSession in App/Sources)
    if (rel.startsWith("App/Sources/") && !AVCAPTURE_ALLOWLIST.has(rel) && /\bAVCaptureSession\b/.test(code)) {
      addViolation("E3-single-desk-capture", rel, lineNo, "Reuse XiaoyaDeskCapture instead of creating a new AVCaptureSession");
    }

    // E4: Unified AI/ASR/TTS transport (no direct LLM/SSE endpoints in App/Sources)
    if (
      rel.startsWith("App/Sources/") &&
      (code.includes("/v1/chat/completions") || code.includes("text/event-stream") || code.includes("/api/v1/device/models/"))
    ) {
      addViolation("E4-single-ai-transport", rel, lineNo, "Route AI/ASR/TTS calls through Packages/XiaoyaAI or PlatformDesktopSync");
    }

    // E5: Swift 6 concurrency safety for CoreAudio tap & closure-based TCC callbacks in @MainActor files
    if (hasMainActor && !inNonisolatedFunc) {
      if (/\binstallTap\s*\(\s*onBus:/.test(code)) {
        addViolation("E5-nonisolated-audio-tap", rel, lineNo, "AVAudioInputNode.installTap must be called from a nonisolated function");
      }
      if (
        !/\bawait\s+(?:AVCaptureDevice\.requestAccess|SFSpeechRecognizer\.requestAuthorization)\b/.test(code) &&
        /\b(?:AVCaptureDevice\.requestAccess|SFSpeechRecognizer\.requestAuthorization)\b[^{]*\{/.test(code)
      ) {
        addViolation("E5-nonisolated-tcc-callback", rel, lineNo, "Closure-based TCC authorization must be called from a nonisolated function (or use async await overload)");
      }
    }

    // E9: New XiaoyaUI components must use XiaoyaType semantic tokens instead of raw numeric font sizes
    if (
      rel.startsWith("Packages/XiaoyaUI/Sources/") &&
      !rel.endsWith("XiaoyaDesignSystem.swift") &&
      !rel.endsWith("XiaoyaMotionSystem.swift")
    ) {
      FONT_SIZE_RE.lastIndex = 0;
      if (FONT_SIZE_RE.test(code)) {
        addViolation("E9-xiaoyaui-use-xiaoyatype", rel, lineNo, "Use XiaoyaType.* semantic typography helpers instead of raw numeric .font(.system/.custom(size:)) in XiaoyaUI components");
      }
    }
  }

  // E9b: XiaoyaUI components using .buttonStyle(.plain) must also wire xiaoyaPointerHover
  if (
    rel.startsWith("Packages/XiaoyaUI/Sources/") &&
    !rel.endsWith("XiaoyaDesignSystem.swift") &&
    !rel.endsWith("XiaoyaMotionSystem.swift") &&
    text.includes(".buttonStyle(.plain)") &&
    !text.includes("xiaoyaPointerHover")
  ) {
    addViolation("E9-plain-button-hover", rel, 0, "Views using .buttonStyle(.plain) in XiaoyaUI must also apply .xiaoyaPointerHover()");
  }
  // E14 & E15: XiaoyaUI icon container <= 28pt and .xiaoyaPaperCard outside ScrollView
  violations.push(...lintXiaoyaUISource(rel, text));
}

// E6: No deprecated BundledWeb directory and no forbidden tracked secrets/build artifacts
if (existsSync(join(repoRoot, "App", "Resources", "BundledWeb"))) {
  addViolation("E6-no-bundled-web", "App/Resources/BundledWeb", 0, "Deprecated App/Resources/BundledWeb directory must not exist");
}

const trackedFiles = execFileSync("git", ["-C", repoRoot, "-c", "core.quotePath=false", "ls-files"], { encoding: "utf8" })
  .split(/\r?\n/)
  .filter(Boolean);

const FORBIDDEN_TRACKED = [
  { re: /\.pem$/i, label: "private key (.pem)" },
  { re: /(?:^|\/)deploy-targets\.json$/, label: "local deploy-targets.json" },
  { re: /(?:^|\/)parent-auth\.json$/, label: "local parent-auth.json" },
  { re: /\.xcodeproj(?:\/|$)/, label: "generated .xcodeproj" },
  { re: /^\.local\//, label: ".local/ runtime data" },
  { re: /^build\//, label: "build/ output" },
  { re: /\.sqlite3(?:-wal|-shm)?$/i, label: "runtime SQLite3 DB" },
];

for (const rel of trackedFiles) {
  for (const rule of FORBIDDEN_TRACKED) {
    if (rule.re.test(rel)) {
      addViolation("E6-forbidden-tracked", rel, 0, `Forbidden tracked artifact (${rule.label})`);
    }
  }
}

// E7: project.yml <-> App/Resources/Info.plist version sync
const projectYmlPath = join(repoRoot, "project.yml");
const infoPlistPath = join(repoRoot, "App", "Resources", "Info.plist");
if (existsSync(projectYmlPath) && existsSync(infoPlistPath)) {
  const yml = readFileSync(projectYmlPath, "utf8");
  const plist = readFileSync(infoPlistPath, "utf8");

  const ymlShort = yml.match(/CFBundleShortVersionString:\s*"([^"]+)"/)?.[1];
  const ymlBuild = yml.match(/CFBundleVersion:\s*"([^"]+)"/)?.[1];
  const plistShort = plist.match(/<key>CFBundleShortVersionString<\/key>\s*<string>([^<]+)<\/string>/)?.[1];
  const plistBuild = plist.match(/<key>CFBundleVersion<\/key>\s*<string>([^<]+)<\/string>/)?.[1];

  if (ymlShort && plistShort && ymlShort !== plistShort) {
    addViolation("E7-plist-sync", "App/Resources/Info.plist", 0, `CFBundleShortVersionString (${plistShort}) != project.yml (${ymlShort}); run xcodegen generate`);
  }
  if (ymlBuild && plistBuild && ymlBuild !== plistBuild) {
    addViolation("E7-plist-sync", "App/Resources/Info.plist", 0, `CFBundleVersion (${plistBuild}) != project.yml (${ymlBuild}); run xcodegen generate`);
  }
}

// E7b: When XiaoyaLauncher.xcodeproj/project.pbxproj exists locally, verify tracked App/Sources/**/*.swift basenames are registered
const pbxprojPath = join(repoRoot, "XiaoyaLauncher.xcodeproj", "project.pbxproj");
if (existsSync(pbxprojPath)) {
  const pbx = readFileSync(pbxprojPath, "utf8");
  for (const rel of trackedFiles) {
    if (rel.startsWith("App/Sources/") && rel.endsWith(".swift")) {
      const base = rel.split("/").pop();
      if (base && !pbx.includes(base)) {
        addViolation("E7-pbxproj-sync", rel, 0, `Swift file ${base} is missing from XiaoyaLauncher.xcodeproj/project.pbxproj; run xcodegen generate`);
      }
    }
  }
}

// E8: XiaoyaDesignSystem token floor invariants (static double-check)
const dsPath = join(repoRoot, "Packages", "XiaoyaUI", "Sources", "XiaoyaUI", "XiaoyaDesignSystem.swift");
if (existsSync(dsPath)) {
  const ds = readFileSync(dsPath, "utf8");
  const floorMatch = ds.match(/public static let floor:\s*CGFloat\s*=\s*([0-9]+(?:\.[0-9]+)?)/);
  if (!floorMatch || Number(floorMatch[1]) < 13) {
    addViolation("E8-design-tokens", "Packages/XiaoyaUI/Sources/XiaoyaUI/XiaoyaDesignSystem.swift", 0, "XiaoyaType.floor must be >= 13");
  }
  const tertiaryMatch = ds.match(/public static let tertiaryInk\s*=\s*[^\n]*\.opacity\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)/);
  if (!tertiaryMatch || Number(tertiaryMatch[1]) < 0.55) {
    addViolation("E8-design-tokens", "Packages/XiaoyaUI/Sources/XiaoyaUI/XiaoyaDesignSystem.swift", 0, "XiaoyaPalette.tertiaryInk opacity must be >= 0.55");
  }
}

// E10: Dabing pet look single resolver invariant (no bypassing DabingLookResolver in DabingSpriteCanvas)
const dabingCanvasPath = join(repoRoot, "App", "Sources", "Host", "DabingPet", "DabingSpriteCanvas.swift");
if (existsSync(dabingCanvasPath)) {
  const canvasSrc = readFileSync(dabingCanvasPath, "utf8");
  if (!canvasSrc.includes("DabingLookResolver.resolve")) {
    addViolation("E10-dabing-single-look-resolver", "App/Sources/Host/DabingPet/DabingSpriteCanvas.swift", 0, "DabingSpriteCanvas must delegate headwear/holiday-cap resolution to DabingLookResolver.resolve");
  }
}

// E11: English word views must show complete word alongside syllables (no syllable-only regression)
for (const rel of [
  "App/Sources/Host/EnglishStudy/EnglishWordCardView.swift",
  "App/Sources/Host/EnglishStudy/EnglishDictationStageView.swift",
  "App/Sources/Host/EnglishStudy/EnglishChoiceTrainingView.swift",
  "App/Sources/Host/EnglishStudy/EnglishTrainingStageShell.swift",
  "App/Sources/Host/EnglishStudy/EnglishDictationCalendarView.swift",
  "App/Sources/Host/EnglishStudy/EnglishRecognitionCheckView.swift",
  "App/Sources/Host/EnglishStudy/NativeEnglishStudyOverlay.swift",
]) {
  const full = join(repoRoot, rel);
  if (existsSync(full)) {
    const src = readFileSync(full, "utf8");
    if (!src.includes("EnglishWordWithSyllablesView")) {
      addViolation("E11-english-complete-word-with-syllables", rel, 0, "Must use EnglishWordWithSyllablesView so the complete word is always shown alongside syllables");
    }
  }
}

// E12: No broken docs/*.md references in agent/kit docs or XiaoyaUI source
const DOC_REF_RE = /docs\/[^\s`'")\]）]+?\.md/g;
const docRefTargets = [
  "AGENTS.md",
  "Ops/app-dev-kit/README.md",
  ...walkSwift(join(repoRoot, "Packages", "XiaoyaUI", "Sources")).map((f) => relative(repoRoot, f).replaceAll("\\", "/")),
];
for (const rel of docRefTargets) {
  const full = join(repoRoot, rel);
  if (!existsSync(full)) continue;
  const lines = readFileSync(full, "utf8").split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    DOC_REF_RE.lastIndex = 0;
    let m;
    while ((m = DOC_REF_RE.exec(lines[i])) !== null) {
      const refPath = m[0];
      if (!existsSync(join(repoRoot, refPath))) {
        addViolation("E12-no-broken-doc-refs", rel, i + 1, `Referenced doc does not exist: ${refPath}`);
      }
    }
  }
}

// E13: Critical Ops safety guards must remain enforced in code
const releaseSignPath = join(repoRoot, "Ops", "release-sign.mjs");
if (existsSync(releaseSignPath)) {
  const signSrc = readFileSync(releaseSignPath, "utf8");
  if (!signSrc.includes("existsSync(outPath)") || !signSrc.includes('"wx"')) {
    addViolation("E13-ops-safety-guards", "Ops/release-sign.mjs", 0, "keygen must refuse to overwrite an existing signing key (existsSync(outPath) + flag 'wx')");
  }
}
const releaseFlowPath = join(repoRoot, "Ops", "release_flow.py");
if (existsSync(releaseFlowPath)) {
  const flowSrc = readFileSync(releaseFlowPath, "utf8");
  if (!flowSrc.includes("requireStagingFirst")) {
    addViolation("E13-ops-safety-guards", "Ops/release_flow.py", 0, "release_flow.py must keep requireStagingFirst gate before prod");
  }
  const migIdx = flowSrc.indexOf("database.migrate(db_path)");
  const intIdx = flowSrc.indexOf("PRAGMA integrity_check");
  const fkIdx = flowSrc.indexOf("PRAGMA foreign_key_check");
  const symIdx = flowSrc.indexOf('ln -sfn "releases/${COMMIT}" "${PLATFORM_ROOT}/current"');
  if (!(migIdx > 0 && intIdx > migIdx && fkIdx > migIdx && symIdx > Math.max(intIdx, fkIdx))) {
    addViolation("E13-ops-safety-guards", "Ops/release_flow.py", 0, "release_flow.py must rehearse migrate + integrity_check + foreign_key_check before switching current symlink");
  }
}

// E16: PlatformPairingClient requests with timeoutInterval > 10s must use performAIRequest (not 10s performRawRequest)
const pairingPlatformDir = join(repoRoot, "Packages", "XiaoyaPlatform", "Sources", "XiaoyaPlatform", "Platform");
if (existsSync(pairingPlatformDir)) {
  const aiFiles = readdirSync(pairingPlatformDir).filter((name) => name.endsWith(".swift"));
  for (const name of aiFiles) {
    const rel = `Packages/XiaoyaPlatform/Sources/XiaoyaPlatform/Platform/${name}`;
    const srcLines = readFileSync(join(pairingPlatformDir, name), "utf8").split(/\r?\n/);
    for (let i = 0; i < srcLines.length; i++) {
      const m = srcLines[i].match(/\.timeoutInterval\s*=\s*(?:[^?]+\?\s*(\d+)\s*:\s*(\d+)|(\d+(?:\.\d+)?))/);
      if (!m) continue;
      const maxTimeout = Math.max(Number(m[1] || 0), Number(m[2] || 0), Number(m[3] || 0));
      if (maxTimeout <= 10) continue;
      for (let j = i + 1; j < Math.min(srcLines.length, i + 18); j++) {
        if (/\bperformRawRequest\s*\(/.test(srcLines[j])) {
          addViolation(
            "E16-pairing-ai-timeout-session",
            rel,
            j + 1,
            `Request sets timeoutInterval=${maxTimeout}s (> 10s resource ceiling) but calls performRawRequest(); use performAIRequest() instead`
          );
          break;
        }
        if (/\b(?:performAIRequest|performChineseAIStream)\s*\(/.test(srcLines[j])) break;
      }
    }
  }
}

if (violations.length > 0) {
  console.error(`Xiaoya repo lint FAILED (${violations.length} violation${violations.length === 1 ? "" : "s"}):`);
  for (const v of violations) console.error(`  - ${v}`);
  process.exit(1);
}

console.log(`Xiaoya repo lint OK (${swiftFiles.length} Swift UI files, ${trackedFiles.length} tracked files checked).`);
}
