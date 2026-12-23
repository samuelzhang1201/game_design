# Settlement houses from Tripo 3D

Since 2026-09-30 every house type in `data/screens/map3d/map3d_houses.csv` is a Tripo 3D generation
(重构房屋3d模型), and the church and palace keep every version that was exported
as a variant (`church_b`, `palace_b`, `palace_c`). A new house comes in through the Tripo canvas line,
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
T["build_all"]()     # reduce, split, uv, bake, footing, grime — about a minute for all 17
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
* **Not for the palaces** (`SHEETS`): their walls are single open sheets and the base is
  one 94 m hole, so a remesh has no inside — palace v1 came back a bare courtyard at 0.49 m
  and a solid wedge at 0.2 m. They are welded FIRST (Tripo splits every vertex on a
  texture seam: 53,129 open edges raw, 1,183 welded — collapsed first, the seams drift
  apart for good), filled, collapsed, fanned, pinched and tidied until `census()` — the
  mesh test's own census, keyed by millimetre position — finds no hole a metre across and
  no flipped face. Degenerate slivers are dissolved before export: the glTF exporter drops
  them and reopens the hole.
* **One atlas, two surfaces.** Roof faces (normal rising past `ROOF_NZ`, above
  `ROOF_ABOVE` of the height) are slot 0, the wall slot 1: Godot's glTF import leaves vertex
  colour off on a mesh's first surface, and the wall carries the grime.
* **The atlas is pre-filled** with the source texture's mean colour and never cleared: on
  black, the gutters and missed texels bled black into every mip.
* **The footing** is traced from the walls' cross-section `SLICE_Z` above the floor, and
  takes its UVs from the wall's own foot only — the eaves' roof UVs painted it orange.

## The palaces in high definition (2026-09-30)

After seeing them in game (宫殿的模型还是太丑太失真了 … 多边形可以多一些，整体要清晰，有细节,
then 房顶怎么那么扭曲，可以修一下平整一下吗), the three palaces take their own path,
`T["build_hd"](t)` — only seven stand on the map, so they can afford it:

* **Tripo's own UVs and 2K texture, no re-bake** (the re-bake blurred them), colour
  unsharp-masked by `HD_SHARPEN`, Tripo's **normal map** carried into the glb — the one
  house kind that has one; `house_surface.gdshader` draws it where a surface brings it.
* Welded, filled and collapsed to **`HD_BUDGET` 60k triangles**, then checked clean.
* **Roofs laid flat** (`flatten_roofs`): patches within `FLAT_ANGLE_DEG` of their own mean
  normal, at least `FLAT_MIN_M2`, projected on their best plane (a ridge vertex takes the
  mean), `FLAT_ROUNDS` passes; the turrets' small cones stay round.
* **Straight slates** (`_slate_roofs`): a roof face painted slate-coloured in the source
  (`SLATE_LUM_MAX`, `SLATE_BLUE_MIN`) wears the kit's tiling `roof_slate`, tinted to the
  palace's own mean slate, in courses along its eave — Tripo paints wavering ones.
* **Hard ridges** (`_shade_by_angle`, `HD_SHARP_DEG`): Tripo's smooth normals melted every
  eave. **Outward faces** (`_outward`): `recalc_face_normals` turned palace_b inside out.
* No runtime tint on a palace (`hh_slate_` / `hh_stone_`), its footing its own tiling stone.
* **Metres as a second UV set** (`tools/map3d/metre_uvs.py`, run on the built `.glb` after an
  export): Tripo's picture gives a palace's 50,000 m² of wall about six texels a metre, where
  the town walls' stone has 2048 every 7 m. UV2 places every face in metres, along the surface
  and down it, level on a wall and running on round a tower, so a stone laid by the metre can
  lie on a palace. The tool's header says what each value is;
  `tests/map3d/test_map3d_houses_meshes.gd` holds the walls level.
* **The built palaces are the ones to change.** They were rescaled where they lay
  (`tools/map3d/scale_houses.py`), so `build_hd` from the sources now gives another size, a
  shallower footing and another triangle count, and the towns' bake stands on the built ones.
* `map3d_houses.csv` `landmark_height_scale` 1.0: a palace stands in true proportion
  (`bake_houses.landmark_height_scale`); every other landmark still takes
  `house_height_max` (1.5), which drew the palaces' towers thin and false.
