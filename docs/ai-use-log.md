# AI Use Log

Per the course AI-use policy, this log records significant AI tool use
across the project: who used it, where, why, what was kept/changed, how it
was checked, and what was learned. Add an entry per significant use as you
go — it's much harder to reconstruct this at the end.

Format (one entry per use):

```
### [Date] — [Person] — [Tool/Model]
- **Where:** file/function/report section
- **Why:** what problem or question prompted this
- **What I kept/changed:** summary of what was used vs. rewritten
- **How I checked it:** docs consulted, tests run, manual verification
- **What I learned:** the actual takeaway
- **Excerpt:** short prompt/response snippet (optional but encouraged)
```

---

### 2026-11-28 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** Godot grenade effects, browser combat presentation, remote
  crouch transitions, and gameplay smoke tests.
- **Why:** The player requested improved graphics and animation.
- **What I kept/changed:** Added a short grenade blast effect, fixed grenade
  visuals for the browser room owner, and smoothed remote crouch transitions.
  The supplied soldier rig has no crouch clip, so crouching still compresses
  the model rather than using a dedicated animation. Teammate review is pending.
- **How I checked it:** Exercised a grenade in the browser and ran Godot
  smoke tests covering replication, cancellation, effect cleanup, and crouch
  transitions. The remote blast uses the last replicated grenade position.
- **What I learned:** The browser room owner controls match start but is not
  the authoritative simulation host.

### 2026-11-28 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** First-person weapon presentation, browser rendering preset,
  WebSocket snapshot timing, and Godot smoke tests.
- **Why:** Iron sights were off-center, and the browser prototype felt laggy.
- **What I kept/changed:** Aligned the rifle sights with the camera, moved
  local tracers to the animated barrel, disabled browser sun shadows, and
  increased browser snapshot frequency. Teammate review remains pending.
- **How I checked it:** Inspected ADS in the browser, measured rendering and
  snapshot timing locally, and ran C++ and Godot integration tests. One
  embedded-browser test improved from about 52 to 56 FPS; 60 FPS and
  cross-device performance are not guaranteed. Pointer lock needs verification
  in a normal browser.
- **What I learned:** Render frame rate and network update frequency are
  separate contributors to perceived responsiveness.

### 2026-11-28 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** Godot web export and browser session, local WebSocket gateway and
  HTTP server, browser multiplayer smoke test, and run instructions.
- **Why:** The team wanted players to join the 3v3 game in a browser instead
  of installing a native build. The initial target is one shared room; public
  hosting will be chosen later.
- **What I kept/changed:** Copilot added a browser client and local gateway
  that forwards inputs to the existing authoritative C++ match. The existing
  LAN mode remains separate. Teammate review and understanding are still
  pending.
- **How I checked it:** Consulted Godot 4.7's web-export documentation;
  exported the game, exercised browser join/start/movement with a second
  WebSocket observer, ran `res://tests/web_multiplayer_smoke.gd`,
  `python3 tests/test_godot_processes.py <godot>`, and the C++ tests.
  Public hosting, cross-browser performance, and separate-device play remain
  unverified.
- **What I learned:** The browser cannot use the existing ENet/UDP transport
  directly; the prototype sends WebSocket messages to a native host instead.

### 2026-11-04 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** Project ideation; `docs/proposal.md`; initial repository
  scaffolding (`CMakeLists.txt`, `.github/` templates/CI, `README.md`).
- **Why:** Brainstormed and stress-tested project-scope options against
  the assignment's grading rubric before committing to an idea; drafted the
  proposal document; set up initial repo structure/tooling.
- **What I kept/changed:** Kept the overall project concept (networked
  tactical shooter with AI-filled lobby slots) and proposal structure after
  review; adjusted role assignments and scope split based on team input.
  Wrote and locally built/tested the CMake + SFML + ENet skeleton myself
  rather than trusting it blindly — see "How I checked it."
