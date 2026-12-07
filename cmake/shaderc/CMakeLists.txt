cmake_minimum_required(VERSION 3.22)
project(mcl_shaderc C CXX)

set(SHADERC_ROOT "" CACHE PATH "Path to upstream google/shaderc source tree")
set(SHADERC_GLSLANG_DIR "" CACHE PATH "Path to glslang source tree")
set(SHADERC_SPIRV_TOOLS_DIR "" CACHE PATH "Path to SPIRV-Tools source tree")
set(SHADERC_SPIRV_HEADERS_DIR "" CACHE PATH "Path to SPIRV-Headers source tree")

if(NOT SHADERC_ROOT OR NOT EXISTS "${SHADERC_ROOT}/CMakeLists.txt")
    message(FATAL_ERROR "SHADERC_ROOT must point to a valid google/shaderc checkout")
endif()
if(NOT SHADERC_GLSLANG_DIR)
    set(SHADERC_GLSLANG_DIR "${SHADERC_ROOT}/third_party/glslang")
endif()
if(NOT SHADERC_SPIRV_TOOLS_DIR)
    set(SHADERC_SPIRV_TOOLS_DIR "${SHADERC_ROOT}/third_party/spirv-tools")
endif()
if(NOT SHADERC_SPIRV_HEADERS_DIR)
    set(SHADERC_SPIRV_HEADERS_DIR "${SHADERC_ROOT}/third_party/spirv-headers")
endif()

set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Trim upstream shaderc / glslang / SPIRV-Tools to libraries only
set(SHADERC_SKIP_TESTS ON CACHE BOOL "" FORCE)
set(SHADERC_SKIP_EXAMPLES ON CACHE BOOL "" FORCE)
set(SHADERC_SKIP_COPYRIGHT_CHECK ON CACHE BOOL "" FORCE)
set(SHADERC_SKIP_EXECUTABLES ON CACHE BOOL "" FORCE)
set(SHADERC_SKIP_INSTALL ON CACHE BOOL "" FORCE)
set(SHADERC_ENABLE_WGSL_OUTPUT OFF CACHE BOOL "" FORCE)
set(ENABLE_CTEST OFF CACHE BOOL "" FORCE)
set(BUILD_TESTING OFF CACHE BOOL "" FORCE)

# Add third-party deps before shaderc to avoid shaderc v2026.5 setting
# GLSLANG_ENABLE_INSTALL to the non-boolean genex "$<NOT:ON>"
set(SPIRV_HEADERS_SKIP_EXAMPLES ON CACHE BOOL "" FORCE)
set(SPIRV_HEADERS_SKIP_INSTALL ON CACHE BOOL "" FORCE)
add_subdirectory("${SHADERC_SPIRV_HEADERS_DIR}" spirv-headers EXCLUDE_FROM_ALL)
# Prevent shaderc/third_party/CMakeLists.txt from adding SPIRV-Headers a second time
set(SHADERC_SPIRV_HEADERS_DIR "${CMAKE_BINARY_DIR}/__spirv_headers_already_added__" CACHE STRING "" FORCE)

set(SKIP_SPIRV_TOOLS_INSTALL ON CACHE BOOL "" FORCE)
set(SPIRV_SKIP_EXECUTABLES ON CACHE BOOL "" FORCE)
set(SPIRV_SKIP_TESTS ON CACHE BOOL "" FORCE)
set(SPIRV_WERROR OFF CACHE BOOL "" FORCE)
add_subdirectory("${SHADERC_SPIRV_TOOLS_DIR}" spirv-tools EXCLUDE_FROM_ALL)

set(GLSLANG_ENABLE_INSTALL OFF CACHE BOOL "" FORCE)
set(GLSLANG_TESTS OFF CACHE BOOL "" FORCE)
set(ENABLE_GLSLANG_BINARIES OFF CACHE BOOL "" FORCE)
set(ENABLE_OPT ON CACHE BOOL "" FORCE)
set(ENABLE_HLSL ON CACHE BOOL "" FORCE)
set(ALLOW_EXTERNAL_SPIRV_TOOLS ON CACHE BOOL "" FORCE)
add_subdirectory("${SHADERC_GLSLANG_DIR}" glslang EXCLUDE_FROM_ALL)

add_subdirectory("${SHADERC_ROOT}" shaderc_upstream EXCLUDE_FROM_ALL)
# Ensure shaderc_* C API symbols are marked visibility("default") in the static archive
target_compile_definitions(shaderc PRIVATE SHADERC_SHAREDLIB SHADERC_IMPLEMENTATION)

# Produce libshaderc.so exporting shaderc C API + SPIRV-Tools C API + LWJGL SPV optional stubs
add_library(mcl_shaderc SHARED
    "${CMAKE_CURRENT_SOURCE_DIR}/shaderc_compat.c"
)
set_target_properties(mcl_shaderc PROPERTIES
    OUTPUT_NAME "shaderc"
    C_VISIBILITY_PRESET default
    CXX_VISIBILITY_PRESET hidden
)

target_link_options(mcl_shaderc PRIVATE
    -Wl,-soname,libshaderc.so
    -Wl,--gc-sections
    -Wl,--whole-archive
    $<TARGET_FILE:shaderc>
    $<TARGET_FILE:SPIRV-Tools-static>
    $<TARGET_FILE:SPIRV-Tools-opt>
    -Wl,--no-whole-archive
)

# Link targets normally as well so CMake tracks build order and transitive deps (glslang, SPIRV, etc.)
target_link_libraries(mcl_shaderc PRIVATE
    shaderc
    SPIRV-Tools-static
    SPIRV-Tools-opt
    m
    dl
)
