#!/bin/sh
set -eu

# 小芽学习桌面（XiaoyaLauncher）跨机 Universal Release 一键打包脚本
# 产出：
#   build/release/XiaoyaLauncher-<version>-universal.dmg
#   build/release/XiaoyaLauncher-<version>-universal.zip
#   build/release/SHA256SUMS.txt
#
# 可选参数：
#   --sign "<Identity>"    使用指定 Developer ID 证书签名（默认 "-" Ad-Hoc）
#   --team-id "<TeamID>"   写入 Info.plist 的 XiaoyaRequiredTeamIdentifier
#   --skip-web-build       跳过前端重建（仅在刚构建同步过 Web 时使用）
#   --out "<dir>"          自定义输出目录（默认 build/release）
#   --airplay-runtime <dir>  随包加入构建好的 Universal AirPlay 运行库

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_IDENTITY="-"
TEAM_ID=""
SKIP_WEB_BUILD=0
OUT_DIR="$ROOT/build/release"
DERIVED_DATA="$ROOT/build/DerivedData-Release"
AIRPLAY_RUNTIME=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --sign)
      SIGN_IDENTITY="${2:-}"
      shift 2
      ;;
    --team-id)
      TEAM_ID="${2:-}"
      shift 2
      ;;
    --skip-web-build)
      SKIP_WEB_BUILD=1
      shift 1
      ;;
    --out)
      OUT_DIR="${2:-}"
      shift 2
      ;;
    --airplay-runtime)
      AIRPLAY_RUNTIME="${2:?请指定 AirPlay 运行库目录}"
      shift 2
      ;;
    -h|--help)
      sed -n '4,15p' "$0"
      exit 0
      ;;
    *)
      echo "未知参数：$1" >&2
      exit 2
      ;;
  esac
done

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/App/Resources/Info.plist" 2>/dev/null || echo '1.0')"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ROOT/App/Resources/Info.plist" 2>/dev/null || echo '1')"
PACKAGE_NAME="XiaoyaLauncher-${VERSION}-universal"
if [ -n "$AIRPLAY_RUNTIME" ]; then
  for helper in uxplay gst-plugin-scanner; do
    if [ ! -x "$AIRPLAY_RUNTIME/Helpers/$helper" ]; then
      echo "错误：AirPlay 运行库缺少 $helper" >&2
      exit 1
    fi
  done
  test -d "$AIRPLAY_RUNTIME/Frameworks/AirPlay/plugins"
  test -d "$AIRPLAY_RUNTIME/Resources/AirPlay-Licenses"
  PACKAGE_NAME="${PACKAGE_NAME}-airplay"
  AIRPLAY_INSTALL_NOTE="- iPhone / iPad 投屏所需的 AirPlay 接收引擎已内置。打开小芽的无线投屏接收窗口并启动 AirPlay 广播，手机在同一 Wi-Fi 的「屏幕镜像」中选择「小芽学习屏」。"
else
  AIRPLAY_INSTALL_NOTE=""
fi

echo "==> [1/5] 准备与校验内置 Web 资源"
if [ "$SKIP_WEB_BUILD" -eq 0 ]; then
  npm --prefix "$ROOT/Web" run build
  "$ROOT/Ops/sync-web-assets.sh" --from-web-build
fi
if [ -d "$ROOT/App/Resources/BundledWeb/Apps" ]; then
  echo "错误：检测到残留目录 App/Resources/BundledWeb/Apps，请先运行 ./Ops/sync-web-assets.sh 清理后再打包。" >&2
  exit 1
fi
node "$ROOT/Ops/validate-app.mjs" --built

echo "==> [2/5] 构建 Release Universal (arm64 + x86_64) XiaoyaLauncher.app"
ALLOW_ADHOC="0"
SIGN_REQUIRED="YES"
if [ "$SIGN_IDENTITY" = "-" ]; then
  ALLOW_ADHOC="1"
  SIGN_REQUIRED="NO"
fi

xcodebuild \
  -project "$ROOT/XiaoyaLauncher.xcodeproj" \
  -scheme XiaoyaLauncher \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
  CODE_SIGNING_REQUIRED="$SIGN_REQUIRED" \
  XIAOYA_ALLOW_ADHOC_RELEASE="$ALLOW_ADHOC" \
  XIAOYA_REQUIRED_TEAM_ID="$TEAM_ID" \
  build

BUILT_APP="$DERIVED_DATA/Build/Products/Release/XiaoyaLauncher.app"
if [ ! -d "$BUILT_APP" ]; then
  echo "错误：未找到 Release 构建产物：$BUILT_APP" >&2
  exit 1
