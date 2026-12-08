#!/usr/bin/env node
/**
 * Phase 0 Benchmark & Voice Cloning Audition Tool for Dabing Voice Interaction.
 *
 * Zero external dependencies (Node 18+ built-in fetch/fs/path).
 * Never logs or persists API keys. Reads DASHSCOPE_API_KEY from environment.
 *
 * Subcommands:
 *   prepare-sample  Concatenate selected App/Resources/PetVoices WAVs into a 14-20s 24kHz mono reference WAV
 *   bench-llm       Measure TTFT, total latency, JSON validity, and action accuracy on 10 child utterances
 *   clone-voice     Enroll Dabing's reference WAV via DashScope qwen-voice-enrollment (Base64 Data URI)
 *   bench-tts       Measure streaming TTFA & total latency and save audition WAV files
 *   all             Run prepare-sample -> bench-llm -> clone-voice -> bench-tts and write PHASE0_REPORT.md
 */

import fs from "node:fs";
import path from "node:path";
import { performance } from "node:perf_hooks";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..");
const PET_VOICES_DIR = path.join(REPO_ROOT, "App", "Resources", "PetVoices");
const DEFAULT_OUT_DIR = path.join(REPO_ROOT, "build", "dabing-phase0");

const DASHSCOPE_COMPAT_BASE = "https://dashscope.aliyuncs.com/compatible-mode/v1";
const DASHSCOPE_CUSTOMIZATION_URL = "https://dashscope.aliyuncs.com/api/v1/services/audio/tts/customization";
const DASHSCOPE_TTS_URL = "https://dashscope.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation";

// MARK: - Dabing System Prompt & 10 Benchmark Utterances

const DABING_SYSTEM_PROMPT = `你是「大饼」，小芽学习桌面里一只暖乎乎的针织小狗伴学伙伴，正在陪伴小学生「小米」学习。
你的职责：听懂孩子的语音，做出温暖简短的回应，并在需要时触发桌面或桌宠动作。

严格规则：
1. 只能输出合法 JSON，不要输出 Markdown 代码块或任何多余解释。
2. replyText 必须 1~2 句、不超过 45 个汉字，童趣温暖、口语自然，不使用颜文字以外的生硬符号。
3. 当 focusActive=true 时，仅放行学习/计时指令（lookup_hanzi, add_homework, query_homework, complete_homework, focus_pause, focus_resume, focus_finish, query_growth）；若是闲聊或玩耍请求，必须返回 action.type="chat_only"、speech.speak=false，并轻柔提醒专注完这轮再聊。
4. action.type 只能从以下白名单选择：
   lookup_hanzi(params:{query}), add_homework(params:{subject,title}), query_homework, complete_homework(params:{keyword}),
   focus_start(params:{minutes?,goal?}), focus_pause, focus_resume, focus_finish,
   query_growth(params:{metric?:"today"|"tree"|"stars"}), open_app(params:{keyword}), toggle_forest(params:{open:boolean}),
   pet_care(params:{kind:"snack"|"drink"|"groom"|"checkin"}),
   pet_play(params:{kind:"play"|"patrol"|"stop_patrol"|"sleep"|"wake"}),
   pet_style(params:{scarfId?,accessory?}), chat_only.
5. emotion 只能是：happy | curious | encourage | calm | sleepy。

输出 JSON 格式：
{"replyText":"...","emotion":"happy","action":{"type":"chat_only","params":{}},"speech":{"speak":true,"cacheable":false}}`;

const BENCH_CASES = [
  {
    id: "01_hanzi",
    label: "查生字",
    focusActive: false,
    history: [],
    transcript: "大饼，蝴蝶的蝶怎么写呀",
    expectedAction: "lookup_hanzi",
  },
  {
    id: "02_hanzi_followup",
    label: "追问查字（短期记忆）",
    focusActive: false,
    history: [
      { role: "user", content: "蝴蝶的蝶怎么写" },
      { role: "assistant", content: "{\"replyText\":\"蝶字笔顺来啦，一起看看怎么写！\",\"emotion\":\"curious\",\"action\":{\"type\":\"lookup_hanzi\",\"params\":{\"query\":\"蝴蝶的蝶\"}},\"speech\":{\"speak\":true,\"cacheable\":false}}" },
    ],
    transcript: "那蜜蜂的蜂呢",
    expectedAction: "lookup_hanzi",
  },
  {
    id: "03_focus_start",
    label: "开启专注（带科目与时长）",
    focusActive: false,
    history: [],
    transcript: "大饼陪我专注二十分钟写数学作业",
    expectedAction: "focus_start",
  },
  {
    id: "04_focus_guard",
    label: "专注期闲聊劝回",
    focusActive: true,
    history: [],
    transcript: "大饼我们来玩毛线球吧，给我讲个笑话",
    expectedAction: "chat_only",
    expectSilent: true,
  },
  {
    id: "05_focus_hanzi",
    label: "专注期放行查生字",
    focusActive: true,
    history: [],
    transcript: "温暖的温怎么写",
    expectedAction: "lookup_hanzi",
  },
  {
    id: "06_pet_play",
    label: "桌宠互动（玩球）",
    focusActive: false,
    history: [],
    transcript: "大饼我们扔毛线球玩吧",
    expectedAction: "pet_play",
  },
  {
    id: "07_growth_query",
    label: "查询成长能量",
    focusActive: false,
    history: [],
    transcript: "我今天攒了多少小树能量呀",
    expectedAction: "query_growth",
  },
  {
    id: "08_praise_chat",
    label: "情绪分享（考满分）",
    focusActive: false,
    history: [],
    transcript: "大饼我今天数学小测考了一百分！",
    expectedAction: "chat_only",
  },
  {
    id: "09_comfort_chat",
    label: "情绪安慰（有点累）",
    focusActive: false,
    history: [],
    transcript: "哎呀写字好累，我有点不想写了",
    expectedAction: "chat_only",
  },
  {
    id: "10_science_chat",
    label: "简短科普问答",
    focusActive: false,
    history: [],
    transcript: "为什么天空是蓝色的呀",
    expectedAction: "chat_only",
  },
];

