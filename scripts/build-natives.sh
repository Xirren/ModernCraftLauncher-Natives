#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OVERRIDE_ABI="${ANDROID_ABI:-}"
source "$REPO_ROOT/versions.env"
if [[ -n "$OVERRIDE_ABI" ]]; then
  ANDROID_ABI="$OVERRIDE_ABI"
fi

API_LEVEL="${ANDROID_PLATFORM#android-}"
case "$ANDROID_ABI" in
  arm64-v8a) TARGET_TRIPLE="aarch64-linux-android${API_LEVEL}" ;;
  x86_64)    TARGET_TRIPLE="x86_64-linux-android${API_LEVEL}" ;;
  *) echo "ERROR: Unsupported ANDROID_ABI=$ANDROID_ABI" >&2; exit 1 ;;
esac

WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
SRC_DIR="$WORK_DIR/src"
BUILD_DIR="$WORK_DIR/build/$ANDROID_ABI"
DIST_DIR="${DIST_DIR:-$REPO_ROOT/dist/$ANDROID_ABI}"
JOBS="${JOBS:-$(nproc)}"

SDK_DIR="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
if [[ -z "$SDK_DIR" ]]; then
  echo "ERROR: ANDROID_SDK_ROOT or ANDROID_HOME must be set" >&2
  exit 1
fi

NDK_DIR="$SDK_DIR/ndk/$NDK_VERSION"
CMAKE_BIN="$SDK_DIR/cmake/$CMAKE_VERSION/bin/cmake"
NINJA_BIN="$SDK_DIR/cmake/$CMAKE_VERSION/bin/ninja"
TOOLCHAIN_FILE="$NDK_DIR/build/cmake/android.toolchain.cmake"
LLVM_BIN="$NDK_DIR/toolchains/llvm/prebuilt/linux-x86_64/bin"
STRIP_BIN="$LLVM_BIN/llvm-strip"
READELF_BIN="$LLVM_BIN/llvm-readelf"
CLANG_BIN="$LLVM_BIN/${TARGET_TRIPLE}-clang"
CLANGXX_BIN="$LLVM_BIN/${TARGET_TRIPLE}-clang++"
NDK_BUILD="$NDK_DIR/ndk-build"

JNILIBS_OUT="$DIST_DIR/jniLibs/$ANDROID_ABI"
JNA_OUT="$DIST_DIR/assets/runtime/jna/$JNA_REF/natives/$ANDROID_ABI"
mkdir -p "$SRC_DIR" "$BUILD_DIR" "$JNILIBS_OUT" "$JNA_OUT"

ensure_repo() {
  local name="$1" url="$2" ref="$3"
  local dest="$SRC_DIR/$name"
  if [[ ! -d "$dest" ]]; then
    echo "[src] Cloning $name ($ref) from $url ..." >&2
    if ! git clone --depth 1 --branch "$ref" "$url" "$dest" >&2 2>&1; then
      rm -rf "$dest"
      git clone "$url" "$dest" >&2
      git -C "$dest" checkout "$ref" >&2
    fi
  fi
  echo "$dest"
}

cmake_build() {
  local name="$1" src="$2"
  shift 2
  local bdir="$BUILD_DIR/$name"
  mkdir -p "$bdir"
  echo "=== Configuring $name ==="
  "$CMAKE_BIN" -S "$src" -B "$bdir" -G Ninja \
    -DCMAKE_MAKE_PROGRAM="$NINJA_BIN" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
    -DANDROID_ABI="$ANDROID_ABI" \
    -DANDROID_PLATFORM="$ANDROID_PLATFORM" \
    -DCMAKE_BUILD_TYPE=MinSizeRel \
    "$@"
  echo "=== Building $name ==="
  "$CMAKE_BIN" --build "$bdir" -j "$JOBS"
}

install_so() {
  local src_so="$1" dst_dir="$2"
  local base
  base="$(basename "$src_so")"
  cp -f "$src_so" "$dst_dir/$base"
  "$STRIP_BIN" --strip-unneeded "$dst_dir/$base"
  echo "[ok] $base ($(stat -c%s "$dst_dir/$base") bytes)"
}

