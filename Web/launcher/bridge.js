function makeRequestId() {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `req-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

export class XiaoyaBridgeError extends Error {
  constructor(code, message) {
    super(message || code);
    this.name = "XiaoyaBridgeError";
    this.code = code;
  }
}

export async function callBridge(method, params = {}) {
  const handler = window.webkit?.messageHandlers?.xiaoyaBridge;
  if (!handler) {
    throw new XiaoyaBridgeError("UNAVAILABLE", "xiaoyaBridge 未挂载");
  }
  const reply = await handler.postMessage({
    v: 2,
    requestId: makeRequestId(),
    method,
    params,
  });
  if (!reply || !reply.ok) {
    const err = reply?.error ?? { code: "INTERNAL_ERROR" };
    throw new XiaoyaBridgeError(err.code, err.message);
  }
  return reply.result;
}

const listeners = new Set();

export function onHostLifecycleEvent(listener) {
  listeners.add(listener);
  if (!window.__xiaoyaHostDispatch) {
    window.__xiaoyaHostDispatch = (event) => {
      for (const fn of listeners) {
        try {
          fn(event);
        } catch {
          // Ignore individual listener failure.
        }
      }
    };
  }
  return () => listeners.delete(listener);
}