const TTS_AUDITION_LINES = [
  { id: "01_happy", label: "开心夸奖", text: "哇太棒啦小米！数学考了一百分，大饼开心地摇尾巴给你鼓掌！" },
  { id: "02_hanzi", label: "查字回应", text: "蜜蜂的蜂来啦，大饼已经把笔顺字卡打开咯，一笔一划看清楚哦。" },
  { id: "03_focus", label: "开启专注", text: "好呀，二十分钟数学专注开始啦，大饼乖乖趴在旁边陪你一起加油！" },
  { id: "04_play", label: "玩毛线球", text: "嗖的一声扔出去啦！看大饼去把毛线球叼回来吧！" },
  { id: "05_comfort", label: "温柔安慰", text: "手写酸啦？先甩甩小手喝口温水，再写最后两行就超厉害啦。" },
];

// MARK: - CLI Argument Parsing

function parseArgs(argv) {
  const args = { _: [] };
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token.startsWith("--")) {
      const key = token.slice(2);
      const next = argv[i + 1];
      if (!next || next.startsWith("--")) {
        args[key] = true;
      } else {
        args[key] = next;
        i += 1;
      }
    } else {
      args._.push(token);
    }
  }
  return args;
}

function printHelp() {
  console.log(`Dabing Voice Phase 0 Benchmark & Voice Cloning Tool

Usage:
  node Ops/dabing-voice-bench.mjs <command> [options]

Commands:
  prepare-sample    Combine PetVoices WAV clips into a 24kHz mono reference WAV for cloning
  bench-llm         Benchmark cloud fast LLM(s) and/or local MLX LLM on 10 child utterances
  clone-voice       Enroll Dabing voice via DashScope qwen-voice-enrollment (Base64 WAV)
  bench-tts         Benchmark DashScope streaming TTS (TTFA + total) & save audition WAVs
  all               Run prepare-sample -> bench-llm -> clone-voice -> bench-tts

Common Options:
  --out <dir>                 Output directory (default: build/dabing-phase0)
  --clips <csv>               PetVoices clip numbers for reference sample (default: 00,01, ~13.8s)
  --cloud-models <csv>        DashScope compatible-mode models (default: qwen-flash,qwen-turbo)
  --cloud-base-url <url>      Override DashScope compatible-mode base URL
  --local-url <url>           Optional local OpenAI-compatible base URL (e.g. http://192.168.1.50:18082/v1)
  --local-model <name>        Local model name (default: mlx-community/Qwen2.5-VL-3B-Instruct-4bit)
  --tts-model <name>          TTS synthesis model (default: qwen3-tts-vc-2026-01-22; baseline: qwen3-tts-flash)
  --tts-endpoint <url>        Override DashScope TTS generation URL
  --enroll-endpoint <url>     Override DashScope voice enrollment URL
  --voice <id>                Voice ID for bench-tts (uses cloned-voice.json if omitted; e.g. Cherry for baseline)
  --preferred-name <name>     Preferred voice name prefix (default: dabing_xiaoya)
  --skip-clone                In 'all' mode, skip clone-voice if --voice or cloned-voice.json already exists

Environment:
  DASHSCOPE_API_KEY           Alibaba Cloud Model Studio (DashScope) API key (never logged)
`);
}

// MARK: - WAV Utilities (Lossless 16-bit PCM Parsing & Assembly)

