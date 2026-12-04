# Battle stand-off, commander on the left, and per-unit melee lanes

Date: 2026-12-03. Owner request (2026-12-03, verbatim):

> 我在游戏的战斗场景中看到军队一多起来，战斗场景显得非常杂乱,各个单位都混在一起，指挥官也莫名其妙的出现在战场中间，完全没有我想要的清晰的一个战斗流程： 敌我双方进入攻击距离后，双方首先间隔一定距离，面对面列队对峙，指挥官在各自军队左边指挥，然后过一段时间后双方向前进入中间的战场进行近距离对战。如果有其他军事单位后来参与进来，同样应当先列队对峙，再参与战斗。我需要兵人模型能够清晰的看到他们所处的战场位置，形态，位置逻辑清晰，兵人单位较为紧凑。

Owner rulings in the brainstorm: close combat stays a MIXED fight, but compact (紧凑区域混战); the stand-off is a REAL engine delay (引擎真推迟); it ends after a minimum number of days AND an attack order (最短天数+命令); the engine tracks it PER UNIT (方案 A).

## Intent

A battle must read as a sequence the player can follow at a glance: the two sides form up facing each other at a distance, stand off for a while (a window in which the player can still decide: order the attack, retreat, wait for reinforcements), then advance into the ground between and fight hand to hand. Each figure's place must say what it is doing. A unit that arrives later does the same: forms up on its side's line, stands off, then joins.

Today, with several units, the field is a salad: one scrum area per battle spans every unit and the areas of neighbouring units overlap; the commander stands ahead of his first rank in the stand-off (a share of the room between the lines, `map3d_commander_standoff_share`) and in the fight follows the mean step of his men into the crowd; and the engine fights its first round on the day of contact, so the stand-off is a flash.

## Goals

1. **Engine stand-off.** No unit takes part in a combat round (melee, ranged fire, charge, closing toward the foe) until it has stood formed on its deployment line for at least `battle_standoff_days` days. After that, the existing orders decide: the enemy attacks by its doctrine as today; the player's side attacks only when ordered (acknowledging an encounter already issues no attack). If neither side attacks, the stand-off simply continues (the existing both-hold path: food eaten, no round, no casualty, no RNG draw).
2. **Reinforcements stand off too.** A unit that joins a battle has its own clock: it walks to the free place on its side's line, is formed on the day it arrives, and joins rounds only after its own `battle_standoff_days`. It takes its side's existing attack order; the player issues nothing new for it.
3. **Commander on the left.** The mounted commander is always on his unit's LEFT (in his unit's own facing frame): in the stand-off beside the left end of his first rank, in the fight beside the left edge of his unit's melee lane. Never between the lines, never inside the fight.
4. **Compact per-unit melee lanes.** The mixed fight is kept (owner 2026-11-21: 双方兵人应该在战场上混在一起) but each unit fights in its OWN lane: as wide as that unit's front, straight ahead of it, shallower than today. Lanes of neighbouring units never overlap, so a battle of many units reads as several side-by-side mixed fights with clear borders.
5. **Readable phase.** Each unit is in exactly one of FORMING (walking to its line), STANDOFF (formed, not fighting), FIGHT (in rounds), derived from saved state, shown by the 3D view and available to any text that wants it.

## Non-goals

- No new player order or UI screen. Attack, hold and retreat are the existing battle orders and unit tasks.
- No change to the battle's arithmetic (odds, losses, morale), to formations (retired), or to the duel/impact/fall animation machinery beyond where figures are placed.
- No change to sieges' own assault timing (see "Town battles" below).
- No battle-level phase field (approach B was rejected).

## Anti-goals (a failure even if it works)

- A stand-off that the player cannot see (lines too close, too short, or skipped because units arrived "already formed").
- Figures of one unit fighting in front of another unit, or a commander drawn among the fighters.
- Any wall clock, float or unseeded draw entering the stand-off (invariant 2), or a stand-off decided by the view.
- Casualties, arrows or a charge during the stand-off.