fi

echo "==> [3/5] 校验 Universal 架构与签名完整性"
LAUNCHER_ARCHS="$(lipo -archs "$BUILT_APP/Contents/MacOS/XiaoyaLauncher")"
SUPERVISOR_ARCHS="$(lipo -archs "$BUILT_APP/Contents/MacOS/XiaoyaSupervisor")"
AUDIO_CAPTURE="$BUILT_APP/Contents/MacOS/XiaoyaAudioCapture"
CAPTURE_ARCHS="$(lipo -archs "$AUDIO_CAPTURE")"
EXAM_CROP_APP="$BUILT_APP/Contents/Helpers/XiaoyaExamCrop.app"
EXAM_CROP_ARCHS="$(lipo -archs "$EXAM_CROP_APP/Contents/MacOS/XiaoyaExamCrop")"
echo "  XiaoyaLauncher 架构: $LAUNCHER_ARCHS"
echo "  XiaoyaSupervisor 架构: $SUPERVISOR_ARCHS"
echo "  XiaoyaAudioCapture 架构: $CAPTURE_ARCHS"
case "$LAUNCHER_ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) ;;
  *) echo "错误：XiaoyaLauncher 非 Universal 架构 ($LAUNCHER_ARCHS)" >&2; exit 1 ;;
esac
case "$SUPERVISOR_ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) ;;
  *) echo "错误：XiaoyaSupervisor 非 Universal 架构 ($SUPERVISOR_ARCHS)" >&2; exit 1 ;;
esac
case "$CAPTURE_ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) ;;
  *) echo "错误：XiaoyaAudioCapture 非 Universal 架构 ($CAPTURE_ARCHS)" >&2; exit 1 ;;
esac
case "$EXAM_CROP_ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) ;;
  *) echo "错误：试卷逐题切图组件非 Universal 架构 ($EXAM_CROP_ARCHS)" >&2; exit 1 ;;
esac

/usr/bin/codesign --verify --deep --strict "$BUILT_APP"
echo "  codesign --verify --deep --strict 通过！"

ENTITLEMENTS_XML="$(/usr/bin/codesign -d --entitlements :- "$BUILT_APP" 2>/dev/null || true)"
for required_ent in com.apple.security.device.camera com.apple.security.device.audio-input; do
  if ! printf '%s' "$ENTITLEMENTS_XML" | python3 -c "import plistlib, sys; d = plistlib.loads(sys.stdin.buffer.read()); sys.exit(0 if d.get('$required_ent') is True else 1)"; then
    echo "错误：发行包签名缺少必需媒体权限 entitlement：$required_ent" >&2
    exit 1
  fi
done
CAPTURE_ENTITLEMENTS="$(/usr/bin/codesign -d --entitlements :- "$AUDIO_CAPTURE" 2>/dev/null || true)"
if ! printf '%s' "$CAPTURE_ENTITLEMENTS" | python3 -c 'import plistlib, sys; d = plistlib.loads(sys.stdin.buffer.read()); sys.exit(0 if d.get("com.apple.security.device.audio-input") is True else 1)'; then
  echo "错误：XiaoyaAudioCapture 缺少麦克风权限 entitlement" >&2
  exit 1
fi
echo "  媒体采集 entitlements (camera + audio-input) 校验通过！"
if ! /usr/bin/codesign -d --entitlements :- "$EXAM_CROP_APP" 2>/dev/null | \
    python3 -c 'import plistlib, sys; d = plistlib.loads(sys.stdin.buffer.read()); sys.exit(0 if all(d.get(k) is True for k in ("com.apple.security.app-sandbox", "com.apple.security.files.user-selected.read-write")) else 1)'; then
  echo "错误：试卷逐题切图组件缺少沙盒或用户选择文件权限" >&2
  exit 1
fi

for required_usage in NSCameraUsageDescription NSMicrophoneUsageDescription; do
  if ! /usr/libexec/PlistBuddy -c "Print :$required_usage" "$BUILT_APP/Contents/Info.plist" >/dev/null 2>&1; then
    echo "错误：Info.plist 缺少必需隐私用途说明：$required_usage" >&2
    exit 1
  fi
done
echo "  Info.plist 摄像头与麦克风用途说明校验通过！"

echo "==> [4/5] 组装跨机一键安装包目录"
mkdir -p "$OUT_DIR"
STAGE_DIR="$OUT_DIR/$PACKAGE_NAME"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/tools"

