# Fireteam: Skirmish — end-to-end gameplay audit

Branch `qa/gameplay-audit`, based on `3c359fd` (Aditya's `feature/3d-fps-foundation`,
re-fetched 2026-12-02 and confirmed still the branch tip). Nothing pushed.

## Baseline (measured before any gameplay change)

| Check | Result |
|---|---|
| C++ doctests (`ctest`) | **101 cases / 1366 assertions PASS** |
| `GODOT_SMOKE`, `GAME_SMOKE`, `TEAM_GAME_SMOKE`, `WEB_MULTIPLAYER` | PASS |
| `PROCESS_CLIENT`, `PROCESS_HOST`, `TWO_PROCESS` (real 1v1 over ENet) | PASS |
| `FIRETEAM_THREE_PROCESS` (3v3 over ENet) | **FAIL** (pre-existing) |
| Build | clean, `cmake --build build-godot --parallel 2` |
| Host machine | 16 GB RAM, Intel iGPU, **~1.4 GB free** during the audit |

`ctest` needs the MinGW runtime on `PATH` or the test exe dies with
`0xc0000139` (STATUS_ENTRYPOINT_NOT_FOUND) before running a single case.

## Bugs found

### A1 — Feet slide even when running straight forward (high)
`player_visuals.gd` never set `speed_scale`, so every clip played at 1.0
regardless of how fast the body actually moved.

Measured with the new `godot/tests/anim_metrics.gd`, which composes the
`pelvis -> thigh -> calf -> foot` chain by hand (Godot's
`get_bone_global_pose()` is stale without a rendered frame, and the clips
animate *rotations*, so bone origins are fixed rest offsets):

| Clip | Implied ground speed | Body speed | Foot slip |
|---|---|---|---|
| `walk` | 0.95 m/s | 5.0 m/s | **4.05 m/s** |
| `jog` | 1.60 m/s | 5.0 m/s | **3.40 m/s** |
| `run` | 2.64 m/s | 5.0 m/s | **2.36 m/s** |

**Fix:** clip chosen by speed (`walk` < 1.8 < `jog` < 3.5 < `run`) and
`speed_scale` set to `speed / implied_speed`, clamped to 0.6–1.8.

### A2 — Strafing played the forward clip (high) — the reported bug
Clip selection used `displacement.length_squared()` only: **magnitude, never
direction**. A soldier moving sideways ran the forward `jog` cycle.

The rig ships twelve clips and **none is a strafe or backpedal**:
`aim, aim_idle, death, fire, idle, jog, jump, jump_land, jump_start, reload,
run, walk`.

**Fix:** world velocity is derived from the replicated positions, the legs
turn toward travel, and the torso counter-twists back to the aim via a new
`SkeletonModifier3D` (`scripts/upper_body_aim.gd`) distributed over
`spine_01/02/03`. Movement in the rear half points the legs along the
*reverse* of travel and plays the cycle with a negative `speed_scale`, which
reads as a backpedal. The leg lead is clamped to the spine's 50° limit so
legs + twist always resolve back to the aim — otherwise the torso cannot
recover the offset and the **weapon points wide of where the player aims**,
trading a visual slide for a much worse aiming bug.

### A3 — Bots never left the stationary aim pose in combat (high)
Any shot or reload set `combat_remaining = 1.5s`, forcing `aim_idle`. Bots
fire every **1.2s** (`Bot.cpp` `fireCooldown_`), so the hold never expired
while `Bot::think` was simultaneously commanding `moveX = 0.5 * strafeDir`
every frame — a bot in combat was *always* sliding.
**Fix:** `aim_idle` is now only used while genuinely stationary; a moving
soldier keeps locomotion in the legs and the aim in the twisted torso.

### A4 — Dead soldiers stood in `idle` (high)
The rig's 2.375s `death` clip was **never played** — clip selection could
only ever yield `aim_idle`/`jog`/`idle`.
**Fix:** `death` plays on the health `>0 -> <=0` edge and holds its final
frame until respawn. (`jump`, `jump_start`, `jump_land` remain unused.)

### A5 — Diagonal movement is 41% faster (medium, NOT yet fixed)
`Player.cpp:62` — `movement = right*moveX + forward*moveZ` with **no
normalisation**, so two keys give `5.0 * sqrt(2) ~= 7.07 m/s`. This is
authoritative C++ shared by host, client and bots; fixing it changes
movement feel and several doctests, so it is reported rather than silently
patched.

### A6 — `THREE_PROCESS` 3v3 failure, sharper diagnosis (high, NOT yet fixed)
Host hangs at `phase: 0`, `connected: false`. Slot 0 is `controller: 1`
(Human) but slots 1–5 are `controller: 0` — **Empty, not Bot**. The bots are
never filled, so the match cannot start. Previously recorded only as "times
out".

### A7 — Gates are flaky under load (low, test infrastructure)
`game_smoke` returned blank and `team_game_smoke` hung past 120s while the
windowed game ran concurrently; both pass in seconds when run alone. Run one
Godot at a time on this machine.

## Deliberate test changes (3, all in `game_smoke.gd`)

No test was weakened to make a change pass:

1. `"Remote position changes must start the locomotion animation"` —
   `== "jog"` became `in ["walk","jog","run"]`. Locomotion is now chosen by
   speed; the test name already said *locomotion*.
2. `"Locomotion must persist briefly between snapshots"` — same change, same
   reason.
3. `"An eliminated player must stop jogging"` — **strengthened** from
   `== "idle"` to `== "death"`, and renamed to say so. The old assertion
   pinned the A4 bug in place.

## Verification

- `godot/tests/locomotion_check.gd` (new): all **eight** movement
  directions assert locomotion clip, leg lead toward travel, leg+twist
  resolving to the aim, the spine limit, and `speed_scale` tracking ground
  speed; plus backpedal reversal, stopping, the death clip, the death hold
  and respawn clearing it.
- `godot/tests/anim_metrics.gd` (new): the foot-slide measurement above.
- `godot/tests/pose_capture.gd` (new): isolated rig renders for
  before/after comparison.
- **Visual:** `docs/qa/captures/pose_before.png` vs `pose_after.png` — before,
  hips and legs square to camera while translating sideways; after, hips and
  legs rotated into travel with an open stride while chest, head and weapon
  stay on the aim.

Full suite after the change: doctests 101/1366, and `GODOT_SMOKE`,
`GAME_SMOKE`, `TEAM_GAME_SMOKE`, `WEB_MULTIPLAYER`, `HUD_PORT_CHECK`,
`LOCOMOTION_CHECK` all PASS.

## Not yet done

Phases still outstanding: the 200-scenario / 50-match automated campaign,
bot-behaviour work (§4), shooting feel (§5), multiplayer soak (§7),
environment/camera sweep (§8), and the 60-minute performance soak (§9).
A5 and A6 above are found and diagnosed but not fixed.

## Running the gates

```sh
# C++ core (needs the MinGW runtime on PATH)
ctest --test-dir build-godot --build-config Debug --output-on-failure

# Godot gates -- ONE AT A TIME on this machine
<godot.exe> --headless --path godot --script res://tests/locomotion_check.gd
<godot.exe> --headless --path godot --script res://tests/anim_metrics.gd

# Pose captures (windowed; headless has no viewport texture)
<godot.exe> --path godot --rendering-driver vulkan --resolution 900x900 \
  --script res://tests/pose_capture.gd -- after 0.87 1.8 -0.87
```
