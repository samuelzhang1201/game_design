# 3D map pipeline (Terrain3D)

The campaign map is built from the pack's Azgaar export
(`data/maps/<id>/`, `assets/maps/<id>/`) at **50 m per pack px** — `beria` is a
128 × 46 km world, a Terrain3D vertex every 20 m, regions of 256 (the ground
kept in memory is whole regions, so small ones keep little beyond the pack). It is the
game's only map (`scripts/map3d/map3d_view.gd`), and its build is committed.

Plugin: `addons/terrain_3d/` (Terrain3D 1.0.2, committed). Renderer: Forward+
(see the traps below).

## Where things live

| Path | What | In git |
|---|---|---|
| `tools/map3d/` | the pipeline scripts (this folder) | yes |
| `assets/3D/model_wip/sources/terrain/polyhaven/` | Poly Haven 4K `.blend` texture sets and `models/` (CC0) | no — local download, `.gdignore` |
| `assets/3D/model_wip/sources/terrain/ambientcg/` | ambientCG Rock023 cliff (CC0), `asset_licenses.txt` | no — local download |
| `assets/3D/terrain/textures/` | packed Terrain3D texture pairs (`*_alb_ht`, `*_nrm_rgh`, 2048 px) | **yes** (2026-10-02: a pull runs the game) — `pack_textures.py` |
| `assets/3D/buildings/` | the settlement house meshes (`<type>/<type>.glb`, each type's references in `assets/3D/model_wip/comfy-out/buildings/<type>/references/`) + `houses.json` | **yes** — by the scripts under "How the shipped meshes are made"; committed like the terrain build itself, so a fresh clone sees settlements |
| `assets/3D/terrain/<map>/bake/` | `height.r32`, `control.r32`, `color.rgba8` (the build's raw inputs), `height_war.r16` (the WAR ROOM's half-float heights), `world.json`, `manor_land.csv`, `fields.png`, `field_edges.png` and `field_marks.png` (per vertex: the metres to a field's edge; its strips' direction and its id), `hedge_lines.png`, `woods.png`, `trees.bin`, `houses.csv`, `streets.csv` (optional: each settlement's own streets and market; without it none are drawn), `town_walls.csv` (the wall each open settlement would have, in the columns of `houses.csv`: what the map draws when the crown walls one, `bake_walls.py`), `quays.csv` (the towns' stone quays; without it none are drawn), previews | **yes** but the three raw inputs (git-ignored: `build_world.gd` reads them once) — `export_manor_land.gd`, `bake_world.py` |
| `scenes/map3d/worlds/<map>.tscn` (2026-10-04: every scene is under `scenes/`, `assets/` holds none) + `assets/3D/terrain/<map>/terrain_assets.tres`, `terrain/`, `rivers.json` | the Terrain3D scene (root metadata `map3d_world`: scale, origin, canvas, sea level, format version), its assets, region data and river courses — DATA only: sun, sky and sea are `scenes/map3d/world_map_3d.tscn`'s | **yes** — `bake_world.py`, `build_world.gd` |
| `assets/3D/terrain/<map>/manifest.json` | what built it (below) | **yes** — `build_world.gd` |

`assets/3D/terrain/<map>/` is the default for the build's DATA; a pack can keep it
elsewhere (`map3d_dir`, below). The world SCENE is always
`scenes/map3d/worlds/<map>.tscn` (`DataRepository.map3d_scene_of`), and
`Map3DWorldLoader.data_dir(scene)` is the one place that finds its data from it
(a world anywhere else, a test fixture, keeps its data beside it).

Runtime game code is `scripts/map3d/` — `Map3DGeometry` (pure: pack px ↔
metres, the camera rig's pose, zoom, tilt, pan, ray to ground),
`Map3DBorders` (pure: live outlines and seams as draped ribbons,
`border_line.gdshader` keeping them a constant screen width) and `Map3DView`,
the map panel's view. It
is a COORDINATOR over `Map3DContext` — what every piece shares — with one
script per layer under `scenes/map3d/world_map_3d.tscn` and a rig, input,
picker, selection and HUD piece beside them: lazy load, the SubViewport
rendering only while shown, settlements placed from live data by
`data/screens/map3d/map3d_settlements.csv`. Tests are in `tests/map3d/` and use a fixture
scene, never the built pack (which a test may not assume is current). Camera values are `balance.csv`
`map3d_*`; the look assets are `scenes/map3d/materials/*.tres`.

## Rebuilding from a clean checkout

**One pack, one command:** `tools/map3d/build_pack.sh [--map ID]` (default:
`data/world/maps.csv`'s `is_default` pack) runs steps 3–5 below in order —
`export_manor_land.gd`, `bake_world.py`, `build_world.gd` — then
`bake_layers.gd` (see Baked layers),
stops at the first failure, and ends with `manifest.json` and `layers/`
written. Its last step is `tools/map_import/routes_ashore.gd --settled`: no
road or trail may lie over the sea or along in a river as this bake draws
it. A course the step had to move changes `routes.csv`, an input of the
bake, so the command fails and is run again; one that cannot be led round
fails it too, and is named. Steps 1–2 (sources and the packed textures) are
shared by every pack and built once. The steps one by one:

1. **Sources** — download the Poly Haven sets named in `pack_textures.py`
   into `assets/3D/model_wip/sources/terrain/polyhaven/` and Rock023 into
   `assets/3D/model_wip/sources/terrain/ambientcg/`. The snow line's `snow_02`, the roads'
   `rocky_trail_02` and the bridges' `medieval_blocks_03` (2026-09-19; the
   first snow, `snow_field_aerial`, read blue-grey and blotchy) are 4K JPEGs
   from the Poly Haven API (`https://api.polyhaven.com/files/<id>`: Diffuse,
   Displacement, nor_gl, Rough), written to
   `<id>_4k.blend/textures/<id>_{diff,disp,nor_gl,rough}_4k.jpg` — the same
   layout the Blender MCP's Poly Haven download leaves; `pack_textures.py`
   takes a set's maps as EXR/PNG or JPEG, and `-- <key>` packs one set. The
   road and bridge sets are not terrain layers: `Map3DView` loads their
   packed pairs itself and draws flat colours without them. A new layer's
   `.import` must copy the others' `[params]` (VRAM `compress/mode=2`): the
   texture array wants one format.
2. **Textures** — `Blender -b --factory-startup --python tools/map3d/pack_textures.py`
   (numpy in Blender; GDScript per pixel on 4K took >10 min).
3. **Manor land** — `Godot --headless --path . -s tools/map3d/export_manor_land.gd [-- --map ID]`
   writes `bake/manor_land.csv` (each manor's starting chief good, decided
   by the game's own `ManorFocus.default_focus`) for the bake's fields.
   Without it every manor is sown as `*` (kitchen gardens only).
4. **Bake** — `python3 tools/map3d/bake_world.py [--map ID] [--jobs N]`
   (about 1 min 50 s on eight cores that other work shares; the Python stages
   after it add 20 s), tuned by
   `data/screens/map3d/map3d_bake.csv` (coast supersample and edge warp, the beach mix,
   river widths and carving — the numbers moved out of the script; the rest
   is still in `bake_world.py` itself, see Open items). Height comes from
   `cells.csv` plus its own ridges and, since 2026-09-24, TERRACES
   (`bake_world.terrace`, `map3d_bake.csv` `terrace_*`: the high ground over
   260 m folded into plateaus and escarpments, look only — the kernel's
   heights stay the cells'), NOT from `world_relief.png` (read only
   for the open sea), whose detail is a 660 m bump every 800 m at
   this scale. The same pass carves rivers into that heightmap and writes
   each course, source to mouth, to `rivers.json` beside the built scene,
   for `Map3DRivers` to draw at runtime. The bake's pure functions have
   their own test: `python3 tools/map3d/test_bake_world.py`. The stages need
   the packages of `tools/requirements-tests.txt` (`python3 -m pip install -r`;
   numba, which compiles the loops that numpy cannot take whole, has ready
   builds for Apple silicon). The settlements' houses and walls are laid out in
   `--jobs` processes, as many as the machine has cores by default: those near
   enough to take each other's ground stay in one process, in order
   (`bake_world.lay_out`), so the bake is byte for byte the same for any number.
   **The patchwork** (`sow_patchwork`): village footprints (built ground by
   the square root of the people, thinning outward), strip FIELDS round
   every settlement within their chief good's reach (`data/screens/map3d/map3d_fields.csv`:
   crops by share, a bake texture and a darkening tint each), laid per
   manor in its own orientation, staggered like brickwork, noise-warped,
   sown densest near the village and thinning outward, soft hedges; and
   every manor cell its own slight shade. Its noise has its own random
   stream, so the rest of the look is untouched; `map3d_bake.csv`
   `field_*`, `hedge_*`, `footprint_*`, `manor_jitter_*`. It also writes `bake/fields.png` (RGB each field's own colour multiplier, A its strip direction, `FIELD_MAP_STEP` vertices a texel), read at runtime — not imported — for the terrain shader's furrows and far fade (`Map3DGroundTint`, `scenes/map3d/ground_look.tres` `furrow_*` / `field_fade*`). **The same pass now also places every settlement's houses** (spec 2026-09-20 §1; `tools/map3d/bake_houses.py`, called from `sow_patchwork` right where the land mask, each burg's population and footprint radius already live, so "never in the sea" is structural) and writes `bake/houses.csv` (world metres, no `y`, plus `rank`, `height_scale`, `stretch` and the `wall` / `roof` tint indices of the settlement's palettes; tuned by `map3d_bake.csv`'s `house_*` keys and `data/screens/map3d/map3d_houses.csv`'s type table; which type stands where comes from `data/screens/map3d/map3d_quarters.csv`, a weight for each type in each quarter: market, street, edge, corner, water, village, farm) — see "House meshes" below for the models those rows place.
   **The farmsteads**: `tools/map3d/bake_farmsteads.py` gives each manor that has no settlement one farm, in rows
   of the same form (`burg_code` is `manor_<cell>`), tuned by `map3d_bake.csv`'s `farmstead_*` keys. `bake_world.py`
   lays them after the fields; run by itself it lays them on the committed bake, says how many found a place, and
   writes the rows where `--to` asks.
   **The castles**: `tools/map3d/bake_castles.py` gives every settlement that has `citadel` in `burgs.csv` a keep at its edge
   on the highest free ground, its front to the market (the square keep in a city or a capital, there across the town from the
   palace; the round one elsewhere), beside it across a court the barracks (not in a village), at the back of the court a stable
   where the ground allows, and a street down to the main street. The town's wall is drawn round it; where the place has no wall,
   the castle has one of its own. A port with a citadel whose ground is a cliff has `pier_cliff` instead, castle and harbour in one
   (`bake_houses.harbour`). Every city has a belfry by its market, where there is a plot for it beside the minster's front: before that front stands nothing but the market. Tuned by `map3d_bake.csv`'s `castle_*` and `pier_cliff_*` keys.
   The **minster** stands in place of the church in two places of the map: the capital of the player's realm and the greatest
   city that is no capital (`bake_streets.minsters`).
   **The works that stand by themselves**: `tools/map3d/bake_works.py` places the ports' cranes (rows of their
   town), the watermills and the windmills (rows under a code of their own, `mill_<settlement or manor>_<which>`),
   tuned by `map3d_bake.csv`'s `crane_*`, `watermill_*` and `windmill_*` keys. A type without a row in
   `map3d_houses.csv` is not placed. A crane's and a watermill's row carry their height (`y_m`), read where the
   type's `seat` is `own`. It runs by itself on the committed bake as the farmsteads do.
   **What furnishes a place**: `tools/map3d/bake_things.py` lays, last of all and each place by a seed of its own
   (so nothing laid before it moves), a market's cross, well and stalls (a capital's fountain), the heaps of goods on
   the markets and behind the quays' walks, a town's smithy at the end of a street, the walled gardens behind some
   merchants' houses, the manor house of a village that is a province's seat, a stable across the yard behind each galleried inn and
   at one end of a manor house, the shipyard of a larger harbour, and the
   haystacks, hay carts and woodpiles of the farmyards, the byres and the mown fields' edges, tuned by `map3d_bake.csv`'s
   `thing_*` keys. They are rows of the place they stand in. The small ones follow the ground (`seat` `ground`): they
   stand only where it falls less than `ground_max_drop_m` across them, and a place with no such spot goes without. A
   garden's trees are the map's own, planted by `bake_trees.py` (`map3d_trees.csv`'s `garden_*` keys).
   The game draws farms and mills in a layer of their own (`scripts/map3d/map3d_layer_farms.gd`): only those near what the
   camera looks at (`balance.csv`'s `map3d_farm_*` keys), one batch a building type, outside the houses' budget.
   In the game `Map3DContext.houses()` gives the settlements alone and `farms()` the farms and mills; a tool or test that
   reads `houses.csv` by burg skips the rows of both (`Map3DHouses.is_lone`).
5. **Scene** — `Godot --headless --path . -s tools/map3d/build_world.gd [-- --map ID]`
   (~2 s, no editor; every tool defaults to `data/world/maps.csv`'s `is_default` pack). Nothing visual is baked into the scene beyond the
   terrain: headless, a MultiMesh saves without its transforms, which is one
   reason settlements are placed at runtime.
   `-- --material-only` re-applies `build_terrain.gd`'s material (`apply_material`:
   dual scaling FIRST, then `SHADER_PARAMS`) and texture tiles (`apply_tiles`) to
   the committed `scenes/map3d/worlds/<map>.tscn` / `terrain_assets.tres` without the raw inputs (2026-10-04;
   a save from script mode drops the `.tres`'s `uid=` lines — restore them from git).
6. **Look / measure** — `Godot --path . -s tools/map3d/shoot.gd -- --camera CameraMid --out /tmp/x.png`;
   the acceptance bench drives the real view —
   `Godot --path . res://scenes/tools/map3d/bench.tscn -- --size WxH` —
   median/mean/p95 frame time per zoom against an 8 ms budget (60 fps; exits
   3 over it).

## House meshes

Settlements stand as clusters of real house meshes (spec 2026-09-20), not the
former black dots. The models are a separate, replaceable layer from where
the bake places them (above): one `.glb` per type in `data/screens/map3d/map3d_houses.csv`, plus
`houses.json` (each type's measured size and triangle count), in `assets/3D/buildings/`.
**These files are committed** — see "Where things live" above — so a fresh clone shows
settlements with no Blender install. They are not part of `build_pack.sh`.

### How the shipped meshes are made

By hand, each by a script with one mason, `palaces/hand_house.py`: four levels of detail in one file, no Blender. What may come from Tripo instead is in `docs/art_team/建筑模型验收标准.md`, "怎么做".

| Script | Builds |
| --- | --- |
| `palaces/build_palaces.py` | the three palaces |
| `churches/build_churches.py` | the four churches; their dressed stone is a surface of its own, `dressed` |
| `churches/build_minster.py` | the minster, of the churches' pieces: two towers at its front, a high nave on flying buttresses, transepts, a square-ended choir. `bake_streets.minsters` says which two places have it |
| `town_hall/`, `market_hall/`, `manor_house/`, `cottages/`, `shop/`, `row_house/`, `galleried_inn/`, `merchant_d/`, `stable/` | the two halls, the manor house, the three cottages and the byre, the shop, the row house, the galleried inn, the merchant's house with two gables, the stable |
| `harbour_crane/`, `watermill/`, `windmill/` | the crane and the mills; treadwheels, wheel and sails are a surface `wheel`, which the house shader turns |
| `castle/` | the two keeps, the barracks, the belfry; their dressed stone is a surface `trim` (`castle/stonework.py`) |
| `street/` | smithy, fountain, walled garden, well, stalls, market cross, barrels, sacks, crates, handcart; one material for all (`street/yard.py`) |
| `farm_things/` | haystack, hay cart, woodpile; one material for all |
| `ships/`, `piers/`, `shipyard/` | the four ships (sails are a surface `cloth`), the three piers (berths and heads: `bake_houses._BERTHS`, `_HEADS`; the rock under the two cliff landings: `piers/rock.py`, in the terrain's own cliff and upland pictures), the shipwright's yard |
| `build_town_houses.py` | the 21 town and farm buildings, from Tommy's own models (Poly Haven CC0 wood, plaster and brick; the archives are not in the repo) |

The dovecote alone has Tripo's shape: `tripo_houses/` (see its README), which runs inside
Blender on the shared kit in `tools/map3d/blender_houses/` (`kit.py`: export, footings, grime;
`textures.py`: the tinted Poly Haven CC0 textures the footings and slate wear). Every
`<type>.glb.import` sets `meshes/force_disable_compression=true` (multi-surface meshes; see
`blender_houses/README.md`). A town building's `.glb` holds its own four levels of detail as surfaces of one
mesh; `house_lods_import.gd` folds them together at import, so Blender shows all four at once. `scale_houses.py` scales a built mesh's vertices to the table's
`footprint_m` and writes the measured `width_m` / `depth_m` / `height_m` / `tris` back into
`data/screens/map3d/map3d_houses.csv` and `houses.json`; `census_house_meshes.py` reports holes
and flipped faces (read-only).

**No AI 3D for the houses** (2026-09-24): Hunyuan3D was removed over its licence
(it excludes the EU, the UK and South Korea), with its whole pipeline. ComfyUI's job ends at the IMAGE: `gen_house_refs.py` renders the
photoreal reference pictures (`assets/imagegen/house_ref_prompts.csv`, on
`generate.py`'s presets, into `assets/3D/model_wip/comfy-out/buildings/<type>/<type>_ref_<model>.png`, or that folder's `references/` where it has one; `cottage_a`'s is the
hand-supplied one and is never overwritten without `--force`) that the houses are
modelled against. A building is SIMPLE REALISM, never toy; roofs are tile or
slate, never thatch.

`check_house_models.py` measures what a calculation can tell of a house as the map draws it up close
(level 0, with its scene's pictures when the file has none):
triangles, texels a metre, slivers and, with its source, how far the reduction moved the surface. The
acceptance standard (`docs/art_team/建筑模型验收标准.md`) asks for the rest. It is run by hand on a new model; CI does not run it on the built ones.

**After replacing any `.glb`, run `Godot --headless --path . --import`**, or
the game keeps loading the previous `.scn` and you will shoot the old mesh.
Godot's glTF importer EXTRACTS each embedded texture to a loose file beside
the `.glb` (`gltf/embedded_image_handling=1`, each imported as Basis Universal,
`compress/mode=4`) and they are COMMITTED: each house type is a scene,
`scenes/models/buildings/<type>.tscn`, inheriting its `.glb`, whose surfaces wear
`house_surface.gdshader` materials referencing those files (2026-10-04;
`house_models.tres` names the scenes). A new house type therefore needs its
scene made in the editor (New Inherited Scene from the `.glb`, a
`house_surface` material per surface with its texture, roughness and `role`
— 1 wall, 2 tile roof, 0 untinted) and entered in `house_models.tres`;
`test_map3d_house_scenes.gd` fails until it is. A re-exported `.glb` keeps its
scene's materials as long as its surfaces keep their order.

## The manifest

`build_world.gd` writes `manifest.json` into the data dir once the scene
has saved: `format_version` (`Map3DWorldLoader.FORMAT_VERSION`, 2 = data
only), `meta` (the root's `map3d_world`) and `built_at` (UTC). A change to a
bake table (`data/screens/map3d/map3d_bake.csv`, `map3d_fields.csv`,
`map3d_houses.csv`) or a bake script needs `build_pack.sh` again. Every stage
records what it was made from in `bake/inputs.json`, and `python3
tools/map3d/bake_inputs.py`, which CI runs, names each stage whose inputs have
changed since; comments, docstrings and `notes` do not count.
`Map3DWorldLoader.status(scene_path)` reads it
before the view loads anything, and the view's notice says honestly why
there is no 3D map and what to run:

| state | when | the view |
|---|---|---|
| `ok` | the manifest's version is the game's and its meta matches the scene's root | loads |
| `legacy` | no `manifest.json` (a build before 2026-09-20; every test fixture) | loads, warns once |
| `missing` | no `scenes/map3d/worlds/<map>.tscn` | "has not been built" + `build_pack.sh --map ID` |
| `stale` | another `format_version`, or a manifest meta that is not the scene's | "built by an older pipeline" + rebuild |
| `bad` | a manifest that is not a JSON object, a scene root without `map3d_world`, or a scene that will not instance | "damaged" + rebuild |

The optional inputs — `rivers.json`, `bake/fields.png`, the packed road and
bridge textures, the pack's `sea_texture` — each warn ONCE when missing
(`Map3DWorldLoader.warn_once`) and the map draws without them.

## Baked layers

Rivers, roads, trails and bridges never move, so the build bakes their
meshes (spec 2026-09-20 §2): `Godot --headless
--path . -s tools/map3d/bake_layers.gd [-- --map ID]`, run by `build_pack.sh`
after `build_world.gd`, opens the built world and saves one `ArrayMesh` per
layer (the bridges a `MeshLibrary`, a mesh for each square of
`map3d_bridge_cell_m`) into `<map3d_dir>/layers/<layer>_<step set>.res` — one set per
distinct step set of `data/screens/ui/graphics_quality.csv` (`road_step_mul` and
`river_step_mul`, e.g. `r100_v100` for high/ultra, `r140_v150` medium,
`r200_v250` low) — and `layers/manifest.json`, the key each set was baked
under (`Map3DLayerBake`). The key covers `Map3DLayerBake.KEYS` (the balance
numbers the geometry depends on: the road and river steps, the river split,
clearance and end fade, the road and trail widths, the route smoothing and
every `map3d_bridge_*`),
the md5 of `rivers.json` and of the pack's `geography/routes.csv`, the world
manifest's `built_at` and the step set. The view uses a set only when it is
COMPLETE (all four files) and its key matches today's inputs; otherwise it
builds the layers at load as before, so a stale bake is never drawn — only
slower to open. Materials are never baked: colours, widths in px and the
shaders' numbers are read at load. After changing any of those inputs, run
`bake_layers.gd` again (or the whole `build_pack.sh`). The key cannot see
the geometry CODE (an exported build need not ship the scripts), so a change
to a geometry script (listed at `Map3DLayerBake.FORMAT`) that can move the
baked vertices bumps `Map3DLayerBake.FORMAT` and re-runs `bake_layers.gd`.
A view that finds a stale
`layers/` warns once and builds at load.

## `map3d_dir`

`data/world/maps.csv`'s `map3d_dir` column says where a pack's 3D build DATA lives (a
`res://` path; empty means `res://assets/3D/terrain/<id>`). The game reads it
through `DataRepository.map3d_dir(id)` (`Map3DView.scene_path_for`), the
GDScript tools through the static `DataRepository.map3d_dir_of(id)`
(`build_terrain.gd` `root()`, `export_manor_land.gd`, `shoot.gd`) and the
Python tools through `tools/packs.py` `map3d_dir(id)` (`bake_world.py`'s
`bake/`). The shared `assets/3D/terrain/textures/` and `trees/` (and the sources in `assets/3D/model_wip/sources/terrain/`) do not
move with it.

## Known traps (macOS)

Those that name GL Compatibility were measured under it; the map draws in
Forward+.

- `Terrain3DData` only initialises inside the tree ("Data not initialized").
- `import_images` slices from a region corner — pad to whole regions.
- `world_background` FLAT/NOISE repeats the map to the horizon — use NONE.
- A fresh `Terrain3DMaterial` saves null shader params (flat grey at runtime);
  `build_terrain.gd` sets every one explicitly.
- BPTC ("high_quality") textures are unsupported → grey terrain; keep
  `high_quality=false` in the textures' `.import`.
- `reload_scene_from_path` on the open terrain scene crashed Apple's GL
  shader compiler.
- The editor camera needs `editors/3d/default_z_far` ≈ 400000 at this scale.
- A shader that references `ALPHA_SCISSOR_THRESHOLD` anywhere — even in a
  branch that never runs — pushes the WHOLE material into an alpha-scissor
  pipeline under Compatibility and silently blanks its blended rendering, no
  error emitted: keep a shadow-only variant in its own file rather than one
  shader gated by a uniform (cloud_deck.gdshader / cloud_shadow.gdshader).
- A `Color` shader uniform set from GDScript passes STRAIGHT THROUGH under
  GL Compatibility (measured: 0.5 renders as 128/255 under a Linear
  tonemap, with or without `source_color`) — hand a `terrain_palette` hex
  in raw, never `srgb_to_linear()`'d. What moves an unshaded or EMISSION
  colour is the environment's Filmic tonemap, which LIFTS it (0.5 -> 162),
  more in the darker channels: fit the emission to the tonemap
  (`map3d_sea_emission_gamma` / `map3d_river_emission_gamma` > 1, sampled
  against the palette) and refit if the tonemap changes.
- Terrain3D's `mipmap_bias` material param is a DERIVATIVE MULTIPLIER, not a
  mip-level offset like a texture import's own bias field — 1.0 is neutral,
  under 1.0 sharpens (`build_terrain.gd` uses 0.85).

## Performance tiers

`data/screens/ui/graphics_quality.csv` holds four rows — `low`, `medium`, `high`,
`ultra` — each a render scale, shadow/cloud/mesh settings and the step
multipliers for lines, roads and rivers (`Map3DQuality`). A first run
detects a tier from the GPU's name (integrated Intel/AMD, llvmpipe → low;
base Apple M-series, GTX ≤ 10xx, MX → medium; else high); the settings'
Graphics page cycles auto → low → medium → high → ultra → auto and saves
the choice to `user://settings.cfg`.

The bench (`tools/map3d/bench.gd`) gates each tier against its own row:

```
Godot --path . res://scenes/tools/map3d/bench.tscn -- \
    --size 3024x1964 --quality high --out tools/map3d/baselines/bench_runs.csv
```

`--quality low|medium|high|ultra` forces the tier before the view loads
(`Map3DQuality.forced`); `--render-scale X` overrides just the render scale
on top of it; `--out FILE` appends every row (size, tier, label, median/
mean/p95 ms, draw calls, primitives) to a CSV; `--layer manors|heights|
military` lights that bottom-bar tab first, so a theme's ground and HUD are
priced too. The budget is the tier row's `bench_budget_ms`; a WARNING prints
if `--size` does not match the row's own `bench_size` (the gate is only
meaningful at the size it names). Exit 0 at or under budget, 3 over it.

**Still or panning** (`--pan`, final review 2026-09-20). Without `--pan` the
camera stands STILL for the whole row, so everything the view cuts once per
camera pose — the output badges, the army counters, the kingdom names, the
landmark marks, the hover pick and the HUD's own redraw — is computed on the
row's first frame and never again: a still number prices the GPU and the
clock, not the per-move CPU. `--pan` pans the ground a little EVERY measured
frame (through the rig's own `pan_by`, the drag's path) and asks for a hover
pick at a wandering pointer, so all of it is paid per frame as it is while the
player drags the map; the pan oscillates, so the framing stays where the row
put it. A run is one or the other, and its rows are labelled `[pan]` (and
`[manors]` / `[heights]` / `[military]` for a `--layer` run) so one `--out`
CSV can hold them all.
**The opening.** The rows begin as a player comes to them: the title's sweep, the
landing on the table and a zoom in with the wheel come first, unmeasured (not with
`--battle-arm`). Carried from the start straight to the closest view instead, the camera
meets frames of 13 to 20 ms for its first 60 or so, and the first row alone reads high
(a 95th percentile of 17.1 to 17.5 ms). What a leap costs is a question of its own and
in none of the rows.
**The hour** (`--hour H`). The map's sky turns with the date, so the
bench holds it at noon; `--hour 0` prices the night, with the fires and the
windows lit, and `--hour 0 --switch FireShadows` what the fires' shadows cost of
it. Only `--days` and `--load` let it turn.
**Zooming** (`--zoom`). The rows above settle on a pose before they measure, so
a hitch while the zoom crosses a level of detail is in none of them. `--zoom`
first turns the wheel in from the view a reign opens with, the zoom every player
makes, then takes the camera from the farthest zoom to the closest three times. It
prints each one's slowest frames: the height, the script's and the draw's share, the
draw calls, the grass tiles laid. It gates nothing and always exits 0.
**Stops** (`--days N`). Play itself: N days at top speed, months' ends and battles
included, the camera carried to another regiment every 900 frames. It prints
every frame over 50 ms with what fell in it, then how many frames passed 33, 50
and 100 ms. It gates nothing either.
**Load** (`--load S`). What the game takes of the processor, not what a frame costs: a
capped frame waits for its turn, so a frame's time hides it. S seconds of a reign are
played at 4x, then 1,000 m (the regiments are figures) and 4,500 m (they are symbols) are
each held 12 seconds at 60 fps, with the clock stopped and at 4x, and each row prints the
main thread's and all threads' CPU time as a share of one core. That moves with the
processor's speed (a low battery, other programs), so on a Mac the row also prints the
instructions a frame ran: compare two versions by those. `--sample DIR` also writes each row's call tree there
(macOS `sample`), which slows the game it looks at. It gates nothing either.

**`--out` must land under `tools/map3d/baselines/` (which carries its own
`.gdignore`) or a scratch path — a bare CSV anywhere else under `res://`
gets auto-imported as a Translation resource and litters the folder with
`.import` / `.translation` sidecars, same trap as `data/`'s (see CLAUDE.md).**

Two things to know when reading a run on a Mac: Godot's Metal backend gives no GPU
timestamps, so "gpu view" and "gpu root" read 0; and the window opens shorter than
asked now and then, when the display clamps it, so read the bench's `window` line
before trusting a row.

**Measured 2026-12-26** (a row with another date in it, on that one), `main` at 2bef4813d, Apple
M5 Pro on mains, tier `high`. Median / p95 of a frame in ms, with every layer on; 60 fps allow
16.7 ms, the tier's own budget is 12:

| 3024×1964 | near (100 m) | close (300 m) | play (4,500 m) | mid (24 km) | far |
|---|---|---|---|---|---|
| still (2026-12-24, eb8a00c61) | 7.2 / 9.7 | 8.1 / 8.9 | 9.5 / 10.7 | 7.4 / 8.7 | 5.3 / 7.3 |
| `--pan` | 8.0 / 9.9 | 7.8 / 8.0 | 8.0 / 10.2 | 9.3 / 11.1 | 5.3 / 5.3 |
| `--pan`, again | 8.1 / 10.3 | 7.8 / 8.0 | 8.0 / 10.5 | 10.0 / 11.8 | 5.3 / 5.6 |
| `--pan --layer manors` | 8.2 / 8.9 | 7.5 / 9.6 | 8.1 / 10.3 | 10.0 / 12.7 | 5.5 / 5.6 |
| `--pan --layer manors`, again | 8.2 / 8.9 | 7.5 / 9.2 | 8.1 / 10.5 | 10.1 / 12.6 | 5.5 / 5.8 |
| `--pan --battle-arm foot` (2026-12-24) | 5.7 / 11.0 | 7.7 / 11.2 | 8.6 / 12.6 | 10.6 / 12.7 | 5.4 / 10.1 |

The displays were asleep on the 26th, so no frame waited for one.

- **Zoom** (`--zoom`, 2560×1440): no frame over 13.6 ms with the wheel from the opening view,
  none over 11.3 in the three passes after it.
- **Play** (`--days 90`, 2026-12-24): median 9.7 ms, p99 12.6; of 18,645 frames 31 took over 33 ms
  and two over 50, both just after the camera was carried to another regiment.
- **Load** (`--load 180`, 2560×1440, 60 fps): the main thread takes 28 % of a core at
  1,000 m and 20 % at 4,500 m with the clock stopped, 33 % and 22 % at 4x.

Only `high` was measured. This machine is well above every tier's target hardware, so
**one run on a PC with an integrated GPU is needed before shipping**.

## Open items before the 3D map ships

- `build_terrain.gd`'s look constants (textures, material, sky, sea) still
  live in the script, not a CSV; `data/screens/map3d/map3d_bake.csv` moved the bake's
  shore, coast-edge, beach and river numbers out of `bake_world.py`, but the
  remaining bake constants (ridges, biome mix, far colours) are still in
  `bake_world.py`.
- The `low` tier's `world` column still reads `full`: the optional LITE
  terrain build (a coarser heightmap and a smaller control map for an
  integrated GPU, Task 23 of the 2026-09-20 refactor plan) was SKIPPED and
  never built. Until it exists, `low` differs from `high` only in the render
  scale, the shadows, the clouds, the mesh and the line steps.

## Woods and aerial ground (look route, 2026-09-30)

- **What stands where is asked of one map**, `taken_ground.py`: the roads and
  trails as they are drawn (smoothed, at their drawn width), the rivers, and
  every building. `bake_world.settle` begins it with the pack's ways and each
  settlement adds its own; `bake_trees.py` reads it back from `rivers.json`
  and `houses.csv`. Distances are exact, never read off the 20 m vertices. A
  new thing the bake stands on the ground asks this map too.
- **A settlement is laid out by its streets** (`bake_streets.py`, numbers
  `street_*`). First the ground under it is eased into a shelf
  (`ease_ground`). Then, in this order: the drawn roads that pass are its main
  streets, and where none does one street runs along the slope; the market lies
  beside them with the church on its far side, a town hall at its head and a
  market hall on it where the town has the people for them
  (`street_hall_people`, `street_square_people`); a capital's palace takes high
  ground near the edge; side streets and back lanes make the blocks; the houses
  stand along them from the middle outward, wall to wall in a town, with yards
  and sheds in a village; the wall is drawn round them (`bake_houses.fortify`);
  a few houses line the roads outside the gates. No street climbs steeper than
  `street_grade_max`: it bends along the slope, or ends. How many houses a place
  has follows its kind and its people. The streets are written to
  `bake/streets.csv` (rank 0 main, 1 side, 2 lane, 3 the market's corners).
- **A town's quays** (`bake_quays.py`, numbers `quay_*`), asked by `bake_world.quay_banks`.
  A quay follows the shore wherever a building stands behind it with no town wall between,
  on to where the wall comes down to the water. Only a laid town tells where that is, so
  the towns are laid once, the ground behind their quays is brought to the walk's height
  and the walk is taken as a way, and those towns are laid again on it. A port's pier runs
  square off the quay's face. The vertices stand wider apart (20 m) than a walk is deep
  (14 m), so the ground is fitted to the walk and then pressed down until no triangle of
  it stands over the paving or out of the water before the face, whichever way the terrain
  cuts the square: behind a walk the ground may lie lower than it, never on it. `bake/quays.csv` has one level stage a row, the water on the
  right of the way, with the gaps in its edge for a pier or a flight of steps. Where the
  water stands higher than the bank there is no quay, and the bake says so.
- **The water's edge** is where the ground's triangles cross the water's plane, so it is a
  smooth line only where the ground leaves the water gently on both sides
  (`bake_world.shore_heights`: `shore_m` over `coast_ramp_m`). Ground that stands high one
  vertex from the water draws the edge along the grid's corners, in saw teeth. So whatever
  fills ground near the water keeps that strand: the shelves (`bake_streets.ease_ground`)
  leave it alone, and a landmark's terrace is filled no higher than it
  (`bake_houses.level_pad`, `house_pad_shore_rise`).
- **A castle's court** is levelled after the landmarks' terraces (`bake_castles.court`,
  `castle_level_*`), for the terrace of a church beside it runs out under it.
- **Low ground** stands over the water beside it (`landform.dry_land`, `river_bank_*`), so
  no sea or river shows through a meadow.
- **The land** (`landform.py`). The low ground keeps only a share of its height
  (`relief_low_*`), so the plains are gentle and the peaks as high as their
  cells. Each river lays a valley whose sides steepen until they meet the hill
  (`valley_*`): there is no reach at which a bank ends, so no wall and no bowl
  at a source. Running water then carves the hills down to those rivers
  (`erosion_*`), its ways drawn afresh each round so that no gully keeps to the
  grid. All of it is look only: the kernel's heights stay the cells'.
- **Woods** are `bake_trees.py` (run by `build_pack.sh` after `bake_world.py`;
  ~15 s; it reads the committed `bake/height_war.r16` and never the raw
  `height.r32`, so it plants the same wood on any checkout): tree CLUMPS on a seeded
  blue-noise (Poisson-disk) set no two nearer than `poisson_r_m`, kept by each
  biome's woodedness (`data/screens/map3d/map3d_trees.csv`), gathered by a grove noise into
  woods with an edge, capped inside and opened by glades, never in water, on
  a sown field, a road, a river bank, a settlement, a cliff or above the tree
  line (`test_bake_trees.py` checks the built pack). What a clump draws at
  random comes from its own place, so a clump lost in one spot changes no
  other. Each clump is a SPECIES
  of `data/screens/map3d/map3d_tree_species.csv`, picked by the ground under it. It writes
  `bake/trees.bin` (x, y, z, yaw, scale, species kind) and `bake/woods.png`
  (the canopy's share and its conifer share per 40 m texel). `Map3DLayerTrees`
  draws the clumps as photo cards, one MultiMesh per 2 km square, level of
  detail and number of crowns in a clump (`Map3DTreeCards`: how a clump's crowns
  stand is read by the shader from one texture), shown by Godot's own visibility ranges and hidden whole past
  `map3d_lod_trees_m`: built once at load, nothing per frame. Past them the
  ground's canopy tint (`Map3DGroundTint`'s woods stage, `ground_look.tres`
  `wood_*`) carries the wood.
- **Sky occlusion** (`bake_relief_ao.py`, visual review 2026-10-05): from
  `bake/height_war.r16`, how much of the sky each 40 m texel sees (horizon
  search along `data/screens/map3d/map3d_bake.csv` `relief_ao_dirs` directions out to
  `relief_ao_radii_m`, blurred by `relief_ao_blur_texels`), written to
  `bake/relief_ao.png` on the woods grid. `Map3DGroundRelief`'s stage
  darkens the ground by it (`ground_look.tres` `relief_ao`, 0 off): the
  valleys and a terrace's foot read darker, with no direction, so the turning
  sun is never contradicted. One texture fetch; `test_bake_relief_ao.py`.
- **Aerial ground layers** (`aerial_meadow`, `aerial_canopy`,
  `aerial_upland`) replace `leafy_grass` and `rocky_trail` — see
  `assets/3D/model_wip/sources/terrain/aerial/README.md`. `pack_aerial.py` makes a picture seamless
  (an offset cross-fade that keeps its contrast, after taking out the
  photograph's own slow light) and writes the two maps AND their `.import`
  with the VRAM compression every Terrain3D layer must share.
