/**
 * Reliable two-step focus session & homework writeback sync engine.
 * Used directly by Web/apps/focus-timer/main.js and unit-tested end-to-end.
 */

const TRANSIENT_ERROR_CODES = new Set([
  "temporarily_unavailable",
  "service_unavailable",
  "server_busy",
  "rate_limited",
  "timeout",
  "internal_error",
  "db_locked",
]);

export function classifySyncResponse(status, body) {
  if (typeof status !== "number" || status === 0) {
    return { outcome: "retryable", reason: "network_error", status: 0 };
  }

  const errCode = typeof body?.error === "string" ? body.error : "";

  if (status === 401 || errCode === "unauthorized") {
    return { outcome: "auth_required", reason: errCode || "unauthorized", status };
  }
  if (status === 429 || status >= 500) {
    return { outcome: "retryable", reason: errCode || `http_${status}`, status };
  }

  if (status >= 200 && status < 300) {
    if (body && body.ok === false) {
      if (TRANSIENT_ERROR_CODES.has(errCode)) {
        return { outcome: "retryable", reason: errCode, status };
      }
      return {
        outcome: "permanent_reject",
        reason: errCode || "business_rejected",
        status,
        notFound: errCode === "not_found",
      };
    }
    return { outcome: "success", reason: "ok", status };
  }

  // Other 4xx errors
  if (status >= 400 && status < 500) {
    return {
      outcome: "permanent_reject",
      reason: errCode || `http_${status}`,
      status,
      notFound: status === 404 || errCode === "not_found",
    };
  }

  return { outcome: "retryable", reason: `http_${status}`, status };
}

export function createFocusOutboxSync({
  pendingFocus,
  storage = null,
  outboxPrefix = "xiaomi_growth_pending_focus_",
  rejectedPrefix = "xiaomi_growth_rejected_focus_",
  requestApi,
  homeworkPayload,
  persistOutbox = () => {},
  onSessionAccepted = () => {},
  onAuthRequired = () => {},
  onRejected = () => {},
  onFlushFinished = () => {},
}) {
  let flushing = null;

  function saveEntryToStorage(id, entry) {
    if (!storage) return;
    try {
      storage.setItem(outboxPrefix + id, JSON.stringify(entry));
    } catch (_) {}
  }

  function removeEntryFromStorage(id) {
    if (!storage) return;
    try {
      storage.removeItem(outboxPrefix + id);
    } catch (_) {}
  }

  function recordPermanentRejection(id, entry, step, detail) {
    const diagnostic = {
      id,
      step,
      status: detail.status,
      reason: detail.reason,
      atMs: Date.now(),
      payload: entry.payload,
      homeworkId: entry.homeworkId ?? null,
    };
    if (storage) {
      try {
        storage.setItem(rejectedPrefix + id, JSON.stringify(diagnostic));
      } catch (_) {}
    }
    removeEntryFromStorage(id);
    pendingFocus.delete(id);
    onRejected(diagnostic);
  }

  function readPendingFocus() {
    if (!storage) return;
    try {
      for (const key of Object.keys(storage)) {
        if (!key.startsWith(outboxPrefix)) continue;
        try {
          const entry = JSON.parse(storage.getItem(key));
          if (entry?.payload?.id && !pendingFocus.has(entry.payload.id)) {
            pendingFocus.set(entry.payload.id, entry);
          }
        } catch (_) {
          try {
            storage.removeItem(key);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  function enqueueFocus(entry) {
    const normalized = {
      ...entry,
      sessionSynced: Boolean(entry.sessionSynced),
      homeworkSynced: Boolean(entry.homeworkSynced),
    };
    pendingFocus.set(normalized.payload.id, normalized);
    saveEntryToStorage(normalized.payload.id, normalized);
    persistOutbox();
  }

  function flushPendingFocus() {
    if (flushing) return flushing;
    readPendingFocus();

    flushing = (async () => {
      for (const [id, entry] of Array.from(pendingFocus.entries())) {
        // Step 1: Submit focus session (skip if already confirmed on server)
        if (!entry.sessionSynced) {
          let resp;
          try {
            resp = await requestApi("/api/v1/sessions", {
              method: "POST",
              body: JSON.stringify(entry.payload),
            });
          } catch (_) {
            break;
          }

          const classified = classifySyncResponse(resp?.status, resp?.data);
          if (classified.outcome === "auth_required") {
            onAuthRequired(classified);
            break;
          }
          if (classified.outcome === "retryable") {
            entry.lastError = classified.reason;
            saveEntryToStorage(id, entry);
            break;
          }
          if (classified.outcome === "permanent_reject") {
            recordPermanentRejection(id, entry, "session", classified);
            continue;
          }

          // Server confirmed session creation! Persist step-1 confirmation before step 2
          entry.sessionSynced = true;
          delete entry.lastError;
          saveEntryToStorage(id, entry);
          persistOutbox();
          onSessionAccepted(id, resp?.data || {});
        }

        // Step 2: Optional homework writeback (only if homeworkId present and not yet synced)
        if (entry.homeworkId && !entry.homeworkSynced) {
          let wbResp;
          try {
            wbResp = await requestApi(`/api/v1/homework/items/${entry.homeworkId}`, {
              method: "POST",
              body: JSON.stringify(homeworkPayload(entry.payload)),
            });
          } catch (_) {
            break;
          }

          const wbClass = classifySyncResponse(wbResp?.status, wbResp?.data);
          if (wbClass.outcome === "auth_required") {
            onAuthRequired(wbClass);
            break;
          }
          if (wbClass.outcome === "retryable") {
            entry.lastError = wbClass.reason;
            saveEntryToStorage(id, entry);
            break;
          }
          if (wbClass.outcome === "permanent_reject") {
            if (wbClass.notFound) {
              // Homework deleted on server; session already synced, treat step 2 as done
              entry.homeworkSynced = true;
            } else {
              recordPermanentRejection(id, entry, "homework", wbClass);
              continue;
            }
          } else {
            entry.homeworkSynced = true;
          }
        }

        // Both required steps confirmed: remove from outbox
        removeEntryFromStorage(id);
        pendingFocus.delete(id);
      }
    })().finally(() => {
      flushing = null;
      persistOutbox();
      onFlushFinished();
    });

    return flushing;
  }

  return {
    readPendingFocus,
    enqueueFocus,
    flushPendingFocus,
  };
}
