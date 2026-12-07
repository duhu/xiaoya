/**
 * XiaoyaLauncher JS Bridge Contract v2
 * Single source of truth shared by Swift BridgeRouter and @xiaoya/bridge-sdk.
 */

export const BRIDGE_CHANNEL_NAME = "xiaoyaBridge" as const;
export const BRIDGE_PROTOCOL_VERSION = 2 as const;
export const BRIDGE_MAX_PAYLOAD_BYTES = 256 * 1024;

export type BridgeErrorCode =
  | "BAD_REQUEST"
  | "UNSUPPORTED_VERSION"
  | "FORBIDDEN"
  | "STALE_SESSION"
  | "RATE_LIMITED"
  | "PAYLOAD_TOO_LARGE"
  | "NOT_FOUND"
  | "CONFLICT"
  | "UNAVAILABLE"
  | "INTERNAL_ERROR";

export type Capability =
  | "learning.context.read"
  | "learning.progress.write"
  | "learning.task.complete"
  | "app.storage.rw"
  | "app.summary.publish"
  | "growth.emit"
  | "media.audio.output"
  | "media.mic.capture"
  | "media.camera.capture"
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
  supportsDesktopWidget?: boolean;
}

export interface LiveWidgetSlotDTO {
  widgetId: string;
  appId: string;
  x: number;
  y: number;
  width: number;
  height: number;
  cornerRadius: number;
}

export interface TaskSummaryDTO {
  taskId: string;
  title: string;
  subject: string;
  appId?: string;
  status: "pending" | "in_progress" | "completed";
}

export interface RegistrationDiagnosticDTO {
  appId?: string;
  code: string;
  message: string;
}

export type SummaryTone = "neutral" | "accent" | "warning" | "success";

export interface SummaryProgressDTO {
  current: number;
  total: number;
}

export interface SummaryClockAnchorDTO {
  mode: "countdown" | "countup";
  targetEpochMs: number;
  label?: string;
}

export interface AppSummaryInput {
  title: string;
  subtitle?: string;
  badge?: string;
  tone?: SummaryTone;
  progress?: SummaryProgressDTO;
  clockAnchor?: SummaryClockAnchorDTO;
}

export interface AppSummaryDTO extends AppSummaryInput {
  appId: string;
  tone: SummaryTone;
  updatedAtMs: number;
}

export type DesktopWallpaperDTO =
  | { kind: "preset"; id: string }
  | { kind: "custom"; assetId: string; ext: string; url?: string };

export interface WallpaperPresetDTO {
  id: string;
  name: string;
  description: string;
}

export interface WallpaperAssetDTO {
  id: string;
  ext: string;
  url: string;
  width: number;
  height: number;
}

export interface WallpaperBackdropDTO {
  scrimOpacity: number;
  blurRadius: number;
}

export interface DesktopWidgetSizeDTO {
  colSpan: number;
  rowSpan: number;
}

export interface WidgetDescriptorDTO {
  type: string;
  name: string;
  description: string;
  defaultSize: DesktopWidgetSizeDTO;
  minColSpan: number;
  maxColSpan: number;
  minRowSpan: number;
  maxRowSpan: number;
  allowedSizes: DesktopWidgetSizeDTO[];
  allowMultiple: boolean;
}

export interface DesktopWidgetInstanceDTO {
  id: string;
  type: string;
  col: number;
  row: number;
  colSpan: number;
  rowSpan: number;
  settings: Record<string, unknown>;
}

export interface DesktopLayoutDTO {
  schemaVersion: 1;
  columns: 12;
  wallpaper: DesktopWallpaperDTO;
  wallpaperBackdrop?: WallpaperBackdropDTO;
  widgets: DesktopWidgetInstanceDTO[];
}

export type PetEventType =
  | "focus.started"
  | "focus.completed"
  | "focus.interrupted"
  | "task.completed"
  | "milestone.achieved"
  | "break.suggested"
  | "encourage"
  | "snack.reward"
  | "play.invite";

export type PetEventPriority = "low" | "normal" | "high";

export interface PetEmitEventParams {
  event: PetEventType;
  message?: string;
  rewardXp?: number;
  priority?: PetEventPriority;
}

export interface PetStateDTO {
  visible: boolean;
  mode: string;
  bondLevel: number;
  bondTitle: string;
  scarfId: string;
  accessory: string;
}

export interface GrowthSummaryDTO {
  starBalance: number;
  totalEnergy: number;
  totalSessions: number;
  totalFocusMinutes: number;
  streakDays: number;
  treeCount: number;
  ripeFruitCount: number;
  primaryTree?: {
    speciesId: string;
    speciesName: string;
    stage: number;
    stageName: string;
    energy: number;
    remainingToNext: number;
  };
}

export interface FocusStateDTO {
  active: boolean;
  state: "idle" | "focus" | "distracted" | "interrupted";
  goal: string;
  targetMinutes: number;
  elapsedSeconds: number;
  todayRounds: number;
  todayEnergy: number;
}

