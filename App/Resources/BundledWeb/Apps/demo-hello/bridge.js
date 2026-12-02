function makeRequestId() {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `req-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

export async function callBridge(method, params = {}) {
  const handler = window.webkit?.messageHandlers?.xiaoyaBridge;
  if (!handler) {
    throw Object.assign(new Error("xiaoyaBridge 未挂载"), { code: "UNAVAILABLE" });
  }
  const reply = await handler.postMessage({
    v: 1,
    requestId: makeRequestId(),
    method,
    params,
  });
  if (!reply || !reply.ok) {
    const err = reply?.error ?? { code: "INTERNAL_ERROR" };
    throw Object.assign(new Error(err.message || err.code), { code: err.code });
  }
  return reply.result;
}

const listeners = new Set();
export function onHostLifecycleEvent(fn) {
  listeners.add(fn);
  if (!window.__xiaoyaHostDispatch) {
    window.__xiaoyaHostDispatch = (event) => {
      for (const cb of listeners) {
        try {
          cb(event);
        } catch {}
      }
    };
  }
  return () => listeners.delete(fn);
}
