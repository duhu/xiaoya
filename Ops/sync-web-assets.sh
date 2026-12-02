#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="$ROOT/App/Resources/BundledWeb"

rm -rf "$TARGET"
mkdir -p "$TARGET/Launcher" "$TARGET/Apps"

cp -R "$ROOT/Web/launcher/." "$TARGET/Launcher/"
cp -R "$ROOT/Web/apps/." "$TARGET/Apps/"

echo "Synced Web assets -> $TARGET"
