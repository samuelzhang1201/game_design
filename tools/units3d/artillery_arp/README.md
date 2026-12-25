# The gun crew: one gunner and his gun

`assets/3D/units/artillery/artillery.glb`, drawn by `scenes/models/units/artillery.tscn`: the Tripo
gunner (kettle hat, jerkin over a quilted tunic, a linstock in his right hand) and the Tripo bronze gun
on a four-wheeled carriage, as ONE piece on ONE skeleton.

**The artillery arm wears it** (`army_models.tres`, `army_art.csv`'s `artillery` row: "On the map" below). It
has its own pivot pair (below) but no locomotion policy of its own, no fire or smoke and no realm tint
yet: "Still to do".

## Source (git-ignored)

`assets/3D/model_wip/blender_output/units/artillery/gun_04_low.blend`: the gunner `Gunner_body` on the
Auto-Rig Pro rig `rig`, the gun `Cannon` and the tools `Tools` (a linstock; a sponge-rammer that no clip shows)
on the armature `cannon_rig`. Every gunner clip is an action on `rig` that names its gun action in
`act["gun"]`. That folder's `README.md` holds every authoring step, gate and ruling; its `scripts/` the
clip engine (`crew.py`, `clips.py`) and the game build's steps (`g1`..`g7`). The export reads the file and saves
nothing into it. `gun_03_crew_hi.blend` beside it is the same file before the decimation (77k + 46k triangles),
the meshes the maps were baked from.

Decimated per Tripo part with decikit (`blender-decimate-quality`), headless, on a rig-free copy:

| | before | after | notes |
|---|---|---|---|
| gunner | 77,177 | 16,163 | head 0.21, hands 0.24, the skirt 0.42 and trousers 0.30 (two layers that move over each other), big cloth 0.155; 22 studs under 2 cm dropped (in the maps) |
| gun | 45,966 | 8,403 | barrel 0.19, wheels 0.22, carriage 0.13; every loose part rigid on one bone; 72 rivets under 3 cm dropped (in the maps) |
| linstock | 172 | 172 | a proxy: staff, forked head, match; flat swatches in the atlas |

After the collapse (the work folder's `g3_shade_audit.py`): face winding made consistent per piece and turned
to agree with the high mesh, single fold-over faces turned; faces whose UVs straddled two islands given an
island of their own; the trousers drawn in under the skirt (their seat came through it in MARCH's lean); sharp
edges by dihedral, the high mesh's normals carried over, Weighted Normal. The UV layout is Tripo's own as the
collapse left it (62 % of the square in 401 islands; a smart projection gave 13 % in 1,640) and every map is
baked again INTO it from the high mesh: colour, metal-rough from the per-face material fix (cloth, leather and
skin are not metal), tangent normals; a texel no ray reached takes its nearest baked neighbour's value.

The gate (`audit_decimate`) and how its failures read. Gunner: shape p95 0.5 mm, worst 7.8 mm (the drawn-in
trousers); slivers 3.1 % against the gate's 3.0 % (the jerkin's lacing and two straps are 94 of them, slivers by
shape); "flipped 1.6 %" is layered cloth found under another part (0.2 % measured against each face's own part,
and no hole with back faces culled); the part count's drop is the 22 studs. Gun: shape p95 1.2 mm, worst
15 mm; its 67 fins are the source's (67 before); slivers 10.6 % because a cone's and a plank's faces run their
length (shading from the high mesh's normals; no stripes in the matcap sheets); "flipped 4.5 %" is the barrel's
double shell (no hole with back faces culled, six views); the part count's drop is the 72 rivets.

## The piece

- **Skeleton** `artillery_rig`, 78 bones: `base` (still, at the piece's origin, parent of everything), the
  gunner's 68 deform bones (`head.x` named `head`, joints parented anatomically as the commander's rider), the
  gun's `carriage` > `barrel`, `wheel_F.l/.r`, `wheel_B.l/.r`, and `linstock` (under `base`: it changes hands,
  is stowed on the carriage in MARCH and falls in DEATH). **Sockets** `muzzle` and `vent`, non-deform bones
  under `barrel`: the muzzle's +Y runs out of the bore, the vent's +Y up.
- **Origin and facing**: the gun stands at the origin, muzzle toward the game's -Z; the gunner's station is
  1.0 m to its left and 0.55 m behind.
- **Mesh** `artillery`, 24,738 triangles, one surface `artillery_atlas` on a 4096 x 2048 atlas (gunner
  2048 px, gun 1536 px, the linstock's swatches in a 512 px corner), metallic x `GAME_METAL` 0.45 as the other
  figures. The scene draws it two-sided: the tunic's skirt and the gun's planks are open sheets.
- **Rest** = STANDBY's first frame.

## Clips (30 frames a second, keyed from 0)

| Clip | Frames | Loop | What |
|---|---|---|---|
| MARCH | 80 | yes | he shoves the gun from behind the breech, in place; one wheel turn a cycle: `stride_m` 0.9915, feet down at 0.1625 (left) and 0.6625 (right) |
| GARRISON | 180 | yes | at ease, the linstock grounded |
| STANDBY | 120 | yes | at the ready beside the breech |
| ATTACK | 124 | no | match to the vent, steps back, the shot, back to the ready |
| ATTACK_2 | 136 | no | the wary one: a hand over his ear |
| ATTACK_3 | 158 | no | the old hand: blows the match bright, peers after the shot |
| HIT | 44 | no | struck by an arrow: a step to catch himself |
| DEATH | 69 | no | falls where he stands; the linstock drops |
| PIVOT_RIGHT / PIVOT_LEFT | 120 | no | the turn in place: he heaves the breech round and steps; the wheels roll, left against right |

Every shot clip and HIT end in STANDBY's first pose with the gun back in battery, so they chain. The gun runs
back 0.42 m at the shot and returns by itself (by ruling).

**Events** of the shot clips, frame and share of the clip (the export's report carries them; the GLB does not):

| Clip | match on vent | priming lit | match off | fire | flame out |
|---|---|---|---|---|---|
| ATTACK | 20 (0.1613) | 24 (0.1935) | 34 (0.2742) | 72 (0.5806) | 81 (0.6532) |
| ATTACK_2 | 36 (0.2647) | 40 (0.2941) | 54 (0.3971) | 84 (0.6176) | 93 (0.6838) |
| ATTACK_3 | 40 (0.2532) | 44 (0.2785) | 52 (0.3291) | 78 (0.4937) | 87 (0.5506) |

No fire or smoke is in the file (by ruling: they are the engine's particles, born at the sockets on these
events).

## The turn in place (`pivot_clips.py`)

2026-12-05: 兵人的所有转向动作都表现的非常僵硬，直接模型旋转一个角度 — a standing battery span as a board, because the
file had no pivot clips. `PIVOT_RIGHT` and `PIVOT_LEFT` are authored on the source by `pivot_clips.py` with the
source's own clip engine (`-- RIGHT LEFT [--preview DIR] [--no-save]`; it saves `gun_04_low.blend`):

- **Every arm's convention**: a quarter turn, in place in the model's frame; the map turns the piece at an even
  rate while it plays, so what is planted turns the other way under the model.
- **The gun** stands still in the model; its four wheels roll, the left pair against the right (the piece turns
  about its origin, between the fore wheels: each wheel runs `x × angle / radius`, 254° for the quarter).
- **The gunner** never leaves the breech: from MARCH's first pose he turns half toward the way the breech has to
  go (58°), lays his weight on it — the rear hand on the round of its end, the fore hand along its top — and
  walks it round in four steps a foot, then comes back square behind it into MARCH's first pose. One man cannot
  go to the flank first: the piece is already turning on the clip's first frame.
- **His feet ride the ground** (`turntable`): a foot down at frame a stands at Rz(turn(f) − turn(a)) of where it
  landed, each landing laid upstream by half its stance's turn. Measured on the source: planted slide 1.7 mm a
  frame, both feet end exactly on MARCH's first stance.
- **Gates** (the source's `audit.py`): wrists bent at most 60° (MARCH 46°; a flat palm on the gun with him turned
  folded them 85°, so each hand lies along its forearm, the wrist a hand's length off the metal), no limb turning
  over 16° a frame, no point of him inside the gun (3 samples on 2 frames of PIVOT_LEFT).
- **In the game** (`Map3DOwnPivot`): the clip is scaled to the turn; a turn past
  a quarter plays the body as authored and his feet slip. A figure off the piece's centre is carried round an
  arc by the piece, as every arm's is.
- Real-window frames: `tools/units3d/royal_install/pivot_frames.gd -- --arm artillery --turn UDEG --out DIR`.

## Install

```
/Applications/Blender.app/Contents/MacOS/Blender -b -y SOURCE.blend \
  --python tools/units3d/artillery_arp/game_export.py -- ROOT [OUT.json]
/Applications/Blender.app/Contents/MacOS/Blender -b -y SOURCE.blend \
  --python tools/units3d/artillery_arp/check_glb.py -- ROOT/assets/3D/units/artillery/artillery.glb [OUT.json]
```

`game_export.py` writes `artillery.glb` and `artillery_artillery_atlas{,_mr,_n}.jpg` and prints the measured
report. `check_glb.py` imports the GLB back beside its source: every clip there at the source's length, every
bone within 2 mm of the source's (measured 0.02 mm), the skinned mesh no deeper under the ground than the
source, each loop's last frame its first. It exits 1 on a failure.

Then a Godot import; the `.import` files keep mesh compression off, 30 fps, `remove_immutable_tracks` OFF (the
linstock stowed in MARCH is a constant key away from its rest: dropped, it would spring back into his hand; `archer_arp/clip_import.gd` drops only what stays at the rest in
every clip),
MARCH / GARRISON / STANDBY set to loop, the three textures Basis Universal. For a new checkout of the scene,
`Godot --headless --path . -s res://tools/units3d/artillery_arp/make_scene.gd` (it writes ext_resources by path
alone: put each uid back from its `.import`).

`review.gd` (real window, never headless) shoots the installed scene under the map's environment and sun: four
pieces abreast at four phases of each clip, the infantry beside the STANDBY row, two close shots.

## On the map

`army_art.csv`'s `artillery` row, every number measured off the installed file
(`tests/map3d/test_artillery_model.gd` holds them):

- `size` 0.669: the infantry's 0.62 x this rest box's 1.7646 m over the infantry's 1.6357 m, so the gunner is
  drawn at the infantry's own scale (the gunner stands 1.77 m with his kettle hat).
- `stride_m` 0.9915, `steps` 0.1625;0.6625, `exact_pace` 1: one loop of MARCH is one turn of the wheels, whose
  axles stand 0.1578 m up (2 pi x 0.1578 = 0.9915); never held, so the rims keep the ground at any clock.
- `spacing` 0.6 and `rank_depth` 1.69, from the piece's SKINNED box (the rest box, half extents 1.354 x 1.000 m,
  only sizes a slot): standing it spans x -1.37..0.57 m, at a shot's widest step -1.62..0.57 m, on the MARCH
  z -1.00..2.19 m with the man behind the gun (x -0.57..0.57 m). Files stand 2.60 m apart (0.41 m clear at that
  widest step). Ranks stand 3.24 m apart: the deepest the block may be inside the arm's 2200 m clearance radius
  (`data/army/army_clearance.csv`, the widest the camp lattice holds; 2026-12-02), 0.8 m clear standing
  and firing, but on the MARCH the muzzle behind is at the gunner's heels (0.06 m at stature 1 with every figure on its
  slot; a taller figure, or the lag spring's trail of up to 0.18 m, overlaps it).
- `crowd_spacing` 0.52: outside a battle a gun's room is 2.25 m across and 2.81 m back, the most with which twelve stay
  inside the clearance radius and one gun's length (`test_map3d_unit_clearance.gd`). Standing, nobody meets another; on the
  MARCH a muzzle straight behind a gunner reaches past his heels.
- `chains` ATTACK:ATTACK;ATTACK_2;ATTACK_3 (`Map3DClipChain`): each gunner plays the shot clips by turns with a
  GARRISON pause between. `duel` HIT:HIT|DEATH:DEATH: an arrow that lands plays HIT (`Map3DVolleys`), a lost
  crew plays DEATH and its gun fades with it. No `contact`: without HIT's share the guns are never gathered into the
  mixed fight (`Map3DDuel.duels`), and a `contact`
  ATTACK share is the archers' release and would loose arrows (`Map3DVolleys`).
- Walking, it wheels with its road as every piece does. Standing, it has no PIVOT clip to step round with
  (`Map3DUnitTurn.pivot`), so the block turns at the Units node's `turn_deg_per_s`.

## Still to do

- **The locomotion policy** (2026-12-01: wire it first, the turning later). The installed
  policy row (`data/army/unit_locomotion.csv`) is still the stand-in infantry's and does not cover
  this figure: the engine keeps its turn time and contact bound, and the opt-in candidate body path would pose
  a gun by the infantry's stride and the infantry's pivot plan. The view's turns do not go through it
  (`army_art.csv` `pivot` `own`, "The turn in place" above). A policy of its own needs the footprint
  first: the MARCH envelope (2.19 m, 1130 simulation m at this scale) is wider than the arm's 875 m footprint
  radius (`data/army/unit_footprints.csv`).
- The engine's bodies are still spaced for a foot soldier (that footprint), so in a battle a foe's figure can
  stand in a gun.
- The shot's fire and smoke: particles at `muzzle` and `vent` on the events above.
- The realm tint: the tunic is Tripo part 11 with the sleeves' parts (the source body's `part` face attribute).
  `realm_tint.tres`'s `artillery` row is still the infantry's overlay, which paints nothing on this atlas.
- DEATH starts in the mocap's own stance, not STANDBY's; the linstock is a proxy.
