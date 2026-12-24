# Cavalry: the ARP heavy knight on the armoured horse (installed 2026-11-21)

THE game cavalry: `assets/3D/units/cavalry/cavalry.glb`, drawn by `scenes/models/units/cavalry.tscn`
(unchanged: its material override still lands on `cavalry_rig/Skeleton3D/cavalry` and reads the same
atlas file names). It replaced the Tripo knight of `tools/units3d/cavalry_tripo/` + `cavalry_rig/`
(2026-11-21: 替换现有骑兵). Spec: 2026-11-21-cavalry-heavy-knight-design (in git history).

## Source (git-ignored)

`assets/3D/model_wip/blender_output/heavy_cavalry/rider_clips.blend`: the Tripo heavy knight
(`Knight_body`) rigged with Auto-Rig Pro (`rig`), the 2.7 m `Spear` on its `cc_weapon.r` socket, riding
the ARP armoured horse (`Horse_armored` on `horse_rig`); each rider clip is an action on `rig` with its
horse action named in `act["horse"]`. Every authoring step, gate and ruling is in that folder's
`README.md` and `scripts/`. The export reads the file and saves nothing into it.

## Install

```
/Applications/Blender.app/Contents/MacOS/Blender -b -y SOURCE.blend \
  --python tools/units3d/cavalry_arp/game_export.py -- ROOT [OUT.json]
```

writes `cavalry.glb` and the three `cavalry_cavalry_atlas{,_mr,_n}.jpg` into
`ROOT/assets/3D/units/cavalry/` and prints (or writes to OUT.json) the measured report. Then a Godot
import, then the pivot steps below.

- **Skeleton** `cavalry_rig`, 120 bones: the knight's 70 deform bones plus `cc_weapon.r` under a bone
  `Saddle` (on the horse's `spine_02.x`), the horse's 48 deform bones. The pivot solver binds the legs
  by name (`Map3DHorsePivot._CHAINS`), so the ARP horse legs are renamed: the front leg (ARP's
  `_dupli_001` leg) `c_thigh_b` / `thigh_twist` / `leg_stretch` / `foot` / `toes_01` →
  `FrontScapula` / `FrontUpperArm` / `FrontForearm` / `FrontCannon` / `FrontHoof` .L/.R, the hind leg
  `thigh_twist` / `leg_stretch` / `foot` / `toes_01` → `HindThigh` / `HindShin` / `HindCannon` /
  `HindHoof`. ARP cuts each long bone into two consecutive halves; the half whose origin is the joint is
  the chain bone, the other half rides it as a side child. The rider's `head.x` → `head` (the chip's
  bone, `Map3DUnitRig.head_m`), the horse's `head.x` → `head_h`, every other horse bone `h_<name>`.
  The stirrups (`h_stirrup.*`) ride the `Saddle` (they are the rider's, for the pivot's blend), the
  rein ends (`h_rein_hand.*`) the knight's left hand. Parents are anatomical (ARP hangs many deform
  bones off controls): the pivot blends the rider by its locals, so every joint is its parent's child.
  ARP's bendy bones (5 segments on the horse's thighs, upper arms, lower legs, `spine_02.x`) are plain
  bones in glTF; the difference is the bend's curvature along those bones.
- **Mesh** `cavalry`: knight, horse and spear merged, posed at rest = STANDBY's first frame (mounted,
  lance upright; the map sizes a piece from its rest mesh). ONE material `cavalry_atlas` on a
  4096 x 2048 atlas: knight (0, 0)-(0.5, 1) 2048 px, horse (0.5, 0.25) 1536 px, spear (0.875, 0.75)
  512 px; metallic x `GAME_METAL` 0.45 as the infantry's (a near-pure metal mirrors the dark map).
- **Crest** `cavalry_crest`: the duel champion's (BATTLE_PARLEY.md §6), a second mesh on the same material and
  atlas, rigid on the rider's `head`. `crest.py` beside this file builds it on the source as object `Crest`: a torse of
  six links in two tinctures round the armet's crown and a panache of five rigid ostrich plumes rising from inside it
  and sweeping back (1,368 tris), on its own 512 px image `crest_tex`, which the export lays into the atlas at
  (0.875, 0.25) - outside the horse's region, so `tunic_luminance` (cloth_mask.py's anchor) never reads it. The
  image's dye half is the trapper's red, so `tools/units3d/helpers/cloth_mask.py`'s cavalry recipe masks it and
  `Map3DUnitDress.paint` tints it in the realm's colour; the silver half is left bare. Re-run `cloth_mask.py` after
  an export (`test_the_cavalry_crest_is_masked` fails until it is). `scenes/models/units/cavalry.tscn` hides it on
  every figure, and it raises no figure's box (`test_the_hidden_crest_never_raises_the_cavalry_box`);
  `Map3DDuelShow` shows it on its two champions. `crest.gates()` measures it over every shipped clip: at least
  0.10 m from the spear and 0.079 m from the horse (the rearing ATTACK); in REST its only vertices sunk into the
  helm are the plumes' roots. Measured apart from the gates, in DEATH the plume tips go at most 57 mm under the
  ground as the rider lies down.
