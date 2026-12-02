# Running the playable Fireteam: Skirmish 3D client

The C++20 gameplay core compiled as a Godot **GDExtension**, driving a first-person
operator in the team arena, with the HUD. Networking lives in the C++ core
(`MatchSession` / `TeamSession` → `NetworkManager` + `NetworkProtocol` over ENet) —
there is no `ENetMultiplayerPeer` and no `rpc(`, per
[`docs/rendering-architecture.md`](rendering-architecture.md).

> **Base client.** This is the `feature/3d-fps-foundation` client, chosen as the base
> on 2026-12-02 because it carries combat, grenades, crouch, bots, 3v3 and real ENet
> multiplayer. The HUD features from PR #20 (match clock, ELIMINATED overlay,
> hitmarker, kill feed) have been ported onto its `scripts/hud.gd`.

## Required free software ($0 — all free / open-source)
- **Godot 4.7.2 stable** — <https://godotengine.org/download> (standard, non-.NET build).
- **CMake 3.17+** and a **C++20 compiler**. Built here with **MinGW-w64 GCC** (the GCC
  bundled with CLion works).
- The first CMake configure downloads **godot-cpp** (a pinned commit) over the network.

## 1. Build the C++ GDExtension
The compiled library is **not** committed (it is machine-specific). This client builds
from the **repository root** (the extension is an `add_subdirectory(godot/cpp)` of the
root `CMakeLists.txt`, gated on `FIRETEAM_BUILD_GODOT`), not from `godot/cpp`:

```sh
cmake -S . -B build-godot -DCMAKE_BUILD_TYPE=Debug
cmake --build build-godot --config Debug --parallel 4
```

> For a core-only build with no Godot bindings, pass `-DFIRETEAM_BUILD_GODOT=OFF`.

This produces **`godot/bin/fireteam.dll`**. Then copy your MinGW runtime DLLs next to
it — Godot reports a missing dependency (Windows error 126) without all three:

```sh
cp "<your-mingw>/bin/libwinpthread-1.dll" godot/bin/
cp "<your-mingw>/bin/libstdc++-6.dll"     godot/bin/
cp "<your-mingw>/bin/libgcc_s_seh-1.dll"  godot/bin/
```

> **Link flags.** With CLion's MinGW GCC 15.2.0 this fails as
> `undefined reference to __intrinsic_setjmpex` / `__ms_vsnprintf` unless
> `godot/cpp/CMakeLists.txt` carries
> `-static-libgcc -static-libstdc++ -Wl,-Bstatic -lwinpthread -Wl,-Bdynamic`.

## 2. Open the project
Launch Godot 4.7.2 → **Import** → pick **`godot/project.godot`**. On first open Godot
imports the assets; let it finish.

## 3. Run the game
`project.godot` sets the main scene to `scenes/game.tscn`, so **F5** runs the 1v1 duel.
For the full 3v3 match open **`scenes/team_game.tscn`** and press **F6**.

Either scene opens with a menu in the top-left:

| Button | What it does |
|---|---|
| **Solo 3v3** / **Solo vs bot** | Single-player against bots — no second machine needed |
| **Host** | Host a LAN match on the chosen port (27770 by default) |
| **Join** | Join a host at the given address + port |
| **Start match (host)** | 3v3 only: begin the match, filling empty slots with bots |
| **Rematch (host)** | Restart after a result |
| **Switch to duel / 3v3** | Swap between `game.tscn` and `team_game.tscn` |

## Controls
| Action | Input |
|---|---|
| Move | `W` `A` `S` `D` |
| Look | Mouse |
| Jump | `Space` |
| Crouch | `Ctrl` or `C` |
| Fire | Left mouse |
| Aim | Right mouse |
| Reload | `R` |
| Grenade | `G` |

The mouse is captured when a match starts; press **Esc** to release it. There is **no
sprint** in this client (the rendering branch's client had one).

> Bindings read from `scripts/game.gd` `_input`/`_physics_process`: movement uses
> `is_physical_key_pressed` (layout-independent), so WASD works on non-QWERTY layouts.

## What works now
- First-person movement, gravity, jumping and **crouch** (crouching shrinks the
  authoritative collision capsule, so low cover actually conceals you).
- **Real hit detection and damage** — health *and* shields, scores race to 30.
- **Grenades** with a 3 s fuse, 5 m blast radius and real projectile physics.
- **Bots** filling empty slots; **3v3 team matches** with per-team scores and respawns.
- **LAN multiplayer over ENet in the C++ core** — verified host + client in two
  processes (1v1).
- **Browser multiplayer** via `scenes/web_host.tscn` + `scripts/web_team_session.gd`.
- **HUD:** health + shield bars, ammo / RELOADING, team indicator, phase + score,
  crosshair, damage numbers, TAKING DAMAGE indicator, and the ported match clock,
  ELIMINATED overlay with respawn countdown, hitmarker and kill feed.

## Known gaps
- **3v3 over the network fails its own regression test.** `FIRETEAM_THREE_PROCESS`
  times out on this machine: the team host never advances, client 2 never occupies
  slot 1 (`connected:false`, all six slots at `id 0 / health 0`, phase 0). Solo 3v3
  and the 1v1 two-process path both pass. **3v3 is single-player-only until this is
  fixed.**
- The **match clock is local, not authoritative.** The C++ team snapshot carries no
  clock, so the HUD measures elapsed time from the phase edge; host and client can
  drift by their join delta. Making it authoritative means adding a clock to
  `TeamSnapshot` and `NetworkProtocol`.
- The kill feed names the **victim only** — the snapshot carries no killer id.
- **Weapon assets are unresolved.** See `godot/assets/models/weapons/`: the
  viewmodel and both team weapons are a Sketchfab port of the Call of Duty: MW 2019
  Fennec (CC-BY-NC-SA), which is incompatible with this repo's MIT license. They must
  be replaced with the CC0 SMG (`smg_teal.glb` / `smg_orange.glb` on
  `feature/rendering`) before this branch merges.

## Validating the build
```sh
ctest --test-dir build-godot --build-config Debug --output-on-failure
python tests/test_godot_processes.py <godot.exe>   # Godot process tests (NOT wired into ctest)
```

`ctest` registers only `fireteam_tests` (the C++ doctests: 101 cases / 1366 assertions).
The Godot process tests are **not** wired into it and must be run by hand.

Individual Godot gates, run headless:

```sh
<godot.exe> --headless --path godot --script res://tests/session_smoke.gd      # GODOT_SMOKE
<godot.exe> --headless --path godot --script res://tests/game_smoke.gd         # GAME_SMOKE
<godot.exe> --headless --path godot --script res://tests/team_game_smoke.gd    # TEAM_GAME_SMOKE
<godot.exe> --headless --path godot --script res://tests/hud_port_check.gd     # HUD_PORT_CHECK
<godot.exe> --headless --path godot --script res://tests/web_multiplayer_smoke.gd
```
