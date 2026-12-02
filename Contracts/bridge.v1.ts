/**
 * XiaoyaLauncher JS Bridge Contract v1
 * Single source of truth shared by Swift BridgeRouter and @xiaoya/bridge-sdk.
 */

export const BRIDGE_CHANNEL_NAME = "xiaoyaBridge" as const;
export const BRIDGE_PROTOCOL_VERSION = 1 as const;
export const BRIDGE_MAX_PAYLOAD_BYTES = 64 * 1024;

export type BridgeErrorCode =
  | "BAD_REQUEST"
  | "UNSUPPORTED_VERSION"
  | "FORBIDDEN"
  | "STALE_SESSION"
  | "RATE_LIMITED"
  | "PAYLOAD_TOO_LARGE"
  | "NOT_FOUND"
  | "UNAVAILABLE"
  | "INTERNAL_ERROR";

export type Capability =
  | "learning.context.read"
  | "learning.progress.write"
  | "learning.task.complete"
  | "media.audio.output"
  | "native.camera.vision"
  | "native.speech.input";

export interface BridgeRequest<M extends BridgeMethod = BridgeMethod> {
  v: typeof BRIDGE_PROTOCOL_VERSION;
  requestId: string;
  method: M;
  params: BridgeMethodMap[M]["params"];
}

export type BridgeReply<R = unknown> =
  | { requestId: string; ok: true; result: R }
  | {
      requestId: string;
      ok: false;
      error: {
        code: BridgeErrorCode;
        message?: string;
      };
    };

export interface AppCardDTO {
  id: string;
  name: string;
  version: string;
  category: string;
  iconUrl: string;
  offline: "bundled" | "cached" | "onlineOnly";
}

export interface TaskSummaryDTO {
  taskId: string;
  title: string;
  subject: string;
  appId?: string;
  status: "pending" | "in_progress" | "completed";
}

export interface BridgeMethodMap {
  "launcher.ready": {
    params: Record<string, never>;
    result: { serverTimeMs: number };
  };
  "launcher.getStatus": {
    params: Record<string, never>;
    result: {
      online: boolean;
      backendState: "online" | "offline" | "auth_required" | "degraded";
      pendingSyncCount: number;
      apps: AppCardDTO[];
      tasks: TaskSummaryDTO[];
    };
  };
  "launcher.openApp": {
    params: { appId: string; taskId?: string };
    result: { accepted: true };
  };
  "launcher.requestParentUnlock": {
    params: Record<string, never>;
    result: { presented: true };
  };
  "app.ready": {
    params: { sdkVersion: string };
    result: {
      appSessionId: string;
      grantedCapabilities: Capability[];
    };
  };
  "learning.getContext": {
    params: Record<string, never>;
    result: {
      appId: string;
      taskId?: string;
      taskTitle?: string;
      lastCheckpoint?: Record<string, unknown>;
      lastRevision: number;
    };
  };
  "learning.saveProgress": {
    params: {
      checkpoint: Record<string, unknown>;
      clientRevision: number;
    };
    result: {
      savedRevision: number;
      synced: boolean;
    };
  };
  "learning.finishTask": {
    params: {
      summary: Record<string, unknown>;
      durationSec: number;
    };
    result: {
      eventId: string;
      recorded: true;
    };
  };
}

export type BridgeMethod = keyof BridgeMethodMap;

export type HostLifecycleEvent =
  | { type: "lifecycle.resume"; appSessionId: string }
  | { type: "lifecycle.suspend"; appSessionId: string; reason: string }
  | { type: "lifecycle.willClose"; appSessionId: string; deadlineMs: number }
  | { type: "status.changed"; online: boolean; pendingSyncCount: number };
