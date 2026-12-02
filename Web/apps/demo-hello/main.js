import { callBridge, onHostLifecycleEvent } from "./bridge.js";

if (new URLSearchParams(window.location.search).get("surface") === "desktop-widget") {
  document.body.classList.add("is-desktop-widget");
}

const sessionInfoEl = document.getElementById("session-info");
const syncBadgeEl = document.getElementById("sync-badge");
const stepsBoxEl = document.getElementById("steps-box");
const logBoxEl = document.getElementById("log-box");

const STEP_LABELS = ["第 1 题", "第 2 题", "第 3 题", "第 4 题", "第 5 题"];
let completedSteps = new Set();
let revision = 0;
const startedAt = Date.now();

function appendLog(line) {
  const time = new Date().toLocaleTimeString("zh-CN", { hour12: false });
  logBoxEl.textContent += `[${time}] ${line}\n`;
  logBoxEl.scrollTop = logBoxEl.scrollHeight;
}

function renderSteps() {
  stepsBoxEl.textContent = "";
  STEP_LABELS.forEach((label, idx) => {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = completedSteps.has(idx) ? "step-btn done" : "step-btn";
    btn.textContent = completedSteps.has(idx) ? `${label} · 已完成` : label;
    btn.addEventListener("click", () => toggleStep(idx));
    stepsBoxEl.appendChild(btn);
  });
}

async function toggleStep(idx) {
  if (completedSteps.has(idx)) {
    completedSteps.delete(idx);
  } else {
    completedSteps.add(idx);
  }
  renderSteps();
  try {
    const res = await callBridge("learning.saveProgress", {
      checkpoint: {
        completedSteps: Array.from(completedSteps).sort((a, b) => a - b),
      },
      clientRevision: revision,
    });
    revision = res.savedRevision;
    syncBadgeEl.textContent = res.synced
      ? `已同步 (rev ${revision})`
      : `本地已保存 / 待同步 (rev ${revision})`;
    appendLog(`saveProgress 成功 -> rev=${revision}, synced=${res.synced}`);
    await publishPracticeSummary();
  } catch (err) {
    appendLog(`saveProgress 失败 -> ${err.code}: ${err.message}`);
  }
}

async function publishPracticeSummary(finished = false) {
  const done = completedSteps.size;
  const total = STEP_LABELS.length;
  try {
    await callBridge("app.publishSummary", {
      summary: {
        title: "热身练习演示",
        subtitle: finished ? "本轮 5 道练习已提交" : `已完成 ${done} / ${total} 道热身题`,
        badge: finished ? "已完成" : done > 0 ? "进行中" : "待开始",
        tone: finished || done === total ? "success" : "accent",
        progress: { current: done, total },
      },
    });
  } catch (err) {
    appendLog(`publishSummary 跳过 -> ${err.code}`);
  }
}

document.getElementById("btn-finish").addEventListener("click", async () => {
  try {
    const durationSec = Math.max(1, Math.round((Date.now() - startedAt) / 1000));
    const res = await callBridge("learning.finishTask", {
      summary: { doneCount: completedSteps.size, total: STEP_LABELS.length },
      durationSec,
    });
    syncBadgeEl.textContent = `已完成 (${res.eventId.slice(0, 8)})`;
    appendLog(`finishTask 成功 -> eventId=${res.eventId}`);
    await publishPracticeSummary(true);
  } catch (err) {
    appendLog(`finishTask 失败 -> ${err.code}: ${err.message}`);
  }
});

document.getElementById("btn-test-forbidden").addEventListener("click", async () => {
  try {
    await callBridge("launcher.requestParentUnlock", {});
    appendLog("异常：越权调用竟然通过了！");
  } catch (err) {
    appendLog(`安全自检通过：宿主已拦截越权调用 (${err.code})`);
  }
});

onHostLifecycleEvent((event) => {
  appendLog(`收到宿主事件: ${JSON.stringify(event)}`);
});

async function init() {
  renderSteps();
  try {
    const ready = await callBridge("app.ready", { sdkVersion: "2.0.0" });
    sessionInfoEl.textContent = `会话 ${ready.appSessionId.slice(0, 8)} · 能力: ${(ready.grantedCapabilities || []).join(", ")}`;
    appendLog(`app.ready 握手成功: session=${ready.appSessionId}`);

    const ctx = await callBridge("learning.getContext", {});
    revision = ctx.lastRevision || 0;
    const saved = ctx.lastCheckpoint?.completedSteps;
    if (Array.isArray(saved)) {
      completedSteps = new Set(saved.filter((x) => typeof x === "number"));
      renderSteps();
      syncBadgeEl.textContent = `已恢复进度 (rev ${revision})`;
      appendLog(`恢复上次检查点: steps=${JSON.stringify(saved)}, rev=${revision}`);
    } else {
      appendLog(`获取上下文完成: taskId=${ctx.taskId ?? "无"}, rev=${revision}`);
    }
  } catch (err) {
    sessionInfoEl.textContent = `初始化失败: ${err.code}`;
    appendLog(`初始化错误: ${err.code} - ${err.message}`);
  }
}

init();