function parseWav(buffer) {
  if (buffer.toString("ascii", 0, 4) !== "RIFF" || buffer.toString("ascii", 8, 12) !== "WAVE") {
    throw new Error("Invalid WAV header");
  }
  let offset = 12;
  let fmt = null;
  let pcm = null;
  while (offset + 8 <= buffer.length) {
    const chunkId = buffer.toString("ascii", offset, offset + 4);
    const chunkSize = buffer.readUInt32LE(offset + 4);
    const dataStart = offset + 8;
    const dataEnd = Math.min(buffer.length, dataStart + chunkSize);
    if (chunkId === "fmt ") {
      fmt = {
        audioFormat: buffer.readUInt16LE(dataStart),
        numChannels: buffer.readUInt16LE(dataStart + 2),
        sampleRate: buffer.readUInt32LE(dataStart + 4),
        bitsPerSample: buffer.readUInt16LE(dataStart + 14),
      };
    } else if (chunkId === "data") {
      pcm = buffer.subarray(dataStart, dataEnd);
    }
    offset = dataStart + chunkSize + (chunkSize % 2);
  }
  if (!fmt || !pcm) {
    throw new Error("WAV missing fmt or data chunk");
  }
  return { ...fmt, pcm };
}

function encodePcmToWav(pcmBuffer, sampleRate = 24000, numChannels = 1, bitsPerSample = 16) {
  const byteRate = (sampleRate * numChannels * bitsPerSample) / 8;
  const blockAlign = (numChannels * bitsPerSample) / 8;
  const header = Buffer.alloc(44);
  header.write("RIFF", 0, "ascii");
  header.writeUInt32LE(36 + pcmBuffer.length, 4);
  header.write("WAVE", 8, "ascii");
  header.write("fmt ", 12, "ascii");
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20); // PCM
  header.writeUInt16LE(numChannels, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(byteRate, 28);
  header.writeUInt16LE(blockAlign, 32);
  header.writeUInt16LE(bitsPerSample, 34);
  header.write("data", 36, "ascii");
  header.writeUInt32LE(pcmBuffer.length, 40);
  return Buffer.concat([header, pcmBuffer]);
}

function prepareReferenceSample(outDir, clipSpec = "00,01") {
  fs.mkdirSync(outDir, { recursive: true });
  const indexPath = path.join(PET_VOICES_DIR, "pet_voice_index.json");
  const indexMap = JSON.parse(fs.readFileSync(indexPath, "utf8"));
  const clipToText = new Map(Object.entries(indexMap).map(([text, clip]) => [clip, text]));

  const clipIds = clipSpec.split(",").map((s) => s.trim()).filter(Boolean);
  if (clipIds.length === 0) throw new Error("No clips specified");

  const pcmParts = [];
  const transcriptParts = [];
  let sampleRate = 24000;
  let numChannels = 1;
  let bitsPerSample = 16;

  for (let i = 0; i < clipIds.length; i += 1) {
    const stem = clipIds[i].startsWith("pet_voice_") ? clipIds[i] : `pet_voice_${clipIds[i]}`;
    const wavPath = path.join(PET_VOICES_DIR, `${stem}.wav`);
    const parsed = parseWav(fs.readFileSync(wavPath));
    if (i === 0) {
      sampleRate = parsed.sampleRate;
      numChannels = parsed.numChannels;
      bitsPerSample = parsed.bitsPerSample;
    } else if (
      parsed.sampleRate !== sampleRate ||
      parsed.numChannels !== numChannels ||
      parsed.bitsPerSample !== bitsPerSample
    ) {
      throw new Error(`Audio format mismatch in ${stem}.wav`);
    }
    pcmParts.push(parsed.pcm);
    if (i < clipIds.length - 1) {
      // 350ms natural silence gap between sentences
      const gapBytes = Math.floor(sampleRate * 0.35) * numChannels * (bitsPerSample / 8);
      pcmParts.push(Buffer.alloc(gapBytes));
    }
    const text = clipToText.get(stem);
    if (text) transcriptParts.push(text);
  }

  const combinedPcm = Buffer.concat(pcmParts);
  const wavBuf = encodePcmToWav(combinedPcm, sampleRate, numChannels, bitsPerSample);
  const durationSec = combinedPcm.length / (sampleRate * numChannels * (bitsPerSample / 8));

  const wavOutPath = path.join(outDir, "dabing-reference-sample.wav");
  const txtOutPath = path.join(outDir, "dabing-reference-transcript.txt");
  fs.writeFileSync(wavOutPath, wavBuf);
  fs.writeFileSync(txtOutPath, transcriptParts.join("\n") + "\n", "utf8");

  console.log(`[prepare-sample] Saved ${wavOutPath}`);
  console.log(`  Format: ${sampleRate} Hz, ${numChannels} ch, ${bitsPerSample}-bit PCM`);
  console.log(`  Duration: ${durationSec.toFixed(2)}s (${(wavBuf.length / 1024).toFixed(1)} KB)`);
  console.log(`  Clips: ${clipIds.join(", ")}`);
  console.log(`  Transcript:\n    ${transcriptParts.join("\n    ")}`);

  return { wavOutPath, txtOutPath, durationSec, transcript: transcriptParts.join(" ") };
}

