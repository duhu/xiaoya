#!/bin/sh
set -eu

PORT="${1:-19821}"

find_adb() {
  if command -v adb >/dev/null 2>&1; then
    command -v adb
    return 0
  fi
  for candidate in \
    /opt/homebrew/share/android-commandlinetools/platform-tools/adb \
    /opt/homebrew/bin/adb \
    /usr/local/bin/adb \
    "$HOME/Library/Android/sdk/platform-tools/adb"; do
    if [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

ADB="$(find_adb || true)"
if [ -z "$ADB" ]; then
  echo "未找到 adb。请先安装 Android Platform Tools（例如 brew install --cask android-platform-tools）。" >&2
  exit 1
fi

DEVICE_LINE="$("$ADB" devices | awk 'NR>1 && NF>=2 { print; exit }')"
if [ -z "$DEVICE_LINE" ]; then
  echo "未检测到已开启 USB 调试的 Android 手机。" >&2
  echo "请在手机上：" >&2
  echo "  1. 下拉通知栏把 USB 用途改为「传输文件 / MTP」" >&2
  echo "  2. 确认「开发者选项 → USB 调试」已开启" >&2
  echo "  3. 若弹出「允许 USB 调试吗？」，点击允许后重跑本脚本" >&2
  exit 2
fi

STATE="$(printf '%s\n' "$DEVICE_LINE" | awk '{print $2}')"
SERIAL="$(printf '%s\n' "$DEVICE_LINE" | awk '{print $1}')"
if [ "$STATE" = "unauthorized" ]; then
  echo "已检测到设备 ($SERIAL)，但尚未授权 USB 调试。请在手机屏幕点击「允许」后重试。" >&2
  exit 3
fi

MODEL="$("$ADB" -s "$SERIAL" shell getprop ro.product.model 2>/dev/null | tr -d '\r' || true)"
echo "已连接 Android 设备：${MODEL:-$SERIAL} ($SERIAL)"

"$ADB" -s "$SERIAL" reverse "tcp:${PORT}" "tcp:${PORT}"
echo "已建立 USB 端口映射：手机 127.0.0.1:${PORT} -> Mac 127.0.0.1:${PORT}"

ENCODED_MODEL="$(python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1]))' "${MODEL:-Android}" 2>/dev/null || printf '%s' "${MODEL:-Android}")"
URL="http://127.0.0.1:${PORT}/desk?device=${ENCODED_MODEL}&t=$(date +%s)"
if "$ADB" -s "$SERIAL" shell pm path com.android.chrome >/dev/null 2>&1; then
  "$ADB" -s "$SERIAL" shell "am start -n com.android.chrome/com.google.android.apps.chrome.Main -a android.intent.action.VIEW -d '${URL}' --es com.android.browser.application_id cn.pang.xiaoya.deskcam" >/dev/null
else
  "$ADB" -s "$SERIAL" shell "am start -a android.intent.action.VIEW -d '${URL}'" >/dev/null
fi
echo "已在手机 Chrome 打开高拍机位页面：${URL}（无需扫码）"
WAKE="$("$ADB" -s "$SERIAL" shell "dumpsys power | grep -m1 mWakefulness=" 2>/dev/null | tr -d '\r' || true)"
case "$WAKE" in
  *Awake*) ;;
  *) echo "注意：检测到手机当前息屏/锁屏，请解锁手机屏幕后即可自动进入 USB 高拍取景。" ;;
esac
echo "提示：请确认 Mac 上「试卷拍切工作台 (XiaoyaExamCrop)」已打开；连接成功后可在 Mac 直接按空格键远程触发手机高清拍照。"
