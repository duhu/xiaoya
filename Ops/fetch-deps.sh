#!/bin/sh
set -eu

# 下载固定版本的 GRDB.swift Release 源码包（仅几 MB，避免 SwiftPM 拉取 300MB+ 完整 Git 历史）。
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="v7.12.1"
EXPECTED_SHA256="99e9ca4cb3324364c02fef7f406f191321b46ae0222c81e9b05839203ec188ad"
URL="https://github.com/groue/GRDB.swift/archive/refs/tags/${VERSION}.tar.gz"
DEST="$ROOT/ThirdParty/GRDB.swift"
MARKER="$DEST/.xiaoya-version"

if [ -f "$MARKER" ] && [ "$(cat "$MARKER")" = "$VERSION" ] && [ -f "$DEST/Package.swift" ]; then
  echo "GRDB.swift $VERSION already prepared at $DEST"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Downloading GRDB.swift ${VERSION} tarball..."
curl -fL --progress-bar "$URL" -o "$TMP_DIR/grdb.tar.gz"

SHA="$(shasum -a 256 "$TMP_DIR/grdb.tar.gz" | awk '{print $1}')"
echo "Downloaded $(du -h "$TMP_DIR/grdb.tar.gz" | awk '{print $1}') (sha256: $SHA)"
if [ "$SHA" != "$EXPECTED_SHA256" ]; then
  echo "ERROR: SHA-256 mismatch! expected $EXPECTED_SHA256, got $SHA" >&2
  exit 1
fi

mkdir -p "$ROOT/ThirdParty"
rm -rf "$DEST"
mkdir -p "$DEST"
tar -xzf "$TMP_DIR/grdb.tar.gz" --strip-components=1 -C "$DEST"
printf "%s\n" "$VERSION" > "$MARKER"
echo "Extracted GRDB.swift ${VERSION} -> $DEST"
