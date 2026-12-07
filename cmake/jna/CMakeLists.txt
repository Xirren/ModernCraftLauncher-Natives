cmake_minimum_required(VERSION 3.22.1)
project(jna_android C ASM)

if(NOT DEFINED JNA_ROOT)
    message(FATAL_ERROR "JNA_ROOT must be defined")
endif()
if(NOT DEFINED LIBFFI_ROOT)
    message(FATAL_ERROR "LIBFFI_ROOT must be defined")
endif()
if(NOT DEFINED LWJGL_ROOT)
    message(FATAL_ERROR "LWJGL_ROOT must be defined")
endif()
if(NOT DEFINED JNA_HEADERS_DIR)
    message(FATAL_ERROR "JNA_HEADERS_DIR must be defined")
endif()
if(NOT DEFINED JNA_JNI_VERSION)
    message(FATAL_ERROR "JNA_JNI_VERSION must be defined")
endif()
if(NOT DEFINED JNA_CHECKSUM)
    message(FATAL_ERROR "JNA_CHECKSUM must be defined")
endif()

if(ANDROID_ABI STREQUAL "arm64-v8a")
    set(FFI_ARCH_DIR aarch64)
    set(FFI_ARCH_SRCS
        "${LIBFFI_ROOT}/src/aarch64/ffi.c"
        "${LIBFFI_ROOT}/src/aarch64/sysv.S"
    )
elseif(ANDROID_ABI STREQUAL "x86_64")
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

# Static libffi
add_library(jna_ffi_static STATIC
    "${LIBFFI_ROOT}/src/prep_cif.c"
    "${LIBFFI_ROOT}/src/types.c"
    "${LIBFFI_ROOT}/src/raw_api.c"
    "${LIBFFI_ROOT}/src/java_raw_api.c"
    "${LIBFFI_ROOT}/src/closures.c"
    "${LIBFFI_ROOT}/src/tramp.c"
    ${FFI_ARCH_SRCS}
)
target_include_directories(jna_ffi_static PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/../lwjgl"
    "${LIBFFI_ROOT}/include"
    "${LIBFFI_ROOT}/src"
    "${LIBFFI_ROOT}/src/${FFI_ARCH_DIR}"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi/${FFI_ARCH_DIR}"
)
target_compile_definitions(jna_ffi_static PRIVATE HAVE_CONFIG_H FFI_BUILDING)
target_compile_options(jna_ffi_static PRIVATE -fPIC -Wno-deprecated-declarations)

add_library(jnidispatch SHARED
    "${JNA_ROOT}/native/dispatch.c"
    "${JNA_ROOT}/native/callback.c"
)
target_include_directories(jnidispatch PRIVATE
    "${JNA_ROOT}/native"
    "${JNA_HEADERS_DIR}"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi"
    "${LWJGL_ROOT}/modules/lwjgl/core/src/main/c/libffi/${FFI_ARCH_DIR}"
)
target_compile_definitions(jnidispatch PRIVATE
    NO_JAWT
    HAVE_PROTECTION
    FFI_STATIC_BUILD
    FFI_MMAP_EXEC_WRIT=1
    FFI_MMAP_EXEC_SELINUX=0
    _REENTRANT
    "JNA_JNI_VERSION=\"${JNA_JNI_VERSION}\""
    "CHECKSUM=\"${JNA_CHECKSUM}\""
)
target_compile_options(jnidispatch PRIVATE
    -fPIC
    -Wno-unused-parameter
    -Wno-pointer-sign
    -Wno-deprecated-declarations
)
target_link_libraries(jnidispatch PRIVATE jna_ffi_static dl m)
