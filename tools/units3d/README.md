# 3D military units

Every unit piece on the 3D map is one glTF per arm, holding the figure, its skeleton and its
clips. `assets/3D/units/army_models.tres` names the .glb an arm wears (couriers:
`courier_models.tres`) and `data/screens/map3d/army_art.csv` its stride and phase map. Each
arm is built by its own folder here; read that folder's README to rebuild it. A new Tripo model reaches `tripo_inbox` through
`tools/art_pipeline/` (the Tripo canvas line); the `tripo/` subfolders some arms still read are the
older layout.

| Arm | Game file | Built by |
| --- | --- | --- |
| infantry, heavy infantry, axemen | `assets/3D/units/{infantry,heavy_infantry,axemen}/` | `infantry_arp/` |
| militia | `assets/3D/units/militia/militia.glb` | `militia_arp/` |
| archers | `assets/3D/units/archers/` | `archer_parts/` |
| cavalry | `assets/3D/units/cavalry/` | `cavalry_arp/` |
| artillery | `assets/3D/units/artillery/` | `artillery_arp/` |
| commander (a figure, not an arm) | `assets/3D/units/commander/commander.glb` | `commander_arp/` |
| royal regiment (the king) | `assets/3D/units/royal/` | `royal_install/` |
| courier | `assets/3D/units/courier/courier.glb` | model: `courier/` (`build.py` is the one command); rig and clips: `courier_rig/` |
| spy (rides as a courier) | `assets/3D/units/spy/spy.glb` | `spy_arp/` |
| king and field camp | the camp scenes | `king_camp/` |

Shared by several arms:

- `soldier_arp/`: the pivot solve and pivot mapping every foot arm's turn clips use
  (`pivot.py`, `pivot_mapping.py`). The ARP knight it was written for
  is no longer in the game.
- `archer_arp/`: `pivot_import.gd` (the post-import script every unit `.glb.import` with a PIVOT pair names) and `clip_import.gd`
  (the same, and it drops the channels that never leave the rest: the cavalry's, the commander's, the
  spy's, the gun crew's and the militia's), and `march_transplant.py`.
- `helpers/`: `crisp_atlas.py`, `loop_seam.py`, `shoot_glb.py`, `cloth_mask.py`,
  `bench_pivot_solve.gd`: atlas, loop, photograph and cloth helpers, and a bench; `quadkit.py`: the quad modelling kit and its `audit_game` gate for a game mesh (`king_camp/` builds with it); `march_gait_review.gd` with `data/cavalry_march_phase.json`: a gait review strip for one
  arm's MARCH against the cavalry contract's measured atlas.
- `refs/`: the ComfyUI reference sheets (`gen_cavalry_v2.py` holds the graphs and calls;
  `gen_arm_refs.py` and `gen_courier_designs.py` use it).
- `legacy/`: the older pipelines' modules that current pipelines still import (below). A script that
  imports one puts `legacy/` on `sys.path`; the module names are unchanged.

Work files (`.blend`, Tripo downloads, the scripts that sit beside a `.blend`) live in the
git-ignored work folders `assets/3D/model_wip/` and `assets/3D/units/*/model_wip/` on the
machine that made them; a README naming one of those files names a local file, not a lost one.

## Rules

- **No base** (2026-09-27: 撤除所有底座). The feet stand on the ground plane; the runtime
  seats a piece on its own half extents (`Map3DUnits.stand_extent`).
- Joint positions and sizes come from measuring the model, never from fixed metres; the runtime
  measures each model's height and half width off its meshes.
- A realm tint's mask (`*_tunic_mask.png`, `*_trapper_mask.png`) imports as BC4 with mipmaps: VRAM
  Compressed, channel pack Optimized, green and blue remapped to Zero, so that red is packed alone.
  Without the remap a grey picture becomes DXT1, whose coarser steps show first at the mask's edge,
  where the realm's colour is cut.

## Blender traps, all of them paid for once

**`ob.bound_box` is a cache.** In background Blender nothing refreshes it
between an operator and the next read, so a mesh that has just had a
rotation applied still reports its old box. `bounds()` measures the
vertices. Reading the cache cost a whole build: the figures turned exactly
as asked, the measurement said they had not moved, and the spear's box and
the shield's box came out on the wrong sides of the man and swapped.

**The glTF importer leaves every object in QUATERNION rotation mode**, where
assigning `rotation_euler` changes nothing and `transform_apply` then
reports `FINISHED` having baked an identity. A silent failure with no error
anywhere. `place()` turns through the matrix instead.

**Nothing raises when weighting fails.** Bone heat prints a *warning*, leaves
the vertices bare, and the glTF exporter quietly invents a `neutral_bone` to
park them on. The file exports, imports, plays both its animations and does
not move — which is exactly what the first cavalry was. `skin()` therefore
measures the share of vertices no real bone holds and falls back to
`weight_by_distance` (nearest three bone segments, distance to the fifth).
The mesh is run through `validate()` first, because "Mesh is not valid" is
what makes heat refuse to solve at all.

**A prop welded to the body tears in two.** The kite shield rests against the
man's side, so heat flows into it from the chest and the hip: half the
shield belongs to the arm, half to the body, and the first frame that turns
one against the other shears the plate. `rigid_props` pins it whole to the
forearm, and the left arm is moved at the CLAVICLE, above everything the box
caught, so the assembly swings as one piece and the shoulder still deforms.
The spear and the lance are pinned the same way but by a fitted cylinder
(`weapon_seed` seeds the axis; `weapon_lock_below_m` cuts it off below the
grip, or the lance's own axis carries on into the horse and welds a stripe
of barrel to the rider's glove).

## Older pipelines

These built pieces the game no longer wears. They stay because current pipelines still import
their code; a helper moved out of one of them lets the rest of it go.

| Folder or file | Its piece was replaced by | Still used by |
| --- | --- | --- |
| `cavalry_rig/` (+ `cavalry_tripo/`, which it imports) | `cavalry_arp/` (2026-11-21) | `cavalry_arp/game_export.py`, `courier_rig/` |
| `royal_rig/` | `royal_install/` | `royal_install/install.py`, `courier_rig/` |
| `legacy/model_cavalry.py`, `legacy/cavalry_scan.py` | `cavalry_arp/` | `courier/`, `cavalry_tripo/`, `infantry_tripo/`, `infantry_blueprint/` |
| `infantry_tripo/`, `infantry_blueprint/` | `infantry_arp/` (2026-11-16) | `data/screens/map3d/unit_models.csv`'s infantry row (`infantry_tripo/tripo.py` imports the blueprint) |
| `legacy/build.sh`, `legacy/shoot_units.py`, `legacy/measure_units.py`, `legacy/make_units.py`, `legacy/unit_common.py` | (the Hunyuan-era build; its sources were deleted 2026-09-29 over the licence) | `make_units.py` and `unit_common.py`: `legacy/model_cavalry.py`, `cavalry_tripo/`, `infantry_blueprint/` |
