# Fireteam: Skirmish

![CI](https://github.com/aditya9064/c-final-project/actions/workflows/ci.yml/badge.svg)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)
![C++20](https://img.shields.io/badge/C%2B%2B-20-blue.svg)
![Platforms](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey)

Fireteam: Skirmish is a C++20 and Godot first-person game for desktop browsers and native LAN play. The default map,
**Strike Yard**, is a 10v10 team deathmatch at Northline Engine Works. Its 104 × 68 m
rail terminal has a walk-through engine hall, a service road under the gantry,
and a rail siding. Two ramps connect the raised loading dock to the street. Select **Deploy**
in the native game for solo play, or **Create lobby** in a browser to invite friends to a private match.
**Switch to Courtyard duel** opens the original two-player arena.

> **Course:** CSC2210 Procedural and Object-Oriented C++ — Dr. Chibuzo Ukegbu
> **Team:** Aditya Miriyala, Khushal Lingamaneni, Koushik Cherukuri

## Table of contents

- [About](#about)
- [Features](#features)
- [Demo](#demo)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Getting started](#getting-started)
- [Project structure](#project-structure)
- [Testing](#testing)
- [Development workflow](#development-workflow)
- [Roadmap](#roadmap)
- [Documentation](#documentation)
- [License](#license)

## About

**Fireteam: Skirmish** is a small 3D first-person LAN shooter. Its core goal
is a playable two-player match in one compact arena: first-person movement
and mouse-look, one hitscan rifle, 3D hit detection, health, elimination,
and a match result. The host owns authoritative match state; ENet carries
the messages between instances. Strike Yard expands this into two teams of ten. Humans choose a team and a tag. The admin starts the match and bots fill open slots on both teams. Each browser lobby has its own roster, admin and simulated world.

Full project rationale, scope, and design justification are in the
[project proposal](docs/proposal.md) ([PDF](docs/proposal.pdf)).

## Features

### Core (required to work)
- Real-time networked gameplay for two human players over LAN via ENet
- 3D first-person movement and mouse-look in one compact arena
- One hitscan rifle, 3D hit detection, health and elimination
- 100 shield and 100 health per player; shield absorbs damage first
- Host-authoritative match result, replicated to both players
- Separate solo match against one patrol-and-engage bot
- 10v10 team lobby with bot backfill, team selection, player tags and mid-round joining
- Team score to 75, four-second respawns, and no team-mode friendly fire
- Host-authoritative thrown grenades with physics, blast falloff, and cover
- Knife on **K** in team matches: 55 damage, 2.5 m reach, no ammo
- Clean OOP structure: polymorphic `Entity` hierarchy, RAII-wrapped
  networking, explicit `GameState` state machine

### Stretch goals
- Persistent multi-room hosting

## Demo

![Orange's view of the 10v10 browser match, with both team rosters open](docs/evidence/strike-yard-10v10.jpg)

Two desktop browser clients joined the same public match as LYRA and ORBIT. The roster shows the remaining 18 seats occupied by bots.

## Architecture

### Entity & subsystem design

```mermaid
classDiagram
    class Entity {
        <<abstract>>
        +Vector3 position
        +int health
        +update()
    }
    class Player {
        +Weapon* weapon
        +bool isLocal
        +readInput()
        +fire()
    }
    class Bot {
        +think()
    }
    class Weapon {
        <<abstract>>
        +fire()
    }
    class Rifle
    Entity <|-- Player
    Bot ..> Player : controls in solo mode
    Weapon <|-- Rifle
    Player "1" *-- "1" Weapon : has-a (composition)

    class NetworkManager {
        +connect()
        +send()
        +receive()
    }
    class GameWorld {
        +entities()
        +addEntity()
        +update()
        +checkHits()
    }
    class Renderer {
        +Camera3D camera
        +draw(GameWorld)
    }

    GameWorld "1" *-- "*" Entity : owns
    GameWorld --> NetworkManager : uses
    Renderer --> GameWorld : reads
```

We use **composition** for `Player`-has-a-`Weapon` (weapons are swappable,
not baked into the player's type) but **inheritance** for the `Entity`
hierarchy, since polymorphic dispatch over one container of entities is the
natural fit for a single game-update loop. See
[docs/proposal.md](docs/proposal.md#3-design-sketch) for the full rationale.

Implemented foundation: `GameWorld` owns entities with `unique_ptr`, updates
living entities, then removes dead ones. Adding a null entity or updating
with negative/non-finite elapsed time throws `std::invalid_argument`.
References to removed entities must not be used after an update.
The renderer reads entity data rather than calling `Entity::render()`, and
the gameplay core does not depend on Godot.

`GameState` starts in `MatchPhase::Lobby` and permits only the cycle
Lobby -> InGame -> MatchOver -> Lobby. Illegal transitions throw
`std::logic_error` without changing the phase. `MatchSession` handles two-player
joining, host-authoritative movement/health, elimination, rematches, and
disconnects. The Godot `FireteamSession` extension delegates movement collision
to Godot physics while keeping match rules in C++. `Vector3` supplies the 3D math
used by entity positions and movement; `Vector2` remains available for
genuinely 2D uses such as HUD layout.

`Player` derives from `Entity` and applies validated, frame-rate-independent
movement in player-relative X/Z directions, plus yaw and pitch. Each player
owns a rifle with host-controlled ammunition, reload and cooldown.
`godot/scripts/game.gd` connects input and a first-person camera; the C++
extension resolves player motion against the arena. The host casts shots from
authoritative positions and validated aim, with arena cover blocking hits.

`NetworkProtocol` defines versioned, fixed-size, little-endian messages for
client movement, aim, and fire input, plus the host's two-player match
snapshot. Encoders and decoders validate ranges, player health, IDs, packet
headers, and malformed data before accepting it. The ENet transport wrapper
from [PR #17](https://github.com/aditya9064/C-Final-Project/pull/17) is integrated
with `MatchSession`. Host is player 1, the sole client is player 2. Client
messages carry controls, never trusted transforms or health. See
[the Godot C++ integration guide](godot/cpp/README.md).

### Match state machine

```mermaid
stateDiagram-v2
    [*] --> Lobby
    Lobby --> InGame: enough players connected
    InGame --> MatchOver: one side eliminated
    MatchOver --> Lobby: rematch
    MatchOver --> [*]: quit
```

### Host-authoritative network data flow (a shot being fired)

```mermaid
sequenceDiagram
    participant P1 as Player 1 (host)
    participant N1 as NetworkManager (host)
    participant N2 as NetworkManager (joining client)
    participant P2 as Player 2 (joining client)

    P2->>N2: Input: fire request
    N2->>N1: Send request (ENet)
    N1->>N1: Validate shot and update match state
    N1-->>N2: Replicate health and match state
    N1->>P1: Update host world
    N2->>P2: Update client world
```

### Client/server component overview

```mermaid
flowchart LR
    subgraph Host [Host]
        InputA[Input] --> PlayerA[Player]
        PlayerA --> WorldA[GameWorld]
        WorldA --> RendererA[Renderer / Godot]
        WorldA <--> NetA[NetworkManager / authority]
    end
    subgraph Client [Joining client]
        InputB[Input] --> PlayerB[Player]
        PlayerB --> WorldB[GameWorld]
        WorldB --> RendererB[Renderer / Godot]
        WorldB <--> NetB[NetworkManager]
    end
    NetA <-->|ENet over UDP| NetB
```

## Tech stack

| Concern | Choice | Why |
|---|---|---|
| Language | C++20 | Course requirement |
| Build | CMake 3.16+ with `FetchContent` | One build system works across Windows/macOS/Linux with no manual dependency installs |
| Rendering/window/input | [Godot](https://godotengine.org/) 4.7 with C++ GDExtension | Reuses Koushik's 3D arena; gameplay and ENet remain C++ |
| Networking | [ENet](http://enet.bespin.org/) 1.3.18 | Purpose-built for real-time game networking (sequencing/reliability over UDP), much smaller surface than general-purpose async I/O libraries |
| Testing | [doctest](https://github.com/doctest/doctest) 2.4.11 | Header-only, fast to compile, fast to run in CI |

## Getting started

### Prerequisites
- CMake ≥ 3.16
- A C++20 compiler (recent MSVC, GCC, or Clang)
- Python 3 (Godot binding generator) and Godot 4.7 standard edition
- Internet connection on first configure (CMake `FetchContent` downloads
  godot-cpp, ENet, and doctest source)

### Build

```bash
git clone https://github.com/aditya9064/c-final-project.git
cd c-final-project
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
```

### Run

```bash
# Replace <godot> with your Godot 4.7 executable.
<godot> --headless --path godot --editor --import --quit
<godot> --path godot -- --host --port 27770
# Run a second instance (or use the host's LAN IP on a second computer).
<godot> --path godot -- --join 127.0.0.1 --port 27770
```

The Courtyard duel has LAN and solo controls, first-person WASD/mouse input,
host-side arena collision, replicated players, health, match state, and a
host rematch control. The local soldier is hidden in first person and the
remote player uses a supplied teal or orange soldier model. An animated
first-person arms-and-weapon model follows the camera. Hold left-click for sustained
rifle fire, hold right-click to aim through the iron sights, R reloads, G throws a grenade,
Space jumps, Shift sprints forward, and holding C or Ctrl crouches.
Confirmed shots produce a short moving tracer and gunshot sound. A distinct tone
confirms damage to an opponent. Grenades have a brief
explosion effect. The HUD, adapted from Koushik's PR #20,
shows replicated health, team, phase, winner, a crosshair, and confirmed damage
dealt to opponents. These visuals
now accompany host-authoritative rifle fire. The rifle has a 30-round magazine,
a two-second reload with unlimited spare ammunition, and a 0.12-second shot
cooldown. Players have 100 shield and 100 health; shield does not regenerate
before a new match. Remote soldiers carry rifles and play movement, firing,
and reload animations based on replicated state. Crouch transitions smoothly
but still uses a compressed model rather than a dedicated crouch animation. Asset attribution and license
details are in [the Godot integration guide](godot/cpp/README.md). The older
raylib smoke test is preserved behind
`-DFIRETEAM_BUILD_LEGACY_SMOKE=ON`; core-only tests can use
`-DFIRETEAM_BUILD_GODOT=OFF`.

In Strike Yard, choose Teal, Orange or Auto-assign and enter an optional tag of up to ten letters, numbers, dashes or underscores. The top HUD shows your team and tag, both scores and how many bots are playing. Hold **Tab** to view both rosters. Browser players also see their FPS and the time between sending an input and receiving its acknowledgment. The first team to reach 75 eliminations wins. Players respawn after four seconds with full health and shield.

Press **K** to swap between the rifle and a knife. Swapping takes 0.35 seconds, and the
knife swings at most once every 0.6 seconds for 55 damage within 2.5 m. It uses no ammo,
so the ammo panel reads **KNIFE** while it is out. Your swings make a swoosh instead of a
gunshot and leave no tracer. Other players see the knife in your hand. Bots always use the rifle, and
every respawn starts with the rifle. The server still decides every hit, so the knife
works the same in the browser as in native play.

The health bar keeps the team colour above 60% health. It turns amber as health drops and red
below 30%, where it also pulses. When you take damage, a pale trail shows how much you
just lost before draining down to your new health. The shield bar has the same trail.
The knife and health bar have their own Godot checks: `godot/tests/knife_smoke.gd`
and `godot/tests/health_bar_smoke.gd`.

The native **Deploy** button starts a round with 19 bots. **Play over LAN** opens the native host and join controls. Friends can join either team. Their seats return to bots when they leave.

### Browser multiplayer

Choose your team and tag, then select **Create lobby**. As its admin, you get a six-character room code and a **Copy invite** button. Friends can open the invite or enter the code and select **Join lobby**. Each waiting room lists the humans on both teams. Empty seats stay open until the admin presses **Start match**, when bots fill the remaining places for 10v10.

Friends joining a running round take over a bot on their chosen team. The admin controls rematches. If the admin leaves, the longest-connected remaining player becomes admin. The room closes when its last human leaves. Desktop browsers need WebGL 2, a mouse and a keyboard.

To host, build the native extension as above and install the Godot 4.7 web export templates and Node.js 18 or newer. Export from the repository root.

```bash
mkdir -p build-web
<godot> --headless --path godot --editor --import --quit
<godot> --headless --path godot --export-release Web ../build-web/index.html
```

Run the game host and web server in separate terminals.

```bash
<godot> --headless --path godot res://scenes/web_host.tscn
node web/serve.mjs
```

Open `http://127.0.0.1:8080` and select **Create lobby**. To share a temporary HTTPS address, run the following in another terminal with Cloudflare Tunnel installed. Share its printed address and keep all three processes running.

```bash
cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8080
```

The Node server serves the exported files and proxies same-origin `/game` WebSocket connections to the simulation. `PORT` sets the HTTP port. To change the match port, pass `-- --web-port=28782` to the Godot host and set `FIRETEAM_MATCH_PORT=28782` for Node. For a host playing on localhost, pass `--public-url=https://your-game-host` after Godot’s `--` so copied invites use the public address. Players can enter the browser lobby and copy an invite before the arena downloads. Each team shows who is loading and who is ready. If the admin starts while someone is loading, the lobby waits for all currently seated players and enters the round automatically. **Graphics → Automatic** selects the optimized Godot graphics profile for integrated, software and unidentified graphics adapters. Players can also choose **Laptop** or **Full detail** before joining. Both modes use the original textured arena, animated characters and weapon, and require WebGL 2. The Laptop profile reduces mesh complexity and adjusts 3D resolution to the measured frame time. Use **WASD** to move, **mouse or arrow keys** to aim, and **left click or F** to fire. The full-detail arena download is about 109 MiB with gzip. The host confirms hits, scores and positions, and sends 20 snapshots per second.

## Project structure

```
c-final-project/
├── .github/            CI workflow, issue/PR templates
├── assets/             Game assets (models, textures, fonts, sounds) as added
├── docs/                proposal, AI-use log, evidence (tests/memory diagnostics)
├── include/fireteam/    Public headers
├── godot/               Arena, gameplay UI, C++ extension, integration tests
├── src/                 Implementation (.cpp)
├── tests/                doctest-based test suite
└── CMakeLists.txt        Build configuration (FetchContent for all dependencies)
```

## Testing

```bash
cd build
ctest --output-on-failure
```

Our test plan (normal, boundary/empty, invalid-input, and failure-condition
cases) is documented in
[docs/proposal.md](docs/proposal.md#6-test-plan-and-sources) and will grow
alongside each subsystem. Memory diagnostic tool output and the required
test-evidence table will be added under `docs/` as they're produced.

## Development workflow

- `main` — always buildable/demoable, protected, merges only via reviewed PR
- `develop` — integration branch for finished feature work
- Short-lived `feature/*` task branches start from `develop` and merge back
  after review and passing checks

```mermaid
gitGraph
    commit id: "init"
    branch develop
    checkout develop
    commit id: "scaffold"
    branch feature/task
    checkout feature/task
    commit id: "tested task"
    checkout develop
    merge feature/task
    checkout main
    merge develop tag: "Check-in 1"
```

Full conventions (commit style, review expectations, code style) are in
[CONTRIBUTING.md](CONTRIBUTING.md).

| Area | Owner |
|---|---|
| Core engine, game loop, `NetworkManager` | Aditya Miriyala |
| Godot arena, 3D rendering, characters, visual design | Koushik Cherukuri |
| Weapons, 3D hit detection, optional bots/grenade | Khushal Lingamaneni |

(Everyone writes tests for their own subsystem and reviews teammates' PRs,
per the course's teamwork requirement — ownership above is primary
responsibility, not exclusive access.)

## Roadmap

| Week | Milestone |
|---|---|
| 9 | Proposal and repository foundation |
| 10 (Check-in 1) | Local 3D arena, first-person movement/look, initial unit tests |
| 11 | Two instances exchange player state; hit detection and damage integrated |
| 12 (Check-in 2) | Two-player core match playable; memory diagnostics run |
| 13 | Stabilize core; optional goals only if required features are reliable |
| 14 (Readiness check) | Fresh-clone build test using only this README; demo rehearsal |
| 15 | Final polish, report, slides, submission |

## Documentation

- [Project proposal (PDF)](docs/proposal.pdf) / [source](docs/proposal.md)
- [AI use log](docs/ai-use-log.md)
- [Contributing / branching conventions](CONTRIBUTING.md)

## License

Project code is licensed under [MIT](LICENSE). Assets have separate
[attribution and license terms](godot/cpp/README.md#asset-attribution).
