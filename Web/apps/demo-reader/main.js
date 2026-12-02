import { callBridge, onHostLifecycleEvent } from "./bridge.js";

if (new URLSearchParams(window.location.search).get("surface") === "desktop-widget") {
  document.body.classList.add("is-desktop-widget");
}

const BOOKS = [
  {
    id: "autumn-rain",
    title: "《秋天的雨》",
    meta: "语文 · 三年级上册",
    totalPages: 12,
    excerpt:
      "秋天的雨，是一把钥匙。它带着清凉和温柔，轻轻地，轻轻地，趁你没留意，把秋天的大门打开了。本样例用于验证通用 App 私有文档持久化与桌面摘要卡进度联动。",
  },
  {
    id: "borrowing-arrows",
    title: "《草船借箭》",
    meta: "语文 · 五年级下册",
    totalPages: 18,
    excerpt:
      "这时候大雾漫天，江上连面对面都看不清。五更时分，船已经靠近曹军的水寨。切换书本与翻页后会自动保存到 demo-reader 独立私有文档，并在退出时触发尾写保护。",
  },
];

const sessionInfoEl = document.getElementById("session-info");
const saveBadgeEl = document.getElementById("save-badge");
const bookTabsEl = document.getElementById("book-tabs");
const pagePillEl = document.getElementById("page-pill");
const bookTitleEl = document.getElementById("book-title");
const bookMetaEl = document.getElementById("book-meta");
const pageBodyEl = document.getElementById("page-body");
const bookmarksBarEl = document.getElementById("bookmarks-bar");
const logBoxEl = document.getElementById("log-box");

let docRevision = 0;
let readerState = {
  bookId: BOOKS[0].id,
  pagesByBook: { "autumn-rain": 1, "borrowing-arrows": 1 },
  bookmarksByBook: { "autumn-rain": [], "borrowing-arrows": [] },
};
let dirty = false;

function appendLog(line) {
  const time = new Date().toLocaleTimeString("zh-CN", { hour12: false });
  logBoxEl.textContent += `[${time}] ${line}\n`;
  logBoxEl.scrollTop = logBoxEl.scrollHeight;
}

function currentBook() {
  return BOOKS.find((b) => b.id === readerState.bookId) || BOOKS[0];
}

function currentPage() {
  const book = currentBook();
  const raw = readerState.pagesByBook[book.id] || 1;
  return Math.max(1, Math.min(book.totalPages, raw));
}

function buildSummaryPayload() {
  const book = currentBook();
  const page = currentPage();
  const bookmarks = readerState.bookmarksByBook[book.id] || [];
  return {
    title: book.title,
    subtitle: `第 ${page} / ${book.totalPages} 页 · ${book.meta}`,
    badge: bookmarks.includes(page) ? "已加书签" : "上次阅读",
    tone: page >= book.totalPages ? "success" : "accent",
    progress: { current: page, total: book.totalPages },
  };
}

function render() {
  const book = currentBook();
  const page = currentPage();
  const bookmarks = readerState.bookmarksByBook[book.id] || [];

  bookTabsEl.textContent = "";
  for (const item of BOOKS) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = `tab-btn${item.id === book.id ? " active" : ""}`;
    btn.textContent = item.title;
    btn.addEventListener("click", () => {
      readerState.bookId = item.id;
      dirty = true;
      render();
      persistDocumentAndSummary();
    });
    bookTabsEl.appendChild(btn);
  }

  bookTitleEl.textContent = book.title;
  bookMetaEl.textContent = book.meta;
  pagePillEl.textContent = `第 ${page} / ${book.totalPages} 页`;
  pageBodyEl.textContent = `【第 ${page} 页】${book.excerpt}`;
  bookmarksBarEl.textContent = bookmarks.length
    ? `本书书签页：${bookmarks.map((p) => `第 ${p} 页`).join("、")}`
    : "本书暂无书签";
}

async function persistDocumentAndSummary(reason = "user") {
  try {
    const res = await callBridge("app.saveDocument", {
      document: readerState,
      expectedRevision: docRevision,
      summary: buildSummaryPayload(),
    });
    docRevision = res.savedRevision;
    dirty = false;
    saveBadgeEl.textContent = `已保存 (rev ${docRevision})`;
    appendLog(`app.saveDocument (${reason}) -> rev=${docRevision}`);
  } catch (err) {
    appendLog(`app.saveDocument 失败 (${reason}) -> ${err.code}: ${err.message}`);
  }
}

document.getElementById("btn-prev").addEventListener("click", () => {
  const book = currentBook();
  const next = Math.max(1, currentPage() - 1);
  readerState.pagesByBook[book.id] = next;
  dirty = true;
  render();
  persistDocumentAndSummary("prev");
});

document.getElementById("btn-next").addEventListener("click", () => {
  const book = currentBook();
  const next = Math.min(book.totalPages, currentPage() + 1);
  readerState.pagesByBook[book.id] = next;
  dirty = true;
  render();
  persistDocumentAndSummary("next");
});

document.getElementById("btn-bookmark").addEventListener("click", () => {
  const book = currentBook();
  const page = currentPage();
  const list = new Set(readerState.bookmarksByBook[book.id] || []);
  if (list.has(page)) {
    list.delete(page);
  } else {
    list.add(page);
  }
  readerState.bookmarksByBook[book.id] = Array.from(list).sort((a, b) => a - b);
  dirty = true;
  render();
  persistDocumentAndSummary("bookmark");
});

document.getElementById("btn-clear-summary").addEventListener("click", async () => {
  try {
    await callBridge("app.publishSummary", { summary: null });
    appendLog("app.publishSummary -> 已清空桌面摘要");
  } catch (err) {
    appendLog(`app.publishSummary 失败 -> ${err.code}: ${err.message}`);
  }
});

onHostLifecycleEvent((event) => {
  appendLog(`收到宿主事件: ${JSON.stringify(event)}`);
  if (event?.type === "lifecycle.willClose" && dirty) {
    persistDocumentAndSummary("willClose");
  }
});

async function init() {
  render();
  try {
    const ready = await callBridge("app.ready", { sdkVersion: "2.0.0" });
    sessionInfoEl.textContent = `会话 ${ready.appSessionId.slice(0, 8)} · 能力: ${(ready.grantedCapabilities || []).join(", ")}`;
    appendLog(`app.ready 握手成功: session=${ready.appSessionId}`);

    const loaded = await callBridge("app.getDocument", {});
    docRevision = loaded.revision || 0;
    if (loaded.document && typeof loaded.document === "object") {
      readerState = {
        bookId: loaded.document.bookId || BOOKS[0].id,
        pagesByBook: { ...readerState.pagesByBook, ...(loaded.document.pagesByBook || {}) },
        bookmarksByBook: { ...readerState.bookmarksByBook, ...(loaded.document.bookmarksByBook || {}) },
      };
      saveBadgeEl.textContent = `已恢复 (rev ${docRevision})`;
      appendLog(`恢复私有文档成功 -> rev=${docRevision}, book=${readerState.bookId}`);
    } else {
      appendLog("首次打开，尚无私有文档");
    }
    render();
  } catch (err) {
    sessionInfoEl.textContent = `初始化失败: ${err.code}`;
    appendLog(`初始化错误: ${err.code} - ${err.message}`);
  }
}

init();
