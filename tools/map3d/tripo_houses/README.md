# Settlement houses from Tripo 3D

Since 2026-09-30 every house type in `data/screens/map3d/map3d_houses.csv` but the palaces and the churches is a Tripo 3D generation
(重构房屋3d模型). The three palaces are built by
`tools/map3d/palaces/build_palaces.py`, the town hall by `tools/map3d/town_hall/build_town_hall.py`, the market hall by
`tools/map3d/market_hall/build_market_hall.py`, the harbour crane by `tools/map3d/harbour_crane/build_harbour_crane.py`, the watermill by
`tools/map3d/watermill/build_watermill.py`, the windmill by `tools/map3d/windmill/build_windmill.py`, `cottage_a`, `cottage_b`, `cottage_c` and `byre` by
`tools/map3d/cottages/build_cottages.py`, the manor house by `tools/map3d/manor_house/build_manor_house.py`, the haystack, the hay cart and the woodpile by
`tools/map3d/farm_things/build_farm_things.py`, the
two keeps, the barracks and the belfry by the builders in `tools/map3d/castle/`, the smithy, the fountain, the walled garden and
the small things of the streets by those in `tools/map3d/street/`, the four churches by
`tools/map3d/churches/build_churches.py`, the ships by
`tools/map3d/ships/`, the piers by `tools/map3d/piers/`, the shipwright's yard by `tools/map3d/shipyard/`. A new house comes in through the Tripo canvas line,
`tools/art_pipeline/` (recipe `building`), filed without the `tripo/` subfolder the table below names. Generated on a **paid** plan
only — paid-plan outputs are ours (Tripo terms §5.2.2), free-tier ones are Tripo's.

## Sources

| step | where |
| --- | --- |
| reference picture | `tools/map3d/gen_house_refs.py` (Z-Image and Qwen-Image-2512 side by side; Qwen was picked) → `assets/3D/model_wip/comfy-out/buildings/<type>/references/<type>_ref_<model>[_vN].png` |
| Tripo generation | by hand, in Tripo's web studio: single image, high-detail model, texture 2K, de-lighting ON, PBR, private |
| GLB | `assets/3D/model_wip/tripo_inbox/buildings/<type>/tripo/<type>_tripo[_vN].glb` (git-ignored, ~100k triangles) |

`JOBS` in `tripo_houses.py` names each game type's source, its yaw (the door to -Y), its
triangle budget, its atlas size and whether its roof takes the runtime's roof tints.

## Run (in the open Blender, through the Blender MCP)

```python
T = {}; exec(open("/Users/samuelzhang/game_design/tools/map3d/tripo_houses/tripo_houses.py").read(), T)
T["load_all"]()      # every source into the scene Tripo_Houses, fitted to its footprint
T["build_all"]()     # reduce, split, uv, bake, footing, grime — about a minute for all 14
T["arrange"]()       # each source with its game model in front of it, for the look
T["export_all"]()    # assets/3D/buildings/<type>/<type>.glb, the CSV's sizes, houses.json
```

Then `Godot --headless --path . --import` (keep `project.godot` as it was: a headless
import drops its renderer lines) and `tools/map3d/build_pack.sh` (the house table is part
of the world's bake). A new type's `<type>.glb.import` must carry
`meshes/force_disable_compression=true` like the others (copy one).

## What it does, and the traps that shaped it

* **A voxel shell before the collapse.** Straight onto Tripo's tile-by-tile roofs a 1%
  collapse tore them into spikes; remeshed first (the footprint / 140, never over 0.2 m)
  the surfaces are clean and closed, so no hole survives.
* **One atlas, two surfaces.** Roof faces (normal rising past `ROOF_NZ`, above
  `ROOF_ABOVE` of the height) are slot 0, the wall slot 1: Godot's glTF import leaves vertex
  colour off on a mesh's first surface, and the wall carries the grime.
* **The atlas is pre-filled** with the source texture's mean colour and never cleared: on
  black, the gutters and missed texels bled black into every mip.
* **The footing** is traced from the walls' cross-section `SLICE_Z` above the floor, and
  takes its UVs from the wall's own foot only — the eaves' roof UVs painted it orange.

## A round building from a high-detail generation: the dovecote

The dovecote's source is a high-detail generation (about five million triangles, 4K PBR), filed as
`assets/3D/model_wip/tripo_inbox/buildings/dovecote/dovecote_tripo.glb`. The last part of
`tripo_houses.py` builds it (`ROUND` holds its numbers), in two halves with one step outside Blender
between them, because Blender's Python has neither PIL nor scipy:

```python
T["round_load"]("dovecote")      # the source as dovecote_hd, on a free cell
T["round_build"]("dovecote")     # the near level and the far levels' outlines, baked
```

```bash
python3 tools/map3d/tripo_houses/grade_atlas.py dovecote
```

```python
T["round_finish"]("dovecote")    # the lantern, the second level, posts, footings, roof and wall
T["round_export"]("dovecote")    # dovecote.glb, the CSV's sizes, houses.json
```

It needs the decimation kit of the `blender-decimate-quality` skill (`DECIKIT`), as
`tools/units3d/cavalry_arp/game_export.py` does. The model is worked in the source's own units, the
building about 1 high, and comes to metres at export.

* **The near level** is the source's voxel shell collapsed in halving passes. The shell closes the
  pigeon holes, so they are cut in again: a ring of rays finds them on the source, and each is a
  wedge-shaped box taken out of the wall.
* **Normal, colour and roughness are baked** from the source through a cage pushed out along the
  smooth normals. The game's material uses the colour and the normal.
* **The lantern is opened.** The shell's posts are thick and leave only slits; what lies between
  the lantern's floor and its ceiling is cut away, the stubs are closed level, and six thin posts
  stand in their place, wearing a patch of the door's boards.
* **The second level** is a collapse of the near one. **The third and the fourth** are the
  building's outline turned round its axis, 24 and 10 sides, on a strip of the same atlas above the
  near level's islands; the third is baked, the fourth shares its rows.
* **The footing** is a plain round wall 18 m deep that repeats two rows of the wall from the strip.
* **The colours** of the bake are brought to the new houses' stone, slate and timber by
  `grade_atlas.py`, which also writes the game's two pictures (`dovecote_atlas.jpg`,
  `dovecote_nrm.jpg`).
* **One mesh, eight surfaces**: each level's roof and wall, named `hh_roof<n>_dovecote` and
  `hh_wall<n>_dovecote` for `house_lods_import.gd`.

**What a rebuild gives.** Run again on the same source, the build gives the same shape: every
point of the near level outside the lantern lies where the installed model has it, and the levels
come to 4,562 / 2,002 / 476 / 102 triangles against the installed 4,550 / 2,002 / 476 / 102 (the
twelve are in the lantern's lids). The atlas does not come out the same: the packing of the islands
turns on differences of a ten-millionth in the points, and those depend on where in the scene the
model stands while it is cut. So a rebuild replaces the mesh and both pictures together.

**The kit's audit** (`round_finish` returns it) passes for the second level. For the near level
against the shell it reports two things, and both are meant: the largest deviation is 2.2 % of the
diagonal against a limit of 2 %, because the holes are cut deeper than the shell has them, and the
model is two parts where the shell is one, because the open lantern parts the little roof from the
body.
