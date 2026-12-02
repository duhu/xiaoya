import { callBridge, onHostLifecycleEvent } from "./bridge.js";
import { describeConnection } from "./status.js";

const clockEl = document.getElementById("clock-label");
const dateEl = document.getElementById("date-label");
const syncPill = document.getElementById("sync-pill");
const taskListEl = document.getElementById("task-list");
const taskCountEl = document.getElementById("task-count");
const appGridEl = document.getElementById("app-grid");
const appCountEl = document.getElementById("app-count");
const toastEl = document.getElementById("toast-label");

function setToast(msg) {
  toastEl.textContent = msg;
}

function updateClock() {
  const now = new Date();
  clockEl.textContent = now.toLocaleTimeString("zh-CN", {
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
  dateEl.textContent = now.toLocaleDateString("zh-CN", {
    year: "numeric",
    month: "long",
    day: "numeric",
    weekday: "long",
  });
}

async function openApp(appId, taskId) {
  try {
    setToast(`正在启动 ${appId}…`);
    const params = taskId ? { appId, taskId } : { appId };
    await callBridge("launcher.openApp", params);
  } catch (err) {
    setToast(`启动失败：${err.code ?? "ERROR"} (${err.message})`);
  }
}

function renderTasks(tasks) {
  taskListEl.textContent = "";
  taskCountEl.textContent = `${tasks.length} 项`;
  if (!tasks.length) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = "今天暂无待办任务，可以直接从右侧打开学习工具。";
    taskListEl.appendChild(empty);
    return;
  }

  for (const task of tasks) {
    const row = document.createElement("div");
    row.className = "task-card";

    const info = document.createElement("div");
    const title = document.createElement("div");
    title.className = "task-title";
    title.textContent = task.title;
    const meta = document.createElement("div");
    meta.className = "task-meta";
    meta.textContent = `${task.subject} · ${task.status}`;
    info.append(title, meta);
    row.appendChild(info);

    if (task.appId) {
      const btn = document.createElement("button");
      btn.className = "btn-primary";
      btn.type = "button";
      btn.textContent = "开始";
      btn.addEventListener("click", () => openApp(task.appId, task.taskId));
      row.appendChild(btn);
    }
    taskListEl.appendChild(row);
  }
}

function renderApps(apps) {
  appGridEl.textContent = "";
  appCountEl.textContent = `${apps.length} 个可用`;
  if (!apps.length) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = "当前策略未启用学习工具。";
    appGridEl.appendChild(empty);
    return;
  }

  for (const app of apps) {
    const card = document.createElement("button");
    card.type = "button";
    card.className = "app-card";
    card.addEventListener("click", () => openApp(app.id));

    const img = document.createElement("img");
    img.className = "app-icon";
    img.src = app.iconUrl;
    img.alt = app.name;

    const name = document.createElement("div");
    name.className = "app-name";
    name.textContent = app.name;

    const meta = document.createElement("div");
    meta.className = "app-meta";
    meta.textContent = `v${app.version} · ${app.offline === "bundled" ? "离线可用" : app.offline}`;

    card.append(img, name, meta);
    appGridEl.appendChild(card);
  }
}

async function refreshStatus() {
  try {
    const status = await callBridge("launcher.getStatus", {});
    const connection = describeConnection(status);
    syncPill.className = connection.className;
    syncPill.textContent = connection.label;
    renderTasks(status.tasks || []);
    renderApps(status.apps || []);
  } catch (err) {
    // A native panel or tool can take over while a status request is in flight.
    if (err.code === "STALE_SESSION") return;
    syncPill.className = "status-pill offline";
    syncPill.textContent = `状态异常 (${err.code ?? "ERR"})`;
  }
}

document.getElementById("btn-refresh").addEventListener("click", () => {
  refreshStatus();
  setToast("已刷新本地状态");
});

document.getElementById("btn-parent").addEventListener("click", async () => {
  try {
    await callBridge("launcher.requestParentUnlock", {});
  } catch (err) {
    setToast(`家长入口暂不可用：${err.code ?? err.message}`);
  }
});

onHostLifecycleEvent((event) => {
  if (event?.type === "status.changed") {
    refreshStatus();
  }
});

async function boot() {
  updateClock();
  setInterval(updateClock, 15_000);
  try {
    await callBridge("launcher.ready", {});
    await refreshStatus();
    setToast("首页已就绪 · 点击任意工具体验完整闭环");
  } catch (err) {
    setToast(`初始化失败：${err.code ?? err.message}`);
  }
}

boot();