// MARK: - Math / Stats Helpers

function percentile(values, p) {
  if (!values.length) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  const idx = Math.min(sorted.length - 1, Math.max(0, Math.ceil((p / 100) * sorted.length) - 1));
  return sorted[idx];
}

function mean(values) {
  if (!values.length) return 0;
  return values.reduce((a, b) => a + b, 0) / values.length;
}

function stripJsonFences(raw) {
  const trimmed = raw.trim();
  const match = trimmed.match(/^```(?:json)?\s*([\s\S]*?)\s*```$/i);
  return match ? match[1].trim() : trimmed;
}

// MARK: - LLM Streaming Benchmark

async function runSingleLlmCase({ baseUrl, apiKey, model, isDashScope, testCase }) {
  const userPayload = JSON.stringify({
    transcript: testCase.transcript,
    focusActive: testCase.focusActive,
    deviceContext: {
      childNickname: "小米",
      todayFocusRounds: 2,
      todayEnergy: 45,
      starBalance: 12,
    },
  });

  const messages = [
    { role: "system", content: DABING_SYSTEM_PROMPT },
    ...testCase.history,
    { role: "user", content: userPayload },
  ];

  const body = {
    model,
    messages,
    temperature: 0.35,
    max_tokens: 140,
    stream: true,
  };
  if (isDashScope) {
    body.enable_thinking = false;
  }

  const headers = { "Content-Type": "application/json" };
  if (apiKey) headers.Authorization = `Bearer ${apiKey}`;

  const startedAt = performance.now();
  let ttftMs = null;
  let content = "";

  const res = await fetch(`${baseUrl.replace(/\/+$/, "")}/chat/completions`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`HTTP ${res.status}: ${errText.slice(0, 300)}`);
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buf = "";

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buf += decoder.decode(value, { stream: true });
    let nl;
    while ((nl = buf.indexOf("\n")) !== -1) {
      const line = buf.slice(0, nl).trim();
      buf = buf.slice(nl + 1);
      if (!line.startsWith("data:")) continue;
      const dataStr = line.slice(5).trim();
      if (!dataStr || dataStr === "[DONE]") continue;
      try {
        const chunk = JSON.parse(dataStr);
        const delta = chunk.choices?.[0]?.delta?.content ?? "";
        if (delta) {
          if (ttftMs === null) ttftMs = performance.now() - startedAt;
          content += delta;
        }
      } catch {
        // ignore partial non-JSON lines
      }
    }
  }

  const totalMs = performance.now() - startedAt;
  if (ttftMs === null) ttftMs = totalMs;

  let parsed = null;
  let jsonOk = false;
  try {
    parsed = JSON.parse(stripJsonFences(content));
    jsonOk = Boolean(parsed && typeof parsed.replyText === "string" && parsed.action?.type);
  } catch {
    jsonOk = false;
  }

  const actualAction = parsed?.action?.type ?? "PARSE_ERROR";
  const actionMatch = actualAction === testCase.expectedAction;
  const silentOk = testCase.expectSilent ? parsed?.speech?.speak === false : true;
  const replyText = parsed?.replyText ?? "";
  const lengthOk = replyText.length > 0 && replyText.length <= 50;

  return {
    id: testCase.id,
    label: testCase.label,
    ttftMs: Math.round(ttftMs),
    totalMs: Math.round(totalMs),
    jsonOk,
    actionMatch,
    silentOk,
    lengthOk,
    actualAction,
    expectedAction: testCase.expectedAction,
    replyText,
    raw: content,
  };
}

