# Commander: the mounted commander with his realm's banner

`assets/3D/units/commander/commander.glb`, drawn by `scenes/models/units/commander.tscn`. Spec:
`docs/superpowers/specs/2026-11-27-commander-figure-design.md` (the owner's placement rulings, the steps
that draw him on the map). Not an arm: he is in no `army_models.tres` / `army_art.csv` row.

## Source (git-ignored)

`assets/3D/model_wip/blender_output/units/commander/cmd_rider_clips_v2.blend` (the first file,
`cmd_rider_clips.blend`, is kept as it was): the Tripo parts commander
(`Commander_body`, already at the game budget: 13,623 tris with its own baked maps; its metallic-roughness
map is `textures/Commander_body_mr_v2.png`, corrected by material: metallic 0 on every cloth, leather, skin
and feather part, roughness in each material's band, the steel and gilt as baked — the method is
`.claude/skills/materials/references/pbr-map-correction.md`) rigged with
Auto-Rig Pro (`rig`), riding the heavy cavalry's armoured horse (`Horse_armored` on `horse_rig`), the
banner (`Banner` armature + `Banner_mesh`) on his `cc_weapon.r` socket; each rider clip is an action on
`rig` naming its horse action in `act["horse"]` and its banner action in `act["flag"]`. Every authoring
step, gate and owner ruling is in that folder's `README.md` and `scripts/`. The export reads the file and
saves nothing into it.

## Install

```
/Applications/Blender.app/Contents/MacOS/Blender -b -y SOURCE.blend \
  --python tools/units3d/commander_arp/game_export.py -- ROOT [OUT.json]
```

writes `commander.glb` and the three `commander_commander_atlas{,_mr,_n}.jpg` into
`ROOT/assets/3D/units/commander/` and prints (or writes to OUT.json) the measured report. Then a Godot
import (`Godot --headless --path . --import`), and for a new checkout of the scene
`Godot --headless --path . -s res://tools/units3d/commander_arp/make_scene.gd` (it writes ext_resources by
path alone: put each uid back from its `.import`).

It is the cavalry's exporter (`tools/units3d/cavalry_arp/`, README there for the skeleton contract, the
hoof lock, the atlas and the clip keying) changed where the commander differs:

- **Skeleton** `commander_rig`, 124 bones: the cavalry's contract (horse legs `FrontScapula`..`FrontHoof`,
  `HindThigh`..`HindHoof` .L/.R, the rider under `Saddle`, `head` the rider's, `head_h` the horse's, other
  horse bones `h_*`) plus the cloth's chain `flag_1..6` under `cc_weapon.r`, hoist to fly.
- **Mesh** `commander`, 24,526 tris, TWO surfaces: `commander_atlas` (body 2048 px, horse 1536 px, the
  staff and its gilt finial two flat swatches in the spear's 512 px region; 4096 x 2048, metallic x
  `GAME_METAL` 0.45) and `banner_cloth` (288 tris, two-sided, 1.2 x 0.8 m, UVs spanning one flag picture
  with the hoist on its left edge). The cloth ships with NO texture, so no realm's picture is embedded:
  `Map3DCommanderFigure.set_flag` puts a realm's flag on it. Nothing is decimated here (the body arrives at
  its budget; the horse is the cavalry's).
