/**
 * Dock customization state & pure helpers (pin/unpin apps, reorder, size, quick actions).
 */

export const DOCK_CONFIG_STORAGE_KEY = "xiaoya_dock_config_v1";
export const DOCK_SIZES = ["compact", "normal", "large"];

export function createDefaultDockConfig() {
  return {
    pinnedAppIds: null, // null => auto-show all enabled apps in registry order
    size: "normal",
    showQuickActions: false,
  };
}

function normalizeDockConfig(config) {
  const defaults = createDefaultDockConfig();
  return {
    pinnedAppIds: Array.isArray(config?.pinnedAppIds)
      ? [...new Set(config.pinnedAppIds.filter((id) => typeof id === "string" && id.trim()))]
      : defaults.pinnedAppIds,
    size: DOCK_SIZES.includes(config?.size) ? config.size : defaults.size,
    showQuickActions: config?.showQuickActions !== false,
  };
}

export function loadDockConfig(storage = typeof localStorage !== "undefined" ? localStorage : null) {
  const fallback = createDefaultDockConfig();
  if (!storage) return fallback;
  try {
    const raw = storage.getItem(DOCK_CONFIG_STORAGE_KEY);
    if (!raw) return fallback;
    return normalizeDockConfig(JSON.parse(raw));
  } catch {
    return fallback;
  }
}

export function saveDockConfig(config, storage = typeof localStorage !== "undefined" ? localStorage : null) {
  const normalized = normalizeDockConfig(config);
  if (storage) {
    try {
      storage.setItem(DOCK_CONFIG_STORAGE_KEY, JSON.stringify(normalized));
    } catch {}
  }
  return normalized;
}

export function resetDockConfig(storage = typeof localStorage !== "undefined" ? localStorage : null) {
  const def = createDefaultDockConfig();
  if (storage) {
    try {
      storage.removeItem(DOCK_CONFIG_STORAGE_KEY);
    } catch {}
  }
  return def;
}

export function resolveDockApps(enabledApps, config) {
  const apps = Array.isArray(enabledApps) ? enabledApps : [];
  if (!config || !Array.isArray(config.pinnedAppIds)) {
    return apps;
  }
  const byId = new Map(apps.map((a) => [a.id, a]));
  const result = [];
  for (const id of config.pinnedAppIds) {
    const app = byId.get(id);
    if (app) result.push(app);
  }
  return result;
}

export function materializePinnedIds(config, enabledApps) {
  if (Array.isArray(config?.pinnedAppIds)) {
    const enabledSet = new Set((enabledApps || []).map((a) => a.id));
    return config.pinnedAppIds.filter((id) => enabledSet.has(id));
  }
  return (enabledApps || []).map((a) => a.id);
}

export function toggleDockApp(config, appId, enabledApps) {
  const current = config.pinnedAppIds ?? materializePinnedIds(config, enabledApps);
  const exists = current.includes(appId);
  const nextIds = exists ? current.filter((id) => id !== appId) : [...current, appId];
  return {
    ...config,
    pinnedAppIds: nextIds,
  };
}

export function moveDockApp(config, appId, delta, enabledApps) {
  const current = materializePinnedIds(config, enabledApps);
  const idx = current.indexOf(appId);
  if (idx < 0) return config;
  const nextIdx = Math.max(0, Math.min(current.length - 1, idx + delta));
  if (nextIdx === idx) return config;
  const ordered = [...current];
  ordered.splice(idx, 1);
  ordered.splice(nextIdx, 0, appId);
  const visible = new Set(current);
  const copy = (config.pinnedAppIds ?? current).map((id) => visible.has(id) ? ordered.shift() : id);
  return {
    ...config,
    pinnedAppIds: copy,
  };
}