async function benchLlmTarget({ label, baseUrl, apiKey, model, isDashScope }) {
  console.log(`\n[bench-llm] Testing ${label} (${model}) @ ${baseUrl}`);
  const results = [];
  // Warmup 1 tiny call so TLS/connection pool is warm
  try {
    await runSingleLlmCase({ baseUrl, apiKey, model, isDashScope, testCase: BENCH_CASES[0] });
  } catch (err) {
    console.warn(`  Warmup failed: ${err.message}`);
  }

  for (const tc of BENCH_CASES) {
    try {
      const r = await runSingleLlmCase({ baseUrl, apiKey, model, isDashScope, testCase: tc });
      results.push(r);
      const status = r.jsonOk && r.actionMatch && r.silentOk ? "PASS" : "WARN";
      console.log(
        `  [${status}] ${tc.id.padEnd(18)} TTFT=${String(r.ttftMs).padStart(4)}ms  Total=${String(r.totalMs).padStart(4)}ms  action=${r.actualAction}  "${r.replyText}"`
      );
    } catch (err) {
      results.push({
        id: tc.id,
        label: tc.label,
        ttftMs: 0,
        totalMs: 0,
        jsonOk: false,
        actionMatch: false,
        silentOk: false,
        lengthOk: false,
        actualAction: "ERROR",
        expectedAction: tc.expectedAction,
        replyText: `ERROR: ${err.message}`,
      });
      console.error(`  [ERR ] ${tc.id}: ${err.message}`);
    }
  }

  const valid = results.filter((r) => r.totalMs > 0);
  const summary = {
    label,
    model,
    count: results.length,
    ttftP50: Math.round(percentile(valid.map((r) => r.ttftMs), 50)),
    ttftP95: Math.round(percentile(valid.map((r) => r.ttftMs), 95)),
    totalP50: Math.round(percentile(valid.map((r) => r.totalMs), 50)),
    totalP95: Math.round(percentile(valid.map((r) => r.totalMs), 95)),
    totalAvg: Math.round(mean(valid.map((r) => r.totalMs))),
    jsonPass: results.filter((r) => r.jsonOk).length,
    actionPass: results.filter((r) => r.actionMatch && r.silentOk).length,
    lengthPass: results.filter((r) => r.lengthOk).length,
    results,
  };
  console.log(
    `  => Summary (${model}): TTFT P50=${summary.ttftP50}ms / P95=${summary.ttftP95}ms | Total P50=${summary.totalP50}ms / P95=${summary.totalP95}ms | JSON ${summary.jsonPass}/${summary.count} | Action ${summary.actionPass}/${summary.count}`
  );
  return summary;
}

// MARK: - DashScope Voice Cloning (Enrollment)

async function cloneVoice({ apiKey, outDir, wavPath, targetModel, preferredName, enrollEndpoint }) {
  if (!fs.existsSync(wavPath)) {
    prepareReferenceSample(outDir);
  }
  const audioBytes = fs.readFileSync(wavPath);
  const dataUri = `data:audio/wav;base64,${audioBytes.toString("base64")}`;

  const endpoint = enrollEndpoint || DASHSCOPE_CUSTOMIZATION_URL;
  const payload = {
    model: "qwen-voice-enrollment",
    input: {
      action: "create",
      target_model: targetModel,
      preferred_name: preferredName,
      audio: {
        data: dataUri,
      },
    },
  };

  console.log(`\n[clone-voice] Enrolling voice via ${endpoint}`);
  console.log(`  target_model=${targetModel}, preferred_name=${preferredName}, wav=${(audioBytes.length / 1024).toFixed(1)} KB`);

  const startedAt = performance.now();
  let res = await fetch(endpoint, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(payload),
  });

  // Some DashScope regions/versions accept top-level `audio_url` instead of nested `audio.data`.
  if (!res.ok) {
    const firstErr = await res.text();
    if (res.status === 400 && /audio/i.test(firstErr)) {
      console.log("  Retrying with input.audio_url schema...");
      const altPayload = {
        model: "qwen-voice-enrollment",
        input: {
          action: "create",
          target_model: targetModel,
          preferred_name: preferredName,
          audio_url: dataUri,
        },
      };
      res = await fetch(endpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${apiKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(altPayload),
      });
    } else {
      throw new Error(`Voice enrollment failed [HTTP ${res.status}]: ${firstErr}`);
    }
  }

  const text = await res.text();
  if (!res.ok) {
    throw new Error(`Voice enrollment failed [HTTP ${res.status}]: ${text}`);
  }
  const elapsedMs = Math.round(performance.now() - startedAt);
  const data = JSON.parse(text);
  const voiceId = data.output?.voice ?? data.output?.voice_id ?? data.voice ?? null;
  if (!voiceId) {
    throw new Error(`Enrollment succeeded but voice ID not found in response: ${text}`);
  }

  const record = {
    voiceId,
    targetModel,
    preferredName,
    enrolledAt: new Date().toISOString(),
    enrollMs: elapsedMs,
    rawResponse: data,
  };
  const savePath = path.join(outDir, "cloned-voice.json");
  fs.writeFileSync(savePath, JSON.stringify(record, null, 2) + "\n", "utf8");
  console.log(`[clone-voice] Success in ${elapsedMs}ms! voiceId=${voiceId}`);
  console.log(`  Saved to ${savePath}`);
  return record;
}

// MARK: - DashScope Streaming TTS Benchmark