## Constraints

- Invariants 1–4, 7 and 11 of the root `CLAUDE.md`: engine-pure, deterministic, every state move with a reason, one JSON save. Design values in `data/battle/balance.csv` and `data/screens/map3d/balance.csv`, never in scripts.
- Two round paths exist and BOTH must obey the gate: the production `BattleSystem.step_battle` → `_fight` (driven by `TickEngine.resolve_day`) and the candidate `BodyBattle` / `BodyBattleRounds` pipeline. Both read a unit's action through `BattleTaskSystem.combat_action` (directly, or via `BattleSystem.unit_action`), and `BodyBattleRounds.plan_candidate` requires the live action to equal the frozen one.
- `scripts/map3d/` never reads `Game`; it reads engine state through `Map3DContext`. Its layer files are at their shape caps (`test_map3d_shape.gd`): new view code goes in its own small files, as the duel code does.
- One small step per PR (root `CLAUDE.md`, Execution discipline). This design lands in three PRs (below).

## Approaches considered

- **A. Per-unit clock, phase derived (CHOSEN by the owner).** Each battle records the day each of its units was formed on its line; a unit's action is HOLD (with a reason) until `battle_standoff_days` have passed since that day. The phase is derived. Reinforcements get their own clock for free; the gate sits at the one place both round paths already read a unit's action; the existing both-hold path does the rest.
- **B. A battle-level phase field** (DEPLOY → STANDOFF → FIGHT). Reads plainly in a save, but reinforcements need a per-unit state anyway (two states side by side), old saves need a migration, and more transitions to keep consistent. Rejected.
- **View-only stand-off** (the 3D view stages a few seconds of stand-off while the engine fights at once). Smallest change, but the stand-off would be theatre: an order given in it could not change the battle. Rejected by the owner.

## Design

### 1. Engine: the stand-off gate (PR 1)

**Data** (`data/battle/balance.csv`):
- `battle_standoff_days` — whole days a unit stands formed on its line before it may fight. Builder's first draft: 2 (it must be long enough to be seen and to act on at normal speed; the owner tunes it).
- `battle_standoff_gap_m` — whole metres between the two sides' STAND-OFF lines, larger than `battle_group_contact_m` (owner 2026-12-03, 引擎拉开: today `battle_line_gap_m` = `battle_group_contact_m` = 100, so deployed fronts are already in contact and there is no ground between them). `BattleGroups.deployment` places units for the stand-off at this gap; first draft 300 (the builder checks it against `battle_contact_km` and the deploy step so a stand-off line is always reachable the day after contact). When a unit's stand-off has ended AND it attacks, it CLOSES from its stand-off line to contact — the owner's "双方向前进入中间的战场" is this real engine move, not a view effect. If the gap is at least `battle_group_contact_m` + `battle_charge_runup_m`, a mounted unit closing from its line earns the charge's run-up; the builder keeps that consistent with `BattleCharge` (closing is a continuous approach) rather than special-casing it.

**Round membership** (owner 2026-12-03, 不会，完全不参战). A unit still forming or standing off is OUT of the battle's rounds entirely: it neither deals nor takes losses, is not shot at, adds no power, and morale effects of the round do not reach it. A round is fought only between the units of each side that are clear of their stand-off; if one side has no such unit, there is no round that day (no RNG draw), however the other side is ordered. This is a change to the round's MEMBERSHIP, not only to an action: `apply_round` / `_plan_side` take the participating lists, `side_power` / `unit_strength` skip non-participants (today a taskless unit's power follows the side order, not its action), and `BattleRanged` targets only participants. `BattleSystem.participants(repo, state, battle, side) -> Array` is the one helper both round paths and the ranged code read.

**Saved state.** `battle["formed_day"]`: `{unit_code: absolute_day}`, written once per unit, the first day-resolution step in which that unit's anchor stands on its deployment target (`BattleGroups.deployment(...)[code]`, the same target the daily deployment step walks toward) — or is a unit the deployment leaves where it is (town-seated, captured: those are formed on the battle's first day). Written with a reason in the battle journal (`BattleReport.note` / the daily journal), never rewritten. A unit leaving the battle drops its key. `BattleMerge` keeps each unit's existing day (units are unique per battle, so a union suffices). A save from before this change: a battle with no `formed_day` key that already has `rounds > 0` treats every present unit as formed on day 0 (no running battle is frozen by the upgrade); a battle with `rounds == 0` starts recording normally.

