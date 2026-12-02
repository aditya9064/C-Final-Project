# C++ gameplay GDExtension

Godot 4.7 loads `FireteamSession` and `FireteamTeamSession`, C++ `Node3D`s backed by the core
and the reviewed ENet transport from PR #17. Koushik's arena from PR #18 is
included without modifying its builder. The source proposal remains historical;
see [the current architecture](../../docs/rendering-architecture.md).

## Build and run

Install CMake, a C++20 compiler, Python 3, and Godot 4.7 standard edition.
From the repository root:

```sh
cmake -S . -B build-godot -DCMAKE_BUILD_TYPE=Debug
cmake --build build-godot --config Debug --parallel 4
ctest --test-dir build-godot --build-config Debug --output-on-failure
<godot> --headless --path godot --editor --import --quit
<godot> --path godot -- --host --port 27770
<godot> --path godot -- --join 127.0.0.1 --port 27770
```

Replace `<godot>` with the executable's path; quote paths containing spaces.
Use the host's LAN IP instead of `127.0.0.1` on another computer. Both instances
must use the same protocol and allow UDP traffic on the selected port.

CMake downloads pinned godot-cpp stable 4.5 bindings (compatible with 4.7)
and outputs `godot/bin/fireteam.{dll,so,dylib}`. Generated bindings, binaries,
and Godot caches are ignored. Build each OS's library locally; do not commit it.
For core-only builds use `-DFIRETEAM_BUILD_GODOT=OFF`.

## Controls and scope

The default menu opens Strike Yard. Deploy plays 3v3 with bots. Play over LAN
opens the host and join controls. The host starts the match, and late friends
replace allied bots. Switch to Courtyard duel for two-player or solo
elimination. Command-line host/join selects the duel by default. Add `--team`
to host or join Strike Yard. At 30 team eliminations the host can start a
rematch. After four seconds, team players respawn with 100 health and 100 shield.
Move with WASD, sprint forward with Shift, and look around with the mouse.
Esc opens the menu. During a match, clicking outside it returns to play.
Hold left-click to fire or right-click to aim through the iron sights.
R reloads, G throws a grenade, and Space jumps. Hold C or Ctrl to crouch. Crouching slows
movement, lowers the camera and hitbox, and prevents standing under low cover.
Confirmed local and remote shots show
short-lived cosmetic tracers based on replicated aim; network timing can make
their direction differ slightly from the resolved shot. Hit detection remains
host-authoritative. The rifle uses iron sights rather than a magnified scope.
Host stays in the lobby until
one client joins. MatchOver enables the
host's rematch button. Disconnect clears the client's slot and returns the
host to Lobby.

The HUD adapts Koushik's work from PR #20 to show the local team, replicated
health, shield, magazine ammunition, reload state, match phase, winner, and a
crosshair in first person. Confirmed damage to opponents appears by the
crosshair, including shield and grenade damage, credited by the host. Team mode
also shows the score and respawn timer.

Koushik's rigged versions of the user-supplied teal and orange soldiers
provide the remote player visuals; the local player sees the supplied
animated arms-and-weapon GLB. Soldiers carry team-colored rifles. Their legs walk
or jog in the direction of travel while the torso can aim, fire, or reload. A crouched
soldier is scaled vertically because the supplied rig has no crouch animation.
Remote visuals interpolate between authoritative positions and yaw, with their
position kept within 0.15 m of the collision body; large jumps snap immediately.
Mouse look updates the local camera as input arrives. The host camera interpolates
between physics positions every rendered frame. Joining cameras smooth received positions.
Shots still use authoritative collision bodies, so the smoothed visual and
hitbox may differ slightly.
Stride speed comes from observed movement. Remote players play their fall animation on elimination.
Both teams use the same first-person viewmodel. It plays draw, fire, and
reload animations when the authoritative state confirms them. Capsules remain
as collision shapes.

Godot's import postprocessor generates missing normals and tangents for the
older static team models without modifying the source GLBs. The rigged soldier
models use Godot's standard importer to retain their skinning. Two small chest details in each rigged
soldier were reassigned from thumb bones to `spine_03` to prevent them from
following the hands. Other visible rigging artifacts remain during locomotion;
they require further work on the source rig.
Movement is host authoritative, with no client prediction yet. Walls/cover
block movement and jumping through Godot physics; the host simulates gravity
and landing. There is no client-side movement prediction.

The rifle uses 25 damage, 300 m range, and a 0.12 s cooldown, adapted from
Khushal's PR #16. Each player has a 30-round magazine and a two-second reload
with unlimited spare ammunition. A host-side ray starts at the player's eye,
uses their requested yaw and pitch, and checks arena geometry and player
collision before applying damage. Misses and blocked shots consume ammunition.
The host controls reloads, cooldowns, damage, and the match result.
Each player starts with 100 shield and 100 health. Damage depletes shield
first; shield does not regenerate during a match and resets on rematch.

The solo bot adapts Khushal's patrol/engage behavior: it follows a fixed
waypoint loop, fires when the player is within 40 m and unobstructed, and
reloads when empty. It has a brief reaction delay, slower firing, and imperfect
aim. Team mode has independent bot controllers that choose visible opponents
and use mirrored waypoint patrols. Bots throw grenades at visible opponents
10–19 m away after a delay, with an 18-second cooldown; the initial delays are
staggered in team mode. Bots strafe while engaging and attempt to
change direction when blocked. They are not navigation-mesh pathfinders and
may still get stuck on obstacles.

