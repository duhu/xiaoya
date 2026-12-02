import {
  buildHomeworkWritebackPayload,
  buildSessionUploadPayload,
  classifyHttpResult,
} from "./engine.js";

export const ALLOWED_SERVER_PRESETS = [
  { label: "本机测试服务 (127.0.0.1:8090)", url: "http://127.0.0.1:8090" },
  { label: "家庭局域网 (bam.home:8090)", url: "http://bam.home:8090" },
  { label: "家庭 HTTPS (bam.home)", url: "https://bam.home" },
  { label: "仅本机离线（暂不连接）", url: "" },
];

export function normalizeServerUrl(raw) {
  const trimmed = (raw || "").trim().replace(/\/+$/, "");
  if (!trimmed) return "";
  try {
    const u = new URL(trimmed);
    if (!["http:", "https:"].includes(u.protocol)) return "";
    return `${u.protocol}//${u.host}`;
  } catch {
    return "";
  }
}

export class HomeServiceClient {
  constructor({ onStatusChange, onRemoteCommand, onStarBalance, onQuote } = {}) {
    this.serverUrl = "";
    this.authToken = "";
    this.deviceId = "mac-xiaoya";
    this.connectionState = "offline_mode"; // offline_mode | connected_sse | connected_poll | auth_required | offline
    this.onStatusChange = onStatusChange || (() => {});
    this.onRemoteCommand = onRemoteCommand || (() => {});
    this.onStarBalance = onStarBalance || (() => {});
    this.onQuote = onQuote || (() => {});

    this._sseAbort = null;
    this._pollTimer = null;
    this._handledCommandIds = new Set();
    this._flushing = null;
  }

  configure({ serverUrl, authToken, deviceId }) {
    const nextUrl = normalizeServerUrl(serverUrl);
    const nextToken = (authToken || "").trim();
    const nextDevice = (deviceId || "mac-xiaoya").trim() || "mac-xiaoya";
    const changed = nextUrl !== this.serverUrl || nextToken !== this.authToken || nextDevice !== this.deviceId;
    this.serverUrl = nextUrl;
    this.authToken = nextToken;
    this.deviceId = nextDevice;
    if (changed) {
      this.stopLiveChannels();
      if (!this.serverUrl) {
        this._setState("offline_mode");
      }
    }
  }

  _setState(next) {
    if (this.connectionState === next) return;
    this.connectionState = next;
    this.onStatusChange(next);
  }

  _headers() {
    const h = { "Content-Type": "application/json" };
    if (this.authToken) h["X-Auth-Token"] = this.authToken;
    return h;
  }

  async _postJson(path, body) {
    const resp = await fetch(`${this.serverUrl}${path}`, {
      method: "POST",
      headers: this._headers(),
      body: JSON.stringify(body),
    });
    let json = null;
    try {
      json = await resp.json();
    } catch {}
    return { status: resp.status, body: json };
  }

  /**
   * Flushes pending focus records idempotently.
   * Tracks `sessionSynced` and `homeworkSynced` separately so partial success never double-counts.
   */
  async flushOutbox(outbox, onMutate) {
    if (!this.serverUrl || !Array.isArray(outbox) || outbox.length === 0) return { syncedCount: 0 };
    if (this._flushing) return this._flushing;

    this._flushing = (async () => {
      let syncedCount = 0;
      for (const entry of outbox) {
        if (entry.quarantined) continue;
        try {
          if (!entry.sessionSynced) {
            const { status, body } = await this._postJson("/api/v1/sessions", buildSessionUploadPayload(entry.record));
            const outcome = classifyHttpResult(status, body);
            if (outcome === "acked") {
              entry.sessionSynced = true;
              entry.starSettlement = body.starSettlement || null;
              entry.lastError = null;
              if (typeof body.starBalance === "number") this.onStarBalance(body.starBalance);
              await onMutate(entry);
            } else if (outcome === "auth_required") {
              entry.lastError = "需要正确的家庭服务配对口令";
              this._setState("auth_required");
              await onMutate(entry);
              break;
            } else if (outcome === "permanent_error") {
              entry.quarantined = true;
              entry.lastError = body?.error || `服务端拒绝 (${status})`;
              await onMutate(entry);
              continue;
            } else {
              entry.lastError = `暂时失败 (${status})`;
              this._setState("offline");
              break;
            }
          }

          if (entry.record.homeworkId && !entry.homeworkSynced) {
            const { status, body } = await this._postJson(
              `/api/v1/homework/items/${entry.record.homeworkId}`,
              buildHomeworkWritebackPayload(entry.record)
            );
            const outcome = classifyHttpResult(status, body);
            if (outcome === "acked" || body?.error === "not_found") {
              entry.homeworkSynced = true;
              entry.lastError = null;
              await onMutate(entry);
            } else if (outcome === "auth_required") {
              this._setState("auth_required");
              break;
            } else if (outcome === "permanent_error") {
              entry.homeworkSynced = true;
              entry.lastError = body?.error || `作业回写被拒绝 (${status})`;
              await onMutate(entry);
            } else {
              entry.lastError = `作业累计暂未同步 (${status})`;
              break;
            }
          }

          if (entry.sessionSynced && (!entry.record.homeworkId || entry.homeworkSynced)) {
            entry.completed = true;
            syncedCount += 1;
            await onMutate(entry);
          }
        } catch {
          this._setState("offline");
          break;
        }
      }
      return { syncedCount };
    })().finally(() => {
      this._flushing = null;
    });

    return this._flushing;
  }