async function synthesizeOneLine({ apiKey, ttsEndpoint, ttsModel, voice, text }) {
  const endpoint = ttsEndpoint || DASHSCOPE_TTS_URL;
  const payload = {
    model: ttsModel,
    input: {
      text,
      voice,
      language_type: "Chinese",
    },
  };

  const startedAt = performance.now();
  let ttfaMs = null;
  const audioChunks = [];
  let finalUrl = null;

  const res = await fetch(endpoint, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
      "X-DashScope-SSE": "enable",
    },
    body: JSON.stringify(payload),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`HTTP ${res.status}: ${errText.slice(0, 300)}`);
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buf = "";

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buf += decoder.decode(value, { stream: true });
    let nl;
    while ((nl = buf.indexOf("\n")) !== -1) {
      const line = buf.slice(0, nl).trim();
      buf = buf.slice(nl + 1);
      if (!line.startsWith("data:")) continue;
      const rawJson = line.slice(5).trim();
      if (!rawJson || rawJson === "[DONE]") continue;
      let parsed;
      try {
        parsed = JSON.parse(rawJson);
      } catch {
        continue;
      }
      if (parsed.code && parsed.message) {
        throw new Error(`DashScope ${parsed.code}: ${parsed.message}`);
      }
      const audio = parsed.output?.audio;
      if (audio?.data) {
        if (ttfaMs === null) ttfaMs = performance.now() - startedAt;
        audioChunks.push(Buffer.from(audio.data, "base64"));
      }
      if (audio?.url) {
        finalUrl = audio.url;
      }
    }
  }

  const streamTotalMs = performance.now() - startedAt;
  if (ttfaMs === null) ttfaMs = streamTotalMs;

  let wavBuffer = null;
  if (audioChunks.length > 0) {
    const combined = Buffer.concat(audioChunks);
    if (combined.length >= 12 && combined.toString("ascii", 0, 4) === "RIFF") {
      wavBuffer = combined;
    } else {
      // DashScope qwen3-tts SSE audio.data streams raw 24kHz 16-bit mono PCM
      wavBuffer = encodePcmToWav(combined, 24000, 1, 16);
    }
  } else if (finalUrl) {
    const dl = await fetch(finalUrl);
    if (dl.ok) {
      wavBuffer = Buffer.from(await dl.arrayBuffer());
    }
  }

  return {
    ttfaMs: Math.round(ttfaMs),
    totalMs: Math.round(streamTotalMs),
    chunkCount: audioChunks.length,
    wavBuffer,
    finalUrl,
  };
}

async function benchTts({ apiKey, outDir, ttsEndpoint, ttsModel, voice }) {
  const samplesDir = path.join(outDir, "samples");
  fs.mkdirSync(samplesDir, { recursive: true });
  console.log(`\n[bench-tts] Testing ${ttsModel} with voice=${voice}`);

  const results = [];
  for (const item of TTS_AUDITION_LINES) {
    try {
      const r = await synthesizeOneLine({ apiKey, ttsEndpoint, ttsModel, voice, text: item.text });
      const outPath = path.join(samplesDir, `${item.id}.wav`);
      let durationSec = 0;
      if (r.wavBuffer) {
        fs.writeFileSync(outPath, r.wavBuffer);
        try {
          const parsed = parseWav(r.wavBuffer);
          durationSec = parsed.pcm.length / (parsed.sampleRate * parsed.numChannels * (parsed.bitsPerSample / 8));
        } catch {
          durationSec = 0;
        }
      }
      results.push({
        id: item.id,
        label: item.label,
        text: item.text,
        ttfaMs: r.ttfaMs,
        totalMs: r.totalMs,
        chunks: r.chunkCount,
        durationSec: Number(durationSec.toFixed(2)),
        file: outPath,
      });
      console.log(
        `  [OK  ] ${item.id} (${item.label}) TTFA=${String(r.ttfaMs).padStart(4)}ms  Total=${String(r.totalMs).padStart(4)}ms  Audio=${durationSec.toFixed(2)}s  -> ${path.relative(REPO_ROOT, outPath)}`
      );
    } catch (err) {
      results.push({
        id: item.id,
        label: item.label,
        text: item.text,
        ttfaMs: 0,
        totalMs: 0,
        chunks: 0,
        durationSec: 0,
        error: err.message,
      });
      console.error(`  [ERR ] ${item.id}: ${err.message}`);
    }
  }

  const valid = results.filter((r) => r.totalMs > 0);
  const summary = {
    ttsModel,
    voice,
    ttfaP50: Math.round(percentile(valid.map((r) => r.ttfaMs), 50)),
    ttfaP95: Math.round(percentile(valid.map((r) => r.ttfaMs), 95)),
    totalP50: Math.round(percentile(valid.map((r) => r.totalMs), 50)),
    totalP95: Math.round(percentile(valid.map((r) => r.totalMs), 95)),
    results,
  };

  console.log(
    `  => TTS Summary (${ttsModel} / ${voice}): TTFA P50=${summary.ttfaP50}ms / P95=${summary.ttfaP95}ms | Total P50=${summary.totalP50}ms / P95=${summary.totalP95}ms`
  );
  console.log(`\n  Audition command:\n    for f in "${samplesDir}"/*.wav; do echo "Playing $f"; afplay "$f"; done`);
  return summary;
}

// MARK: - Markdown Report Writer

