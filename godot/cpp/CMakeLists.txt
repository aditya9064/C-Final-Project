# Builds the Fireteam combat code (fireteam_core) as a Godot GDExtension, so
# the Godot arena can run the real C++ hit detection, damage and bot AI.
#
# LOCAL PROTOTYPE -- not part of the main build or CI. Build it with:
#   cmake -S godot/cpp -B godot/cpp/build -G Ninja -DCMAKE_BUILD_TYPE=Release
#   cmake --build godot/cpp/build
# The DLL lands in godot/bin/, which godot/fireteam.gdextension points at.
cmake_minimum_required(VERSION 3.17)
project(fireteam_gdext LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Our combat code throws std::invalid_argument for a bad dt, so godot-cpp
# must not turn C++ exceptions off.
set(GODOTCPP_DISABLE_EXCEPTIONS OFF CACHE BOOL "" FORCE)
set(GODOT_DISABLE_EXCEPTIONS OFF CACHE BOOL "" FORCE)
set(GODOTCPP_USE_STATIC_CPP OFF CACHE BOOL "" FORCE)

include(FetchContent)
# godot-cpp 4.5 is the newest release; extensions built on it load in
# Godot 4.5 and later (we run 4.7).
FetchContent_Declare(
  godot-cpp
  GIT_REPOSITORY https://github.com/godotengine/godot-cpp.git
  GIT_TAG godot-4.5-stable
  GIT_SHALLOW TRUE
)
FetchContent_MakeAvailable(godot-cpp)

set(REPO_ROOT ${CMAKE_CURRENT_SOURCE_DIR}/../..)

add_library(fireteam_gdext SHARED
  src/register_types.cpp
  src/fireteam_combat.cpp
  # The same game code the tests use (no SFML / ENet needed).
  ${REPO_ROOT}/src/Vector2.cpp
  ${REPO_ROOT}/src/Vector3.cpp
  ${REPO_ROOT}/src/Entity.cpp
  ${REPO_ROOT}/src/Weapon.cpp
  ${REPO_ROOT}/src/Rifle.cpp
  ${REPO_ROOT}/src/GameWorld.cpp
  ${REPO_ROOT}/src/GameState.cpp
  ${REPO_ROOT}/src/Combat.cpp
  ${REPO_ROOT}/src/Grenade.cpp
  ${REPO_ROOT}/src/Projectile.cpp
  ${REPO_ROOT}/src/Bot.cpp
)
target_include_directories(fireteam_gdext PRIVATE ${REPO_ROOT}/include)
target_link_libraries(fireteam_gdext PRIVATE godot-cpp)

# Link the MinGW C++ runtime as DLLs instead of statically: with CLion's
# MinGW, the fully static link fails (libwinpthread can't find symbols the
# linker has already passed). The three runtime DLLs are copied next to
# libfireteam.dll below, where Godot finds them.
if(MINGW)
  get_filename_component(MINGW_BIN ${CMAKE_CXX_COMPILER} DIRECTORY)
  add_custom_command(TARGET fireteam_gdext POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
      ${MINGW_BIN}/libstdc++-6.dll
      ${MINGW_BIN}/libgcc_s_seh-1.dll
      ${MINGW_BIN}/libwinpthread-1.dll
      ${CMAKE_CURRENT_SOURCE_DIR}/../bin
  )
endif()

set_target_properties(fireteam_gdext PROPERTIES
  OUTPUT_NAME "fireteam"
  PREFIX "lib"
  RUNTIME_OUTPUT_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/../bin
  LIBRARY_OUTPUT_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/../bin
)
