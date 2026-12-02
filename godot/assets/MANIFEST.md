# Asset manifest — Fireteam: Skirmish (Godot arena)

Every asset the arena uses, where it came from, and its licence. The third-party
arena assets listed below are CC0 1.0 (public domain); their sources are recorded
here for provenance. The generated arena meshes come from the project's Blender
scripts. Player and weapon assets are outside this arena manifest; see the
[C++ integration guide](../cpp/README.md#animated-viewmodel-attribution) for the
animated viewmodel's attribution and license.

## Downloaded — PBR textures (ambientCG, CC0) — `godot/textures/`
| Folder | ambientCG asset | Maps | Used by |
|---|---|---|---|
| `concrete/` | **Concrete034** | color, normal, rough | walls, floor slab, barriers, portal, spawn bays |
| `metal/` | **Metal032** | color, normal, rough | olive equipment surfaces |
| `fabric/` | **Fabric062** | color, normal, rough, ao | sandbags |
| `foliage/ivy_leaf.png` | from the MegaKit atlas `Leaves_NormalTree_C` (CC0) | albedo + alpha | ivy strands, bush recolour |

Resolution 1K JPG. Re-download: `python -I godot/pipeline/fetch_assets.py`.

## Downloaded — lighting (Poly Haven, CC0)
| File | Source |
|---|---|
| `hdri/sky.hdr` | **kloofendal_48d_partly_cloudy_puresky**, 2K HDR — sky + ambient in `scenes/arena.tscn` |

## Strike Yard rail terminal

The engine hall, railcars, water tower, terrain and loading ramps are project-authored
geometry. The terminal uses these [CC0 assets from Poly Haven](https://polyhaven.com/license).

| Use | Source assets | Local package |
|---|---|---|
| Walls and cladding | [Factory Brick](https://polyhaven.com/a/factory_brick), [Factory Wall](https://polyhaven.com/a/factory_wall), [Rusty Corrugated Iron](https://polyhaven.com/a/rusty_corrugated_iron) | 1K colour, OpenGL normal and roughness JPGs in `godot/textures/` |
| Ground surfaces | [Worn Asphalt](https://polyhaven.com/a/worn_asphalt), [Hangar Concrete Floor](https://polyhaven.com/a/hangar_concrete_floor), [Gravel Stones](https://polyhaven.com/a/gravel_stones) | 1K colour, OpenGL normal and roughness JPGs in `godot/textures/` |
| Street and shop props | [Concrete Road Barrier 02](https://polyhaven.com/a/concrete_road_barrier_02), [Barrel 03](https://polyhaven.com/a/barrel_03), [Hand Truck](https://polyhaven.com/a/hand_truck), [Portable Generator](https://polyhaven.com/a/portable_generator), [Hanging Industrial Lamp](https://polyhaven.com/a/hanging_industrial_lamp), [Portable Welding Cart](https://polyhaven.com/a/portable_welding_cart) | glTF meshes and their 1K textures bundled as GLBs in `godot/assets/models/terminal/` |
| Exterior sky and workshop glazing | [Industrial Sunset 02 (Pure Sky)](https://polyhaven.com/a/industrial_sunset_02_puresky), [Machine Shop 02](https://polyhaven.com/a/machine_shop_02) | 2K lighting panorama in `godot/assets/hdri/terminal_yard.hdr` and tone-mapped interior in `godot/textures/workshop/interior.jpg` |

## Downloaded — vegetation & rocks (Quaternius, CC0) — `models/nature/`
**Stylized Nature MegaKit** (free/standard), <https://opengameart.org/content/stylized-nature-megakit>,
CC0 1.0. Converted by `pipeline/convert_nature.py` to `<name>.gltf` + `<name>.bin` with one shared
`nature/textures/` folder (the kit's trees share a bark atlas, the rocks a rock atlas — stored once,
≈17 MB instead of 54 MB of embedded copies); see `nature/CREDITS.txt`.

| Model (`.gltf` + `.bin`) | Used in scene |
|---|---|
| `CommonTree_1..5` | yes — three-depth tree belt (native heights 7.0–9.4 m, rescaled) |
| `Bush_Common_Flowers` | yes — shrubs (flower surface recoloured green in-engine) |
| `Rock_Medium_1..3`, `Pebble_Round_1/3/5` | yes — boulders and pebbles |
| `Bush_Common` | converted, not placed (autumn-red atlas) |
| `Fern_1`, `Grass_Common_Tall`, `Grass_Wispy_Tall` | converted, not placed |

Shared textures: `nature/textures/Bark_NormalTree(.png|_Normal.png)`, `Leaves_NormalTree_C.png`,
`Leaves_TwistedTree_C.png`, `Flowers.png`, `Leaves.png`, `Grass.png`, `Rocks_Diffuse.png`,
`PathRocks_Diffuse.png` (all from the MegaKit, CC0). Their `.import` files are committed with
`mipmaps/generate=true`; with that setting the render is pixel-identical to the former GLBs.

## Generated — meshes (Blender 4.2 Python → GLB, project-authored) — `models/`
| GLB | Generator | Used in scene |
|---|---|---|
| `barrier_tall`, `barrier_low`, `barrier_L` | `gen_assets.py` | yes — bevelled concrete cover |
| `crate`, `case` | `gen_assets.py` | yes — crate clusters, spawn-bay cases |
| `barrel` | `gen_assets.py` | yes — barrel groups |
| `sandbag_pile` | `gen_assets.py` | yes — straight piles and curved arcs |
| `canopy`, `rock`, `spawn_arch` | `gen_assets.py` | no — superseded (canopy is now built procedurally in `build_arena.gd`) |
| `ivy` | `gen_vegetation.py` | yes — wall-top ivy |
| `tree_a`, `tree_b`, `tree_c`, `shrub` | `gen_vegetation.py` | no — superseded by the MegaKit |
| `terrain` | `gen_terrain.py` | yes — vertex-coloured ground |

Unused GLBs are kept because the generators are deterministic and the repeatability
test hashes the whole set; they cost < 1 MB in total.

## Reference images — `art/references/`
The concept renders the arena was matched against are **not committed** (redistribution
rights unconfirmed) and are not used at runtime; see `art/references/README.md`.

## Tools (not redistributed)
| Tool | Licence |
|---|---|
| Blender 4.2.23 LTS | GPL (tool only; outputs are ours) |
| Godot 4.7.2 | MIT |
