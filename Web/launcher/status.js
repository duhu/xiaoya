const labels = {
  online: "家庭服务在线",
  offline: "离线模式",
  auth_required: "需家长重新绑定",
  degraded: "家庭服务暂不稳定"
};

export function describeConnection({ backendState, online, pendingSyncCount }) {
  const state = Object.hasOwn(labels, backendState) ? backendState : online ? "online" : "offline";
  const pending = pendingSyncCount > 0 ? " · 待同步 " + pendingSyncCount : "";
  return {
    className: state === "online" ? "status-pill" : "status-pill offline",
    label: labels[state] + pending
  };
}