export interface BridgeMethodMap {
  "launcher.ready": {
    params: Record<string, never>;
    result: { serverTimeMs: number; bridgeVersion: 2 };
  };
  "launcher.getStatus": {
    params: Record<string, never>;
    result: {
      online: boolean;
      platformPaired?: boolean;
      platformConnected?: boolean;
      backendState: "online" | "offline" | "auth_required" | "degraded";
      pendingSyncCount: number;
      apps: AppCardDTO[];
      tasks: TaskSummaryDTO[];
      appSummaries: Record<string, AppSummaryDTO>;
      diagnostics: RegistrationDiagnosticDTO[];
      petSync?: {
        scarfId?: string;
        unlockedScarves?: string[];
        completedSessionsCount?: number;
      };
    };
  };
  "launcher.openApp": {
    params: { appId: string; taskId?: string };
    result: { accepted: true };
  };
  "launcher.nativeDock": {
    params:
      | { action: "list" | "add" | "enableWindowTracking" }
      | { action: "open" | "remove"; id: string };
    result:
      | { available: false }
      | {
          available: true;
          canTrackWindows: boolean;
          apps: { id: string; name: string; iconDataUrl?: string }[];
          notice?: string;
        };
  };
  "launcher.requestParentUnlock": {
    params: Record<string, never>;
    result: { presented: true };
  };
  "launcher.getDesktop": {
    params: Record<string, never>;
    result: {
      layout: DesktopLayoutDTO;
      presets: WallpaperPresetDTO[];
      widgetCatalog: WidgetDescriptorDTO[];
      recoveredFromCorruption: boolean;
      recoveryDiagnostic?: string;
    };
  };
  "launcher.saveDesktop": {
    params: { layout: DesktopLayoutDTO };
    result: { saved: true; layout: DesktopLayoutDTO };
  };
  "launcher.pickWallpaper": {
    params: Record<string, never>;
    result:
      | { cancelled: true }
      | { cancelled: false; asset: WallpaperAssetDTO };
  };
  "launcher.discardStagedWallpapers": {
    params: { assetIds?: string[] };
    result: { discardedCount: number };
  };
  "launcher.toggleTask": {
    params: { taskId: string; completed: boolean };
    result: { taskId: string; status: "pending" | "completed" };
  };
  "launcher.syncLiveWidgets": {
    params: { visible: boolean; slots: LiveWidgetSlotDTO[] };
    result: { activeWidgetIds: string[] };
  };
  "launcher.expandLiveWidget": {
    params: { widgetId: string };
    result: { expanded: true };
  };
  "app.ready": {
    params: { sdkVersion: string };
    result: {
      appSessionId: string;
      grantedCapabilities: Capability[];
      serverTimeMs: number;
    };
  };
  "app.setDesktopActivity": {
    params: { active: boolean };
    result: { tracked: boolean };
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
  "app.studyProgress": {
    params: {
      operation: "read" | "save" | "sync";
      scope?: string | null;
      entries: Record<string, unknown>[];
      completionId?: string;
    };
    result: {
      scope: string | null;
      entries: Record<string, unknown>[];
      pending: number;
      saved: boolean;
      synced: boolean;
      conflicts: { id: string; steps: number[] }[];
      rewardReceipts: string[];
    };
  };
  "app.getDocument": {
    params: Record<string, never>;
    result: {
      appId: string;
      revision: number;
      document: Record<string, unknown> | null;
      summary: AppSummaryDTO | null;
      updatedAtMs: number | null;
    };
  };
  "app.saveDocument": {
    params: {
      document: Record<string, unknown>;
      expectedRevision?: number;
      summary?: AppSummaryInput | null;
    };
    result: {
      savedRevision: number;
      updatedAtMs: number;
      summary: AppSummaryDTO | null;
    };
  };
  "app.publishSummary": {
    params: {
      summary: AppSummaryInput | null;
    };
    result: {
      summary: AppSummaryDTO | null;
      updatedAtMs: number;
    };
  };
  "pet.emitEvent": {
    params: PetEmitEventParams;
    result: {
      accepted: boolean;
      throttled?: boolean;
    };
  };
  "pet.getState": {
    params: Record<string, never>;
    result: PetStateDTO;
  };
  "growth.emit": {
    params: {
      kind?: string;
      minutes?: number;
      energy?: number;
      stars?: number;
      note?: string;
      completionId?: string;
    };
    result: {
      accepted: boolean;
      energy: number;
      stars: number;
    };
  };
  "growth.getSummary": {
    params: Record<string, never>;
    result: GrowthSummaryDTO;
  };
  "focus.getState": {
    params: Record<string, never>;
    result: FocusStateDTO;
  };
}

export type BridgeMethod = keyof BridgeMethodMap;

export type HostLifecycleEvent =
  | { type: "lifecycle.resume"; appSessionId: string }
  | { type: "lifecycle.suspend"; appSessionId: string; reason: string }
  | { type: "lifecycle.willClose"; appSessionId: string; deadlineMs: number }
  | { type: "lifecycle.displayModeChanged"; mode: "widget" | "fullscreen"; cornerRadius: number }
  | { type: "window.minimized"; appSessionId: string }
  | { type: "window.restored"; appSessionId: string }
  | { type: "status.changed"; online: boolean; pendingSyncCount: number };
