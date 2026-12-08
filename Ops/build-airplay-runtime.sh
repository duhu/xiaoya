#!/bin/sh
set -eu

# Build the lightweight, GStreamer-free universal XiaoyaAirPlayHelper binary.
# Output layout:
#   <out>/Helpers/XiaoyaAirPlayHelper   (Universal arm64 + x86_64, zero non-system dylibs)
#   <out>/Resources/AirPlay-Licenses/   (License texts & corresponding source notices)
#
# Usage: Ops/build-airplay-runtime.sh <new-output-dir> [download-cache-dir]
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?请指定新的 AirPlay 运行库输出目录}"
CACHE="${2:-$ROOT/build/airplay-downloads}"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
if [ -e "$OUT" ]; then
  echo "AirPlay 运行库输出路径已存在：$OUT" >&2
  exit 1
fi
for tool in cmake clang lipo make tar curl shasum; do
  command -v "$tool" >/dev/null
done

mkdir -p "$CACHE" "$(dirname "$OUT")"
CACHE="$(cd "$CACHE" && pwd)"
WORK="$(mktemp -d "$CACHE/work.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

fetch() {
  name="$1"
  checksum="$2"
  url="$3"
  if ! (cd "$CACHE" && printf '%s  %s\n' "$checksum" "$name" | shasum -a 256 -c - >/dev/null 2>&1); then
    echo "==> Downloading $name ..."
    curl --retry 3 --fail --silent --show-error --location "$url" -o "$WORK/$name"
    printf '%s  %s\n' "$checksum" "$name" | shasum -a 256 -c -
    mv "$WORK/$name" "$CACHE/$name"
  else
    echo "==> Using cached $name"
  fi
}

UXPLAY=1.73.7
PLIST=2.8.1
SSL=3.5.9
fetch "uxplay-$UXPLAY.tar.gz" 65feb8732de666a7161a9e562aa603a7f5fe0ebb890c2a30c5e1a9c85c76309f \
  "https://codeload.github.com/FDH2/UxPlay/tar.gz/refs/tags/v$UXPLAY"
fetch "libplist-$PLIST.tar.bz2" 2a1792e5820e1657c173735fde75baeebd6dd967d2ac47be1e3891ddc64ebefa \
  "https://github.com/libimobiledevice/libplist/releases/download/$PLIST/libplist-$PLIST.tar.bz2"
fetch "openssl-$SSL.tar.gz" 796831ec533bf41998eaaee9d632d921b8a69f57394fa4086ff01a941113d26d \
  "https://codeload.github.com/openssl/openssl/tar.gz/refs/tags/openssl-$SSL"

tar -xzf "$CACHE/uxplay-$UXPLAY.tar.gz"
tar -xjf "$CACHE/libplist-$PLIST.tar.bz2"
tar -xzf "$CACHE/openssl-$SSL.tar.gz"

SDK="$WORK/sdk"
mkdir -p "$SDK/lib" "$SDK/include"

JOBS="$(sysctl -n hw.logicalcpu)"
for arch in arm64 x86_64; do
  echo "==> Building libplist & OpenSSL libcrypto ($arch) ..."
  mkdir "plist-$arch" "ssl-$arch"
  (
    cd "plist-$arch"
    flags="-arch $arch -mmacosx-version-min=14.0"
    CC=clang CFLAGS="$flags -O2" LDFLAGS="$flags" \
      "../libplist-$PLIST/configure" --prefix="$PWD/install" \
      --without-cython --enable-static --disable-shared >/dev/null
    make -C libcnary -j "$JOBS" >/dev/null
    make -C src -j "$JOBS" >/dev/null
    make -C src install >/dev/null
  )
  (
    cd "ssl-$arch"
    "../openssl-openssl-$SSL/Configure" "darwin64-$arch-cc" \
      no-shared no-tests no-docs --prefix="$PWD/install" -mmacosx-version-min=14.0 >/dev/null
    make -j "$JOBS" build_libs >/dev/null
    make install_dev >/dev/null
  )
done

lipo -create -output "$SDK/lib/libplist-2.0.a" \
  "plist-arm64/install/lib/libplist-2.0.a" "plist-x86_64/install/lib/libplist-2.0.a"
ditto "libplist-$PLIST/include" "$SDK/include"

lipo -create -output "$SDK/lib/libcrypto.a" \
  "ssl-arm64/install/lib/libcrypto.a" "ssl-x86_64/install/lib/libcrypto.a"
ditto "ssl-arm64/install/include/openssl" "$SDK/include/openssl"

echo "==> Building Universal XiaoyaAirPlayHelper (zero GStreamer) ..."
cmake -S "$ROOT/Tools/XiaoyaAirPlayHelper" -B helper-build \
  -DCMAKE_BUILD_TYPE=Release \
  '-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64' \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DUXPLAY_SOURCE_DIR="$WORK/UxPlay-$UXPLAY" \
  -DLIBPLIST_STATIC="$SDK/lib/libplist-2.0.a" \
  -DLIBCRYPTO_STATIC="$SDK/lib/libcrypto.a" \
  -DSDK_INCLUDE_DIR="$SDK/include"
cmake --build helper-build --parallel "$JOBS"

mkdir -p Contents/Helpers Contents/Resources/AirPlay-Licenses
cp helper-build/XiaoyaAirPlayHelper Contents/Helpers/XiaoyaAirPlayHelper
chmod 755 Contents/Helpers/XiaoyaAirPlayHelper

licenses="Contents/Resources/AirPlay-Licenses"
cp "$ROOT/Ops/airplay-source-notices.txt" "$licenses/README.txt"
cp "UxPlay-$UXPLAY/LICENSE" "$licenses/UxPlay-GPL-3.0.txt"
cp "UxPlay-$UXPLAY/lib/llhttp/LICENSE-MIT" "$licenses/llhttp-MIT.txt"
cp "UxPlay-$UXPLAY/lib/playfair/LICENSE.md" "$licenses/playfair.md"
cp "libplist-$PLIST/COPYING.LESSER" "$licenses/libplist-LGPL.txt"
cp "libplist-$PLIST/COPYING" "$licenses/libplist-GPL.txt"
cp "openssl-openssl-$SSL/LICENSE.txt" "$licenses/OpenSSL-Apache-2.0.txt"
cp "$CACHE/uxplay-$UXPLAY.tar.gz" "$licenses/"
cp "$ROOT/Tools/XiaoyaAirPlayHelper/main.c" "$licenses/XiaoyaAirPlayHelper-main.c"
cp "$ROOT/Tools/XiaoyaAirPlayHelper/CMakeLists.txt" "$licenses/XiaoyaAirPlayHelper-CMakeLists.txt"

mv Contents "$OUT"
printf 'AirPlay 原生轻量运行库构建完成：%s\n' "$OUT"
ls -lh "$OUT/Helpers/XiaoyaAirPlayHelper"
lipo -archs "$OUT/Helpers/XiaoyaAirPlayHelper"
otool -L "$OUT/Helpers/XiaoyaAirPlayHelper"
