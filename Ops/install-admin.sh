#!/bin/sh
set -eu

# 管理员账户安装/升级 XiaoyaLauncher.app 到 /Applications，并保留上一版本备份以便秒级回滚。
# 用法：sudo ./Ops/install-admin.sh [path/to/XiaoyaLauncher.app]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_APP="${1:-$ROOT/build/DerivedData/Build/Products/Debug/XiaoyaLauncher.app}"
DEST_APP="/Applications/XiaoyaLauncher.app"
BACKUP_APP="/Applications/XiaoyaLauncher.previous.app"
ADMIN_DIR="/Library/Application Support/XiaoyaLauncher"

DEFAULT_POLICY_SRC=""
if [ -f "$SCRIPT_DIR/DefaultPolicy.json" ]; then
  DEFAULT_POLICY_SRC="$SCRIPT_DIR/DefaultPolicy.json"
elif [ -f "$ROOT/App/Resources/DefaultPolicy.json" ]; then
  DEFAULT_POLICY_SRC="$ROOT/App/Resources/DefaultPolicy.json"
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "错误：请在管理员账户使用 sudo 执行安装。" >&2
  exit 1
fi

if [ ! -d "$SRC_APP" ]; then
  echo "错误：未找到构建产物 $SRC_APP" >&2
  exit 1
fi

if [ ! -x "$SRC_APP/Contents/MacOS/XiaoyaSupervisor" ] || \
   [ ! -f "$SRC_APP/Contents/Library/LaunchAgents/cn.pang.xiaoya.supervisor.plist" ]; then
  echo "错误：应用包缺少内嵌的 XiaoyaSupervisor 或 LaunchAgent plist，请重新构建。" >&2
  exit 1
fi

# 先校验准备安装的副本，保留当前应用至验证通过。
STAGE_ROOT="$(mktemp -d /Applications/.XiaoyaLauncher.staging.XXXXXX)"
trap 'rm -rf "$STAGE_ROOT"' EXIT
STAGE_APP="$STAGE_ROOT/XiaoyaLauncher.app"
ditto "$SRC_APP" "$STAGE_APP"
xattr -dr com.apple.quarantine "$STAGE_APP" 2>/dev/null || true
chown -R root:admin "$STAGE_APP"
chmod -R go-w "$STAGE_APP"
/usr/bin/codesign --verify --deep --strict "$STAGE_APP"

# 1. 初始化管理员维护域（儿童标准账户只读不可篡改）
mkdir -p "$ADMIN_DIR"
chown root:admin "$ADMIN_DIR"
chmod 755 "$ADMIN_DIR"
if [ ! -f "$ADMIN_DIR/policy.json" ] && [ -n "$DEFAULT_POLICY_SRC" ] && [ -f "$DEFAULT_POLICY_SRC" ]; then
  cp "$DEFAULT_POLICY_SRC" "$ADMIN_DIR/policy.json"
  chown root:admin "$ADMIN_DIR/policy.json"
  chmod 644 "$ADMIN_DIR/policy.json"
fi

# 2. 安装已验证的应用并保留上一版本供回滚
if [ -d "$DEST_APP" ]; then
  rm -rf "$BACKUP_APP"
  mv "$DEST_APP" "$BACKUP_APP"
fi
if ! mv "$STAGE_APP" "$DEST_APP"; then
  if [ ! -e "$DEST_APP" ] && [ -d "$BACKUP_APP" ]; then
    mv "$BACKUP_APP" "$DEST_APP"
  fi
  exit 1
fi

echo "已安装：$DEST_APP"
if [ -d "$BACKUP_APP" ]; then
  echo "已保留上一版本备份：$BACKUP_APP"
fi
if [ ! -f "$ADMIN_DIR/parent-auth.json" ]; then
  echo "提示：尚未设置家长 PIN，请执行：sudo ./Ops/set-parent-pin.sh"
fi