Grenades adapt Khushal's three-second fuse, 15 m throw, 5 m blast radius,
and distance-based damage to Godot rigid-body gravity and bouncing. The host
simulates grenades and resolves cover and blast damage. Duel grenades include
self-damage; team grenades cannot damage the thrower or allies.
Clients request throws and receive grenade positions. Each player may have one
grenade in flight at a time, with unlimited throws. Aim pitch does not change
the throw trajectory. Grenades have a simple sphere visual and a brief
cosmetic explosion. Remote clients place that effect at the last replicated
grenade position, so its placement may differ slightly from the host's.

`TeamSession` uses server-assigned peer IDs, validates six-player snapshots,
and keeps movement, bots, scoring, and damage authoritative on the LAN host.
The experimental browser client uses WebSockets to a local gateway and does not
load the native extension. A headless Godot host still runs this C++ extension;
the gateway forwards browser inputs to it and sends snapshots approximately
30 times per second. Browser movement remains server-authoritative without
client-side prediction. ENet/UDP is
used only inside the host process. See the [local browser instructions](../../README.md#local-browser-prototype).
Public hosting and internet play remain unverified.

## Teammate interfaces

`FireteamSession` methods available to Godot:

- `host_game(port)` / `host_solo()` / `join_game(address, port)` / `stop_game()`.
- `set_input(move_x, move_z, yaw, pitch, fire, reload = false, grenade = false, crouch = false, jump = false, sprint = false)`; normalized
  movement, angles in radians. Positive yaw rotates toward +X, positive pitch
  looks up. Fire, reload, grenade, and jump are one-shot requests; crouch is held.
- `get_state()` returns `local_player_id`, `port`, `host`, `active`,
  `connected`, `solo`, `phase` (0 Lobby, 1 InGame, 2 MatchOver), `winner_id`, and
  two player dictionaries (`id`, `position`, `yaw`, `pitch`, `health`,
  `max_health`, `shield`, `max_shield`, `ammo`, `max_ammo`, `reloading`,
  `shots_fired`, `crouching`, `damage_dealt`). Positions are
  feet in metres; player ID zero is an empty slot. `grenades` has two active
  flags and positions, one per player. The wire protocol is version 7; both
  peers must run this version.
- `damage_player(player_id, amount, attacker_id = 0)` is host-only. The combat handler calls it
  only after a host-side raycast; clients never supply hits or damage.
- `restart_match()` is host-only.
- `set_grenade_state()` and `damage_blast()` are host-only combat interfaces.
- Signals: `shot_fired(player_id, yaw, pitch, damage, range)` and the legacy
  `fire_requested(player_id)` on the host for accepted shots,
  `grenade_thrown(player_id, yaw, pitch)` for accepted throws, and
  `session_error(message)` for explicit connection/validation failures.

The child soldier visuals follow the replicated body position and yaw.
Godot camera yaw uses the negative of core yaw.
Core physics/combat callbacks are configured by the extension; the core does
not import Godot headers.

`FireteamTeamSession` provides separate host/join, start, input, damage and
rematch methods for the six-slot mode. Its state includes six players, slot
controllers, scores and respawn timers. Inputs are associated with the
transport-assigned peer, never a client-supplied slot.

## Integration validation

```sh
<godot> --headless --path godot --script res://tests/session_smoke.gd
python3 tests/test_godot_processes.py "<godot>"
<godot> --headless --path godot --script res://tests/web_multiplayer_smoke.gd
```

The first script loads the native class, connects two sessions, verifies IDs,
movement, real Godot wall collision, replicated transforms, host/client
shooting, misses, cover, grenade replication and explosions, solo bot behavior,
damage, winner, rematch, and disconnect.
The Python runner first imports assets and requires explicit PASS markers
without script errors. It runs the native-session script and a real-arena
keyboard/mouse/camera/menu test, including both local perspectives, animation
triggers and bone motion, and model lighting data, then launches two independent Godot processes
and verifies client input, actual raycast damage/result, rematch, and
disconnect over loopback. Team tests exercise the real arena and three
independent processes, including host start, late joining, and score
replication.
CI builds/tests the extension on Linux, macOS, and Windows and runs core
ASan/LSan separately. Remote CI results require publishing the branch.

Koushik's render QA still works via `-- --view overview`, `-- --bench`, or
`-- --inspect` for the free-fly camera. Render screenshots need a GPU; the
headless integration tests do not claim visual or two-computer LAN validation.

## Asset attribution

The rigged `teal_soldier.glb` and `orange_soldier.glb` were integrated from
Koushik's commit `76e80fd` in PR #20. His player rig identifies the skeleton
and animation clips as the same ones used with his original models. His
character credits identify the
[Quaternius Universal Base Characters](https://quaternius.com/packs/universalbasecharacters.html)
and [Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html)
as CC0 sources for that rig and its animations.

### Animated viewmodel

The supplied `fennec_animated_viewmodel.glb` identifies its source as
["[MW: 2019] Fennec (Viper's GMod MW Base)" by VuckyZ](https://sketchfab.com/3d-models/mw-2019-fennec-vipers-gmod-mw-base-d34cd93090b0409382790b3c63818bba),
with [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)
in its embedded metadata. The user confirmed permission to use and share this
model and its animations. The original GLB is included unchanged; the game
positions it and plays selected animations. This asset's license and any
underlying rights must be respected when distributing the project.
