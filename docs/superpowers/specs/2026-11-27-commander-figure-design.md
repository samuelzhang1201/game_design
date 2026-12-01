# The mounted commander on the map

A unit's commander is drawn: one rider on the armoured horse, carrying his realm's banner. The model was
made on 2026-11-27 from the owner's Tripo commander (source and authoring record:
`assets/3D/model_wip/blender_output/units/commander/`, git-ignored; its `README.md` is the whole
pipeline). The owner approved the motions (动作可以), asked for the decimation and the game export, and
ruled how he enters the game.

## The owner's rulings (2026-11-27)

> 装入游戏的原则：所有指挥官不占用任何人数，平时行进是单独处于整个队伍第一排正前方，两军对峙时也是单独处于队伍
> 第一排正前方。两军交战时移动到队伍面向敌人方向的左边靠后的位置进行指挥。

1. **No headcount** — every commander takes up none of the unit's men.
2. **On the march** — alone, straight in front of the unit's first rank.
3. **In a stand-off between two armies** — likewise alone, straight in front of the first rank.
4. **When the two armies fight** — he moves to the unit's left rear, seen facing the enemy, and commands
   from there.

The banner is a new ruling for the commander only: `scripts/map3d/guide/national_flags.md` keeps the
2026-11-23 ruling that no SOLDIER of a unit carries a standard.

## What a commander is, from the code as it stands

- **State**: `GameState.military_rosters[unit_code].commander_id` (a character id, `""` when the unit has
  none) and `commander_cohort_id` (`MilitaryCommanders`, `MilitaryRoster.assign_commander`). Eligibility
  is `data/army/commanders.csv`. The opening gives every unit of every realm a named commander
  (`MilitaryBootstrap`); `MilitaryCommanders.clear_unfit` empties the appointment when he is wounded,
  captured or dead; a raised town militia has none.
- **In the engine he IS one person**: a one-man noble cohort inside the unit ("A commander occupies one
  noble place, never an additional person", `military_roster.gd`). This spec changes nothing there.
- **Which units get the figure**: a unit that has a 3D piece (`Map3DLayerUnits.has_piece`: land arms, not a
  fleet) and a non-empty `commander_id`. No commander, no figure — a unit whose commander fell is seen
  to be leaderless until a new appointment. The royal piece (`is_royal`) gets none: the king himself is
  that rider (R2).

## Presentation only (不占用任何人数)

The figure is one more node under the unit's piece. It is not a formation slot (`Map3DFormation.fit_tier`
still counts `BattleGroups.counts` of the fit people and nothing else), not a battle group, not a body in
`unit_footprints.csv`, not in the piece's `figs` / `anims`, and it changes no number the engine or a card
shows. Nothing is saved for it; a loaded game draws him from the roster.

## Where he stands, from what the view already knows

The Units layer's piece dictionary already carries everything needed (`Map3DLayerUnits._pieces[code]`):
`action` (the clip the unit plays), `layout`, `extent` (the formation's half extents, model metres; x
right, z to the rear, front is −z), `figure_extent`, and for a battle unit `groups` and `facing_deg`.

| The unit is | How the view knows | Commander | Clip |
|---|---|---|---|
| marching | `action == "MARCH"` | alone, centred, ahead of the first rank: local (0, −(`extent.y` + a gap)) | `MARCH_WALK` ahead of foot, `MARCH` ahead of cavalry (R1) |
| in a stand-off | a battle unit (`layout == "physical_groups"`) whose action is not a fighting one — the battle has had no round yet (`BattlePresentation.map_snapshot`: `rounds == 0` → `GARRISON`) | the same place, in the frame of the unit's saved facing | `STANDBY` |
| fighting | a battle unit whose action is `ATTACK` or `DEFEND` (`rounds > 0`) | the unit's left rear seen facing the enemy: outside the left file, level with the rear rank — local (−(`extent.x` + a gap), +`extent.y`) in the facing's frame | `COMMAND` |
| standing outside a battle (standby, garrison, holding a front) | any other action | ahead of the first rank, as in a stand-off (R3) | `STANDBY` |

- For a battle unit the extents are the bounding box of its groups' drawn points in the frame of
  `facing_deg`; for an ordinary formation, `extent`.
- The gap is one horse's length (the commander's own `stand_extent`), tuned in the visual review, a
  `data/screens/map3d/balance.csv` key if it needs a number.
- **He rides between the two places** (front ↔ left rear) round the unit's left flank, view-only, on a
  stopped clock too, as the figures walk into a battle (`Map3DBattleGroups._walk`); never after a state
  swap (a loaded save stands him where he belongs).