- **Clips**, all looping, keyed from frame 0 and closed on their own period: `MARCH` (the run, 13
  frames; its hooves locked on 8 keys a frame and moved in at 240 fps as the cavalry's, stride 2.4224 m),
  `MARCH_WALK` (32: a four-beat walk, stride 1.638 m), `STANDBY` (80), `COMMAND` (160: the horse stands
  alive under the banner's two sweeps, hooves planted). The cloth's keys are baked: nothing is simulated at
  run time.
- **`commander.glb.import`**: the four clips loop; `animation/fps=240` (MARCH's dense keys);
  `animation/remove_immutable_tracks=false`; mesh compression off. The three atlas `.import` files are the
  cavalry's settings (Basis Universal).

## Realm tint mask

```
/Applications/Blender.app/Contents/MacOS/Blender -b -y SOURCE.blend \
  --python tools/units3d/commander_arp/tunic_mask.py -- ROOT [GARMENTS [SOFT_PX [OUT.png]]]
```

writes `ROOT/assets/3D/units/commander/commander_tunic_mask.png` (the atlas's 4096 x 2048, lossless, mipmapped)
and prints the coverage and the overlay's `tunic_luminance` (0.012: the coat's MEDIAN linear luminance in the
atlas, not the mean the other arms' masks print — its baked folds are deep, mean 0.021, and on the mean the
coat drew darker than the same realm's soldiers; it goes into
`scenes/map3d/materials/unit_realm_tint_commander.tres` through the editor). It reads the
source's low body (its face attribute `part` survived the decimation: 71 of the Tripo parts) and the INSTALLED
atlas, and changes neither the source nor `commander.glb`; re-run it after a re-export that moves the body's
UVs or re-bakes its maps. White = the dyed cloth: the red coat (part 2) whole, less its gilt studs and edging
(an HSV window); the hat (parts 7, 20), never the feather; the same red where it shows on the collar, sleeve,
bracer, cuff and shoulder-strap parts (a loose HSV window, a texel wider). Each island is grown by the bake's
margin without entering another part's texels and softened outward only. `GARMENTS` (`coat,cuffs,hat`, and
`horse` for the trapper's red cloth by the cavalry's window) and `SOFT_PX` exist for a review bracket;
`OUT.png` writes a candidate elsewhere.

`-- ROOT horse` (the trapper ALONE) writes the second installed mask, `commander_trapper_mask.png`: the red
cloth of the horse's trapper by the cavalry's window, its holes of two texels or less closed (its studs and
seams stayed red specks on a dyed cloth), in the horse's atlas region only (owner 2026-11-29: 染马衣). It is worn by its own overlay, `unit_realm_tint_commander_trapper.tres`, set in the editor as the
`next_pass` of `unit_realm_tint_commander.tres`: under the coat's anchor the far lighter trapper drew pale
and flat. That overlay's `tunic_luminance` is the 0.041 this run prints (the trapper cloth's median) and
is held EQUAL to the cavalry overlay's, which `tools/units3d/cloth_mask.py` prints from the same cloth: the
horse is the cavalry's horse texel for texel, and on one anchor its trapper is the dye of the cavalry
trappers beside him. Re-run both commands after a re-export; change the two anchors together or neither
(`tests/map3d/test_map3d_commander_tint.gd` holds them equal).
`Map3DCommanderFigure.set_tint` wears both (`scripts/map3d/guide/national_flags.md`).

## Look check

```
Godot --path . --resolution 2560x1440 -s tools/units3d/commander_arp/review.gd -- --out DIR
```

A real window (never `--headless`): each clip at four phases under four realms' flags, the installed
cavalry beside the STANDBY row, and the standing figure side-on from both sides (the cloth's two faces),
under the map's environment and sun. With `--tint [--mask PNG]` it shoots the realm tint instead: the
commander in four realms' colours beside a foot soldier and a horseman of each realm, from his right, his
left and behind, and two of them close from both quarters; `--mask` draws a candidate mask, `--lum` another
`tunic_luminance` and `--trapper PNG,F` another trapper mask and anchor, for the shots only.
`--phase-shift 0.125` shoots the other four of eight phases.

## Not made

No pivot plan, no locomotion certificate. `MARCH_WALK`'s stride is not locked by the
exporter: it is measured off the installed clip and kept in `balance.csv` `map3d_commander_walk_stride_m`
(re-measure after a re-export with the source folder's `scripts/m6_stride.py` on the installed GLB: the
hind hooves' median planted speed times the clip's length; the size key `map3d_commander_size` too, which
`tests/map3d/test_map3d_commander_rider.gd` checks against the model).