  startLiveChannels(getHeartbeatPayload) {
    this.stopLiveChannels();
    if (!this.serverUrl) {
      this._setState("offline_mode");
      return;
    }
    this._startSSE();
    const beat = () => this.sendHeartbeat(getHeartbeatPayload()).catch(() => {});
    beat();
    this._pollTimer = setInterval(beat, 12_000);
  }

  stopLiveChannels() {
    if (this._sseAbort) {
      this._sseAbort.abort();
      this._sseAbort = null;
    }
    if (this._pollTimer) {
      clearInterval(this._pollTimer);
      this._pollTimer = null;
    }
  }

  async sendHeartbeat(payload) {
    if (!this.serverUrl) return;
    try {
      const { status, body } = await this._postJson("/api/v1/device/heartbeat", {
        deviceId: this.deviceId,
        deviceName: "小芽 Mac 桌面",
        platform: "macos",
        ...payload,
      });
      if (status === 401 || status === 403) {
        this._setState("auth_required");
        return;
      }
      if (status >= 200 && status < 300 && body?.ok) {
        if (this.connectionState !== "connected_sse") {
          this._setState("connected_poll");
        }
        if (body.latestQuote?.text) this.onQuote(body.latestQuote.text);
        if (Array.isArray(body.commands)) {
          for (const cmd of body.commands) {
            await this._dispatchCommand(cmd);
          }
        }
      }
    } catch {
      if (this.connectionState !== "connected_sse") {
        this._setState("offline");
      }
    }
  }

  async _dispatchCommand(cmd) {
    if (!cmd || !cmd.id || this._handledCommandIds.has(cmd.id)) return;
    this._handledCommandIds.add(cmd.id);
    this.onRemoteCommand(cmd);
    try {
      await this._postJson(`/api/v1/device/commands/${cmd.id}/ack`, { deviceId: this.deviceId });
    } catch {}
  }

  async _startSSE() {
    if (!this.serverUrl) return;
    const ctrl = new AbortController();
    this._sseAbort = ctrl;
    try {
      const headers = {};
      if (this.authToken) headers["X-Auth-Token"] = this.authToken;
      const resp = await fetch(
        `${this.serverUrl}/api/v1/events?deviceId=${encodeURIComponent(this.deviceId)}`,
        { headers, signal: ctrl.signal }
      );
      if (!resp.ok || !resp.body) return;
      this._setState("connected_sse");
      const reader = resp.body.getReader();
      const decoder = new TextDecoder();
      let buffer = "";
      while (!ctrl.signal.aborted) {
        const { done, value } = await reader.read();
        if (done) break;
        buffer += decoder.decode(value, { stream: true });
        let idx;
        while ((idx = buffer.indexOf("\n\n")) !== -1) {
          const chunk = buffer.slice(0, idx);
          buffer = buffer.slice(idx + 2);
          for (const line of chunk.split("\n")) {
            if (!line.startsWith("data:")) continue;
            try {
              const evt = JSON.parse(line.slice(5).trim());
              if (typeof evt.starBalance === "number") this.onStarBalance(evt.starBalance);
              if (Array.isArray(evt.commands)) {
                for (const cmd of evt.commands) {
                  await this._dispatchCommand(cmd);
                }
              }
            } catch {}
          }
        }
      }
    } catch {
      // SSE unavailable (e.g. CORS header missing on server or offline) -> heartbeat polling handles sync seamlessly.
    }
  }
}
