#!/bin/sh
set -eu

# Build the universal UxPlay runtime without installing any system frameworks.
# Usage: Ops/build-airplay-runtime.sh <new-output-dir> [download-cache-dir]
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?请指定新的 AirPlay 运行库输出目录}"
CACHE="${2:-$ROOT/build/airplay-downloads}"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
if [ -e "$OUT" ]; then
  echo "AirPlay 运行库输出路径已存在：$OUT" >&2
  exit 1
fi
for tool in cmake pkg-config python3; do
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
    curl --retry 3 --fail --silent --show-error --location "$url" -o "$WORK/$name"
    printf '%s  %s\n' "$checksum" "$name" | shasum -a 256 -c -
    mv "$WORK/$name" "$CACHE/$name"
  fi
}

GST=1.28.9
UXPLAY=1.73.7
PLIST=2.8.1
SSL=3.5.9
gst_url="https://gstreamer.freedesktop.org/data/pkg/osx/$GST"
gst_runtime="gstreamer-1.0-$GST-universal.pkg"
gst_devel="gstreamer-1.0-devel-$GST-universal.pkg"
fetch "$gst_runtime" 05d27c8e9b4374bbcf1788cf1604bb4b1a4bdcbdc13bc37b67d3a225c8aa86a6 "$gst_url/$gst_runtime"
fetch "$gst_devel" 54e27ccc9af096f7f12cff32b6111b7f1b867d968cb8888e80719ad46a97c777 "$gst_url/$gst_devel"
fetch "uxplay-$UXPLAY.tar.gz" 65feb8732de666a7161a9e562aa603a7f5fe0ebb890c2a30c5e1a9c85c76309f \
  "https://codeload.github.com/FDH2/UxPlay/tar.gz/refs/tags/v$UXPLAY"
fetch "libplist-$PLIST.tar.bz2" 2a1792e5820e1657c173735fde75baeebd6dd967d2ac47be1e3891ddc64ebefa \
  "https://github.com/libimobiledevice/libplist/releases/download/$PLIST/libplist-$PLIST.tar.bz2"
fetch "openssl-$SSL.tar.gz" 796831ec533bf41998eaaee9d632d921b8a69f57394fa4086ff01a941113d26d \
  "https://codeload.github.com/openssl/openssl/tar.gz/refs/tags/openssl-$SSL"

pkgutil --expand-full "$CACHE/$gst_runtime" runtime
pkgutil --expand-full "$CACHE/$gst_devel" devel
tar -xzf "$CACHE/uxplay-$UXPLAY.tar.gz"
tar -xjf "$CACHE/libplist-$PLIST.tar.bz2"
tar -xzf "$CACHE/openssl-$SSL.tar.gz"

SDK="$WORK/sdk"
mkdir -p "$SDK/lib"
for component in base-system-1.0 gstreamer-1.0-core; do
  payload="devel/$component-devel-$GST-universal.pkg/Payload"
  ditto "$payload/include" "$SDK/include"
  ditto "$payload/lib/pkgconfig" "$SDK/lib/pkgconfig"
done
ditto "devel/base-system-1.0-devel-$GST-universal.pkg/Payload/lib/glib-2.0/include" "$SDK/lib/glib-2.0/include"
for library in runtime/*/Payload/lib/*.dylib; do
  ln -sfn "$WORK/$library" "$SDK/lib/${library##*/}"
done

JOBS="$(sysctl -n hw.logicalcpu)"
for arch in arm64 x86_64; do
  mkdir "plist-$arch" "ssl-$arch"
  (
    cd "plist-$arch"
    flags="-arch $arch -mmacosx-version-min=15.0"
    CC=clang CFLAGS="$flags -O2" LDFLAGS="$flags" \
      "../libplist-$PLIST/configure" --prefix="$PWD/install" \
      --without-cython --enable-shared --disable-static
    make -C libcnary -j "$JOBS"
    make -C src -j "$JOBS"
    make -C src install
  )
  (
    cd "ssl-$arch"
    "../openssl-openssl-$SSL/Configure" "darwin64-$arch-cc" \
      no-shared no-tests no-docs --prefix="$PWD/install" -mmacosx-version-min=15.0
    make -j "$JOBS" build_libs
    make install_dev
  )
done

plist_dylib="$(find plist-arm64/install/lib -type f -name 'libplist-2.0.*.dylib')"
plist_dylib="${plist_dylib##*/}"
lipo -create -output "$SDK/lib/$plist_dylib" \
  "plist-arm64/install/lib/$plist_dylib" "plist-x86_64/install/lib/$plist_dylib"
install_name_tool -id "@rpath/$plist_dylib" "$SDK/lib/$plist_dylib"
ditto "libplist-$PLIST/include" "$SDK/include"
sed '1s|.*|prefix=${pcfiledir}/../..|' plist-arm64/install/lib/pkgconfig/libplist-2.0.pc > "$SDK/lib/pkgconfig/libplist-2.0.pc"

lipo -create -output "$SDK/lib/libcrypto.a" ssl-arm64/install/lib/libcrypto.a ssl-x86_64/install/lib/libcrypto.a
ditto ssl-arm64/install/include/openssl "$SDK/include/openssl"
for pc in openssl libssl libcrypto; do
  sed '1s|.*|prefix=${pcfiledir}/../..|' "ssl-arm64/install/lib/pkgconfig/$pc.pc" > "$SDK/lib/pkgconfig/$pc.pc"
done

# UxPlay's CMake adds system directories to PKG_CONFIG_PATH on macOS.
cat > pkg-config-airplay <<'EOF'
#!/bin/sh
unset PKG_CONFIG_PATH
exec pkg-config "$@"
EOF
chmod +x pkg-config-airplay
export PKG_CONFIG_LIBDIR="$SDK/lib/pkgconfig"

cmake -S "UxPlay-$UXPLAY" -B uxplay-build \
  -DCMAKE_BUILD_TYPE=Release '-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64' \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DNO_MARCH_NATIVE=ON \
  -DCMAKE_EXE_LINKER_FLAGS=-Wl,-headerpad_max_install_names \
  -DPKG_CONFIG_EXECUTABLE="$WORK/pkg-config-airplay" \
  -DLIBPLIST="$SDK/lib/$plist_dylib" -DLIBCRYPTO="$SDK/lib/libcrypto.a"
cmake --build uxplay-build --parallel "$JOBS"

python3 "$ROOT/Ops/assemble-airplay-runtime.py" uxplay-build/uxplay runtime "$SDK/lib/$plist_dylib" Contents
licenses="Contents/Resources/AirPlay-Licenses"
mkdir -p "$licenses"
cp "$ROOT/Ops/airplay-source-notices.txt" "$licenses/README.txt"
cp "UxPlay-$UXPLAY/LICENSE" "$licenses/UxPlay-GPL-3.0.txt"
cp "UxPlay-$UXPLAY/lib/llhttp/LICENSE-MIT" "$licenses/llhttp-MIT.txt"
cp "UxPlay-$UXPLAY/lib/playfair/LICENSE.md" "$licenses/playfair.md"
cp "libplist-$PLIST/COPYING.LESSER" "$licenses/libplist-LGPL.txt"
cp "libplist-$PLIST/COPYING" "$licenses/libplist-GPL.txt"
cp "openssl-openssl-$SSL/LICENSE.txt" "$licenses/OpenSSL-Apache-2.0.txt"
cp runtime/Resources/license.txt "$licenses/GStreamer.txt"
cp "$CACHE/uxplay-$UXPLAY.tar.gz" "$licenses/"
mv Contents "$OUT"
printf 'AirPlay 运行库：%s\n' "$OUT"
