import type {
  AppSummaryInput,
  BridgeMethod,
  BridgeMethodMap,
  BridgeReply,
  BridgeRequest,
  HostLifecycleEvent,
  PetEmitEventParams,
  PetEventPriority,
  PetEventType,
  PetStateDTO,
} from "../../../../Contracts/bridge.v2.js";
import { BRIDGE_PROTOCOL_VERSION } from "../../../../Contracts/bridge.v2.js";

export type {
  AppSummaryInput,
  BridgeMethod,
  BridgeMethodMap,
  BridgeReply,
  BridgeRequest,
  HostLifecycleEvent,
  PetEmitEventParams,
  PetEventPriority,
  PetEventType,
  PetStateDTO,
};

declare global {
  interface Window {
    webkit?: {
      messageHandlers?: {
        xiaoyaBridge?: {
          postMessage(body: unknown): Promise<BridgeReply>;
        };
      };
    };
    __xiaoyaHostDispatch?: (event: HostLifecycleEvent) => void;
  }
}

export class XiaoyaBridgeError extends Error {
  readonly code: string;
  constructor(code: string, message?: string) {
    super(message || code);
    this.name = "XiaoyaBridgeError";
    this.code = code;
  }
}

function makeRequestId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `req-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

export async function callBridge<M extends BridgeMethod>(
  method: M,
  params: BridgeMethodMap[M]["params"]
): Promise<BridgeMethodMap[M]["result"]> {
  const handler = window.webkit?.messageHandlers?.xiaoyaBridge;
  if (!handler) {
    throw new XiaoyaBridgeError("UNAVAILABLE", "xiaoyaBridge is not mounted");
  }
  const req: BridgeRequest<M> = {
    v: BRIDGE_PROTOCOL_VERSION,
    requestId: makeRequestId(),
    method,
    params,
  };
  const reply = await handler.postMessage(req);
  if (!reply) {
    throw new XiaoyaBridgeError("INTERNAL_ERROR");
  }
  if (!reply.ok) {
    throw new XiaoyaBridgeError(reply.error.code, reply.error.message);
  }
  return reply.result as BridgeMethodMap[M]["result"];
}

export function appReady(sdkVersion = "1.0.0") {
  return callBridge("app.ready", { sdkVersion });
}

export function setDesktopActivity(active: boolean) {
  return callBridge("app.setDesktopActivity", { active });
}

export function getAppDocument() {
  return callBridge("app.getDocument", {});
}

export function saveAppDocument(
  document: Record<string, unknown>,
  options: { expectedRevision?: number; summary?: AppSummaryInput | null } = {}
) {
  const params: BridgeMethodMap["app.saveDocument"]["params"] = { document };
  if (typeof options.expectedRevision === "number") {
    params.expectedRevision = options.expectedRevision;
  }
  if ("summary" in options) {
    params.summary = options.summary;
  }
  return callBridge("app.saveDocument", params);
}

export function publishAppSummary(summary: AppSummaryInput | null) {
  return callBridge("app.publishSummary", { summary });
}

export function emitPetEvent(params: PetEmitEventParams) {
  return callBridge("pet.emitEvent", params);
}

export function getPetState() {
  return callBridge("pet.getState", {});
}

const listeners = new Set<(event: HostLifecycleEvent) => void>();

export function onHostLifecycleEvent(
  listener: (event: HostLifecycleEvent) => void
): () => void {
  listeners.add(listener);
  if (!window.__xiaoyaHostDispatch) {
    window.__xiaoyaHostDispatch = (event) => {
      for (const fn of listeners) {
        try {
          fn(event);
        } catch {
          // Keep dispatch resilient across listeners.
        }
      }
    };
  }
  return () => {
    listeners.delete(listener);
  };
}
