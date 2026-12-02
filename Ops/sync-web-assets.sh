#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="$ROOT/App/Resources/BundledWeb"
case "${1:-}" in
  ""|--from-web-build)
    if [ ! -f "$ROOT/Web/dist/Launcher/index.html" ]; then
      npm --prefix "$ROOT/Web" run build
    fi
    LAUNCHER="$ROOT/Web/dist/Launcher"
    APPS="$ROOT/Web/dist/Apps"
    ;;
  --from-source)
    LAUNCHER="$ROOT/Web/launcher"
    APPS="$ROOT/Web/apps"
    ;;
  *)
    echo "用法：$0 [--from-web-build | --from-source]" >&2
    exit 2
    ;;
esac

if [ ! -f "$LAUNCHER/index.html" ] || [ ! -d "$APPS" ]; then
  echo "错误：Web 资源不存在，请先检查源码或执行 npm run build --prefix Web。" >&2
  exit 1
fi
STAGING="$(mktemp -d "$ROOT/App/Resources/.BundledWeb.XXXXXX")"
cleanup() {
  if [ ! -e "$TARGET" ] && [ -d "$STAGING/previous" ]; then
    mv "$STAGING/previous" "$TARGET" || return
  fi
  rm -rf "$STAGING"
}
trap cleanup EXIT
mkdir -p "$STAGING/next/Launcher" "$STAGING/next/Apps"
cp -R "$LAUNCHER/." "$STAGING/next/Launcher/"
cp -R "$APPS/." "$STAGING/next/Apps/"

if [ -d "$TARGET" ]; then
  mv "$TARGET" "$STAGING/previous"
fi
mv "$STAGING/next" "$TARGET"

echo "Synced Web assets -> $TARGET"
