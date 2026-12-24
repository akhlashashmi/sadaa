cmake_minimum_required(VERSION 3.18.1)

project(local_echo_whisper LANGUAGES C CXX ASM)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_C_STANDARD 11)

set(WHISPER_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../native/third_party/whisper.cpp")

# Minimal, deterministic CPU-only static build for Android AAB size budget (<25MB).
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(WHISPER_CURL OFF CACHE BOOL "" FORCE)
set(WHISPER_SDL2 OFF CACHE BOOL "" FORCE)
set(WHISPER_COREML OFF CACHE BOOL "" FORCE)
set(WHISPER_OPENVINO OFF CACHE BOOL "" FORCE)
set(WHISPER_VITISAI OFF CACHE BOOL "" FORCE)

set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_LLAMAFILE OFF CACHE BOOL "" FORCE)
set(GGML_CUDA OFF CACHE BOOL "" FORCE)
set(GGML_VULKAN OFF CACHE BOOL "" FORCE)
set(GGML_METAL OFF CACHE BOOL "" FORCE)
set(GGML_BLAS OFF CACHE BOOL "" FORCE)
set(GGML_BACKEND_DL OFF CACHE BOOL "" FORCE)
set(GGML_CPU_KLEIDIAI OFF CACHE BOOL "" FORCE)
set(GGML_CCACHE OFF CACHE BOOL "" FORCE)
set(GGML_ALL_WARNINGS OFF CACHE BOOL "" FORCE)
set(WHISPER_ALL_WARNINGS OFF CACHE BOOL "" FORCE)

add_subdirectory("${WHISPER_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/whisper_build" EXCLUDE_FROM_ALL)

add_library(
    whisper_jni
    SHARED
    whisper_jni_bridge.cpp
)

target_include_directories(
    whisper_jni
    PRIVATE
    "${WHISPER_DIR}/include"
    "${WHISPER_DIR}/ggml/include"
)

target_compile_options(
    whisper_jni
    PRIVATE
    -O3
    -DNDEBUG
    -fvisibility=hidden
    -fvisibility-inlines-hidden
    -ffunction-sections
    -fdata-sections
)

if (ANDROID_ABI STREQUAL "arm64-v8a")
    # ARMv8.2 baseline with NEON/FP16 optimizations compatible with modern arm64-v8a SoCs.
    target_compile_options(whisper_jni PRIVATE -march=armv8-a)
elseif (ANDROID_ABI STREQUAL "armeabi-v7a")
    target_compile_options(whisper_jni PRIVATE -mfpu=neon-vfpv4)
endif()

target_link_options(
    whisper_jni
    PRIVATE
    -Wl,--gc-sections
    -Wl,--exclude-libs,ALL
)

find_library(LOG_LIB log)
find_library(ANDROID_LIB android)

target_link_libraries(
    whisper_jni
    PRIVATE
    whisper
    ${LOG_LIB}
    ${ANDROID_LIB}
)