- **Scale**: he is drawn at the world scale a cavalry figure has at that camera (`army_art.csv` cavalry
  `size` over the cavalry model's height), whatever arm he leads, so a horse is a horse everywhere.
- **Ground**: planted on his own ground like every figure (`Map3DUnitRig.plant`).
- A seen enemy unit in a battle has no `map_snapshot` row of its own (the snapshot is the crown's): its
  state is read from the battle the crown's units share with it; step 3 settles the lookup.

## The realm's flag

The cloth is the model's second surface (`banner_cloth`, 288 triangles, two-sided, UVs spanning one flag
picture, hoist = the picture's left edge). It ships bare. `Map3DCommanderFigure.set_flag(figure, texture)`
puts a realm's flag on it — `Map3DNationalFlag.texture_for(repo, realm_flags, kingdom_code)`, the table
the Units layer already holds — on a copy of the scene's cloth material shared by every commander of that
realm. A realm with no flag art keeps the bare linen. The model shipped with no realm tint mask (the banner
told the side); the owner asked for one on 2026-11-28 ("The realm tint as built", below).

The cloth's material lets light through (`backlight`, set in the scene): with none, a flag turned from the
sun is black and a dark realm's charge is lost.

## Sight

He belongs to his unit's piece: drawn only for a unit `Map3DContext.regiments()` admits (the crown's own,
and the foes it SEES), hidden with it, never for a ghost (a ghost reads nothing live) and never in symbol
mode (the far zoom draws no figures). Not in the WAR ROOM. A click on him is a click on his unit.

## Performance

24,526 triangles, 124 bones, 372 animation tracks: one more cavalry-class figure (the cavalry's is 23,929
triangles, 120 bones) per unit that has a commander, beside up to ten figures the unit already draws. No
distance cut is designed in: far out the symbols replace every figure, and an offscreen piece's clips are
stopped (his too). Step 2 measures it — `tools/map3d/bench.gd` at the three zooms, every tier, with every
commander drawn, against the tier's `bench_budget_ms` — and only if a tier fails does it add a camera
distance past which he is not drawn (a balance key), before any second, lighter model is made.

## The royal carrier's pinned files

`map3d_royal_carrier_source.gd` pins `map3d_layer_units.gd`, `map3d_formation.gd`, `map3d_units.gd`,
`map3d_unit_rig.gd`, `map3d_battle_groups.gd`, `map3d_national_flag.gd`, `map3d_context.gd`. The plan
needs none of them edited: `Map3DUnitDress.sync` (not pinned) is already called by the Units layer for
every admitted regiment — never for a ghost — with the piece, the roster row and the realm flag table; it
hangs the commander's node on the piece, and that node places and animates itself each frame from the
piece's dictionary. If a later step finds it must touch a pinned file after all, that session asks the
owner first, renews the SHA and runs `map3d`.

## Steps (one PR each)

1. **The asset** (this PR): `tools/units3d/commander_arp/` (exporter, scene maker, real-window look
   check), `assets/3D/units/commander/`, `scenes/models/units/commander.tscn`, the import settings,
   `Map3DCommanderFigure.set_flag`, `tests/map3d/test_commander_model.gd`. Nothing draws him.
2. **Ahead of the first rank**: the node on every admitted commanded unit, the flag, scale, planting,
   `MARCH` / `MARCH_WALK` / `STANDBY` by the unit's action and arm, sight, the bench. The walk's stride is measured off
   `MARCH_WALK` first (the gallop's is the cavalry's 2.4224 m). Visual review on the real map.
3. **The battle** (built, "Step 3 as built"): the left rear in the fight, `COMMAND`, the ride there
   round the left flank and the ride back.
4. **The close stand-off** (built, R6 below): beside the left end of his first rank where the lines
   leave him no place between them.
5. **The walk-in** (built, R7 below): drawn while his block's figures walk to their battle points,
   coming in with them.

Steps 1–3 are merged, the realm tint on his coat after them ("The realm tint as built"). Follow-ups, each
its own step if the owner wants it: a commander for split-off units, the Blender fixes to the cloth listed
under the look review.

## Rulings on the five questions (2026-11-28)

Each was put to the owner with a proposal; he took all five as proposed (都按建议).

- **R1 — the march clip.** `MARCH` is the gallop (the cavalry's march); `MARCH_WALK` is the same carriage
  at the walk. He walks ahead of foot (infantry, heavy infantry, axemen, archers, militia, artillery) and
  gallops ahead of cavalry.
- **R2 — the king's own unit.** The royal piece is the king himself on horseback: no commander figure
  there.
- **R3 — standing still outside a battle** (standby, garrison, holding a front line): ahead of the first
  rank on `STANDBY`, as in a stand-off.
- **R4 — "不占用任何人数" in the engine.** The engine stays as it is: the commander remains one of the
  unit's noble personnel (he can be wounded or captured, which empties the appointment). The ruling is met
  by the figure taking no formation place and changing no number.
- **R5 — enemy commanders.** A seen enemy unit shows its commander under its own realm's banner; a ghost
  never does.

## Ruling on the stand-off (2026-11-28)

- **R6 — a stand-off with no room between the lines.** Put to the owner with what the real staged
  battles showed (neither side's commander was drawn) and a proposal; his words: 对峙规则按建议改：
  站第一排左端旁边. Where the two lines stand too close to give him a place between them, he stands
  beside the left end of his first rank, seen facing the enemy.

## Ruling on the walk-in (2026-11-28)

- **R7 — while his block walks to its battle points.** Put to the owner as "士兵走位进场的那约十秒，
  也要画出指挥官跟着走进来吗？" with the proposal that he walks in with his unit instead of appearing
  once the block stands; his word: 「跟着走进来」.

## Defaults chosen without a ruling

- The cloth with no flag is undyed linen; the scene authors no realm's flag.
- He is not separately clickable, has no card and no name over him (near mode draws nothing over a piece).
- No sound of his own; no dust.
- The ride between the two battle places uses the walk.

## Look review of the installed model (2026-11-27)

Real-window shots by `tools/units3d/commander_arp/review.gd` (each clip at four phases under four realms'
flags, the cavalry beside him, the cloth's two faces in the sun and from behind it), one independent
critic pass: nothing blocks the install. Changed after it: the cloth's backlight, bracketed 0 / 0.3 / 0.45 /
0.6 (0 and 0.3 leave a dark flag black from behind the sun, 0.6 makes a pale one glow; 0.45 kept). Left for
the source file, each needing Blender work on the owner's approved motions:

- `COMMAND`'s lowest sweep folds the cloth into a hard Z (the six-bone chain shears). Fixed: "Motions rework" below.
- At rest the cloth is a skewed sheet whose ripple is small.
- The feather is white from his right and dark from his left.
- The right fist sits beside the staff more than round it; the staff passes close to the horse's ears at
  the sweep's lowest point (fixed below: 414 mm clear at the closest); the finial reads cream, not brass.

## Step 2 as built (2026-11-28)

`Map3DCommanderRider` (the rule as it stands: `scripts/map3d/guide/national_flags.md`). What the build
settled beyond the plan above:

- **The first rank is the formation's foremost SLOT**, not its half `extent`: a block's ranks stand at
  z 0 and +1 pitch, so `extent.y` overshoots the front by a rank and the first real-window shot stood him
  two horse-lengths clear instead of one.
- **`MARCH_WALK`'s stride was 1.359 m**, measured off the installed clip (the hind hooves' median planted
  speed, 1.4067 m/s, times the clip's 0.96667 s); the same measure reads `MARCH` at 2.4238 m against the
  lock's 2.4224 m. The reworked walk measures 1.638 m ("Motions rework" below).
- **His size key is 1.2382**: the cavalry's 1.075 times his 4.6419 m box (banner tip) over the cavalry's
  4.0300 m.
- **The stand-off is drawn in this step, with a rule the owner has not ruled on.** At one horse-length
  ahead of each first rank the two sides' commanders met nose to nose between lines four lengths apart,
  so in a battle block he stands `map3d_commander_standoff_share` of the clear ground between his first
  rank and the nearest drawn enemy figure, never past his ordinary lead. Where that would back his tail
  into his own rank (two cavalry lines commonly stand closer than that) he is NOT drawn. Step 3 owns the
  final stand-off place.
- **The fight**: he is not drawn once a round is fought (`BattleSystem.battle_of(...).rounds`, read for a
  seen foe as for the crown: the duel driver reads it the same way). Step 3 rides him to the left rear.
- **A click on him picks his unit** with no code of his own: the picker's ray test walks every mesh
  under the piece's node. Joining his screen box to the unit's was tried and dropped (the union claimed
  the empty ground between him and a unit standing diagonally on screen).
  The ray tests his horse and body only (his mesh box cut at his head's height): the whole box, banner
  tip included, took clicks meant for the men standing behind its air.
- **A new rider is unseen until his piece is seated** (his first frame): hung on an unseated piece he
  was sized and placed against a scale of 1, eighteen times too big, and a click in that frame met him.
- **Entering a battle** he is hidden while the figures walk to their points and shown once they stand:
  the room between the lines is not settled until then.
- **Bench** (`bench.tscn`, still camera, every commander drawn, the GPU shared with other sessions' Godot
  runs): low 6.27 ms of 8.5, medium 6.27 of 8.5, high 11.19 of 12, ultra 12.24 of 12.5 — every tier inside
  its budget, so no draw distance was added.
- Split-off units (`…:living:v2:N`) have no `commander_id`, so they ride without a figure.

## Step 3 as built (2026-11-28)

`Map3DCommanderRider` only (no pinned file, no engine file). The rule as it stands:
`scripts/map3d/guide/national_flags.md`. What the build settled beyond the plan:

- **A fight is `rounds > 0`** of the unit's battle (`BattleSystem.battle_of`), for the crown's unit
  and a seen foe's alike — not the unit's action, which a foe's figures do not carry the same way.
- **A figure claimed by a duel or the mixed fight counts where it STANDS**
  (`Map3DBattleGroups.stand_xz`, its saved point drawn in; the claim is its player's `duel` meta),
  every other where it is drawn. Measured off the live nodes alone his place wandered with the mêlée;
  measured off the stand points alone he rode ahead to where a redeploying block was GOING and stood
  alone there for the seconds its men took to walk (the first real-window runs showed both). For the
  same reason `easing` hides him only before the first round.
- **The place**: outside the left file by `map3d_commander_rear_gap` (1) of his own lengths and half
  his width, `map3d_commander_rear_back` (0.5) of his lengths behind the rear rank's own line, facing
  the enemy with his unit, on `COMMAND` at speed 1. The spec's "level with the rear rank" was built
  first and bracketed at gaps 0.25 / 0.5 / 1: the independent critic found that under 1 the banner's
  sweep lands among his own left file, and that level with the rear rank his horse — as long as a
  two-rank block is deep — reaches the first rank, so he read as on the flank, not at the rear.
- **The ride goes round the left flank by corners**: a leg is clear when both its ends are outside
  the left file, both ahead of the first rank or both behind the rear rank. Front to left rear is one
  corner (front-left); a unit whose saved points moved off in the fight (the first real-window run
  showed the archers shifting ground at a day's end, and him jumping to their new left rear) is
  reached round the rear-left corner. Only from the block's right, level with it, is there no way,
  and he is stood at his place at once.
- **He rides the way he faces, turning as he goes**, so a corner is an arc and he never slides
  sideways; the last stretch (two turning radii) he rides straight onto his place, only as far as he
  faces it, and there turns to his unit's facing before he takes `COMMAND` or `STANDBY`. He turns at
  the Units node's `turn_deg_per_s`. (Built first as a pivot on the spot at each corner: the critic
  called it a rook's move.)
- **His hooves are paced off the ground he covers that frame**, held within `map3d_unit_anim_min` /
  `_max`, so the walk slows through a turn and keeps the ground on a block that is itself marching
  off. The ride's own pace is `map3d_commander_ride_pace` times `MARCH_WALK`'s.
- **Out of the battle the piece is REPLACED** (a battle block and an ordinary block are different
  pieces, so his node is freed with the old one). The old rider's world place is handed to the new
  piece's rider in the same refresh, who rides on from there; the same hand-over carries him across a
  formation rebuilt under him. A hand-over is dropped the moment he is not drawn.
- **No ride** under a swapped state (he keeps the `GameState` he last stood under), on first sight,
  after he was not drawn, or when his scale changed (a window resized). A place nearer than
  `map3d_commander_ride_min` of his lengths does not move him at all.
- **He keeps with a block that walks to new points** (the archers shift ground at a day's end and
  walk there over real seconds): while his place moves at `map3d_unit_anim_min` of his walk's pace
  or more he walks beside it at its speed; a slower drift he lets go and commands, and rides after
  it once it is `ride_min` off. Riding always to the exact place instead kept him walking on the
  spot through a whole day of a slow advance, never commanding.
- **A battle block's root jumps to the unit's new place at a day's end** while its figures still
  stand where they were. He is the root's child, so he jumped with it and waited alone, hundreds of
  metres ahead, for his men to arrive (seen in the first real-window runs). He now keeps his own
  ground when the root moves (`_anchor`).
- **Walking in** he keeps step 2's behaviour (not drawn until the block stands): the stand-off place
  depends on the room between two lines that are both still walking.
- **What the real staged battles showed** (`snapshot_screen --battle-case field`, foot against foot
  and archers against foot): under step 2's stand-off rule NEITHER side's commander is drawn in the
  stand-off — the lines the engine draws stand about two of his lengths apart, under the rule's 2.5.
  So in play, as the rule stands, he is not seen from contact until the first round, when he appears
  at the left rear; the ride from the front is seen only where a stand-off is wider. The review's
  ride was shot with `map3d_commander_standoff_share` forced to 0.5 for the shot (one commander then
  has his place between the lines). The owner then ruled R6.
- **Review** (real windows, `snapshot_screen --battle-case field --battle-arm archers --battle-foe
  foot`; sheets and the scratch shot flags in the session's notes folder, `commander-step3-review/`):
  one independent critic pass; its three defects fixable by a number or a placement were fixed (the
  gap, the half length back, the arced corners) and re-shot. Left open, each needing art or a ruling:
  he is not drawn in a close stand-off; both sides' commanders wear the same maroon; the horse stands
  stock-still under `COMMAND`; `MARCH_WALK` is a short, high-kneed step.
- **Bench** (`bench.tscn --battle-arm foot`, still camera, the owner's editor and other sessions'
  Godot running): low 6.31 ms of 8.5, medium 7.21 of 8.5, high 10.18 of 12, ultra 10.61 of 12.5 — no
  draw distance was added.

## Step 4 as built (2026-11-28): the close stand-off

R6 in `Map3DCommanderRider` only. Where `standoff_lead` finds no place between the lines (the common
case: the engine's lines stand about two of his lengths apart) he stands beside the left end of his
first rank — outside the left file by the fight's `map3d_commander_rear_gap` and half his width, level
with the foremost figures' own line (`first_rank_left_of`) — facing the enemy on `STANDBY`. No new key:
he is then already in the lane he rides down, so when the fight starts he wheels about and rides down
the flank to the left rear without crossing his unit's front. A wider stand-off keeps step 2's place
between the lines; if the room changes he rides between the two. He is still not drawn while a
block's figures walk to their points before the first round (a staged archers' walk-in lasts about
ten seconds), and appears at his place once they stand.

## Step 5 as built (2026-11-28): the walk-in

R7 in `Map3DCommanderRider` only.

- **Drawn from the first frame.** A block gone into its battle is a new piece; the old block's rider
  hands the new one his world place (step 3's hand-over), and `easing` no longer hides him.
- **Which place, while both lines still move.** The room between the lines is measured between where
  the two sides will STAND (`Map3DBattleGroups.stand_xz`, the saved points drawn in), not between the
  drawn figures. It is known on the first frame, so "ahead of the first rank" or "beside its left
  end" (R6) is chosen once and he cannot swap back and forth as the lines close. Once the figures
  stand the two measures are the same number, so a stand-off that is not walking in is unchanged.
- **Where, each frame.** That place is measured off the figures as they are DRAWN, so it comes in
  with them and he keeps with it (step 3's keeping); when they stand he is on it, with no jump.
- **The way there is the shortest clear way round the block**, by any of its four corners. Step 3's
  route knew only the left flank; a unit that stood facing one way and forms its battle line facing
  another has its commander on the new block's right or rear, where step 3 would have stood him at
  his place at once (a jump). From ahead of the first rank to the left rear the shortest way is still
  round the left flank, as the ruling has it. Only from inside the block is there no way.
- **Turns count.** The first build took the plainly shortest way; in the staged walk-in that was
  across his own archers' new front, past his place, a hook back and an about-face on the spot before
  the first rank (the critic's first defect). Every half turn on a way, and the turn to his unit's
  facing at its end, now counts `map3d_commander_about_face` (3) of his lengths, and the corners
  stand half his length off the ranks instead of his whole side gap: in the same staged battle he
  rides round behind his men and up their left, and comes onto his place facing the enemy. From
  straight ahead of the first rank to the left end the short hook back remains (the rear way is far
  longer).
- **His gait is his unit's.** A cavalry block gallops in at the cavalry's own stride, four times his
  walk; a walk cannot keep with it, so while a galloping arm's block walks in he rides `MARCH` paced
  off its measured stride. Every other ride (the fight's, the ride back) stays at the walk.
- **Review** (real windows, `snapshot_screen --battle-case field --battle-arm archers --battle-foe
  foot --dev`, every frame of the walk-in; sheets in the session's notes folder,
  `commander-step5-review/`): one independent critic pass on the first build; the route was changed
  for its first defect and re-shot. In the staged battle he reaches his place about a second after
  his men stand, riding on without a jump. No bench: no node or draw was added.
- **Not built**: a place may sit up to `map3d_commander_ride_min` of his lengths off the exact
  one after a walk-in slower than his walk can play (step 3's rule for a slow drift).

## The walk-in's two recorded items (2026-11-30)

The owner's word on the list they stood in: 「全部修理」 (2026-11-30).

- **「被看见的敌军指挥官不会走进来，直接站在位置上」 — nothing to build.** Measured in the staged
  battle (`snapshot_screen --screen root --battle-case field --battle-arm archers_archers
  --battle-foe foot --dev`, every frame, with each figure's place printed): the foe's FIGURES stand
  on their saved points from the first frame and never move (`easing` false throughout) — the
  staging puts the foe there in one step, so its old block was never seated and
  `Map3DBattleGroups.starts_of` has nothing to walk from. Its commander standing with them is the
  same rule, not a defect. Where a foe's block WAS drawn before contact its figures walk in and the
  old block's rider hands his place over like the crown's (`test_map3d_commander_rider.gd` walks
  both sides in, every frame). The pinned `map3d_battle_groups.gd` is untouched. Sheets
  `01_FOE…`, `02_FOE…` in `commander-walkin-fixes-review/`.
- **「走进来时，如果起点在队伍另一侧，他绕得很远」 — the long way is galloped.** In the staged
  battle the archers stood facing the map's rest heading and form their line facing east, so their
  commander starts on the new block's right and his place is beside its left end: about 475 m round
  the rear while his men walk 50 to 160 m. At his walk's ride (38 m a second at that scale) he stood
  about two seconds after their ten-second walk-in, and read as a rider lapping his company. Four
  rides of the same moment were shot and put to one independent critic with `taste.md` (sheets
  `03…` to `11…` there): A as it was; B his gallop paced to arrive as his men stand; C his gallop at
  its full pace; D his walk played faster. The critic's order: B, C, D, A — C reads as a sprint and
  then a loiter, D and A as a walk pose at a gallop's ground speed. Built, B (`Map3DCommanderWay.
  hurry_speed`): a way of `map3d_commander_hurry_far` (3) of his lengths or more that his walk
  cannot finish in time is ridden on `MARCH` at the way left over the seconds his men still walk,
  held between `map3d_commander_hurry_pace` (0.6) and 1 × the gallop's own pace; under half of that
  length he drops to the walk and walks no faster than brings him onto his place as they take
  theirs. In the staged battle he stands two frames after his men (it was eighteen). The way itself
  is unchanged — the cheapest clear way, never through the block, never across his own first rank's
  front where the rear way exists — and so is the short hook from straight ahead of the first rank,
  which is always walked. The pure geometry of his rides (`route`, `ride`, `hurry_speed`) now lives
  in `Map3DCommanderWay`; `Map3DCommanderRider` stands him by it.
- **Found while testing it, fixed with it: a jump on the long way.** The block's box was measured
  off the drawn figures alone, so a rear rank walking BACK to its place could come over the lane he
  rode behind it; inside the box there is no clear way and he was stood at his place at once (a
  172 m jump in the far-side fixture at the walk). The box is now the drawn men together with where
  they will stand, so the lane is clear of both from the first frame; only when his place or he lies
  inside that is the old box used.
- **Not built**: the critic still reads the long way as lapping, less so ("hurrying rather than
  sliding"): he circles three sides of his company, five to six times his men's ground, and that is
  the start and the way, which no pace mends. Shortening it means another PLACE for him when he
  starts on the far side (the near end of his first rank), which R6 does not allow: a question for
  the owner. The short hook back from straight ahead of the first rank to its left end remains. The
  gallop is the cavalry's `MARCH` clip; there is no trot between his walk and it, so the gallop's
  floor (0.6 of its own pace) is the slowest quick gait he has.

## The realm tint as built (2026-11-28)

The owner, 2026-11-28, on the critics' finding that both sides' commanders wear the same red-brown coat:

> 做阵营染色遮罩

Built with the soldiers' own mechanism, nothing new (`scripts/map3d/guide/national_flags.md`, "Realm colours
on the figures"): the shared `unit_realm_tint.gdshader` under `unit_realm_tint_commander.tres` (the `commander`
entry of `assets/3D/units/realm_tint.tres`), the colour `Map3DUnitDress.tint_of` — so a commander's coat is
his own soldiers' tunic colour, the crown's and a seen foe's alike. No pinned file, no engine file, no key,
nothing saved; `commander.glb` is unchanged.

- **The mask** (`commander_tunic_mask.png`, `tools/units3d/commander_arp/tunic_mask.py`): by the source's
  parts, not by colour alone. The low body kept the Tripo face attribute `part`; the coat is one part (2) and
  is set whole, less its gilt studs and edging. An HSV window over the whole body was not used: his riding
  boots, the belt and the red baked under the mail's hems sit within a few degrees of the coat's hue. The
  window is used only inside the collar, sleeve, bracer, cuff and shoulder-strap parts, for the coat's red
  where it shows on them, taken loose and a texel wider (tight, it left a pink fringe where the red meets
  the mail).
- **What takes the colour**: the coat, the hat and the cuff bands (every red cloth he wears). Bracketed
  against coat-and-cuffs only (a red hat on a blue coat) and against the horse's trapper as well.
- **The overlay's `tunic_luminance` is the coat's median (0.012), not its mean (0.021)**: the shader draws a
  texel of that luminance in exactly the realm's colour, and this coat's baked folds are deep. Bracketed
  0.021 / 0.015 / 0.011 beside a foot soldier and a horseman of the same realm: on the mean his coat is a
  shade darker than theirs, at the median it is the same dye. The gilt studs keep their brass (they are cut
  from the mask), so a blue coat is not dotted with pale blue.
- **Not a `material_overlay`**: that draws on every surface of the mesh, and the cloth's UVs span one whole
  flag picture, so the mask would be painted across the banner. The overlay is the body surface's next pass,
  on one copy of the scene's body material shared by every commander.
- **The horse's trapper kept its red in that step** although the cavalry's own horses (the same horse, the
  cavalry's mask) wear their realm's colour on it: the task was his coat. The critic ranked dyeing it above
  not, and called the red trapper under a blue coat a defect (it is the largest and most saturated cloth on
  the figure, and red is the raiders' dye). In the one mask it cannot be done well: the trapper's cloth is
  far lighter than the coat (median 0.041 against 0.012), so under the coat's anchor it draws pale and flat.
  Put to the owner with a second-pass candidate; ruled the next day ("The trapper as built", below).
- **Review** (real windows; sheets and the critic's report outside the repo in the session notes folder,
  `commander-tint-review/`): the mask over the atlas; `review.gd --tint`, four realms' commanders each beside
  a foot soldier and a horseman of his realm from his right, his left and behind, and two close from both
  quarters; the staged field battle (`snapshot_screen --battle-case field --battle-arm archers --battle-foe
  foot`) before and after at 450 m, 900 m and the opening camera. Bracketed: the garments (coat and cuffs /
  with the hat / with the trapper), the edge's softening (0 / 2 / 5 px: no visible difference, 2 kept), the
  luminance, the studs dyed or brass. One independent critic pass: its fringe finding was fixed and
  re-shot. Left open, each needing art or a ruling: the trapper; the hat's crown faces the sun and draws
  a step lighter than the coat; a pale ring round each stud and a satin sheen on the coat's back, in
  close-up only; a dark blotch baked into the coat's back that the maroon hid; the belt's leather is red.
  At the opening camera the two commanders part by colour only just: the coat is a few pixels and both
  horses still wear red.
- **Bench** (`bench.tscn`, still camera, tint off against on by taking the one call out; another session's
  headless Godot ran beside most rows, and many runs hung at start and were retried). Every commander
  drawn: ultra 11.35 ms off / 11.57 on of 12.5 (the one pair with no other Godot running), high 11.49 /
  11.50 of 12. With a fight on screen (`--battle-arm foot`): ultra 12.28 / 12.30 of 12.5, high 11.78 / 11.76
  of 12, medium 8.53 on of 8.5, low 8.44 on of 8.5. The overlay is one more pass on one figure a unit: at
  most 0.2 ms, inside the noise on every row. NOT inside budget that night, with the tint and without
  it: low and medium with every commander drawn read 11.5 to 11.8 ms of 8.5 on their FAR row alone (medium
  11.51 off / 11.65 on, low 11.81 off / 11.45 on; near and mid 8.0 to 8.6), where no figure is drawn at
  all — not this change's, and not chased here.

## The trapper as built (2026-11-29)

The owner, 2026-11-29, to "dye the commander's horse trapper in the realm colour too?":

> 染马衣

- **A second pass, chained in the editor**: `unit_realm_tint_commander_trapper.tres`, the same shared shader
  on the commander's atlas with `commander_trapper_mask.png`, is the `next_pass` of the coat's overlay. No
  code names it and `Map3DCommanderRider` is untouched: `set_tint` puts the coat's overlay on the body
  surface, and the mesh's one `realm_tint` instance colour reaches every pass. The banner's cloth still takes
  none.
- **The mask** is the tool's second output (`tunic_mask.py -- ROOT horse`): the trapper's red cloth by the
  cavalry's own HSV window, inside the horse's atlas region and nowhere else, its holes of two texels or
  less closed (the critic: studs and seams left as red specks on a blue trapper; the cavalry's mask has the
  same holes and is not changed here). It covers the cloth the cavalry's mask covers there (mean coverage
  0.126 against 0.126).
- **Its anchor is the cavalry overlay's `tunic_luminance`**, whatever that is: the horse's region of the two
  atlases is the same texel for texel, so on one anchor the commander's trapper is exactly the colour of the
  cavalry trappers beside him. In that step the cavalry's was 0.034 (its whole mask's mean) and the
  trapper's own median, 0.041, was bracketed and not taken, because it drew his trapper a shade darker than
  theirs; both moved to 0.041 together the next day ("The trappers' anchor", below).
- **Review** (real windows; sheets 20-28 and `critic_trapper_2026-11-29.md` in the session notes folder,
  `commander-tint-review/`): the mask over the horse's atlas region beside the cavalry's; four realms abreast
  from his right, his left and behind, before and after; the anchor bracket; close shots; the staged field
  battle before and after at 450 m, 900 m and the opening camera (`--set …commander.tres:next_pass=null`
  gives the before). One independent critic pass: after is better and no realm is worse; on 0.034 the
  crown's trapper measures the cavalry's to a level (70,111,118 against 71,112,118). Its fixable finding,
  the red specks, was fixed and re-shot. Left open: the trapper sits lighter than his coat (about 9 % on the
  crown, 20 % on the raiders, where it reads salmon) because that is the cavalry's anchor — to be changed
  for both together or not at all; the neighbour's ochre trapper merges with the tan saddle and gilt; at
  the opening camera the change is not visible (about nine pixels).
- **Bench** (`bench.tscn`, still camera, the trapper's pass off against on by swapping the overlay file; the
  owner's Godot editor was open throughout, so not an idle GPU). A fight on screen (`--battle-arm foot`):
  ultra 10.88 ms off / 10.88 on of 12.5, high 10.40 / 10.29 of 12, medium 6.50 / 6.47 of 8.5, low 5.88 / 5.84
  of 8.5. Every commander drawn: ultra 10.62 / 10.76, high 10.52 / 10.56, medium 6.05 / 5.96, low 5.21 /
  5.19. Every tier inside its budget; the pass is within the noise. (The low and medium far rows that read
  over budget the night before, with the coat's tint and without it, read 2.8 to 4.5 ms here.)

## Split-off units (2026-11-30)

The item, in the owner's words: 「拆分出来的部队没有指挥官，所以不画」, on a list he ruled 「全部修理」.

**What was true.** `MilitaryReorganization` splits a unit over `army_living_cap_men` into leaves; leaf zero
kept the commander and every `:living:v2:` leaf was left vacant. In the opening campaign that was 84 of
338 units (the crown's 13 of 55, all cavalry, 7,960 men). A vacant unit is not only undrawn: `ARMY_MARCH`
refuses it ("needs an eligible commander before departure"), its courier lapses, and it never runs. The
player's one way to fill it was a paid reinforcement that names a commander; no card showed the vacancy;
another realm's leaves could never be filled. Every realm had free eligible officers for all its leaves
(the crown 84), which is what `commanders.csv` was sized for.

**The ruling.** Shown three ways — keep the rule and show the vacancy, let the engine appoint, or draw a
figure with no commander behind it — the owner chose 「引擎自动任命」: at the split, at the opening and
after, the engine appoints a free eligible commander to each new leaf, and leaves it empty only when none
is left.

**As built.** `MilitaryReorganization._appoint`, inside the split's own transaction, so the opening
(`MilitaryBootstrap.initialize` partitions through it and repeats the appointments after mobilizing) and a
saved game's migration share it. The officer is `MilitaryCommanders.pick` — the opening's own order: active
pool before reserve, narrowest qualification first, `reserve_priority`, id — among people who hold no
personnel place and no command. R4 holds: he is one of the leaf's own fit people NAMED (a noble's place
before a commoner's), a one-man noble cohort carved from that cohort with its origin, so the unit's
headcount and its province's reserved population do not change. A leaf with no fit person, or a realm with
no free qualified officer, stays vacant. The figure needed no change: it draws whoever has a
`commander_id`.

**Not in this step.** A vacancy that remains (or a commander lost later) is still filled only by a paid
reinforcement and is still not shown on the unit's card; a saved game already split before this rule keeps
its vacant leaves.

## The trappers' anchor (2026-11-30)

The owner, 2026-11-30, on the open item "the trapper sits a shade lighter than his coat, salmon on the
raiders; darkening it means changing the cavalry's too":

> 全部修理

- **Both anchors are the trapper cloth's median, 0.041**: `unit_realm_tint_cavalry.tres` and
  `unit_realm_tint_commander_trapper.tres`, set through the editor and held equal by a test. The cavalry's
  0.034 was the mean of its WHOLE mask — two fifths of it the rider's own darker cloth (mean 0.025) — so the
  trapper, three fifths of the mask and the largest dyed cloth on the figure (median 0.041), drew
  0.041 / 0.034 = 1.2 times the realm's colour. `tools/units3d/cloth_mask.py` now prints the cavalry's
  anchor from its horse's atlas region (the recipe's `anchor` box), and `tunic_mask.py -- ROOT horse`
  prints the same number for the commander's.
- **Measured** on the four-realm sheet (median sRGB of each cloth, value in brackets): crown at 0.034 —
  tunic 54,91,94 (0.37), coat 62,100,106 (0.42), commander's trapper 80,122,129 (0.51), cavalry trapper
  76,117,124 (0.49); at 0.041 the two trappers are 71,112,117 (0.46) and 68,106,112 (0.44). Raiders at
  0.034 — tunic 134,64,39 (0.53), coat 136,66,43 (0.53), commander's trapper 146,76,43 (0.57); at 0.041
  140,71,39 (0.55). Bracketed against 0.048, where the raiders' trapper equals the coat (0.53) but the
  cavalryman's own cloth and the trapper's shaded folds go dull; 0.041 kept as the cloth's own median, the
  rule every other overlay follows.
- **The rider's own cloth** on the cavalry model moved with the anchor: its median texel (0.0215) drew
  0.63 of the realm's colour and draws 0.52 of it, a shade deeper than his trapper. One overlay cannot anchor both; the trapper is the
  larger cloth and the one that reads at the play camera.
- **The cavalry's mask had the commander's specks** (studs and seams left red on a dyed trapper): its recipe
  takes the same two-texel closing (`close`). A re-run of the existing bake; the royal piece's mask is
  byte-identical. The archers' stale recipe (an atlas that no longer exists; their mask comes from their
  exporter) is removed from the tool.
- **Review** (real windows; sheets 30-34 and `critic_anchor_2026-11-30.md` in the session notes folder,
  `commander-tint-review/`): the three anchors on four realms abreast (foot soldier, commander, horseman of
  each), the two realms' horsemen and commanders close, the crown's commander and the crown's cavalry on
  the map (`--battle-arm archers` / `--battle-arm horse`, each anchor by `--set`), the mask's closing before
  and after. One independent critic pass, nothing changed after it: 0.041 lands the trapper on the
  commander's coat in all four realms (within 0.006 of display luma), the raiders' salmon is gone, 0.048
  overshoots to brick-brown and reads black under trees, and the closing bled onto no plate, strap or gilt.
  Left as they are: the commander's coat is itself a little lighter than the foot tunic (0.02 to 0.04), so
  the trapper matches the coat, not the tunic; the cavalryman's own cloth is darker than his trapper from
  behind; the larger rust studs and the piping at the plates' edges stay red; the map sheet of the crown's
  commander was shot in three runs under different light and ranks nothing by itself.

## Motions rework (2026-12-01)

Owner 2026-11-30 on the three motions left for the source file (指挥动作下马完全不动，旗面在最低点折成硬 Z 形，慢走步子短而抬膝高):
「全部修理」; after the previews: 衣服的材质错误，太油光; 挥旗帜时大臂太的过高，角度扭曲怪异不自然; approved 「动作可以，导出进游戏」
(2026-12-01). Source `cmd_rider_clips_v2.blend` (the first file kept); every step and gate is in the source folder's `README.md`.
Mesh, UVs, base colour and normal atlases, skeleton (124 bones), `MARCH` and `STANDBY` are unchanged; the two tint masks stay valid.

- **`COMMAND`**: the horse stands alive (breath, the weight carried to one hind and back, brace and surge under the sweeps, neck,
  head, ears and tail answering the banner), every hoof planted, the loop closed on 160 frames. The rider's elbow stays low: the
  staff is carried back on the shoulder and swept forward, turning in the fist through each sweep, the wrist straight. The cloth is
  re-simulated with drag across the sheet and bend and turn limits: no fold sharper than 32 degrees between links. Staff to the
  horse's head and ears: at least 414 mm. Known: at the lowest sweep (frame ~61) the staff's butt touches the holding arm's own
  forearm by 4 mm, 11 cm behind the fist.
- **`MARCH_WALK`**: a four-beat lateral walk, 32 frames, lower and longer (hoof lift ~73 mm), the rider's seat following, planted
  slide ~0.5 mm a frame. `map3d_commander_walk_stride_m` is 1.638 m (hind hooves' median planted speed 1.5359 m/s x the clip's
  1.06667 s; `MARCH` reads 2.4224 m by the same measure).
- **Material**: the body's metallic-roughness map is corrected by material (metallic 0 on cloth, leather, skin and feather, roughness
  in each material's band, steel and gilt as baked); only `commander_commander_atlas_mr.jpg` changes. The method went into the
  `materials` and `texture-workflow` skills (`.claude/skills/materials/references/pbr-map-correction.md`).
- **Review** (real windows: `review.gd` each changed clip at eight phases, before and after; the staged battle `--battle-case field
  --battle-arm archers --battle-foe foot` before and after; sheets in the session notes folder, `commander-motions-review/`).
