#!/usr/bin/env bash
# Slims a freshly built Android OpenJDK 25 JRE (arm64 or x86_64) into ModernCraftLauncher's
# split asset format: universal.tar.xz + bin-<arch>.tar.xz + version
set -euo pipefail

if [[ $# -lt 4 ]]; then
  echo "Usage: $0 <jre25-arch.tar.xz> <jmods-dir> <out-dir> <arch: arm64|x86_64> [slim-suffix]" >&2
  exit 1
fi

JRE_TAR="$1"
JMODS_DIR="$2"
OUT_DIR="$3"
ARCH_NAME="$4"
SLIM_SUFFIX="${5:-slim3}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/orig" "$WORK/bin-out" "$WORK/universal-out" "$OUT_DIR"
tar -xf "$JRE_TAR" -C "$WORK/orig"

# Handle optional single top-level directory inside tar
ORIG_ROOT="$WORK/orig"
if [[ ! -f "$ORIG_ROOT/release" ]]; then
  SUB="$(find "$ORIG_ROOT" -maxdepth 2 -name release -printf '%h\n' | head -n 1)"
  if [[ -n "$SUB" ]]; then
    ORIG_ROOT="$SUB"
  fi
fi

JAVA_VER="$(grep -oP '^JAVA_VERSION="\K[^"]+' "$ORIG_ROOT/release" | head -n 1)"
JAVA_VER="${JAVA_VER:-25.0.0}"
echo "[jre25] Arch=$ARCH_NAME Source JAVA_VERSION=$JAVA_VER"

MODULES="java.base,java.compiler,java.datatransfer,java.xml,java.prefs,java.desktop,java.instrument,java.logging,java.management,java.security.sasl,java.naming,java.rmi,java.management.rmi,java.net.http,java.scripting,java.security.jgss,java.transaction.xa,java.sql,java.sql.rowset,java.xml.crypto,java.se,jdk.charsets,jdk.crypto.ec,jdk.dynalink,jdk.management,jdk.naming.dns,jdk.net,jdk.nio.mapmode,jdk.security.auth,jdk.unsupported,jdk.zipfs"

echo "[jre25] Running jlink to generate slimmed lib/modules ..."
jlink \
  --module-path "$JMODS_DIR" \
  --add-modules "$MODULES" \
  --strip-debug \
  --no-man-pages \
  --no-header-files \
  --compress=zip-0 \
  --output "$WORK/linked"

# Build universal-out (conf + platform-independent lib + slimmed lib/modules)
cp -a "$ORIG_ROOT/conf" "$WORK/universal-out/"
mkdir -p "$WORK/universal-out/lib"
for item in "$ORIG_ROOT/lib/"*; do
  base="$(basename "$item")"
  case "$base" in
    *.so|server|jexec|jspawnhelper|modules|ct.sym|fonts|jfr|jrt-fs.jar|src.zip) continue ;;
    *) cp -a "$item" "$WORK/universal-out/lib/" ;;
  esac
done
cp -f "$WORK/linked/lib/modules" "$WORK/universal-out/lib/modules"

# Build bin-out (bin + needed .so + lib/server + jexec + release)
cp -a "$ORIG_ROOT/bin" "$WORK/bin-out/"
cp -f "$ORIG_ROOT/release" "$WORK/bin-out/release"
mkdir -p "$WORK/bin-out/lib/server"
if [[ -f "$ORIG_ROOT/lib/jexec" ]]; then
  cp -a "$ORIG_ROOT/lib/jexec" "$WORK/bin-out/lib/"
fi
if [[ -f "$ORIG_ROOT/lib/jspawnhelper" ]]; then
  cp -a "$ORIG_ROOT/lib/jspawnhelper" "$WORK/bin-out/lib/"
fi
cp -a "$ORIG_ROOT/lib/server/"* "$WORK/bin-out/lib/server/"

KEEP_SOS=(
  libawt.so
  libawt_headless.so
  libextnet.so
  libfontmanager.so
  libinstrument.so
  libj2gss.so
  libjaas.so
  libjava.so
  libjavajpeg.so
  libjawt.so
  libjimage.so
  libjli.so
  libjsig.so
  liblcms.so
  libmanagement.so
  libmanagement_agent.so
  libmanagement_ext.so
  libmlib_image.so
  libnet.so
  libnio.so
  libprefs.so
  librmi.so
  libsyslookup.so
  libverify.so
  libzip.so
)
for so in "${KEEP_SOS[@]}"; do
  if [[ -f "$ORIG_ROOT/lib/$so" ]]; then
    cp -a "$ORIG_ROOT/lib/$so" "$WORK/bin-out/lib/"
  fi
done

# Pack single-stream xz -9e (64 MiB dict) for maximum LZMA2 deduplication across lib/modules (~13 MB)
echo "[jre25] Packing universal.tar.xz and bin-${ARCH_NAME}.tar.xz with xz -9e ..."
tar -C "$WORK/universal-out" -cf - . | xz -9e > "$OUT_DIR/universal.tar.xz"
tar -C "$WORK/bin-out" -cf - . | xz -9e > "$OUT_DIR/bin-${ARCH_NAME}.tar.xz"
printf '%s' "${JAVA_VER}-${SLIM_SUFFIX}" > "$OUT_DIR/version"

ls -lh "$OUT_DIR"