**The gate.** `BattleTaskSystem.combat_action` (after the retreat/rout precedence, which still wins — a unit may always retreat in the stand-off) returns `{"kind": "hold", "task_id": "", "standoff": true, "reason": "Standing off: formed on day D, may fight from day D+N"}` (or `"Forming: not yet on its line"` when no `formed_day`) while `today < formed_day + battle_standoff_days`. The hold is what text and the view read; it is NOT enough on its own (builder check): the round membership above keeps stand-off units out of the round, and CLOSING must be gated separately on the production path — `deploy_day`'s `close_line` ignores the action for a unit with no task (only the candidate path, `body_battle_motion.gd`, reads `combat_action`). Both paths close a unit only when it is a participant and attacking.

**Formed on the line** (builder check: a newcomer's re-centred slot can land among friends who never move). A unit JOINING a battle that already has formed units on its side takes the free end of its side's stand-off line nearer the way it came in (not the code-sorted re-centred slot), so existing units never shift. **Admission (2026-12-04, PR #465 review):** real footprints make a battle's rows ~9.6 km wide, so a joiner's rows laid where it stands always overlapped them and `BattleGroups.refresh` declined it ("Occupied battle discs overlap"); and deployed rows widen march clearance, so a column marching in halted beyond `battle_contact_km` of every foe anchor and was never contacted. A joiner now takes its line-end target on admission (`refresh`), and a free unit within `battle_contact_km` of any row of a field battle holding its allegiance joins it (`BattleSystem._reinforce`). No balance value changed. A unit is formed the first day its anchor stands on its target, OR the first day its guarded deployment step is blocked for a whole day (formed where it stopped, the reason naming the block), so it can never stay "Forming" for good. `formed_day` is written by its own check at the end of each day's battle phase, not inside `deploy_day` (which skips every unit while a round is pending or a unit withdraws).

**Which attack counts** (designer's call). The attack a side already carries — the doctrine's at contact, the player's received advance plan or saved `battle_plan` when it marched into a standing enemy, a delivered unit task — is held through the stand-off and fights when the stand-off ends. The stand-off is the window to CHANGE it (hold, retreat); no fresh order is needed.

**What still happens in the stand-off:** the daily deployment step (walking to the line), meals, couriers, orders, retreat, joining, sight. Not: rounds, losses, morale loss from combat, firing, closing, charging.

**Ending.** The stand-off ends per unit by the clock; whether it then fights is the existing order: the enemy's doctrine attack (`EnemyAi.engages` at contact) is held, not lost, and takes effect the first day its units are clear; the player's side fights once the player has ordered attack (side order or unit task). A side holding forever leaves the battle in a stand-off forever, as two holding sides do today.

**Town battles.** A town battle (garrison vs. assault, `SiegeSystem`) already has its own build-up (deployment, assault flag); the gate applies to FIELD battles only (`battle` without a town). Builder's call, flagged for the owner in the PR body.

**Tests** (GUT, data from `SuiteData`): a hand-built field battle — (a) no round, no RNG draw, no casualty on days before `formed_day + N` with both sides ordered to attack; the first round on exactly that day, after the units close from `battle_standoff_gap_m` to contact; (b) a unit joining on day 5 stands off to day 5+N at its side's line end while the rest fight, takes no loss, deals none, is not shot at, and adds no power until then; (b2) one side clear and attacking, the other's only unit still standing off: no round, no draw; (c) retreat in the stand-off works; (d) JSON round-trip keeps `formed_day`; (e) an old-save battle with `rounds > 0` and no `formed_day` keeps fighting; (f) the candidate path freezes the stand-off hold and plans no round.

### 2. View: commander on the left + phase (PR 2)

- Expose the phase to the view: `BattlePresentation.unit_phase(repo, state, battle, code) -> "forming"|"standoff"|"fight"` (pure, engine side; `fight` = not standing off AND the battle has had a round with this unit in it — the builder settles the exact test from the round journal). The 3D layer reads it through `Map3DContext`, replacing its `rounds > 0` tests for the commander and the stand-off block.
- **Commander, stand-off and forming:** always `first_rank_left_of` (beside the left end of his first rank, `map3d_commander_rear_gap` clear of the file, level with the front line, facing the enemy). The "ahead of the first rank by a share of the room" rule (`standoff_lead`, `map3d_commander_standoff_share`) is removed with its balance key.
- **Commander, fight:** beside the LEFT edge of his unit's melee lane (section 3), outside it by `map3d_commander_rear_gap` of his lengths plus half his width, level with the lane's rear edge, facing the enemy. This keeps the 2026-12-01 ruling (a line gone into the fight takes him with it) without his following the men's mean step into the crowd: he follows the LANE, which moves only when the unit's saved points move.
- His rides between places (walk / gallop, `Map3DCommanderWay`) are unchanged.
- Visual review (`visual-review` skill) of a field battle of 3+ units a side in all three phases.

### 3. View: per-unit melee lanes (PR 3)

- `Map3DScrum.area` is built per UNIT PAIRING instead of per battle: each unit's lane spans its own front (its drawn stands' extent across its facing, plus a margin `map3d_melee_lane_margin_h`) and runs `map3d_melee_depth_h` deep straight ahead of its first rank toward the enemy. Two opposed units whose lanes face each other share the overlap of their two lanes (the mixed fight between them happens there); a unit with no opposite unit in front of it fights in its lane against the nearest foe whose lane overlaps it.
- Lanes of units on the same side never overlap: where two neighbours' lanes would, each is clipped at the midpoint between them.
- A figure's hashed point (`Map3DScrum.target`) is drawn inside its OWN unit's lane (its side's half), pairs form within the lane, and `separate` / `inside` hold a pair inside the lane, not the battle's area.
- `map3d_melee_depth_h` is retuned shallower (builder's first draft 2, from 3) and `map3d_melee_space_h` tighter as far as the duel spacing allows, so units read compact; final values by the real-window review.
- Archers, artillery and the king are never in a lane (as today: no `duel` clips).
- A unit in the rounds whose lane meets no foe's lane (offset or unequal lines; designer's call): its lane turns toward the nearest foe lane and runs until it overlaps it, so every unit that takes losses in the engine is seen fighting. A unit standing off (engine) has no lane and stands on its line.
- Visual review of the same 3+-unit battle, plus a late reinforcement joining.

## Left to the builder

- The exact day-resolution substep that writes `formed_day` (the end of the daily deployment step is the natural one), and the precise "on its line" test (exact target, or within one deploy pitch).
- Where the stand-off reason is shown to the player (the battle report line it produces is enough for PR 1).
- How the view's lane geometry is computed from the pieces' drawn stands (the duel guide's `stand_xz` is the existing source).
- First-draft numbers; the owner tunes them.

## Owner calls made by the designer (check these)

1. `battle_standoff_days` first draft = 2.
2. Town battles are exempt from the stand-off (sieges keep their own build-up).
3. In the fight the commander stands at the left edge of his unit's lane, level with its rear edge.
4. Archers do not shoot during the stand-off (the stand-off has no casualties at all).
5. A reinforcement takes its side's existing attack order once its own stand-off ends, and takes the free END of its side's line nearer the way it came.
6. The attack a side carries from contact (doctrine, advance plan, saved battle plan, unit task) fights when the stand-off ends; no fresh order is needed.
7. A unit blocked from its line for a whole day is formed where it stopped.
8. A fighting unit whose lane meets no foe's lane turns its lane toward the nearest fight.
9. `battle_standoff_gap_m` first draft 300.

Owner answers in review (2026-12-03): the stand-off gap is real in the engine (引擎拉开); a unit standing off is out of the rounds entirely (不会，完全不参战).

## PR order

1. Engine stand-off gate (`prd_step`: the battle system; `wired`: yes — it changes every field battle).
2. Phase to the view + commander on the left.
3. Per-unit melee lanes.

Each PR: its own targeted GUT categories, the engine one with hand-computed day counts; PRs 2 and 3 through `visual-review`.

## Owner rulings of 2026-12-05 (after playing the build)

Verbatim, items 5 and 6 of that day's debug list:

> 5. 对峙时间太长了，请缩短
>
> 6. 对峙距离请在拉远一点，空出足够的战场空间，战斗开始后快速行进到战场双方战斗，不要擅自把战场扩大！混战战场就是双方对峙的中间那一块。双方的指挥官各占一角设置一个矩形，战斗场景如图所示。

The sketch: `2026-12-05-battlefield-sketch.png` beside this file. Two armies as two parallel lines (each two ranks) far apart; the ground between them is the battlefield (战场); both sides advance straight into its middle and meet there; one commander stands outside the top-left corner behind the left army, the other outside the bottom-right corner behind the right army — each at his own army's left rear, so the two sit on opposite corners of the rectangle whose long sides are the two stand-off lines.

These override the earlier rulings where they conflict: the fight no longer grows along the front when short of room (2026-11-29), and the commander no longer stands level with his first rank (§2 above).

### Step A — a shorter, wider stand-off (data)

- `battle_standoff_days` 2 → 1.
- `battle_standoff_gap_m` 400 → 3000. The number is derived, not guessed (the arithmetic is the CSV row's note). Measured in a real window with the infantry block (`snapshot_screen --battle-case field` prints each line's drawn stands): one world metre is 20 engine metres and a foot figure stands 44 world m high; the figures are drawn closed in on their unit's place (the ordinary block's pitch), so the drawn first ranks stand `gap / 20 + 92.6` world m apart — 112.6 m, 2.6 figure heights, at 400 (212.7 m at 2400). The fight of two full blocks (20 figures a figure height apart) across one block's lane (4.44 heights with a height of margin each side) needs 4.5 heights of depth; with half a height clear before each line the lines must stand 5.5 heights (242 world m) apart, which is a gap of 2988, rounded to 3000.
- Checked against the engine: a line stands 3399 m from the battle's place, inside one `battle_deploy_step_m` of where contact puts a unit, so forming still takes one step; the gap exceeds `battle_group_contact_m` + `battle_charge_runup_m`; it is wider than `battle_ranged_reach_m`, so an attacking ranged unit steps in to bow range from its line (`BattleGroups.standoff_back`, unchanged) and a holding one answers once the foe is in reach.
- Not done here (a proposal): counting the stand-off in the day's `battle_substeps` would allow less than a day. It needs `formed_day` to become a (day, substep) pair in the save and the round gate to read it; 1 whole day ships first.

### Step B — both sides advance into the middle, the fight stays in the rectangle

Found first (real window, the staged foot-against-foot field battle): the engine closed only the ATTACKER, all the way to the holder's line, so the fight stood on the holder's line, not in the middle; and `Map3DScrum.lanes` gave 13 figures a zone 1.5 figure heights deep and 8.7 long against units 1.2 to 1.8 heights wide — the "enlarged battlefield".

**Engine** (`BattleGroups.meeting`, `_deploy_steps`): once both sides have a unit in the round and a melee one of them attacks — and from then on, once a round has been fought — every unit of BOTH sides that is clear of its stand-off steps (`battle_standoff_gap_m` − `battle_group_contact_m`) / 2 forward of its line: exactly where a battle with no stand-off deploys, fronts in contact about the battle's place. They step first, both sides, inside the day's one `battle_deploy_step_m`, so the fight is joined the day the stand-off ends; an attacker then closes the last staggered metres with what is left of its step. Not stepping up: ranged units (their own distance), reserves, a unit under any task but an attacking advance, seated or captured units, a unit still standing off, and a mounted attacker (it charges from its line); an attacker closes on to one of these where it stands. Nothing new is saved: the line places are the existing `line_slot_m`, and `BattleGroups.line_offset_m` tells the view where a unit's line lies from where it stands now. The candidate body path (`BodyBattleMotion`, not live) is untouched.

**View** (`Map3DScrum.lanes`, `Map3DDuelScrum`): a pairing's zone is centred in the open ground between the two units' stand-off LINES (each figure's stand moved back by its piece's `line_back`), not between the units as they now stand. A zone short of room grows DEEPER, never longer, up to that ground less `map3d_melee_line_clear_h` before each line, and nothing is pushed along the front; a sliver of overlap between two units that only half face each other widens to the narrower unit's front, inside the two units' own lanes. A figure's first walk into the fight covers the ground at `map3d_melee_charge_pace` times its MARCH's own pace (its clip plays that much faster, feet on the ground).

**Values by the real-window review** (2560x1600, independent critic over the brackets): the gap of 5.5 heights "about right and at the upper limit"; `map3d_melee_lane_margin_h` 0.5 / 1 / 1.5 — 0.5 a column deeper than wide, 1.5 the best band but over twice the standing front, **1** taken (the owner's 不要擅自把战场扩大 outranks the shallower band); `map3d_melee_line_clear_h` **1** (at 0.5 the rear men fought beside their own line and commander); `map3d_melee_charge_pace` 1 / 1.6 / 2.2 — 1 a march, 2.2 a charge, **1.8** taken so riders, whose MARCH is a gallop, are not played past twice it. Staged result: lines 242.7 m (5.4 heights) apart; both units step to 97.7 m; 12 figures fight in a zone 143 m along the front by 153 m deep in the middle.

**Left open:** the archers' SPRINT clip is not used for the charge (only MARCH has a measured `stride_m`; a faster clip without one would slide); where the middle is blocked (a river between the lines) nobody steps up and the rounds are fought from the lines, as a blocked closing always was; a small unit's line is short (3 files), so its fight is nearly as deep as wide — a longer, thinner deployment is an engine layout question, not taken here.

### Step C — commanders on opposite corners

Each mounted commander stands clear outside the LEFT-REAR corner of his own unit's block as it stands on its stand-off line — outside the left file by `map3d_commander_rear_gap` of his lengths, behind the rear rank by `map3d_commander_corner_back` — forming, standing off and fighting alike (`Map3DCommanderRider._place`). When the engine steps his unit up to the middle, his corner stays the line's (`Map3DDuelScrum.line_back`), so the two commanders keep opposite corners of the rectangle whose long sides are the two stand-off lines; he no longer rides anywhere when the fight begins, and plays COMMAND where he stood. This replaces §2's two places (level with the first rank in the stand-off, beside the melee lane in the fight); `first_rank_left_of`, `lane_left_rear` and the `melee_areas` hang are removed.

Reading taken (a default the owner can overturn): "his own army's left rear" is each UNIT's, as the 2026-12-03 ruling put each commander on his own unit's left; with one unit a side that is exactly the sketch's two corners, and with several units a side each commander stands behind his own unit's left end, never between the lines.