# 1. SDL3
SDL_SRC="$(ensure_repo SDL3 "$SDL3_REPO" "$SDL3_REF")"
cmake_build sdl3 "$SDL_SRC" \
  -DSDL_SHARED=ON \
  -DSDL_STATIC=OFF \
  -DSDL_TESTS=OFF \
  -DSDL_EXAMPLES=OFF \
  -DSDL_CAMERA=OFF \
  -DSDL_OPENGLES=OFF \
  -DSDL_VULKAN=ON
install_so "$BUILD_DIR/sdl3/libSDL3.so" "$JNILIBS_OUT"

# 2. FreeType
FT_SRC="$(ensure_repo freetype "$FREETYPE_REPO" "$FREETYPE_REF")"
cmake_build freetype "$FT_SRC" \
  -DBUILD_SHARED_LIBS=ON \
  -DFT_DISABLE_BROTLI=ON \
  -DFT_DISABLE_BZIP2=ON \
  -DFT_DISABLE_HARFBUZZ=ON \
  -DFT_DISABLE_PNG=ON \
  -DFT_DISABLE_ZLIB=OFF
install_so "$BUILD_DIR/freetype/libfreetype.so" "$JNILIBS_OUT"

# 3. OpenAL Soft
AL_SRC="$(ensure_repo openal-soft "$OPENAL_REPO" "$OPENAL_REF")"
cmake_build openal "$AL_SRC" \
  -DANDROID_STL=c++_shared \
  -DALSOFT_UTILS=OFF \
  -DALSOFT_EXAMPLES=OFF \
  -DALSOFT_INSTALL=OFF \
  -DALSOFT_BACKEND_OBOE=OFF \
  -DALSOFT_BACKEND_SDL2=OFF \
  -DALSOFT_BACKEND_SDL3=OFF
install_so "$BUILD_DIR/openal/libopenal.so" "$JNILIBS_OUT"

# 4. SPIRV-Cross
SPVC_SRC="$(ensure_repo SPIRV-Cross "$SPIRV_CROSS_REPO" "$SPIRV_CROSS_REF")"
cmake_build spvc "$SPVC_SRC" \
  -DANDROID_STL=c++_shared \
  -DSPIRV_CROSS_SHARED=ON \
  -DSPIRV_CROSS_STATIC=OFF \
  -DSPIRV_CROSS_CLI=OFF \
  -DSPIRV_CROSS_ENABLE_TESTS=OFF \
  -DSPIRV_CROSS_ENABLE_C_API=ON
install_so "$BUILD_DIR/spvc/libspirv-cross-c-shared.so" "$JNILIBS_OUT"

# 5. shaderc (NDK third_party/shaderc + shaderc_compat.c)
echo "=== Building shaderc (NDK third_party) ==="
SHADERC_BUILD="$BUILD_DIR/shaderc"
mkdir -p "$SHADERC_BUILD"
"$NDK_BUILD" \
  NDK_PROJECT_PATH="$SHADERC_BUILD" \
  APP_BUILD_SCRIPT="$NDK_DIR/sources/third_party/shaderc/Android.mk" \
  APP_STL=c++_static \
  APP_ABI="$ANDROID_ABI" \
  APP_PLATFORM="$ANDROID_PLATFORM" \
  APP_MODULES="shaderc shaderc_util glslang SPIRV HLSL OGLCompiler OSDependent SPIRV-Tools SPIRV-Tools-opt" \
  -j"$JOBS"

"$CLANG_BIN" -O2 -fPIC -c "$REPO_ROOT/cmake/shaderc/shaderc_compat.c" -o "$SHADERC_BUILD/shaderc_compat.o"
OBJ_DIR="$SHADERC_BUILD/obj/local/$ANDROID_ABI"
"$CLANGXX_BIN" -shared -Wl,-soname,libshaderc.so \
  -Wl,--whole-archive \
  "$OBJ_DIR/libshaderc.a" \
  "$OBJ_DIR/libSPIRV-Tools.a" \
  "$OBJ_DIR/libSPIRV-Tools-opt.a" \
  -Wl,--no-whole-archive \
  "$SHADERC_BUILD/shaderc_compat.o" \
  "$OBJ_DIR/libshaderc_util.a" \
  "$OBJ_DIR/libglslang.a" \
  "$OBJ_DIR/libSPIRV.a" \
  "$OBJ_DIR/libHLSL.a" \
  "$OBJ_DIR/libOGLCompiler.a" \
  "$OBJ_DIR/libOSDependent.a" \
  -static-libstdc++ -lm -ldl -Wl,--gc-sections \
  -o "$SHADERC_BUILD/libshaderc.so"
