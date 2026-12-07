cmake_minimum_required(VERSION 3.22.1)
project(lwjgl3_android C CXX ASM)

if(NOT DEFINED LWJGL_ROOT)
    message(FATAL_ERROR "LWJGL_ROOT must be defined")
endif()
if(NOT DEFINED LIBFFI_ROOT)
    message(FATAL_ERROR "LIBFFI_ROOT must be defined")
endif()

if(ANDROID_ABI STREQUAL "arm64-v8a")
    set(LWJGL_ARCH_DEF LWJGL_arm64)
    set(FFI_ARCH_DIR aarch64)
    set(FFI_ARCH_SRCS
        "${LIBFFI_ROOT}/src/aarch64/ffi.c"
        "${LIBFFI_ROOT}/src/aarch64/sysv.S"
    )
elseif(ANDROID_ABI STREQUAL "x86_64")
    set(LWJGL_ARCH_DEF LWJGL_x64)
    set(FFI_ARCH_DIR x86)
    set(FFI_ARCH_SRCS
        "${LIBFFI_ROOT}/src/x86/ffi64.c"
        "${LIBFFI_ROOT}/src/x86/unix64.S"
        "${LIBFFI_ROOT}/src/x86/ffiw64.c"
        "${LIBFFI_ROOT}/src/x86/win64.S"
    )
    add_compile_definitions(X86_64)
else()
    message(FATAL_ERROR "Unsupported ANDROID_ABI: ${ANDROID_ABI}")
endif()

set(CORE_INC
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/linux"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi/${FFI_ARCH_DIR}"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/dependencies/miniz"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/linux/liburing"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/linux/liburing/include"
)

add_compile_definitions(
    LWJGL_LINUX
    ${LWJGL_ARCH_DEF}
    NDEBUG
)

# 1. Static libffi
add_library(ffi_static STATIC
    "${LIBFFI_ROOT}/src/prep_cif.c"
    "${LIBFFI_ROOT}/src/types.c"
    "${LIBFFI_ROOT}/src/raw_api.c"
    "${LIBFFI_ROOT}/src/java_raw_api.c"
    "${LIBFFI_ROOT}/src/closures.c"
    "${LIBFFI_ROOT}/src/tramp.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/ffi_compat.c"
    ${FFI_ARCH_SRCS}
)
target_include_directories(ffi_static PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${LIBFFI_ROOT}/include"
    "${LIBFFI_ROOT}/src"
    "${LIBFFI_ROOT}/src/${FFI_ARCH_DIR}"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi/${FFI_ARCH_DIR}"
)
target_compile_definitions(ffi_static PRIVATE HAVE_CONFIG_H FFI_BUILDING)
target_compile_options(ffi_static PRIVATE -fPIC -Wno-deprecated-declarations)

# 2. liblwjgl.so (core + linux)
file(GLOB CORE_GEN_C "${LWJGL_ROOT}/modules/lwjgl/core/src/generated/c/*.c")
file(GLOB CORE_LINUX_GEN_C "${LWJGL_ROOT}/modules/lwjgl/core/src/generated/c/linux/*.c")
# Skip liburing & UIO generated C on Android (API 26 Bionic lacks process_vm_readv/preadv)
list(FILTER CORE_LINUX_GEN_C EXCLUDE REGEX "liburing|UIO")

add_library(lwjgl SHARED
    ${CORE_GEN_C}
    ${CORE_LINUX_GEN_C}
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/common_tools.c"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/org_lwjgl_system_MemoryUtil.c"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/org_lwjgl_system_SharedLibraryUtil.c"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/org_lwjgl_system_ThreadLocalUtil.c"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/org_lwjgl_system_Upcalls.c"
)
target_include_directories(lwjgl PRIVATE ${CORE_INC})
target_compile_definitions(lwjgl PRIVATE LWJGL_SHARED_LIBRARY)
target_compile_options(lwjgl PRIVATE -Wno-unused-parameter -Wno-pointer-sign)
target_link_libraries(lwjgl PRIVATE ffi_static dl m)

# 3. liblwjgl_stb.so
file(GLOB STB_GEN_C "${LWJGL_ROOT}/modules/lwjgl/stb/src/generated/c/*.c")
add_library(lwjgl_stb SHARED ${STB_GEN_C})
target_include_directories(lwjgl_stb PRIVATE
    ${CORE_INC}
    "${LWJGL_ROOT}/modules/lwjgl/stb/src/main/c"
)
target_compile_options(lwjgl_stb PRIVATE -Wno-unused-parameter -Wno-unused-function)
target_link_libraries(lwjgl_stb PRIVATE m)

# 4. liblwjgl_vma.so
file(GLOB VMA_GEN_CPP "${LWJGL_ROOT}/modules/lwjgl/vma/src/generated/c/*.cpp")
add_library(lwjgl_vma SHARED ${VMA_GEN_CPP})
target_include_directories(lwjgl_vma PRIVATE
    ${CORE_INC}
    "${LWJGL_ROOT}/modules/lwjgl/vma/src/main/c"
    "${LWJGL_ROOT}/modules/lwjgl/vulkan/src/main/c"
)
target_compile_options(lwjgl_vma PRIVATE -Wno-unused-parameter -Wno-nullability-completeness)
target_link_libraries(lwjgl_vma PRIVATE m)

# 5. liblwjgl_opengl.so
file(GLOB GL_GEN_C "${LWJGL_ROOT}/modules/lwjgl/opengl/src/generated/c/*.c")
list(FILTER GL_GEN_C EXCLUDE REGEX "WGL|CGL|GLX")
add_library(lwjgl_opengl SHARED ${GL_GEN_C})
target_include_directories(lwjgl_opengl PRIVATE
    ${CORE_INC}
    "${LWJGL_ROOT}/modules/lwjgl/opengl/src/main/c"
)
target_compile_options(lwjgl_opengl PRIVATE -Wno-unused-parameter)
target_link_libraries(lwjgl_opengl PRIVATE m)
