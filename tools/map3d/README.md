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
| `assets/3D/buildings/` | the settlement house meshes (`<type>/<type>.glb`, each type's references in `assets/3D/model_wip/comfy-out/buildings/<type>/references/`) + `houses.json` | **yes** — `tripo_houses/`; committed like the terrain build itself, so a fresh clone sees settlements |
| `assets/3D/terrain/<map>/bake/` | `height.r32`, `control.r32`, `color.rgba8` (the build's raw inputs), `height_war.r16` (the WAR ROOM's half-float heights), `world.json`, `manor_land.csv`, `fields.png`, `field_edges.png` and `field_marks.png` (per vertex: the metres to a field's edge; its strips' direction and its id), `hedge_lines.png`, `woods.png`, `trees.bin`, `houses.csv`, `streets.csv` (optional: each settlement's own streets and market; without it none are drawn), `quays.csv` (the towns' stone quays; without it none are drawn), previews | **yes** but the three raw inputs (git-ignored: `build_world.gd` reads them once) — `export_manor_land.gd`, `bake_world.py` |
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
`bake_layers.gd` (see Baked layers), with `GDAI_MCP_SERVER_PORT=3999` set,
stops at the first failure, and ends with `manifest.json` and `layers/`
written. Steps 1–2 (sources and the packed textures) are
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
3. **Manor land** — `GDAI_MCP_SERVER_PORT=3999 Godot --headless --path . -s tools/map3d/export_manor_land.gd [-- --map ID]`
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
   **The works that stand by themselves**: `tools/map3d/bake_works.py` places the ports' cranes (rows of their
   town), the watermills and the windmills (rows under a code of their own, `mill_<settlement or manor>_<which>`),
   tuned by `map3d_bake.csv`'s `crane_*`, `watermill_*` and `windmill_*` keys. A type without a row in
   `map3d_houses.csv` is not placed. A crane's and a watermill's row carry their height (`y_m`), read where the
   type's `seat` is `own`. It runs by itself on the committed bake as the farmsteads do.
   **What furnishes a place**: `tools/map3d/bake_things.py` lays, last of all and each place by a seed of its own
   (so nothing laid before it moves), a market's cross, well and stalls (a capital's fountain), the heaps of goods on
   the markets and behind the quays' walks, a town's smithy at the end of a street, the walled gardens behind some
   merchants' houses, the manor house of a village that is a province's seat, the shipyard of a larger harbour, and the
   haystacks, hay carts and woodpiles of the farmyards, the byres and the mown fields' edges, tuned by `map3d_bake.csv`'s
   `thing_*` keys. They are rows of the place they stand in. The small ones follow the ground (`seat` `ground`): they
   stand only where it falls less than `ground_max_drop_m` across them, and a place with no such spot goes without. A
   garden's trees are the map's own, planted by `bake_trees.py` (`map3d_trees.csv`'s `garden_*` keys).
   The game draws farms and mills in a layer of their own (`scripts/map3d/map3d_layer_farms.gd`): only those near what the
   camera looks at (`balance.csv`'s `map3d_farm_*` keys), one batch a building type, outside the houses' budget.
   In the game `Map3DContext.houses()` gives the settlements alone and `farms()` the farms and mills; a tool or test that
   reads `houses.csv` by burg skips the rows of both (`Map3DHouses.is_lone`).
5. **Scene** — `GDAI_MCP_SERVER_PORT=3999 Godot --headless --path . -s tools/map3d/build_world.gd [-- --map ID]`
   (~2 s, no editor; every tool defaults to `data/world/maps.csv`'s `is_default` pack). Nothing visual is baked into the scene beyond the
   terrain: headless, a MultiMesh saves without its transforms, which is one
   reason settlements are placed at runtime.
   `-- --material-only` re-applies `build_terrain.gd`'s material (`apply_material`:
   dual scaling FIRST, then `SHADER_PARAMS`) and texture tiles (`apply_tiles`) to
   the committed `scenes/map3d/worlds/<map>.tscn` / `terrain_assets.tres` without the raw inputs (2026-10-04;
   a save from script mode drops the `.tres`'s `uid=` lines — restore them from git).
6. **Look / measure** — `Godot --path . -s tools/map3d/shoot.gd -- --camera CameraMid --out /tmp/x.png`;
   the acceptance bench drives the real view —
   `GDAI_MCP_SERVER_PORT=3999 Godot --path . res://scenes/tools/map3d/bench.tscn -- --size WxH` —
   median/mean/p95 frame time per zoom against an 8 ms budget (60 fps; exits
   3 over it).

## House meshes

Settlements stand as clusters of real house meshes (spec 2026-09-20), not the
former black dots. The models are a separate, replaceable layer from where
the bake places them (above): one `.glb` per type in `data/screens/map3d/map3d_houses.csv`, plus
`houses.json` (each type's measured size and triangle count), in `assets/3D/buildings/`.
**These files are committed** — see "Where things live" above — so a fresh clone shows
settlements with no Blender install. They are not part of `build_pack.sh`.

### The shipped meshes are Tripo 3D generations

Every type but the three palaces, which `palaces/build_palaces.py` builds without Blender, the town hall, the market hall, the harbour crane, the watermill, the windmill, the three cottages, the byre, the manor house, the haystack, the hay cart, the woodpile, the two keeps, the barracks, the belfry and all that stands in the streets (smithy, fountain, walled garden, well, stalls, market cross, barrels, sacks, crates, handcart), which `town_hall/build_town_hall.py`, `market_hall/build_market_hall.py`, `harbour_crane/build_harbour_crane.py`, `watermill/build_watermill.py`, `windmill/build_windmill.py`, `cottages/build_cottages.py`, `manor_house/build_manor_house.py`, `farm_things/build_farm_things.py`, `castle/build_keeps.py`, `castle/build_barracks.py`, `castle/build_belfry.py` and the builders in `street/` build with the same mason (four levels of detail in one file, `palaces/hand_house.py`; the crane's treadwheels, the watermill's wheel and the windmill's sails are a surface of their own, `wheel`, which the house shader turns; the dressed stone of the castle's buildings is one too, `trim`, `castle/stonework.py`; the things of the streets share one material, `street/yard.py`, and those of the farmyard another, `farm_things/build_farm_things.py`), the four churches, which `churches/build_churches.py` builds likewise (their dressed stone is a surface of its own, `dressed`), the four ships, the three piers and the shipwright's yard, which `ships/build_<type>.py`, `piers/build_<type>.py` and `shipyard/build_shipyard.py` build the same way (a ship's sails are a surface of their own, `cloth`; the piers' berths and heads are `bake_houses._BERTHS` and `_HEADS`), and the 21 town and farm buildings, which `build_town_houses.py` takes from Tommy's own models (Poly Haven CC0 wood, plaster and brick; the archives are not in the repo), is built by `tools/map3d/tripo_houses/` (see its README), which runs inside the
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
meshes (spec 2026-09-20 §2): `GDAI_MCP_SERVER_PORT=3999 Godot --headless
--path . -s tools/map3d/bake_layers.gd [-- --map ID]`, run by `build_pack.sh`
after `build_world.gd`, opens the built world and saves one `ArrayMesh` per
layer into `<map3d_dir>/layers/<layer>_<step set>.res` — one set per
distinct step set of `data/screens/ui/graphics_quality.csv` (`road_step_mul` and
`river_step_mul`, e.g. `r100_v100` for high/ultra, `r140_v150` medium,
`r200_v250` low) — and `layers/manifest.json`, the key each set was baked
under (`Map3DLayerBake`). The key covers `Map3DLayerBake.KEYS` (the balance
numbers the geometry depends on: the road and river steps, the river split,
clearance and end fade, the road and trail widths, the route smoothing and
every `map3d_bridge_*` but `max_view_m`, which is only the material's fade),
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
- A second Godot process steals the editor's gdai port 3571: launch tools with
  `GDAI_MCP_SERVER_PORT=3999`.
- The editor camera needs `editors/3d/default_z_far` ≈ 400000 at this scale.
- gdai `execute_editor_script` times out after 5 s while the script runs on:
  write a marker file at the end and poll for it.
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
GDAI_MCP_SERVER_PORT=3999 Godot --path . res://scenes/tools/map3d/bench.tscn -- \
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
**The hour** (`--hour H`). The map's sky turns with the date, so the
bench holds it at noon; `--hour 0` prices the night, with the fires and the
windows lit, and `--hour 0 --switch FireShadows` what the fires' shadows cost of
it. Only `--days` and `--load` let it turn.
**Zooming** (`--zoom`). The rows above settle on a pose before they measure, so
a hitch while the zoom crosses a level of detail is in none of them. `--zoom`
takes the camera from the farthest zoom to the closest three times and prints
each pass's slowest frames: the height, the script's and the draw's share, the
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

Gates, run 2026-09-20 on the dev machine (Apple Silicon, GL Compatibility;
`tools/map3d/baselines/bench_runs.csv` has the full per-layer breakdown).
**STILL camera** — the GPU and the clock, none of the per-move CPU:

| tier | size | budget | WORST (all on) | WORST (`--layer manors`) | WORST (`--layer heights`) |
|---|---|---|---|---|---|
| high | 3024×1964 | 8.00 ms | 6.87 ms | 7.01 ms | 6.95 ms |
| medium | 1920×1080 | 6.00 ms | 2.46 ms | 2.57 ms | 2.49 ms |
| low | 1920×1080 | 4.00 ms | 1.47 ms | 1.49 ms | 1.47 ms |

**PANNING** (`--pan`, added in the final review of 2026-09-20 — the same
machine, later the same day, with the Godot editor open; `high` re-measured
still at 7.34 ms in that session, so read the pan column against 7.34, not
against 6.87):

| tier | size | budget | WORST (all on, `--pan`) | WORST (`--layer manors --pan`) |
|---|---|---|---|---|
| high | 3024×1964 | 8.00 ms | **9.05 ms — OVER** | **12.30 ms — OVER** |
| medium | 1920×1080 | 6.00 ms | 3.42 ms | not measured |
| low | 1920×1080 | 4.00 ms | 2.50 ms | not measured |

**Forward+ (2026-09-24, the look route's Phase 0/1 — supersedes the two
tables above for today's renderer).** The map left GL Compatibility for
Forward+ (by decision), tilted its camera (more ground in view), and gained SSAO
(now faded over the whole view: Godot's default 50–300 m fade had switched
it off on every map view), depth haze and AgX. Two things change how to read
the bench: Godot's Metal backend gives no GPU timestamps, and **macOS holds a
windowed Metal app at the display's refresh whatever the vsync mode**, so on
this Mac no row reads under ~8.33 ms (120 Hz) — a row at that floor means
"holds the refresh", not a cost. Budgets moved with it (graphics_quality.csv
notes): low / medium 8.5 ms (hold the floor), high 12, ultra 12.5 ms.

| tier | size | budget | still near / mid / far | pan near / mid / far |
|---|---|---|---|---|
| ultra | 3024×1964 | 12.5 ms | 11.51 / 11.05 / 10.32 | 11.46 / 11.01 / 10.54 |
| high | 3024×1964 | 12 ms | 11.12 / 9.87 / 9.46 | 11.14 / 10.32 / 9.82 |
| medium | 1920×1080 | 8.5 ms | at the floor | at the floor |
| low | 1920×1080 | 8.5 ms | at the floor | at the floor |

Priced at `high`, near (`--tier` overrides one tier column): SSAO ~1.9 ms,
MSAA 4x ~1.2 ms, houses ~2.5 ms, sun shadows ~2 ms; `ssao_quality` barely
matters and `render_scale` 0.85 takes 11.1 → 9.5 ms (the frame is fill-bound
at Retina size). Found on the way: a drag cost ~48 ms a frame at mid/far under
EITHER renderer since the houses' 5×5 ground sampling of 2026-09-24 — every
visible house re-sampled on each rebuild; the seat is now kept per house.

**Battle site (2026-11-22, `--battle-arm foot`, still).** Ultra read
24.6 ms (near 14.7 / mid 24.6 / far 16.7) at 3024×1964 and ~13 ms near even
at home: it kept MSAA 4x and SSAO past `map3d_close_effects_m` and drew every
Retina pixel. Priced in one process, A/B interleaved: high's `far_*` took mid
24 → 13 ms and far 19 → 10.5; the 1.8 pixel cap took near ~14 → ~10; SSIL,
`ssao_quality` and the 64/8 terrain mesh are each under 1 ms. Ultra now wears
high's `far_*` and `max_px_scale`:

| tier | size | budget | near / mid / far |
|---|---|---|---|
| ultra | 3024×1964 | 12.5 ms | 11.27 / 10.85 / 8.20 (again: 11.81 / 11.26 / 8.29) |
| high | 3024×1964 | 12 ms | 10.96 / 10.25 / 8.33 |
| medium | 1920×1080 | 8.5 ms | 6.91 / 5.28 / 3.20 |
| low | 1920×1080 | 8.5 ms | 8.08 / 3.28 / 2.65 |

The window opens shorter than asked now and then (3024×1704 when the display
clamps it): read the bench's `window` line before trusting a row.

**(Compatibility, 2026-09-20:) The `high` tier does not clear its 8 ms budget while the map is being
dragged.** It is reported, not tuned away (whether the
budget, the tier's contents or the per-move work moves is a decision to make): a drag costs ~1.7 ms
a frame on top of the still figure with no theme up, and ~5 ms with MANORS up
— the manor edges and the ground tint push the draw calls from 433 to 699,
and the HUD's own per-move share is ~1.6 ms of it. 110 fps and 81 fps are
still comfortably playable; what the numbers say is that the 60 fps gate has
no headroom left at `high` on a machine well above the tier's floor, which the
still figures had hidden. Memoising the badges and the counters per camera
pose (the same final review) already took 0.5–1.0 ms a frame off the MANORS
pan figure (12.81 → 12.30 ms mid, 8.78 → 7.80 ms far).

Every still gate passed with wide headroom on this machine (an Apple Silicon
GPU, well above every tier's target hardware), so no tier's CSV row was
tuned. As the spec notes (§4): this is the M5 Pro to Iris Xe / low-end APU
gap — **one real run on an integrated-GPU machine is recommended before
shipping**, since a GPU actually AT a tier's floor may not clear its budget
by the same margin.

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
- **The bench's headline numbers were STILL-camera numbers** until
  2026-09-20's `--pan` (above), and `high` does not clear its budget while
  the map is dragged (9.05 ms plain, 12.30 ms under MANORS, against 8.00 ms).
  Nothing was retuned: whether the budget, the tier's
  contents or the per-move work gives is a decision to make.
- **House clusters add measured cost, honestly reported.** Under `--pan`
  (the drag figure — see "Still or panning" above) the `high` tier's worst
  frame with the house layer on is 10.93 ms against its 8.00 ms budget —
  still over, on top of the pre-existing 9.05 ms plain / 12.30 ms under
  MANORS this file already records above (still-camera *with* houses clears
  at 6.49 ms; the cost is draw calls, +70–80, not the ~11k added triangles —
  real house geometry is 20–52 triangles each). **Every one of those pan
  numbers, houses included, was measured with a Godot editor resident on the
  same GPU** (open on `world_map_3d.tscn` for part of the session), so they
  were flagged as likely pessimistic.
  **Re-measured 2026-09-20 with no editor resident** (`GDAI_MCP_SERVER_PORT=3999
  /Applications/Godot.app/Contents/MacOS/Godot --path . res://scenes/tools/map3d/bench.tscn
  -- --size 3024x1964 --quality high --layer houses [--pan]`, after a full
  `build_pack.sh` rebuild so the world matched the house-table changes): the
  editor-closed number is **not** better — `--pan` gave a worst frame of
  **14.63 ms** and, run again immediately after, **15.07 ms** (both far-zoom,
  against the near-zoom worst the editor-resident run reported), clearing
  10.93 ms further, not clearing it; the still-camera worst was **6.87 ms**,
  close to the editor-resident 6.49 ms. So the editor was not hiding cost
  here — with it gone the `high` tier is worse over budget while dragging
  (14.6–15.1 ms vs. 10.93 ms, both against 8.00 ms), and about the same
  standing still (6.87 ms vs. 6.49 ms). Old (editor-resident) and new
  (editor-closed) numbers are both kept above for comparison; nothing was
  retuned to close the gap either way.
- Compare Compatibility vs Forward+ on the target PC (without trees
  Compatibility measured 5.0 vs 8.4 ms at 1440p).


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
  square off the quay's face. `bake/quays.csv` has one level stage a row, the water on the
  right of the way, with the gaps in its edge for a pier or a flight of steps. Where the
  water stands higher than the bank there is no quay, and the bake says so.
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
  ~15 s; it reads `bake/height_war.r16` when the raw `height.r32` is
  older or absent, so it re-runs on any checkout): tree CLUMPS on a seeded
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