install_so "$SHADERC_BUILD/libshaderc.so" "$JNILIBS_OUT"

# 6. LWJGL 3.4.3
LWJGL_SRC="$(ensure_repo lwjgl3 "$LWJGL_REPO" "$LWJGL_REF")"
FFI_SRC="$(ensure_repo libffi "$LIBFFI_REPO" "$LIBFFI_REF")"
cmake_build lwjgl "$REPO_ROOT/cmake/lwjgl" \
  -DANDROID_STL=c++_shared \
  -DLWJGL_ROOT="$LWJGL_SRC" \
  -DLIBFFI_ROOT="$FFI_SRC"
for lib in liblwjgl.so liblwjgl_opengl.so liblwjgl_stb.so liblwjgl_vma.so; do
  install_so "$BUILD_DIR/lwjgl/$lib" "$JNILIBS_OUT"
done

# 7. JNA 5.19.1
JNA_SRC="$(ensure_repo jna "$JNA_REPO" "$JNA_REF")"
JNA_MAJOR="$(grep -oP 'name="jni\.major"\s+value="\K[^"]+' "$JNA_SRC/common.xml" | head -n 1)"
JNA_MINOR="$(grep -oP 'name="jni\.minor"\s+value="\K[^"]+' "$JNA_SRC/common.xml" | head -n 1)"
JNA_REV="$(grep -oP 'name="jni\.revision"\s+value="\K[^"]+' "$JNA_SRC/common.xml" | head -n 1)"
JNA_JNI_VERSION="${JNA_MAJOR}.${JNA_MINOR}.${JNA_REV}"
JNA_CHECKSUM="$(grep -oP 'name="jni\.md5"\s+value="\K[^"]+' "$JNA_SRC/common.xml" | head -n 1)"
echo "[jna] jni.version=$JNA_JNI_VERSION checksum=$JNA_CHECKSUM"

JNA_HEADERS_DIR="$BUILD_DIR/jna-headers"
JNA_CLASSES_DIR="$BUILD_DIR/jna-classes"
mkdir -p "$JNA_HEADERS_DIR" "$JNA_CLASSES_DIR"
find "$JNA_SRC/src/com/sun/jna" -name '*.java' -print0 | xargs -0 javac -encoding UTF-8 -sourcepath "$JNA_SRC/src" -d "$JNA_CLASSES_DIR" -h "$JNA_HEADERS_DIR"

cmake_build jna "$REPO_ROOT/cmake/jna" \
  -DJNA_ROOT="$JNA_SRC" \
  -DLIBFFI_ROOT="$FFI_SRC" \
  -DLWJGL_ROOT="$LWJGL_SRC" \
  -DJNA_HEADERS_DIR="$JNA_HEADERS_DIR" \
  -DJNA_JNI_VERSION="$JNA_JNI_VERSION" \
  -DJNA_CHECKSUM="$JNA_CHECKSUM"
install_so "$BUILD_DIR/jna/libjnidispatch.so" "$JNA_OUT"

echo "=== Verification ==="
(
  cd "$DIST_DIR"
  find jniLibs assets -name '*.so' | LC_ALL=C sort | while read -r rel; do
    needed="$("$READELF_BIN" -d "$rel" | grep NEEDED | sed -E 's/.*\[([^]]+)\].*/\1/' | paste -sd ',' -)"
    printf "  %-60s %8d bytes  NEEDED: %s\n" "$rel" "$(stat -c%s "$rel")" "$needed"
  done
  find jniLibs assets -name '*.so' | LC_ALL=C sort | xargs sha256sum > SHA256SUMS.txt
)
echo "Done: $DIST_DIR"
