cmake_minimum_required(VERSION 3.16)
project(XiaoyaAirPlayHelper C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

if(NOT DEFINED UXPLAY_SOURCE_DIR)
  message(FATAL_ERROR "UXPLAY_SOURCE_DIR must point to extracted UxPlay source directory")
endif()

if(NOT DEFINED LIBPLIST_STATIC OR NOT DEFINED LIBCRYPTO_STATIC OR NOT DEFINED SDK_INCLUDE_DIR)
  message(FATAL_ERROR "LIBPLIST_STATIC, LIBCRYPTO_STATIC, and SDK_INCLUDE_DIR are required")
endif()

add_subdirectory("${UXPLAY_SOURCE_DIR}/lib/playfair" "${CMAKE_BINARY_DIR}/playfair")
add_subdirectory("${UXPLAY_SOURCE_DIR}/lib/llhttp" "${CMAKE_BINARY_DIR}/llhttp")

file(GLOB AIRPLAY_LIB_SRCS "${UXPLAY_SOURCE_DIR}/lib/*.c")
add_library(airplay_core STATIC ${AIRPLAY_LIB_SRCS})

target_compile_definitions(airplay_core PRIVATE
  NOHOLD
  PLIST_210
  PLIST_230
)

target_include_directories(airplay_core PUBLIC
  "${UXPLAY_SOURCE_DIR}/lib"
  "${UXPLAY_SOURCE_DIR}/lib/playfair"
  "${UXPLAY_SOURCE_DIR}/lib/llhttp"
  "${SDK_INCLUDE_DIR}"
)

target_link_libraries(airplay_core PUBLIC
  playfair
  llhttp
  "${LIBPLIST_STATIC}"
  "${LIBCRYPTO_STATIC}"
  pthread
)

add_executable(XiaoyaAirPlayHelper main.c)
target_link_libraries(XiaoyaAirPlayHelper PRIVATE airplay_core)
target_link_options(XiaoyaAirPlayHelper PRIVATE -Wl,-dead_strip)