ditto "$BUILT_APP" "$STAGE_DIR/XiaoyaLauncher.app"
if [ -n "$AIRPLAY_RUNTIME" ]; then
  CONTENTS="$STAGE_DIR/XiaoyaLauncher.app/Contents"
  ditto "$AIRPLAY_RUNTIME" "$CONTENTS"
  if [ "$SIGN_IDENTITY" = "-" ]; then
    SIGN_TIMESTAMP="--timestamp=none"
    set --
  else
    SIGN_TIMESTAMP="--timestamp"
    set -- --options runtime
  fi
  for binary in "$CONTENTS/Helpers/uxplay" "$CONTENTS/Helpers/gst-plugin-scanner" \
      "$CONTENTS/Frameworks/AirPlay/"*.dylib "$CONTENTS/Frameworks/AirPlay/plugins/"*.dylib; do
    case "$(lipo -archs "$binary")" in
      *arm64*x86_64*|*x86_64*arm64*) ;;
      *) echo "错误：AirPlay 组件非 Universal 架构 ($binary)" >&2; exit 1 ;;
    esac
    /usr/bin/codesign --force --sign "$SIGN_IDENTITY" "$SIGN_TIMESTAMP" "$@" "$binary"
  done
  STAGED_ENTITLEMENTS="$(mktemp "$OUT_DIR/.airplay-entitlements.XXXXXX")"
  trap 'rm -f "$STAGED_ENTITLEMENTS"' EXIT
  printf '%s' "$ENTITLEMENTS_XML" > "$STAGED_ENTITLEMENTS"
  /usr/bin/codesign --force --sign "$SIGN_IDENTITY" "$SIGN_TIMESTAMP" --options runtime \
    --entitlements "$STAGED_ENTITLEMENTS" "$STAGE_DIR/XiaoyaLauncher.app"
  rm "$STAGED_ENTITLEMENTS"
  trap - EXIT
  /usr/bin/codesign --verify --deep --strict "$STAGE_DIR/XiaoyaLauncher.app"
fi
cp "$ROOT/Ops/install-admin.sh" "$STAGE_DIR/tools/install-admin.sh"
cp "$ROOT/Ops/set-parent-pin.sh" "$STAGE_DIR/tools/set-parent-pin.sh"
cp "$ROOT/Ops/uninstall-admin.sh" "$STAGE_DIR/tools/uninstall-admin.sh"
cp "$ROOT/App/Resources/DefaultPolicy.json" "$STAGE_DIR/tools/DefaultPolicy.json"
chmod 755 "$STAGE_DIR/tools/install-admin.sh" "$STAGE_DIR/tools/set-parent-pin.sh" "$STAGE_DIR/tools/uninstall-admin.sh"

cat > "$STAGE_DIR/点我一键安装并设置家长PIN.command" <<'EOF'
#!/bin/sh
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$SCRIPT_DIR/XiaoyaLauncher.app"
ADMIN_DIR="/Library/Application Support/XiaoyaLauncher"

clear || true
echo "======================================================"
echo "      小芽学习桌面（XiaoyaLauncher）跨机一键安装"
echo "======================================================"
echo ""
echo "本安装向导将完成以下步骤（需要输入当前 Mac 管理员密码）："
echo "  1. 将 XiaoyaLauncher.app 安装到 /Applications（自动备份旧版本）"
echo "  2. 初始化策略目录 /Library/Application Support/XiaoyaLauncher"
echo "  3. 引导设置家长解锁 PIN（正式 Kiosk 全屏模式退出必备）"
echo ""

if [ ! -d "$APP_SRC" ]; then
  echo "错误：未在当前目录找到 XiaoyaLauncher.app，请勿单独移走此脚本。" >&2
  read -r _
  exit 1
fi

echo "-> 第 1 步：安装应用到 /Applications ..."
sudo "$SCRIPT_DIR/tools/install-admin.sh" "$APP_SRC"

echo ""
echo "-> 第 2 步：配置家长解锁 PIN（PBKDF2 离线加密存储）"
if [ -f "$ADMIN_DIR/parent-auth.json" ]; then
  printf "检测到本机已设置过家长 PIN，是否重新设置？[y/N]: "
  IFS= read -r RESET_PIN
  case "${RESET_PIN:-n}" in
    y|Y)
      sudo "$SCRIPT_DIR/tools/set-parent-pin.sh"
      ;;
    *)
      echo "保留现有家长 PIN 配置。"
      ;;
  esac
else
  echo "首次安装必须先设置至少 6 位的家长 PIN，才能在 Kiosk 全屏模式中解锁家长中心与退出学习模式。"
  sudo "$SCRIPT_DIR/tools/set-parent-pin.sh"
fi