- **How I checked it:** Ran `cmake -S . -B build`, `cmake --build build`,
  `ctest`, and the smoke-test executable locally before committing, to
  confirm the fetched dependencies (SFML, ENet, doctest) actually configure,
  compile, link, and run rather than just "looking right."
- **What I learned:** ENet's own `CMakeLists.txt` uses directory-scoped
  `include_directories()` instead of `target_include_directories()`, so its
  headers don't automatically propagate to consuming targets in other
  directories — had to add `${enet_SOURCE_DIR}/include` explicitly to our
  targets.

### 2026-11-04 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** `include/fireteam/Vector2.hpp`, `src/Vector2.cpp`,
  `include/fireteam/Entity.hpp`, `src/Entity.cpp`, `tests/test_vector2.cpp`,
  `tests/test_entity.cpp`, `fireteam_core` library target in `CMakeLists.txt`
  (issue #2).
- **Why:** Asked Copilot to write the engine foundation with line-by-line
  explanations as a teaching exercise, so I could study the concepts
  (operator overloading, abstract classes / pure virtual functions, virtual
  destructors, deleted copy operations, const-correctness, `unique_ptr`
  ownership) before implementing the dependent classes myself.
- **What I kept/changed:** Kept the implementation after reading every
  line and the explanatory comments. [Update this line if you change
  anything while studying it.]
- **How I checked it:** Built with `cmake --build build`, ran all 19 tests
  via `ctest` / `./build/tests/fireteam_tests` (47 assertions pass), and ran
  the test binary under AddressSanitizer -- see
  `docs/evidence/asan-2026-11-04-entity-vector2.md`.
- **What I learned:** (1) A class with virtual methods needs a virtual
  destructor or `unique_ptr<Entity>` would skip the derived destructor.
  (2) `operator+=` returns `Vector2&` (a reference to `*this`) so it can be
  chained, while `operator+` returns a new value and is `const`. (3) Pure
  virtual (`= 0`) makes the class abstract; `std::is_abstract_v` can verify
  that at compile time in a test. (4) Apple clang's ASan has no
  LeakSanitizer, so leak detection has to run on Linux.
- **Excerpt:** Prompt: "you write it all, line by line explained and ill
  study it and you write the tests as well." Response included the
  explanation that deleting a `Player` through an `Entity*` without a
  virtual destructor "would only run ~Entity() and skip ~Player(), leaking
  whatever Player owns."

### 2026-11-13 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** `docs/proposal.md`, `README.md`, CMake/rendering smoke test, and CI.
- **Why:** The team chose a 3D first-person direction and the professor
  approved the core-scope change. The project plan and rendering dependency
  needed to reflect that decision without expanding the required game beyond
  a two-player LAN arena.
- **What I kept/changed:** Kept the team's 3D FPS decision and narrowed the
  core to one arena, first-person controls, one hitscan rifle, and a
  two-player ENet match. Replaced the SFML rendering plan with raylib; bots,
  grenades, and 5v5 remain stretch goals.
- **How I checked it:** Verified the raylib 5.5 release tag. Ran
  `cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug`,
  `cmake --build build --parallel 4`,
  `ctest --test-dir build --output-on-failure`, and
  `./build/fireteam_skirmish`; the build succeeded, all tests passed, and the
  3D renderer smoke test opened, rendered, and closed successfully. Updated
  `docs/proposal.pdf` from the revised Markdown source and confirmed it is a
  readable three-page PDF. GitHub CI has not yet run for this branch.
- **What I learned:** The pivot affects more than rendering: gameplay
  positions and hit detection must become 3D, while rendering should remain
  separate from gameplay so logic can still be tested without a window.

### 2026-11-13 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** `include/fireteam/Vector3.hpp`, `src/Vector3.cpp`,
  `include/fireteam/Entity.hpp`, `src/Entity.cpp`, and vector/entity tests.
- **Why:** The FPS pivot requires 3D positions, movement, and direction math
  for gameplay and hit detection.
- **What I kept/changed:** Added a tested `Vector3` value type with arithmetic,
  dot/cross products, length, normalization, and distance; migrated `Entity`
  and its tests from `Vector2` to `Vector3`. Kept `Vector2` available for
  future 2D UI use.
- **How I checked it:** `cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug`,
  `cmake --build build --parallel 4`, and
  `ctest --test-dir build --output-on-failure` passed.
- **What I learned:** A 3D cross product gives a perpendicular direction,
  which will be useful for camera-relative movement, while dot products
  support aiming and hit-direction calculations.

### 2026-11-13 — Aditya Miriyala — GitHub Copilot (Copilot SDK in VS Code)
- **Where:** `include/fireteam/Player.hpp`, `src/Player.cpp`,
  `include/fireteam/NetworkProtocol.hpp`, `src/NetworkProtocol.cpp`, tests,
  CMake, and README.
- **Why:** The FPS needs a defined, validated wire format for client controls
  and host-authoritative player/match state, plus a gameplay entity that can
  consume those controls without depending on the renderer.
- **What I kept/changed:** Added `Player`, with validated frame-rate-independent
  movement, aim updates, and a fire-request result for later combat handling.
  Its `PlayerInput` is shared with the protocol. Added versioned little-endian
  packet encoding for movement/aim/fire input and fixed two-player snapshots.
  Validation rejects malformed headers, invalid ranges, non-finite world
  values, impossible health, duplicate player IDs, and invalid empty slots.
  The ENet transport remains in approved PR #17 and is not duplicated here.
- **How I checked it:** `cmake --build build --parallel 4`,
  `ctest --test-dir build --output-on-failure`, and
  `./build/tests/fireteam_tests` passed: 46 test cases and 166 assertions.
  `./build/fireteam_skirmish` initialized ENet, rendered the raylib smoke
  scene, and exited successfully; this is not a playable game loop.
- **What I learned:** ENet moves packet bytes but does not define application
  meaning; a versioned, explicitly encoded protocol is needed so peers can
  reject invalid data before it reaches gameplay. The shared input type also
  avoids separate movement rules for local and future networked controls.

<!-- Add further entries above this line as the project progresses. -->

### 2026-11-19 - Jump and crouch controls - GitHub Copilot
- **Why:** The user reported being unable to jump or crouch. Jumping had not
  been implemented, and crouch previously relied only on physical Ctrl input.
- **Generated changes:** Added Space-to-jump, host-side gravity, landing and
  overhead collision, replicated jump requests, and C as an alternative to
  Ctrl for crouching. Control also checks the logical modifier-key state.
  The updated protocol requires matching version 6 builds.
- **Validation:** Core tests cover jump buffering, no double jumping, landing,
  collision recovery, and multiplayer replication. Godot tests exercise both
  crouch inputs, jumping in the arena, ceiling collisions and multiplayer.

### 2026-11-19 - Bot combat, hit feedback, and crouch - GitHub Copilot
- **Why:** The user wanted teammates that visibly fight and use grenades,
  outgoing damage numbers, and crouching.
- **Generated changes:** Equipped remote soldiers with rifles and firing/reload
  animations; added bot grenade decisions, host-attributed damage feedback,
  and replicated crouching with slower movement, lower eye/hitbox and a
  standing-clearance check. Version 5 of the wire protocol is required on all
  peers. The supplied soldier rig has no crouch or grenade-throw animation;
  crouched models are vertically compressed, and bot navigation remains basic.
- **Validation:** C++ tests cover both teams' bot attacks, damage attribution,
  crouch clearance decisions and protocol round trips. Godot tests exercise
  actual collision shapes, overhead clearance, input, HUD and multiplayer
  replication; inspected a rendered close-up of the equipped soldier.

### 2026-11-19 - Aim, tracers, and bot movement - GitHub Copilot
- **Why:** The user could not see bullets, wanted first-person aim zoom, and
  reported stationary bots.
- **Generated changes:** Added right-click zoom and viewmodel positioning,
  cosmetic tracers for confirmed local and remote shots, and movement while
  bots engage. Bots also attempt to reverse or change patrol direction when
  blocked; they do not have navigation-mesh pathfinding.
- **Validation:** Added C++ movement/recovery tests and Godot tests for zoom,
  tracers, and movement in the real arena. Windowed aim and tracer captures
  were inspected; a windowed input test passed on retry after losing focus.
  Physical LAN performance and all map obstructions remain unverified.

### 2026-11-19 - 3v3 lobby and match foundation - GitHub Copilot
- **Why:** The user requested an online lobby, manual start with bot filling,
  late joining, and 3v3 score-and-respawn rules.
- **Generated changes:** Added a LAN 3v3 lobby and match with host-controlled
  start, bot filling and late replacement, shields, friendly-fire prevention,
  10-second respawn, a 30-kill win, and rematch. Added six-player snapshots,
  server-assigned peer/input ownership, per-bot controllers and Godot arena,
  HUD, rifle and grenade integration. Browser support and a website are
  not implemented.
  Learner and teammate review remain unconfirmed.
- **Validation:** C++ tests cover roster capacity, unauthorized start,
  late join and disconnect, input ownership, invalid packets, shield damage,
  respawn, match completion and rematch. Godot tests cover team visuals,
  shots, grenades and respawn in the arena; three separate processes tested
  late joining and replicated score on loopback. A windowed team smoke test
  passed. Physical LAN, browser and public internet play remain unverified.

### 2026-11-19 - Combat feedback, shields, and bot balance - GitHub Copilot
- **Why:** The user reported sudden deaths, stationary figures, and overly
  accurate bot fire, and requested 100 shield plus 100 health per player.
- **Generated changes:** Hid arena QA mannequins in gameplay while retaining
  them for arena inspection; added enemy shot tracers and damage feedback;
  slowed and varied bot shots; and added shield-first damage, replication,
  HUD display, and shield reset on rematch. Shield regeneration is disabled.
- **Validation:** C++ tests cover shield damage and bot reaction/cadence.
  Godot tests cover health/shield display, combat, and two-process loopback.
  The requested 3v3 mode and score-based respawn are not yet implemented.

### 2026-11-19 - Solo bot and grenades - GitHub Copilot
- **Why:** The user requested Khushal's combat work in the existing game and
  chose a separate solo bot mode.
- **Generated changes:** Adapted Khushal's patrol/engage bot and grenade
  fuse, throw, blast radius, and falloff to the authoritative two-player
  session and Godot physics. Added replicated grenade state and throw input,
  simultaneous blast damage, and an offline solo option. The bot uses fixed
  waypoints, not full pathfinding; the grenade uses Godot rigid-body physics
  rather than Khushal's standalone projectile class. Review by teammates and
  the learner remains unconfirmed.
- **Validation:** C++ tests and Godot host/client loopback tests exercise bot
  behavior, cover, grenade replication, explosions, and match outcomes.
  Two-computer LAN play and cross-platform gameplay remain unverified.

### 2026-11-18 - Player smoothing and rig repair - GitHub Copilot
- **Why:** The user requested smoother multiplayer and fewer character
  animation artifacts.
- **Generated changes:** Copilot added render-frame interpolation for remote
  soldier positions and yaw, bounded position offset from authoritative
  collision bodies, and immediate camera rotation on mouse input. Two small
  chest details in each soldier GLB were reassigned from thumb bones to
  `spine_03`; other mesh and animation data were retained.
- **Validation:** Inspected idle and jogging poses for both models and checked
  smoothing, collision-body separation, teleport and reconnect handling in
  the Godot game smoke test. Other floating or distorted details remain during
  locomotion; the source rig needs further correction. The changes do not
  implement client prediction or reduce actual network latency; physical LAN
  performance is not yet verified.

### 2026-11-18 - Host-authoritative combat - GitHub Copilot
- **Why:** The user requested playable combat and chose unlimited spare ammo.
- **Generated changes:** Copilot adapted the rifle's damage, range and cadence
  from Khushal's PR #16 to the current 3D multiplayer branch, added a timed
  magazine reload and host-side hit/cover raycasts, and replicated ammunition
  and shot state. The PR's distance-only 2D hit check was not used. Teammate
  and learner review have not yet been confirmed.
- **Validation:** C++ tests cover rifle cooldown, empty magazines, reload,
  protocol validation, and authoritative client requests. Godot tests cover
  host/client shots, missed and blocked shots, damage, match result, and
  rematch, including two independent processes on loopback. A windowed game
  smoke test passed. A physical two-computer LAN test remains outstanding.

### 2026-11-18 - Rigged multiplayer soldiers - GitHub Copilot
- **Why:** The user requested Koushik's latest changes while retaining the
  first-person multiplayer prototype and the selected soldier designs.
- **Generated changes:** Copilot integrated Koushik's rigged soldier GLBs
  from commit `76e80fd`, with presentation-only idle/jog animations inferred
  from replicated movement. The existing camera, animated viewmodel, and
  networking remain in place. Learner and teammate review are not confirmed.
- **Validation:** Godot integration tests cover skeletal motion, movement
  transitions, visibility, and two-process loopback. Front/back and first-person
  windowed captures were inspected; the windowed input smoke test failed
  after losing window focus. Firing and other combat animations are not
  synchronized, and two-computer LAN play and performance remain unverified.

### 2026-11-18 - First-person HUD adaptation - GitHub Copilot
- **Why:** The user asked to adapt useful work from the open teammate PRs
  while preserving first-person multiplayer and the newer player models.
- **Generated changes:** Copilot adapted Koushik's HUD layout from PR #20 to
  the existing C++ session snapshot. It displays the team, health, phase,
  winner, and crosshair without inventing ammo, scores, or timers.
  Learner and teammate review have not yet been confirmed.
- **Validation:** Godot integration tests exercised host and client HUD state,
  elimination, result, and multiplayer loopback; a windowed capture was
  inspected. PR #20 contains additional work that is not integrated here.

### 2026-11-18 - First-person animation integration - GitHub Copilot
- **Why:** The user supplied a rigged arms-and-weapon GLB and chose to use it
  for the first-person viewmodel, confirming permission to use and share it.
- **Generated changes:** Copilot imported the unchanged model, positioned it
  in front of the camera, and connected draw, visual fire, and visual reload
  animations. The local viewmodel replaces the team-colored static weapons;
  the soldiers remain static. The asset's source and license metadata are
  attributed in `godot/cpp/README.md`. Learner review has not been confirmed.
- **Validation:** The Godot integration tests exercise both local player
  views, animation triggers and skeletal movement, and multiplayer loopback.
  A windowed capture was inspected. Combat and ammunition are not implemented,
  and cross-platform performance and two-computer LAN play remain unverified.

### User-supplied character integration - GitHub Copilot
- **Why:** The user requested their supplied teal/orange soldier and weapon
  GLBs in the existing first-person multiplayer prototype.
- **Generated changes:** Copilot integrated the supplied static models,
  kept collision capsules and multiplayer behavior, adjusted the models'
  orientation and first-person weapon placement, and generated missing mesh
  normals and tangents during Godot import. The source GLBs were not edited.
  Learner review and understanding have not yet been confirmed.
- **Validation:** The Godot process test runner passed its asset import,
  native-session, game-scene, and two-process loopback checks. Windowed
  captures were inspected for weapon placement and both soldier orientations.
  This does not establish cross-platform performance or two-computer LAN behavior.
- **Limitations:** The assets have no skeleton or animation, and there are no
  first-person hands. Fire is still an integration hook, not working combat.

### 2026-11-14 - C++ Godot engine/network integration - GitHub Copilot
- **Scope:** The user selected Godot, confirmed instructor approval for C++
  GDExtension, and requested only their engine/networking work. Teammate
  weapons, final characters, and arena visual design remain separate.
- **Generated changes:** Imported the reviewed ENet transport from PR #17
  and Koushik's Godot arena/assets from PR #18. Added `MatchSession` for
  authoritative two-player inputs/snapshots, IDs, timeouts, disconnect,
  damage/result, and rematch. Added the C++ `FireteamSession` bridge, Godot
  collision callbacks, first-person input/camera and host/join UI, integration
  tests, build configuration, and CI. The arena builder is unchanged.
  Learner review and understanding have not yet been confirmed.
- **Validation:** `cmake --build build-godot --parallel 4` passed;
  `ctest --test-dir build-godot --output-on-failure` and
  `./build-godot/tests/fireteam_tests` passed: 69 cases, 320 assertions.
  `python3 tests/test_godot_processes.py
  /tmp/fireteam-godot-4.7/Godot.app/Contents/MacOS/Godot` passed import,
  native-session tests, real-arena keyboard/mouse/camera tests, and two
  independent process replication/result/rematch/disconnect tests.
  Windowed `game_smoke.gd` also passed on Apple M4/Vulkan; a non-fatal
  MoltenVK pipeline-cache warning remains.
- **Memory validation:** Core-only Debug build with
  `-fsanitize=address,undefined -fno-omit-frame-pointer` passed all 69 cases /
  320 assertions using `ASAN_OPTIONS=detect_leaks=0:halt_on_error=1`.
  LeakSanitizer is disabled locally because Apple Clang does not support it;
  Linux CI retains ASan/LSan. Updated remote CI has not run on this work yet.
- **Fixes during validation:** Added required OS binding to the trimmed
  godot-cpp profile; enabled exception support so core validation can be
  logged at the Godot boundary. Fixed fresh spawn/body synchronization,
  explicit input-capture/focus state, and automatic menu restoration after
  disconnect. The test runner rejects Godot script errors even if Godot
  returns exit status zero.
- **Limitations:** Fire/damage integration hooks are tested using test-only
  damage, not a working weapon. No bots, grenades, jumping/crouching, or
  client prediction. Two-computer LAN and cross-platform runs still require
  teammates/CI; only loopback multiplayer is locally verified.

### 2026-11-08 - GameWorld/GameState scaffolding - GitHub Copilot
- **Where:** `GameWorld.hpp/.cpp`, `GameState.hpp/.cpp`, their tests,
  CMake targets, and README architecture notes (issue #3).
- **Why:** Implement the next engine task with beginner explanations.
- **Generated changes:** Copilot implemented ownership, update/removal,
  elapsed-time validation, and legal phase transitions. The learner's
  review, modifications, and understanding have not yet been confirmed.
- **Validation performed by Copilot:** `cmake -S . -B build
  -DCMAKE_BUILD_TYPE=Debug`, `cmake --build build --parallel 4`,
  `ctest --test-dir build --output-on-failure`, and
  `./build/tests/fireteam_tests` passed: 27 cases, 88 assertions.
  `git diff --check` passed. Existing third-party CMake deprecation
  warnings remain.
- **Memory check:** Configured with
  `cmake -S . -B build-asan -DCMAKE_BUILD_TYPE=Debug
  -DCMAKE_CXX_FLAGS="-fsanitize=address -fno-omit-frame-pointer"
  -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address"`, then built with
  `cmake --build build-asan --target fireteam_tests --parallel 4`.
  `./build-asan/tests/fireteam_tests --test-case='*GameWorld*,*GameState*'`
  passed with no ASan diagnostics (exit 0). Actual summary:

  ```text
  [doctest] test cases:  8 |  8 passed | 0 failed | 19 skipped
  [doctest] assertions: 41 | 41 passed | 0 failed |
  [doctest] Status: SUCCESS!
  ```

  Leak detection is not supported by Apple clang on this platform.
  No remote CI run or gameplay integration was performed for this change.
- **Learning topics to review:** `std::move` transfers ownership, removal
  destroys owned entities, and a state machine rejects illegal transitions.
  These are teaching topics, not a claim of learning already completed.
- **Excerpt:** Request: "lets get started then". Explanation:
  "GameWorld owns and updates entities, while GameState tracks the match phase."
