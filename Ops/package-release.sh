#!/bin/sh
set -eu

# 小芽学习桌面（XiaoyaLauncher）标准拖放 DMG + 在线更新 ZIP 一键打包脚本
# 产出：
#   build/release/XiaoyaLauncher-<version>-universal.dmg   (标准拖放式 DMG，含 Applications 快捷方式)
#   build/release/XiaoyaLauncher-<version>-universal.zip   (用于 xiaoya-platform 在线更新的标准 .app 压缩包)
#   build/release/launcher-release.json                    (可上传至 xiaoya-platform 的发布清单，可选 Ed25519 签名)
#   build/release/SHA256SUMS.txt
#
# 可选参数：
#   --sign "<Identity>"            使用指定 Developer ID 证书签名（默认 "-" Ad-Hoc）
#   --team-id "<TeamID>"           写入 Info.plist 的 XiaoyaRequiredTeamIdentifier
#   --update-public-key "<Base64>" 写入 Info.plist 的 XiaoyaUpdatePublicKey（Ed25519 原始 32 字节公钥）
#   --sign-key "<private.pem>"     使用 Ed25519 私钥签名 launcher-release.json（同时自动推导公钥写入 App）
#   --release-notes "<text>"       写入 launcher-release.json 的更新说明
#   --skip-web-build               跳过前端重建（仅在刚构建同步过 Web 时使用）
#   --out "<dir>"                  自定义输出目录（默认 build/release）
#   --airplay-runtime <dir>        随包加入新版零 GStreamer Universal AirPlay 运行库（含 Helpers/XiaoyaAirPlayHelper）

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_IDENTITY="-"
TEAM_ID=""
UPDATE_PUBLIC_KEY=""
SIGN_KEY_PATH=""
RELEASE_NOTES=""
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
    --update-public-key)
      UPDATE_PUBLIC_KEY="${2:-}"
      shift 2
      ;;
    --sign-key)
      SIGN_KEY_PATH="${2:-}"
      shift 2
      ;;
    --release-notes)
      RELEASE_NOTES="${2:-}"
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
      sed -n '4,19p' "$0"
      exit 0
      ;;
    *)
      echo "未知参数：$1" >&2
      exit 2
      ;;
  esac
done

if [ -n "$SIGN_KEY_PATH" ] && [ -z "$UPDATE_PUBLIC_KEY" ]; then
  UPDATE_PUBLIC_KEY="$(node "$ROOT/Ops/release-sign.mjs" pubkey --key "$SIGN_KEY_PATH")"
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/App/Resources/Info.plist" 2>/dev/null || echo '1.0')"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ROOT/App/Resources/Info.plist" 2>/dev/null || echo '1')"
PACKAGE_NAME="XiaoyaLauncher-${VERSION}-universal"
if [ -n "$AIRPLAY_RUNTIME" ]; then
  if [ -e "$AIRPLAY_RUNTIME/Helpers/uxplay" ] || [ -e "$AIRPLAY_RUNTIME/Helpers/gst-plugin-scanner" ] || [ -e "$AIRPLAY_RUNTIME/Frameworks/AirPlay" ]; then
    echo "错误：检测到已废弃的旧版 GStreamer/uxplay AirPlay 运行库（${AIRPLAY_RUNTIME}）。" >&2
    echo "请先在最新 main 上执行 ./Ops/build-airplay-runtime.sh build/airplay-runtime-native 构建新版零 GStreamer 运行库，再传入 --airplay-runtime。" >&2
    exit 1
  fi
  if [ ! -x "$AIRPLAY_RUNTIME/Helpers/XiaoyaAirPlayHelper" ]; then
    echo "错误：AirPlay 运行库（${AIRPLAY_RUNTIME}）缺少原生可执行文件 Helpers/XiaoyaAirPlayHelper（请用 ./Ops/build-airplay-runtime.sh 重新构建）。" >&2
    exit 1
  fi
  if [ ! -d "$AIRPLAY_RUNTIME/Resources/AirPlay-Licenses" ]; then
    echo "错误：AirPlay 运行库（${AIRPLAY_RUNTIME}）缺少许可与源码声明目录 Resources/AirPlay-Licenses。" >&2
    exit 1
  fi
  PACKAGE_NAME="${PACKAGE_NAME}-airplay"
  AIRPLAY_INSTALL_NOTE="- iPhone / iPad 投屏所需的原生 AirPlay 接收引擎已内置。可在顶部「学习工具」或家长中心开启「AirPlay 常驻接收」，手机在同一 Wi-Fi 的「屏幕镜像」中选择「小芽学习屏」。"
else
  AIRPLAY_INSTALL_NOTE=""
fi

echo "==> [1/5] 校验独立 Web 示例应用合规门禁"
if [ "$SKIP_WEB_BUILD" -eq 0 ]; then
  npm --prefix "$ROOT/Web" run build
fi
if [ -d "$ROOT/App/Resources/BundledWeb" ]; then
  echo "错误：检测到已废弃的残留目录 App/Resources/BundledWeb，请先清理后再打包。" >&2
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

set -- xcodebuild \
  -project "$ROOT/XiaoyaLauncher.xcodeproj" \
  -scheme XiaoyaLauncher \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
  CODE_SIGNING_REQUIRED="$SIGN_REQUIRED" \
  XIAOYA_ALLOW_ADHOC_RELEASE="$ALLOW_ADHOC" \
  XIAOYA_REQUIRED_TEAM_ID="$TEAM_ID"
if [ "$SIGN_IDENTITY" != "-" ]; then
  set -- "$@" CODE_SIGN_STYLE=Manual PROVISIONING_PROFILE_SPECIFIER=""
  if [ -n "$TEAM_ID" ]; then
    set -- "$@" DEVELOPMENT_TEAM="$TEAM_ID"
  fi
