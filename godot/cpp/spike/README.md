# GDExtension proof-of-concept spike (2026-11-16)

This folder is the **throwaway proof** that the team's chosen architecture — C++20 gameplay as a
**godot-cpp GDExtension** driven by the approved Godot 4.7 client — is buildable and correct on our
$0 Windows toolchain. It is **evidence, not the integration**: it is not wired into the top-level
`CMakeLists.txt` and nothing here is required to build the graded C++ program.

**Full results, environment, build issues and the recommendation:**
[`docs/evidence/gdextension-spike-2026-11-16.md`](../../../docs/evidence/gdextension-spike-2026-11-16.md).

## What it proved (Godot 4.7.2 headless, all PASS)
- Godot loads a C++ GDExtension; GDScript↔C++ calls return correct values.
- The existing `GameWorld`/`Entity`/`GameState` (develop) + teammates' `Weapon`/`Rifle` (PR #16) and
  `NetworkManager` (PR #17) compile and run **unchanged** inside it.
- Real ENet server+client connect on localhost from inside the extension.
- The engine ticks a C++ `GameWorldNode : Node3D` via `_physics_process` (the recommended pattern).
- Exceptions thrown in the core are caught at the bound-method boundary (godot-cpp is `-fno-exceptions`).

## How it was built (reproduce)
Built in a scratch workspace against:
- **godot-cpp** `master` @ `abb196939767b7bbee0b3a380faefdcbdb118a54` (bundles `extension_api-4-7.json`).
- The real `src/*.cpp` + `include/` from this repo, the two PR branches' sources
  (`origin/feature/weapon-rifle`, `origin/feature/network-manager`), and vendored ENet
  (`build-arena/_deps/enet-src/`).

```
# 1) build godot-cpp once (MinGW GCC; cygwin ninja is broken, use MinGW Makefiles)
cmake -S godot-cpp -B gc_build -G "MinGW Makefiles" -DGODOTCPP_API_VERSION=4.7 \
      -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++ -DCMAKE_BUILD_TYPE=Release
cmake --build gc_build -j
# 2) build this extension (set -D paths: GC, GCB, CORE, TM, ENET); links prebuilt godot-cpp; C++20
cmake -S godot/cpp/spike -B ext_build -G "MinGW Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++
cmake --build ext_build -j         # -> fireteam.dll
# 3) ship libwinpthread-1.dll beside fireteam.dll (demo/bin/), then:
godot --headless --path godot/cpp/spike/demo   # prints SPIKE_RESULT PASS
```
The `CMakeLists.txt` here takes all external paths as cache variables (`CORE`, `TM`, `ENET`, `GC`,
`GCB`) — no hard-coded user path except a default `CORE` you override on the command line.

## Status
Isolated on `feature/gdextension-spike`; **not pushed, not merged, not integrated.** The real
GDExtension target (its own `src/`, a `fireteam.gdextension`, cross-platform CI) is the next step —
only after the architecture is approved.
