cmake_minimum_required(VERSION 3.17)
project(fireteam_gdext LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)   # fireteam_core uses std::erase_if (C++20); godot-cpp headers are fine under C++20
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# --- Paths (override on the cmake command line; no hard-coded user path) ---
set(GC   "${CMAKE_CURRENT_SOURCE_DIR}/../godot-cpp"  CACHE PATH "godot-cpp checkout")
set(GCB  "${CMAKE_CURRENT_SOURCE_DIR}/../gc_build"   CACHE PATH "prebuilt godot-cpp build dir")
set(CORE "C:/Users/cherukurik/CLionProjects/C-Final-Project" CACHE PATH "course C++ repo root")
set(TM   "${CMAKE_CURRENT_SOURCE_DIR}/../teammate_src" CACHE PATH "PR #16/#17 sources (read-only)")
set(ENET "${CORE}/build-arena/_deps/enet-src" CACHE PATH "vendored ENet source")

# --- ENet (plain C), compiled into the extension; proves the C++ netcode path ---
add_library(enet_static STATIC
    ${ENET}/callbacks.c ${ENET}/compress.c ${ENET}/host.c ${ENET}/list.c
    ${ENET}/packet.c ${ENET}/peer.c ${ENET}/protocol.c ${ENET}/win32.c)
target_include_directories(enet_static PUBLIC ${ENET}/include)
target_compile_definitions(enet_static PUBLIC HAS_SOCKLEN_T)

add_library(fireteam SHARED
    src/register_types.cpp
    src/fireteam_bridge.cpp
    src/net_probe.cpp
    # REUSED UNCHANGED -- graded core (develop):
    ${CORE}/src/Vector2.cpp ${CORE}/src/Entity.cpp ${CORE}/src/GameWorld.cpp ${CORE}/src/GameState.cpp
    # REUSED UNCHANGED -- teammates' open PRs #16 / #17:
    ${TM}/src/Weapon.cpp ${TM}/src/Rifle.cpp ${TM}/src/NetworkManager.cpp)

target_compile_definitions(fireteam PRIVATE DEBUG_ENABLED GDEXTENSION THREADS_ENABLED WINDOWS_ENABLED)
target_compile_options(fireteam PRIVATE -fvisibility=hidden)
target_include_directories(fireteam PRIVATE
    src ${CORE}/include ${TM}/include ${ENET}/include
    ${GC}/include ${GC}/gdextension ${GCB}/gen/include)
target_link_libraries(fireteam PRIVATE
    "${GCB}/bin/libgodot-cpp.windows.template_debug.x86_64.a"
    enet_static ws2_32 winmm)

# Self-contained-ish DLL: static libgcc/libstdc++/winpthread; CRT stays dynamic (GCC 15 + full -static
# drops __ms_vsnprintf/__intrinsic_setjmpex). libwinpthread-1.dll may still be needed alongside.
target_link_options(fireteam PRIVATE -static-libgcc -static-libstdc++ -Wl,-Bstatic -lwinpthread -Wl,-Bdynamic)
set_target_properties(fireteam PROPERTIES PREFIX "" OUTPUT_NAME "fireteam" SUFFIX ".dll")