echo ""
echo "======================================================"
echo "  ✅ 安装与家长 PIN 配置全部完成！"
echo "  • 启动方式：打开 /Applications/XiaoyaLauncher.app"
echo "  • 退出全屏学习模式：点右上角「家长」→ 输入刚设的 PIN → 点「退出学习模式」"
echo "  • 提示：建议在 macOS 为孩子单独建立标准账户，家长账户保留管理权限"
echo "======================================================"
echo ""
printf "现在是否立即启动小芽学习桌面（正式全屏 Kiosk 模式）？[y/N]: "
IFS= read -r LAUNCH_NOW
case "${LAUNCH_NOW:-n}" in
  y|Y)
    open "/Applications/XiaoyaLauncher.app"
    ;;
  *)
    echo "稍后可在「应用程序」文件夹双击 XiaoyaLauncher 启动。"
    ;;
esac
EOF
chmod 755 "$STAGE_DIR/点我一键安装并设置家长PIN.command"

cat > "$STAGE_DIR/卸载小芽学习桌面.command" <<'EOF'
#!/bin/sh
set -eu
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
echo "即将卸载 /Applications/XiaoyaLauncher.app（需要管理员密码）..."
status=0
if sudo "$SCRIPT_DIR/tools/uninstall-admin.sh" --uninstall; then
  echo ""
  echo "卸载完成。按回车键关闭窗口。"
else
  status=$?
  echo ""
  echo "卸载失败（退出码：${status}）。按回车键关闭窗口。" >&2
fi
if [ -t 0 ]; then
  read -r _
fi
exit "$status"
EOF
chmod 755 "$STAGE_DIR/卸载小芽学习桌面.command"

cat > "$STAGE_DIR/安装与使用说明.txt" <<EOF
小芽学习桌面（XiaoyaLauncher v${VERSION} Build ${BUILD_NUM} · Universal 通用版）
================================================================

一、运行环境要求
- 系统版本：macOS 15.0（Sequoia）或更高版本
- 处理器：Apple Silicon（M1/M2/M3/M4/M5）与 Intel Mac 通用（Universal 二进制）

二、在其他 Mac 上安装（推荐一键安装）
1. 双击本目录中的「点我一键安装并设置家长PIN.command」。
   - 若 macOS 提示“无法打开，因为来自身份不明的开发者”：
     右键点击该文件 → 选择「打开」→ 在弹窗中点「打开」；
     或在「系统设置 → 隐私与安全性」底部点击「仍要打开」。
2. 在终端窗口输入本机管理员密码，完成应用安装与至少 6 位家长 PIN 设置。
3. 安装完成后即可在「应用程序」中打开 XiaoyaLauncher.app。

三、正式 Kiosk 全屏模式如何退出
- 正式 Release 版启动后默认进入无边框全屏学习模式（隐藏 Dock/菜单栏并禁用 Cmd+Tab/Cmd+Q）。
- 如需进入家长中心或退出学习模式：
  点击屏幕右上角「家长」→ 输入安装时设置的家长 PIN →
  在「小芽控制中心」左下角点击「退出学习模式（进入维护）」。

四、如需改为非锁屏窗口模式（可选）
- 编辑 /Library/Application Support/XiaoyaLauncher/policy.json，
  将 "kioskEnabledByDefault": true 改为 false 后重启应用即可。

五、离线与局域网说明
- 学习桌面、大饼宠物、口算小达人、课本演示等均 100% 离线随包运行。
- 如使用「小米成长」连接局域网后端，请在应用设置中填入局域网地址并在 policy.json 中放行对应 Origin。
$AIRPLAY_INSTALL_NOTE

六、回滚与卸载
- 升级安装会自动备份旧版至 /Applications/XiaoyaLauncher.previous.app。
- 彻底卸载请双击「卸载小芽学习桌面.command」。
EOF

echo "==> [5/5] 生成 .dmg 与 .zip 发行包"
DMG_PATH="$OUT_DIR/${PACKAGE_NAME}.dmg"
ZIP_PATH="$OUT_DIR/${PACKAGE_NAME}.zip"
rm -f "$DMG_PATH" "$ZIP_PATH"

hdiutil create \
  -volname "XiaoyaLauncher ${VERSION}" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

ditto -c -k --sequesterRsrc --keepParent "$STAGE_DIR" "$ZIP_PATH"

(
  cd "$OUT_DIR"
  shasum -a 256 "${PACKAGE_NAME}.dmg" "${PACKAGE_NAME}.zip" > SHA256SUMS.txt
)

echo ""
echo "🎉 跨机 Release Universal 发行包构建完成："
ls -lh "$DMG_PATH" "$ZIP_PATH"
echo ""
cat "$OUT_DIR/SHA256SUMS.txt"
