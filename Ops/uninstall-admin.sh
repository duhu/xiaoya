#!/bin/sh
set -eu

# 管理员账户停用维护 / 回滚 / 卸载 XiaoyaLauncher。
# 用法：
#   sudo ./Ops/uninstall-admin.sh --pause-supervision   # 写入管理员维护覆盖标记（立即暂停监督拉起）
#   sudo ./Ops/uninstall-admin.sh --resume-supervision  # 移除管理员维护覆盖标记
#   sudo ./Ops/uninstall-admin.sh --rollback            # 回滚到上一保留版本
#   sudo ./Ops/uninstall-admin.sh --uninstall           # 移除应用与维护标记（保留儿童学习数据）

DEST_APP="/Applications/XiaoyaLauncher.app"
BACKUP_APP="/Applications/XiaoyaLauncher.previous.app"
ADMIN_DIR="/Library/Application Support/XiaoyaLauncher"
OVERRIDE_FILE="$ADMIN_DIR/maintenance-override.json"
AGENT_LABEL="cn.pang.xiaoya.supervisor"

if [ "$(id -u)" -ne 0 ]; then
  echo "错误：请在管理员账户使用 sudo 执行维护。" >&2
  exit 1
fi

bootout_supervisors() {
  accounts="$(/usr/bin/dscl . -list /Users UniqueID)"
  printf '%s\n' "$accounts" | while read -r _account uid; do
    case "$uid" in
      ''|*[!0-9]*) continue ;;
    esac
    service="gui/$uid/$AGENT_LABEL"
    if /bin/launchctl print "$service" >/dev/null 2>&1; then
      if ! /bin/launchctl bootout "$service" && /bin/launchctl print "$service" >/dev/null 2>&1; then
        echo "错误：无法停止 $service，应用已保留。" >&2
        exit 1
      fi
    fi
  done
}

case "${1:-}" in
  --pause-supervision)
    mkdir -p "$ADMIN_DIR"
    printf '{"reason":"admin_cli_pause"}\n' > "$OVERRIDE_FILE"
    chmod 644 "$OVERRIDE_FILE"
    echo "已写入管理员维护标记：$OVERRIDE_FILE（XiaoyaSupervisor 将暂停自动拉起）"
    ;;
  --resume-supervision)
    rm -f "$OVERRIDE_FILE"
    echo "已移除管理员维护标记：$OVERRIDE_FILE"
    ;;
  --rollback)
    if [ ! -d "$BACKUP_APP" ]; then
      echo "错误：未找到上一版本备份 $BACKUP_APP" >&2
      exit 1
    fi
    rm -rf "$DEST_APP"
    mv "$BACKUP_APP" "$DEST_APP"
    echo "已回滚 $DEST_APP"
    ;;
  --uninstall)
    mkdir -p "$ADMIN_DIR"
    printf '{"reason":"uninstall"}\n' > "$OVERRIDE_FILE"
    chmod 644 "$OVERRIDE_FILE"
    bootout_supervisors
    rm -rf "$DEST_APP" "$BACKUP_APP"
    rm -f "$OVERRIDE_FILE"
    echo "已移除 $DEST_APP（儿童学习数据 ~/Library/Application Support/XiaoyaLauncher/ 已保留）"
    ;;
  *)
    echo "用法：$0 [--pause-supervision | --resume-supervision | --rollback | --uninstall]" >&2
    exit 2
    ;;
esac
