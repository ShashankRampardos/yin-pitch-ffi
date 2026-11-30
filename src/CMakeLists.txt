cmake_minimum_required(VERSION 3.10)
project(yin_pitch_ffi_library VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_WINDOWS_EXPORT_ALL_SYMBOLS ON)

add_library(yin_pitch_ffi SHARED
  "sound_freq_engine.cpp"
  "ffi_bridge.cpp"
)
set_target_properties(yin_pitch_ffi PROPERTIES
  PUBLIC_HEADER "sound_freq_engine.h"
  OUTPUT_NAME "yin_pitch_ffi"
)

target_compile_definitions(yin_pitch_ffi PUBLIC DART_SHARED_LIB)