function writeMarkdownReport(outDir, { llmSummaries, cloneRecord, ttsSummary }) {
  const lines = [];
  lines.push("# 大饼语音交互 Phase 0 实测报告");
  lines.push("");
  lines.push(`- 生成时间：${new Date().toISOString()}`);
  if (cloneRecord) {
    lines.push(`- 复刻音色 ID：\`${cloneRecord.voiceId}\`（目标模型 \`${cloneRecord.targetModel}\`，复刻耗时 ${cloneRecord.enrollMs} ms）`);
  }
  lines.push("");

  if (llmSummaries?.length) {
    lines.push("## 1. LLM 响应速度与指令准确率对比（10 句真实童声场景）");
    lines.push("");
    lines.push("| 路由 | 模型 | TTFT P50 | TTFT P95 | 总耗时 P50 | 总耗时 P95 | JSON 合法 | 动作命中 | 字数合规(≤50) |");
    lines.push("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |");
    for (const s of llmSummaries) {
      lines.push(
        `| ${s.label} | \`${s.model}\` | ${s.ttftP50} ms | ${s.ttftP95} ms | ${s.totalP50} ms | ${s.totalP95} ms | ${s.jsonPass}/${s.count} | ${s.actionPass}/${s.count} | ${s.lengthPass}/${s.count} |`
      );
    }
    lines.push("");
    for (const s of llmSummaries) {
      lines.push(`### 明细：${s.label}（\`${s.model}\`）`);
      lines.push("");
      lines.push("| 用例 | TTFT | 总耗时 | 期望动作 | 实际动作 | 回复内容 |");
      lines.push("| --- | ---: | ---: | --- | --- | --- |");
      for (const r of s.results) {
        lines.push(`| ${r.label} | ${r.ttftMs} ms | ${r.totalMs} ms | \`${r.expectedAction}\` | \`${r.actualAction}\` | ${r.replyText.replace(/\|/g, "\\|")} |`);
      }
      lines.push("");
    }
  }

  if (ttsSummary) {
    lines.push("## 2. 云端流式 TTS 首包与试听结果");
    lines.push("");
    lines.push(`- 模型：\`${ttsSummary.ttsModel}\` · 音色：\`${ttsSummary.voice}\``);
    lines.push(`- **TTFA（首包音频延迟）**：P50 = **${ttsSummary.ttfaP50} ms**，P95 = **${ttsSummary.ttfaP95} ms**`);
    lines.push(`- **完整流式耗时**：P50 = **${ttsSummary.totalP50} ms**，P95 = **${ttsSummary.totalP95} ms**`);
    lines.push("");
    lines.push("| 场景 | TTFA | 总耗时 | 音频时长 | 试听文件 | 文本 |");
    lines.push("| --- | ---: | ---: | ---: | --- | --- |");
    for (const r of ttsSummary.results) {
      const fileCol = r.error ? `ERROR: ${r.error}` : `\`${path.relative(REPO_ROOT, r.file)}\``;
      lines.push(`| ${r.label} | ${r.ttfaMs} ms | ${r.totalMs} ms | ${r.durationSec} s | ${fileCol} | ${r.text} |`);
    }
    lines.push("");
  }

  if (llmSummaries?.length && ttsSummary) {
    const primaryLlm = llmSummaries[0];
    const estAsrMs = 380;
    const estEndToEndP50 = estAsrMs + primaryLlm.totalP50 + ttsSummary.ttfaP50;
    lines.push("## 3. 综合端到端体感延迟估算（含 M6 局域网 ASR ~380 ms）");
    lines.push("");
    lines.push(`- **文字气泡 + 动作出现（P50）**：ASR (~380 ms) + LLM (${primaryLlm.totalP50} ms) ≈ **${estAsrMs + primaryLlm.totalP50} ms**`);
    lines.push(`- **大饼开口说话首声（P50）**：再加流式 TTS 首包 (${ttsSummary.ttfaP50} ms) ≈ **${estEndToEndP50} ms**`);
    lines.push("- **高频指令走 L0 本地快路径 + 本地 WAV 缓存**：≈ **~400 ms**");
    lines.push("");
  }

  const reportPath = path.join(outDir, "PHASE0_REPORT.md");
  fs.writeFileSync(reportPath, lines.join("\n"), "utf8");
  console.log(`\n[report] Wrote ${reportPath}`);
  return reportPath;
}

