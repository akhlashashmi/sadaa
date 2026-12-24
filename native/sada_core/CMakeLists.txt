cmake_minimum_required(VERSION 3.16)
project(sada_core LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_C_STANDARD 11)

option(SADA_BUILD_TESTS "Build sada_core C++ unit tests" OFF)
option(SADA_ENABLE_WHISPER "Compile and link whisper.cpp static engine" ON)
option(SADA_ENABLE_SHERPA_ONNX "Link prebuilt sherpa-onnx C API shared library" ON)

set(SADA_NATIVE_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/..")
set(WHISPER_DIR "${SADA_NATIVE_ROOT}/third_party/whisper.cpp")
set(MINIAUDIO_DIR "${SADA_NATIVE_ROOT}/third_party/miniaudio")

set(SADA_CORE_SOURCES
    src/json_value.cpp
    src/audio_resampler.cpp
    src/wav_writer.cpp
    src/tag_engine.cpp
    src/queue_spool.cpp
    src/sada_config.cpp
    src/hardware_profiler.cpp
    src/audio_engine.cpp
    src/worker_pool.cpp
    src/capture_controller.cpp
    src/sherpa_engine.cpp
)

if (SADA_ENABLE_WHISPER)
    list(APPEND SADA_CORE_SOURCES src/whisper_engine.cpp)
else()
    list(APPEND SADA_CORE_SOURCES src/whisper_engine_stub.cpp)
endif()

add_library(sada_core STATIC ${SADA_CORE_SOURCES})
target_include_directories(sada_core
    PUBLIC
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    PRIVATE
        "${MINIAUDIO_DIR}"
)

if (MSVC)
    target_compile_options(sada_core PRIVATE /W3 /utf-8 /EHsc)
    target_compile_definitions(sada_core
        PUBLIC NOMINMAX _CRT_SECURE_NO_WARNINGS
        PRIVATE WIN32_LEAN_AND_MEAN
    )
else()
    target_compile_options(sada_core PRIVATE -Wall -Wextra -Wno-unused-parameter -fPIC)
endif()

# Whisper.cpp static build
if (SADA_ENABLE_WHISPER)
    if (NOT EXISTS "${WHISPER_DIR}/CMakeLists.txt")
        message(FATAL_ERROR "whisper.cpp not found at ${WHISPER_DIR}. Run git submodule update --init.")
    endif()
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
    set(GGML_CUDA OFF CACHE BOOL "" FORCE)
    set(GGML_VULKAN OFF CACHE BOOL "" FORCE)
    set(GGML_METAL OFF CACHE BOOL "" FORCE)
    set(GGML_BLAS OFF CACHE BOOL "" FORCE)
    set(GGML_BACKEND_DL OFF CACHE BOOL "" FORCE)
    set(GGML_CCACHE OFF CACHE BOOL "" FORCE)

    add_subdirectory("${WHISPER_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/whisper_build" EXCLUDE_FROM_ALL)
    target_link_libraries(sada_core PUBLIC whisper)
    target_include_directories(sada_core PRIVATE "${WHISPER_DIR}/include" "${WHISPER_DIR}/ggml/include")
endif()

# Prebuilt sherpa-onnx C API detection
if (SADA_ENABLE_SHERPA_ONNX)
    if (WIN32)
        set(SHERPA_DIR "${SADA_NATIVE_ROOT}/third_party/sherpa-onnx/win-x64")
        set(SHERPA_LIB "${SHERPA_DIR}/lib/sherpa-onnx-c-api.lib")
    elseif (UNIX AND NOT APPLE)
        set(SHERPA_DIR "${SADA_NATIVE_ROOT}/third_party/sherpa-onnx/linux-x64")
        set(SHERPA_LIB "${SHERPA_DIR}/lib/libsherpa-onnx-c-api.so")
    endif()

    if (EXISTS "${SHERPA_DIR}/include/sherpa-onnx/c-api/c-api.h" AND EXISTS "${SHERPA_LIB}")
        message(STATUS "sada_core: Enabling sherpa-onnx C API from ${SHERPA_DIR}")
        target_compile_definitions(sada_core PRIVATE SADA_ENABLE_SHERPA_ONNX=1)
        target_include_directories(sada_core PRIVATE "${SHERPA_DIR}/include")
        target_link_libraries(sada_core PUBLIC "${SHERPA_LIB}")
        if (NOT CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
            set(SADA_SHERPA_RUNTIME_DIR "${SHERPA_DIR}/lib" PARENT_SCOPE)
            set(SADA_SHERPA_FOUND TRUE PARENT_SCOPE)
        endif()
    else()
        message(WARNING "sada_core: Prebuilt sherpa-onnx not found at ${SHERPA_DIR}; building with whisper.cpp only.")
        if (NOT CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
            set(SADA_SHERPA_FOUND FALSE PARENT_SCOPE)
        endif()
    endif()
endif()

find_package(Threads REQUIRED)
target_link_libraries(sada_core PUBLIC Threads::Threads)

if (UNIX AND NOT APPLE)
    target_link_libraries(sada_core PUBLIC ${CMAKE_DL_LIBS} m)
elseif (WIN32)
    target_link_libraries(sada_core PUBLIC ole32 uuid)
endif()

if (SADA_BUILD_TESTS)
    enable_testing()
    add_executable(sada_core_tests tests/sada_core_tests.cpp)
    target_link_libraries(sada_core_tests PRIVATE sada_core)
    add_test(NAME sada_core_tests COMMAND sada_core_tests)
endif()