fi
if [ -n "$UPDATE_PUBLIC_KEY" ]; then
  set -- "$@" XIAOYA_UPDATE_PUBLIC_KEY="$UPDATE_PUBLIC_KEY"
fi
"$@" build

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

echo "==> [4/5] 组装标准拖放式 DMG 目录"
mkdir -p "$OUT_DIR"
STAGE_DIR="$OUT_DIR/$PACKAGE_NAME"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"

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
  AIRPLAY_BINARY="$CONTENTS/Helpers/XiaoyaAirPlayHelper"
  if [ -e "$CONTENTS/Helpers/uxplay" ] || [ -e "$CONTENTS/Helpers/gst-plugin-scanner" ] || [ -e "$CONTENTS/Frameworks/AirPlay" ]; then
    echo "错误：成品目录中存在已废弃的旧版 uxplay/GStreamer 组件，已中止打包。" >&2
    exit 1
  fi
  case "$(lipo -archs "$AIRPLAY_BINARY")" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "错误：AirPlay 组件非 Universal 架构 ($AIRPLAY_BINARY)" >&2; exit 1 ;;
  esac
  /usr/bin/codesign --force --sign "$SIGN_IDENTITY" "$SIGN_TIMESTAMP" "$@" "$AIRPLAY_BINARY"
  STAGED_ENTITLEMENTS="$(mktemp "$OUT_DIR/.airplay-entitlements.XXXXXX")"
  trap 'rm -f "$STAGED_ENTITLEMENTS"' EXIT
  printf '%s' "$ENTITLEMENTS_XML" > "$STAGED_ENTITLEMENTS"
  /usr/bin/codesign --force --sign "$SIGN_IDENTITY" "$SIGN_TIMESTAMP" --options runtime \
    --entitlements "$STAGED_ENTITLEMENTS" "$STAGE_DIR/XiaoyaLauncher.app"
  rm "$STAGED_ENTITLEMENTS"
  trap - EXIT
  /usr/bin/codesign --verify --deep --strict "$STAGE_DIR/XiaoyaLauncher.app"
fi

# 标准 macOS 拖放安装快捷方式：直接把 XiaoyaLauncher.app 拖入 Applications
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/安装与使用说明.txt" <<EOF
小芽学习桌面（XiaoyaLauncher v${VERSION} Build ${BUILD_NUM} · Universal 通用版）
================================================================

一、安装（免脚本，2 步完成）
1. 将本窗口中的「XiaoyaLauncher.app」拖入右侧「Applications」文件夹。
2. 在「应用程序」中双击打开 XiaoyaLauncher：
   - 若 macOS 提示“无法打开，因为来自身份不明的开发者”：
     右键点击 XiaoyaLauncher.app →「打开」，或在「系统设置 → 隐私与安全性」底部点击「仍要打开」。
   - 首次打开会自动弹出图形化引导窗口，直接设置 6 位家长 PIN 并选择「全屏学习模式」或「窗口模式」，无需运行任何终端脚本。

二、在线更新
- 在家长控制中心登录小芽家庭账号后，桌面会自动在后台检测新版本。
- 发现新版本时，顶栏控制中心与家长入口会出现小红点；由家长进入「系统管理 → 设备与安全 → 版本与在线更新」一键下载、校验并重启更新（自动保留旧版 XiaoyaLauncher.previous.app 以便回滚）。

三、退出与切换模式
- 全屏学习模式下，点击右上角控制中心 →「家长入口」→ 输入家长 PIN，即可切换全屏/窗口模式、修改家长 PIN 或退出学习模式。
$AIRPLAY_INSTALL_NOTE

四、高级多账户只读隔离（可选）
- 如需为儿童单独建立 macOS 标准账户并把策略锁定到 /Library，可从源码仓库使用 Ops/install-admin.sh、Ops/set-parent-pin.sh 与 Ops/uninstall-admin.sh。
EOF

echo "==> [5/5] 生成标准拖放 .dmg、在线更新 .zip 与发布清单"
DMG_PATH="$OUT_DIR/${PACKAGE_NAME}.dmg"
ZIP_PATH="$OUT_DIR/${PACKAGE_NAME}.zip"
MANIFEST_PATH="$OUT_DIR/launcher-release.json"
rm -f "$DMG_PATH" "$ZIP_PATH" "$MANIFEST_PATH"

hdiutil create \
  -volname "XiaoyaLauncher ${VERSION}" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

# 在线更新 ZIP 仅打包顶层 XiaoyaLauncher.app，供客户端解压验签并原地替换
ditto -c -k --sequesterRsrc --keepParent "$STAGE_DIR/XiaoyaLauncher.app" "$ZIP_PATH"

set -- node "$ROOT/Ops/release-sign.mjs" sign \
  --zip "$ZIP_PATH" \
  --version "$VERSION" \
  --build "$BUILD_NUM" \
  --min-macos "15.0" \
  --out "$MANIFEST_PATH"
if [ -n "$RELEASE_NOTES" ]; then
  set -- "$@" --notes "$RELEASE_NOTES"
fi
if [ -n "$SIGN_KEY_PATH" ]; then
  set -- "$@" --key "$SIGN_KEY_PATH"
fi
"$@"

(
  cd "$OUT_DIR"
  shasum -a 256 "${PACKAGE_NAME}.dmg" "${PACKAGE_NAME}.zip" "launcher-release.json" > SHA256SUMS.txt
)

echo ""
echo "🎉 标准拖放 DMG 与在线更新包构建完成："
ls -lh "$DMG_PATH" "$ZIP_PATH" "$MANIFEST_PATH"
echo ""
cat "$OUT_DIR/SHA256SUMS.txt"
