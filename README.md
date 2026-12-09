# Fireteam: Skirmish

![CI](https://github.com/aditya9064/c-final-project/actions/workflows/ci.yml/badge.svg)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)
![C++20](https://img.shields.io/badge/C%2B%2B-20-blue.svg)
![Platforms](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey)

A real-time, team-based tactical shooter for small LAN groups — built as our
CSC2210 (Procedural and Object-Oriented C++) final project. Host a match
with your friends over a local network, fill empty slots with AI bots, and
fight it out with hitscan weapons and (stretch goal) physics-based
grenades.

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
- [Team and contributions](#team-and-contributions)
- [Documentation](#documentation)
- [License](#license)

## About

Friend groups who want a quick, casual team shootout don't have a
lightweight way to do it themselves — commercial games assume matchmaking
infrastructure or a dedicated server, which is overkill for "a few people on
the same Wi-Fi for twenty minutes." **Fireteam: Skirmish** solves that: two
or more human players connect directly over LAN, and AI bots fill any
remaining slots so a match is never blocked on having exactly the "right"
number of people.

Full project rationale, scope, and design justification are in the
[project proposal](docs/proposal.pdf).

## Features

### Core (required to work)
- Real-time networked gameplay over LAN (2+ human players) via ENet
- Player movement, aiming, and a hitscan weapon
- Hit detection and damage, synced consistently across clients
- Win condition when one side/player remains
- Clean OOP structure: polymorphic `Entity` hierarchy, RAII-wrapped
  networking, explicit `GameState` state machine

### Implemented beyond the core
- **3D combat subsystem** - hitscan resolution with cover checks, grenades
  with projectile physics, and AI bots (`Combat`, `Grenade`, `Projectile`,
  `Bot`), built on a `Vector3` math type
- **First-person 3D client** - the local player gets a first-person camera
  and weapon; other players appear as rigged, animated full-body operators
- **Operator character models** - team-coloured teal/orange operatives
  (CC0 base meshes tailored to the project's turnaround reference) with
  locomotion and death animations, plus procedural SMG/carbine props
- **Player HUD** - health, ammo, team, match timer and score, a crosshair,
  and authoritative team-spawn respawn

### Stretch goals (still open)
- Full 5v5 / larger-scale matches
- Sound, further HUD polish, multiple maps

## Demo

> 🚧 **Coming soon.** A gameplay demo (recording + screenshots) will be
> added here once core features are implemented and playable end-to-end —
> we're not going to fake footage of a game that doesn't exist yet. Check
> back around Check-in 2 / the readiness check milestone.

What does exist is the **3D client**: the Godot arena environment, the
team-coloured operator characters, a first-person local player, and the
match HUD. Arena screenshots and QA reports are in
[`godot/qa/arena_final_candidate/`](godot/qa/arena_final_candidate/README.md).

![Arena overview (Godot 4.7, environment only)](godot/qa/arena_final_candidate/final/overview.jpg)

## Architecture

### Entity & subsystem design

```mermaid
classDiagram
    class Entity {
        <<abstract>>
        +Vector2 position
        +int health
        +update()
    }
    class Player {
        +Weapon* weapon
        +bool isLocal
        +handleInput()
        +fire()
    }
    class Bot {
        +AIState state
        +decide()
    }
    class Projectile {
        +Vector2 velocity
        +applyPhysics()
    }
    class Weapon {
        <<abstract>>
        +fire()
    }
    class Rifle
    class Grenade

    Entity <|-- Player
    Entity <|-- Bot
    Entity <|-- Projectile
    Weapon <|-- Rifle
    Weapon <|-- Grenade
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
    }

    GameWorld "1" *-- "*" Entity : owns
    GameWorld --> NetworkManager : uses
```

We use **composition** for `Player`-has-a-`Weapon` (weapons are swappable,
not baked into the player's type) but **inheritance** for the `Entity`
hierarchy, since polymorphic dispatch over one container of entities is the
natural fit for a single game-update loop. See
[docs/proposal.md](docs/proposal.md#3-design-sketch) for the full rationale.

`NetworkManager` currently wraps ENet host lifetime with RAII and exposes
server creation, client connection, server broadcast, client-to-server send,
and connection/disconnection/packet events. It carries opaque payload bytes;
application-message framing and validation belong to the game protocol,
which is not implemented yet. A localhost integration test connects separate
server/client managers and exchanges packets.
Implemented foundation: `GameWorld` owns entities with `unique_ptr`, updates
living entities, then removes dead ones. Adding a null entity or updating
with negative/non-finite elapsed time throws `std::invalid_argument`.
References to removed entities must not be used after an update.
The renderer will read entity data rather than calling `Entity::render()`;
gameplay has no SFML dependency.

`GameState` starts in `MatchPhase::Lobby` and permits only the cycle
Lobby -> InGame -> MatchOver -> Lobby. Illegal transitions throw
`std::logic_error` without changing the phase. Player-count checks and
winner detection are future work in #11, not implemented by this skeleton.

### How combat works

Hit detection runs in **3D** even though entities stand on a 2D ground
plane (`Vector2` x/z), so cover height matters:

- **`Weapon` / `Rifle`** — abstract `Weapon` base with a fire cooldown;
  `Rifle` fires a hitscan `Shot` (origin, direction, range, damage).
  Elapsed time is validated (`Time.hpp`): negative or non-finite values throw
  `std::invalid_argument` without changing the cooldown.
- **`Combat`** — `resolveShot` finds the closest entity a shot hits. Bodies
  are cylinders, cover is axis-aligned boxes (`CoverBox`), and a shot stops
  at the first cover box. Standing (eyes 1.63 m) you can shoot over low
  cover (1.28 m); crouching, or tall cover (2.10 m), blocks the shot. Also
  provides line-of-sight checks and grenade blast damage.
- **`Bot`** — an `Entity` with a Patrol/Engage state machine: walks a
  waypoint route, switches to Engage when it can see a target, and fires
  slower than a player (`BOT_FIRE_COOLDOWN` = 0.6 s).
- **`Grenade` / `Projectile`** — a thrown projectile with gravity, bounces
  off the ground, a 3 s fuse, and blast damage that falls off with distance.

### Match state machine

```mermaid
stateDiagram-v2
    [*] --> Lobby
    Lobby --> InGame: enough players connected
    InGame --> MatchOver: one side eliminated
    MatchOver --> Lobby: rematch
    MatchOver --> [*]: quit
```

### Network data flow (a shot being fired)

```mermaid
sequenceDiagram
    participant P1 as Player 1 (local client)
    participant N1 as NetworkManager (Client 1)
    participant N2 as NetworkManager (Client 2)
    participant P2 as Player 2 (remote, on Client 2)

    P1->>P1: Input: fire weapon
    P1->>N1: serialize FireEvent
    N1->>N2: send packet (ENet, UDP)
    N2->>P2: apply damage, update health
    N2-->>N1: state sync / ack
    N1-->>P1: confirm hit (UI update)
```

### Client/server component overview

```mermaid
flowchart LR
    subgraph ClientA [Client A]
        InputA[Input] --> PlayerA[Player]
        PlayerA --> WorldA[GameWorld]
        WorldA --> RendererA[Renderer / SFML]
        WorldA <--> NetA[NetworkManager]
    end
    subgraph ClientB [Client B]
        InputB[Input] --> PlayerB[Player]
        PlayerB --> WorldB[GameWorld]
        WorldB --> RendererB[Renderer / SFML]
        WorldB <--> NetB[NetworkManager]
    end
    NetA <-->|ENet over UDP| NetB
```

## Tech stack

| Concern | Choice | Why |
|---|---|---|
| Language | C++20 | Course requirement |
| Build | CMake 3.16+ with `FetchContent` | One build system works across Windows/macOS/Linux with no manual dependency installs |
| Rendering/window/input | [SFML](https://www.sfml-dev.org/) 2.6.2 | Gentle learning curve, strong OOP fit, team's first graphics library |
| Networking | [ENet](http://enet.bespin.org/) 1.3.18 | Purpose-built for real-time game networking (sequencing/reliability over UDP), much smaller surface than general-purpose async I/O libraries |
| Testing | [doctest](https://github.com/doctest/doctest) 2.4.11 | Header-only, fast to compile, fast to run in CI |
| 3D client (arena, operator characters, first-person player, HUD) | [Godot](https://godotengine.org/) 4.7 Forward+ + [Blender](https://www.blender.org/) 4.2 asset pipeline | The arena (walls, canopy, standing-vs-crouching cover) is inherently 3D, which SFML cannot render; Godot adds 3D physics raycasts for cover tests and drives the rigged operator characters. C++ gameplay is exposed to the Godot client through GDExtension. See [docs/rendering-architecture.md](docs/rendering-architecture.md). |

## Getting started

### Prerequisites
- CMake ≥ 3.16
- A C++20 compiler (recent MSVC, GCC, or Clang)
- Internet connection on first configure (CMake `FetchContent` downloads
  SFML, ENet, and doctest source)

### Build

```bash
git clone https://github.com/aditya9064/c-final-project.git
cd c-final-project
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
```

### Run

```bash
# macOS / Linux
./build/fireteam_skirmish

# Windows (Visual Studio generator)
build\Release\fireteam_skirmish.exe
```

This currently runs a **build/dependency smoke test** (opens a window,
draws a placeholder shape, initializes networking) rather than the full
game — see [Roadmap](#roadmap) for what's implemented so far.

#### Combat demo

`fireteam_combat_demo` is a small first-person 3D window for trying the
combat code by hand (it's a test program, not the game). All hit detection,
damage, cover and bot AI come from `fireteam_core`; only the movement,
camera and drawing are made up for the demo.

```bash
# macOS / Linux
./build/fireteam_combat_demo

# Windows (Visual Studio generator)
build\Release\fireteam_combat_demo.exe
```

Controls: **WASD** move, **mouse** look, **left click** fire, **C** crouch
(hold), **R** reset everyone's health, **Esc** quit. Bots are blue while
patrolling and turn red when they can see you.

## Project structure

```
c-final-project/
├── .github/            CI workflow, issue/PR templates
├── art/references/      Where to put arena concept-art references (images not committed)
├── assets/             Game assets (sprites, fonts, sounds) as they're added
├── demo/                Combat demo (first-person 3D test window, not the game)
├── docs/                proposal, AI-use log, evidence (tests/memory diagnostics),
│                        rendering-architecture.md
├── godot/               Godot 4.7 3D arena environment (standalone project; see godot/README.md)
├── include/fireteam/    Public headers
├── src/                 Implementation (.cpp)
├── tests/                doctest-based test suite
└── CMakeLists.txt        Build configuration (FetchContent for all dependencies)
```

The Godot arena is **not** built by CMake and does not affect `fireteam_skirmish`
or the tests; it needs only a Godot 4.7 download — see
[godot/README.md](godot/README.md) for how to run it.

## Testing

```bash
cd build
ctest --output-on-failure
```

The suite currently runs **151 doctest cases / 669 assertions**, covering both
the C++ gameplay core (`Vector2`, `Vector3`, `Entity`, `GameWorld`,
`GameState`, `Player`, `NetworkManager`) and the combat subsystem (`Weapon`,
`Rifle`, `Combat`, `Grenade`, `Bot`, delta-time validation).

Our test plan (normal, boundary/empty, invalid-input, and failure-condition
cases) is documented in
[docs/proposal.md](docs/proposal.md#6-test-plan-and-sources) and will grow
alongside each subsystem. Memory diagnostic tool output and the required
test-evidence table will be added under `docs/` as they're produced.

## Development workflow

- `main` — always buildable/demoable, protected, merges only via reviewed PR
- `develop` — integration branch for finished feature work
- `feature/networking`, `feature/rendering`, `feature/combat` — long-lived
  branches matching subsystem ownership (see below)

```mermaid
gitGraph
    commit id: "init"
    branch develop
    checkout develop
    commit id: "scaffold"
    branch feature/networking
    checkout feature/networking
    commit id: "enet wrapper"
    checkout develop
    branch feature/rendering
    checkout feature/rendering
    commit id: "sfml window"
    checkout develop
    merge feature/networking
    merge feature/rendering
    checkout main
    merge develop tag: "Check-in 1"
```

Full conventions (commit style, review expectations, code style) are in
[CONTRIBUTING.md](CONTRIBUTING.md).

| Area | Owner |
|---|---|
| Core engine, game loop, `NetworkManager` | Aditya Miriyala |
| Rendering, player movement/input, HUD | Koushik Cherukuri |
| Combat systems, hit detection, AI bots, grenade physics | Khushal Lingamaneni |

(Everyone writes tests for their own subsystem and reviews teammates' PRs,
per the course's teamwork requirement — ownership above is primary
responsibility, not exclusive access.)

## Roadmap

| Week | Milestone |
|---|---|
| 9 | Proposal finalized; repo + CMake skeleton; SFML/ENet intro tutorials |
| 10 (Check-in 1) | Local 2-player movement + rendering; first unit tests; networking integration begins |
| 11 | Player movement synced across machines; hit detection begins |
| 12 (Check-in 2) | Full core loop playable end-to-end; memory diagnostics run |
| 13 | Stretch goals (bots / grenade physics) as time allows |
| 14 (Readiness check) | Fresh-clone build test using only this README; demo rehearsal |
| 15 | Final polish, report, slides, submission |

## Team and contributions

| Area | Owner | Issues |
|---|---|---|
| Core math, world and networking - `Vector2`/`Entity` base classes, `GameWorld`/`GameState` skeleton, ENet `NetworkManager`, match phases | Aditya Miriyala ([@aditya9064](https://github.com/aditya9064)) | #2, #3, #4, #10, #11 |
| Combat - `Weapon`/`Rifle` hitscan, cover checks, grenades and projectiles, AI bots | Khushal Lingamaneni ([@KhushalLingamaneni](https://github.com/KhushalLingamaneni)) | #8, #9, #12, #13 |
| 3D rendering, characters, player and HUD - Godot arena and Blender asset pipeline, operator character models, game window and main loop, first-person `Player`, match HUD | Koushik Cherukuri ([@cherukuri-k](https://github.com/cherukuri-k)) | #5, #6, #7 |

Per-change AI assistance is logged in [docs/ai-use-log.md](docs/ai-use-log.md).

## Documentation

- [Project proposal (PDF)](docs/proposal.pdf) / [source](docs/proposal.md)
- [AI use log](docs/ai-use-log.md)
- [Contributing / branching conventions](CONTRIBUTING.md)
- [Rendering architecture: SFML program vs Godot arena, integration options](docs/rendering-architecture.md)
- [Godot arena: run, dimensions, cover tests, presets](godot/README.md) · [asset pipeline](godot/pipeline/README.md) · [asset licences](godot/assets/MANIFEST.md) · [QA evidence](godot/qa/arena_final_candidate/README.md)

## License

[MIT](LICENSE)
