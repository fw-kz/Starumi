# The engine for the scripts of modules, see engine.c.
cmake_minimum_required(VERSION 3.14)
project(starumi_scripts LANGUAGES C)

include(FetchContent)
# QuickJS, by its version kept up as quickjs-ng. It is under the MIT licence,
# see licenses/quickjs.
FetchContent_Declare(quickjs_source
  URL https://github.com/quickjs-ng/quickjs/archive/refs/tags/v0.15.0.tar.gz
  URL_HASH SHA256=d65f951fa9d347a912a53ec2c151bd0ac79bf73d445788e67670ca1b894c67c4
  SOURCE_SUBDIR nowhere)
FetchContent_MakeAvailable(quickjs_source)

add_library(starumi_scripts SHARED
  engine.c
  ${quickjs_source_SOURCE_DIR}/dtoa.c
  ${quickjs_source_SOURCE_DIR}/libregexp.c
  ${quickjs_source_SOURCE_DIR}/libunicode.c
  ${quickjs_source_SOURCE_DIR}/quickjs.c)
target_include_directories(starumi_scripts PRIVATE ${quickjs_source_SOURCE_DIR})
target_compile_definitions(starumi_scripts PRIVATE _GNU_SOURCE)
set_target_properties(starumi_scripts PROPERTIES
  C_STANDARD 11 C_STANDARD_REQUIRED ON PREFIX "")
if(MSVC)
  target_compile_definitions(starumi_scripts PRIVATE
    WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0601 _CRT_SECURE_NO_WARNINGS)
  target_compile_options(starumi_scripts PRIVATE /experimental:c11atomics /w)
else()
  target_compile_options(starumi_scripts PRIVATE -fvisibility=hidden -w)
  target_link_libraries(starumi_scripts PRIVATE m pthread)
endif()
