cmake_minimum_required(VERSION 3.15)
project(dwani_setup LANGUAGES CXX RC)

set(APP_VERSION "1.0.0" CACHE STRING "Application semantic version")
set(APP_BUILD_NUMBER "1" CACHE STRING "Application build number")
set(PAYLOAD_ZIP_PATH "" CACHE FILEPATH "Path to Release zip payload")
set(ICON_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../runner/resources/app_icon.ico" CACHE FILEPATH "Path to app icon")

if(NOT EXISTS "${PAYLOAD_ZIP_PATH}")
  message(FATAL_ERROR "PAYLOAD_ZIP_PATH must point to an existing zip archive (got '${PAYLOAD_ZIP_PATH}').")
endif()

string(REPLACE "." ";" VERSION_PARTS "${APP_VERSION}")
list(LENGTH VERSION_PARTS PART_COUNT)
if(PART_COUNT LESS 3)
  set(VERSION_COMMA "1,0,0,${APP_BUILD_NUMBER}")
else()
  list(GET VERSION_PARTS 0 V_MAJOR)
  list(GET VERSION_PARTS 1 V_MINOR)
  list(GET VERSION_PARTS 2 V_PATCH)
  set(VERSION_COMMA "${V_MAJOR},${V_MINOR},${V_PATCH},${APP_BUILD_NUMBER}")
endif()

string(REPLACE "\\" "\\\\" ICON_PATH_ESC "${ICON_PATH}")
string(REPLACE "\\" "\\\\" PAYLOAD_ZIP_PATH_ESC "${PAYLOAD_ZIP_PATH}")

configure_file(
  "${CMAKE_CURRENT_SOURCE_DIR}/dwani_setup.rc.in"
  "${CMAKE_CURRENT_BINARY_DIR}/dwani_setup.rc"
  @ONLY
)

add_executable(dwani_setup WIN32
  "dwani_setup.cpp"
  "${CMAKE_CURRENT_BINARY_DIR}/dwani_setup.rc"
  "dwani_setup.manifest"
)

set_target_properties(dwani_setup PROPERTIES
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
  OUTPUT_NAME "Spotune-${APP_VERSION}-x64-Setup"
)

target_compile_definitions(dwani_setup PRIVATE
  UNICODE
  _UNICODE
  "DWANI_APP_VERSION=L\"${APP_VERSION}\""
)

if(MSVC)
  target_compile_options(dwani_setup PRIVATE /W4 /WX /EHsc)
endif()

target_link_libraries(dwani_setup PRIVATE
  "comctl32.lib"
  "ole32.lib"
  "shell32.lib"
  "shlwapi.lib"
  "advapi32.lib"
  "user32.lib"
)