- **Decimation** (blender-decimate-quality skill, its `decikit`): knight 47,122 → 12,000 tris COLLAPSE
  (two passes, symmetry X, the face, hands, couter wings and every part under 120 vertices protected
  at weight 0.25; normals transferred from the source, which carries `k6_plate_normals.py`'s smoothed
  plates; no Weighted Normal, which would replace them). The skill's weld and normal recalc are not
  run: the knight is cut into parts on purpose (k2: each part owns its border vertices and weights) and
  its corner normals keep the winding they show. Spear: the head and butt cap COLLAPSE to 1,200 tris,
  the shaft between them rebuilt as an 8-sided tube (the skill: never collapse a slender part) on one
  line of the source's own wood texels. The horse (10,525 tris) is in budget and untouched.
- **Clips** (rider clip → game): MARCH ← MARCH (the run), STANDBY, GARRISON, DEFEND (the rear),
  ATTACK ← ATTACK_REAR_LOOP (in place; `ATTACK` / `ATTACK_STAB` gallop), ATTACK_CLEAVE and ATTACK_ARC
  (2026-11-24/28: two more strikes, in place — both hands on the lance and a leant cut down to the
  right; one hand and a rising arc — each from and back to GARRISON's guard), PIVOT_LEFT / PIVOT_RIGHT ←
  the source turns (fixtures the pivot provider seeks, never plays). Keyed from frame 0; a loop whose
  last frame is not its first pose gets its first pose appended (MARCH: 13 frames, frame 14 = 1), else
  the residual is spread over its last 6 frames. DEATH (2026-12-02, played once by
  `Map3DDuelDriver.fall`): the source's `c10_clips.py` DEATH on the horse action `Death_fall`
  (`d1_death_fall.py`: the Death drawn in toward the origin) and `d2_death_arms.py` (the rider's arms
  relaxed, the lance let go) - rider and horse go down together and the whole fall stays inside the
  run's body envelope (cf01 tilt rule in the source: MARCH 2.197 m, DEATH 2.186). The duel of champions'
  two (BATTLE_PARLEY.md §6, `Map3DDuelShow`): SALUTE (`melee_clips.py`, 40 frames on the horse's `Idle_salute`:
  the fist carried out from the thigh, the lance dipped forward to 36 deg over level with the trunk and head bowed
  after it, held, raised past upright into the carry; from and back to STANDBY's upright carry, played once,
  scaled to fill the halt before the first pass) and MARCH_WALK ← RIDE_WALK (the horse's Walk, lance upright,
  29 frames, its hooves planted in the source; a captured man and his captor led to the winner's line at
  `map3d_duel_walk_stride_m`, measured off the installed clip). Not shipped: KICK, HEAD_BUT, GRAZE,
  RIDE_TROT, ATTACK / ATTACK_STAB / ATTACK_REAR, STAND_REST / STAND_RISE.
- **The melee's replies and two more strikes** (2026-12-05: the mounted melee was one motion over and over, and a
  struck rider only slid; `melee_clips.py` beside this file authors them on the source, `-- HIT …` per clip, `-- MERGE`
  to bring parallel builds into `rider_clips.blend`): HIT (the frontal blow: the horse knocked up off its forehand —
  half the Rear's rise, the fore hooves 0.55 m off the ground — and 0.3 m back, its hind hooves stepping under it one
  after the other; the rider flung back over the cantle, the lance tip thrown up, then jolted forward as it lands),
  HIT_2 (struck from the left: the horse knocked 0.4 m over to its right, its right legs flung out to catch it and the
  left pair dragged after; the rider hanging over to the right, the lance knocked down and out), HIT_3 (struck from
  the right: the horse shies its forehand 0.4 m round to the left, head up; the rider folded over the blow to the
  left, the tip knocked up). Each is 42 frames, the blow on frame 3, its big shape reached by frame 8 and held to
  about 15, and all ground given is stepped and stepped back: the map moves no struck figure. Then BLOCK (the crossing guard: the fist brought in before the
  right breast, the shaft laid across the front with its tip up and over the horse's neck to the left, the rider
  crouched in behind it), BLOCK_2 (the shaft beaten out low to the right), ATTACK_THRUST (a low thrust from the
  guard's fist on the Head_But's lunge, the horse's tail taken a third of the way) and ATTACK_CHOP (ATTACK_ARC's keys
  the other way: the tip raised high as the horse comes up three tenths of the Rear's rise, struck down as it comes
  down, the forehand dipping as it lands). A horse off its forehand lifts the left fore higher and sets it down
  later, never both alike. The three HITs part at a glance: horse up and rider flung back, horse and rider
  over to the right with the tip down, horse shied to the left with the rider folded forward. Each is rider AND horse, from and back
  to GARRISON's guard, played once. The rider has no shield: both BLOCKs are the lance's. The horse's legs are FK, so
  a horse action made by laying offsets over the Idle re-plants every hoof (`plant`: thigh and hinge turned until the
  fetlock is back, 0.2 mm). Rules the clips keep: the fist at or under the shoulder and the upper arm hanging (a
  couched thrust put the elbow over the shoulder); the lance in a fore-and-aft plane to the right of the body — gripped
  0.6 m above the butt, a flat sweep to the right brings the butt round into the rider, so there is none; a blow's
  lean to the LEFT carries the lance in only half way (its butt meets the thigh). A raised
  lance is drawn back to the shoulder as the trunk goes back: left out in front, the arm reaches for it straight
  and lifted. Gates per clip (the source's `c8_check.py` / `c8c_stirrup_check.py`, and the spear arm against the
  approved ATTACK_ARC and ATTACK_CLEAVE, whose upper arm is never less than 29 deg under level): stirrup pairs
  0 / 0, hand targets within 16 mm, lance at least 47 mm from the horse and 6 mm from the knight outside the fist, no
  bone step over 29 deg a frame, the upper arm at least 24 deg under level (a struck rider's flung arm; 26 in the
  chop's cut, 30 elsewhere).
- **MARCH contacts** (`LOCK`, `_lock`): in the source run the left hind never comes nearer the ground
  than 44 mm, the right hind 11 mm, and the fronts skate (the horse pipeline left the run's fronts
  unpinned). The run is resampled 8 keys a frame (each bone's local interpolated, as Godot would) and
  each hoof's stance is locked: the cyclic run of keys where its lowest sole point is within 25 mm of
  its own lowest (or of the ground), narrowed to the longest part whose hoof stays within 5 cm of a
  straight path at the run's speed (the hinds set that speed); the hoof is held rigid at its
  mid-stance pose set down on the ground and carried straight back, the offset eases out over 16 keys
  either side, the leg follows by two-bone IK (upper arm / forearm, thigh / shin) with the pastern kept,
  and no key leaves a hoof under the ground. The dense MARCH is exported alone at 240 fps and its
  channels moved into the shipped GLB (`_transplant`); `cavalry.glb.import` bakes at `animation/fps`
  240 so Godot keeps them. The stride is the locked speed over the loop's 104 keys.
- **The melee chain** (`army_art.csv` `chains`, `Map3DClipChain`): ATTACK, ATTACK_CLEAVE, ATTACK_ARC, ATTACK_THRUST
  and ATTACK_CHOP by turns, each ONCE, the guard between them — so all five are LOOP_NONE in the import (a looped clip never
  finishes and the chain would stand on it; `test_map3d_clip_chain.gd`). The cleave cants and slides the
  lance in the fist: `cc_weapon.r` is exported as a bone, so its keys ride along. Known wart (2026-11-28: keep all three): ATTACK is in the reverse grip, so the blend in and out of it turns the lance
  end for end in about 0.2 s; it goes when the rearing strike is re-authored in the usual grip.
- **`cavalry.glb.import`**: MARCH, MARCH_WALK, STANDBY, GARRISON and DEFEND loop;
  `animation/remove_immutable_tracks=false` (the reverse grip keys `cc_weapon.r` turned half round,
  constant over ATTACK: dropped, the lance would show the usual grip); the import script
  (`archer_arp/clip_import.gd`) re-keys the PIVOT pair exactly as `archer_arp/pivot_import.gd` does, then takes out of the
  clips every channel that stands at its bone's rest in all of them: 107 of 360 are left, and a horse on the map
  costs a frame that much less.

## Pivots

The cavalry pivot is `Map3DHorsePivot` on this rig's plan
(`assets/3D/units/cavalry/cavalry_pivot_plan.json`): it leaves, holds and rejoins MARCH at
`march_phase` 63/104 (the left hind and right fore planted). Its stand is the held MARCH pose with every
hoof seated (`stand_clip` MARCH): STANDBY's horse stands its left fore 22 cm ahead of the right, and
from the run's body the solver could not set that hoof down. The policy row is
`data/army/unit_locomotion.csv`'s `cavalry`.