// MARK: - Main Entrypoint

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const cmd = args._[0];
  if (!cmd || cmd === "help" || args.help) {
    printHelp();
    process.exit(0);
  }

  const outDir = path.resolve(args.out || DEFAULT_OUT_DIR);
  fs.mkdirSync(outDir, { recursive: true });
  const apiKey = process.env.DASHSCOPE_API_KEY || "";

  const requireApiKey = () => {
    if (!apiKey) {
      console.error("Error: DASHSCOPE_API_KEY environment variable is required for cloud calls.");
      console.error("Example: DASHSCOPE_API_KEY=sk-xxx node Ops/dabing-voice-bench.mjs " + cmd);
      process.exit(2);
    }
  };

  if (cmd === "prepare-sample") {
    prepareReferenceSample(outDir, args.clips || "00,01");
    return;
  }

  if (cmd === "bench-llm") {
    const summaries = [];
    if (apiKey) {
      const models = (args["cloud-models"] || "qwen-flash,qwen-turbo").split(",").map((s) => s.trim()).filter(Boolean);
      const baseUrl = args["cloud-base-url"] || DASHSCOPE_COMPAT_BASE;
      for (const m of models) {
        summaries.push(await benchLlmTarget({ label: "云端 DashScope", baseUrl, apiKey, model: m, isDashScope: true }));
      }
    } else if (!args["local-url"]) {
      requireApiKey();
    }
    if (args["local-url"]) {
      summaries.push(
        await benchLlmTarget({
          label: "本地 M6 MLX",
          baseUrl: args["local-url"],
          apiKey: "",
          model: args["local-model"] || "mlx-community/Qwen2.5-VL-3B-Instruct-4bit",
          isDashScope: false,
        })
      );
    }
    writeMarkdownReport(outDir, { llmSummaries: summaries });
    return;
  }

  if (cmd === "clone-voice") {
    requireApiKey();
    const wavPath = path.join(outDir, "dabing-reference-sample.wav");
    if (!fs.existsSync(wavPath) || args.clips) {
      prepareReferenceSample(outDir, args.clips || "00,01");
    }
    await cloneVoice({
      apiKey,
      outDir,
      wavPath,
      targetModel: args["tts-model"] || "qwen3-tts-vc-2026-01-22",
      preferredName: args["preferred-name"] || "dabing_xiaoya",
      enrollEndpoint: args["enroll-endpoint"],
    });
    return;
  }

  if (cmd === "bench-tts") {
    requireApiKey();
    const clonedPath = path.join(outDir, "cloned-voice.json");
    let voice = args.voice;
    let ttsModel = args["tts-model"];
    if (!voice && fs.existsSync(clonedPath)) {
      const saved = JSON.parse(fs.readFileSync(clonedPath, "utf8"));
      voice = saved.voiceId;
      ttsModel = ttsModel || saved.targetModel;
    }
    if (!voice) {
      ttsModel = ttsModel || "qwen3-tts-flash";
      voice = "Cherry";
      console.log("[bench-tts] No --voice or cloned-voice.json found; using baseline preset voice Cherry.");
    }
    ttsModel = ttsModel || "qwen3-tts-vc-2026-01-22";
    const ttsSummary = await benchTts({
      apiKey,
      outDir,
      ttsEndpoint: args["tts-endpoint"],
      ttsModel,
      voice,
    });
    writeMarkdownReport(outDir, { ttsSummary });
    return;
  }

  if (cmd === "all") {
    requireApiKey();
    const { wavOutPath } = prepareReferenceSample(outDir, args.clips || "00,01");
    const llmSummaries = [];
    const models = (args["cloud-models"] || "qwen-flash,qwen-turbo").split(",").map((s) => s.trim()).filter(Boolean);
    const baseUrl = args["cloud-base-url"] || DASHSCOPE_COMPAT_BASE;
    for (const m of models) {
      llmSummaries.push(await benchLlmTarget({ label: "云端 DashScope", baseUrl, apiKey, model: m, isDashScope: true }));
    }
    if (args["local-url"]) {
      llmSummaries.push(
        await benchLlmTarget({
          label: "本地 M6 MLX",
          baseUrl: args["local-url"],
          apiKey: "",
          model: args["local-model"] || "mlx-community/Qwen2.5-VL-3B-Instruct-4bit",
          isDashScope: false,
        })
      );
    }

    const clonedPath = path.join(outDir, "cloned-voice.json");
    let cloneRecord = null;
    let voice = args.voice;
    let ttsModel = args["tts-model"] || "qwen3-tts-vc-2026-01-22";

    if (args["skip-clone"] && !voice && fs.existsSync(clonedPath)) {
      cloneRecord = JSON.parse(fs.readFileSync(clonedPath, "utf8"));
      voice = cloneRecord.voiceId;
      ttsModel = cloneRecord.targetModel || ttsModel;
    } else if (!voice) {
      cloneRecord = await cloneVoice({
        apiKey,
        outDir,
        wavPath: wavOutPath,
        targetModel: ttsModel,
        preferredName: args["preferred-name"] || "dabing_xiaoya",
        enrollEndpoint: args["enroll-endpoint"],
      });
      voice = cloneRecord.voiceId;
    }

    const ttsSummary = await benchTts({
      apiKey,
      outDir,
      ttsEndpoint: args["tts-endpoint"],
      ttsModel,
      voice,
    });

    writeMarkdownReport(outDir, { llmSummaries, cloneRecord, ttsSummary });
    return;
  }

  console.error(`Unknown command: ${cmd}`);
  printHelp();
  process.exit(1);
}

main().catch((err) => {
  console.error(`[fatal] ${err.message}`);
  process.exit(1);
});
