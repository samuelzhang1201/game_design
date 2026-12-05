# The day's end across frames

Status: DESIGN ONLY (2026-12-05). Nothing here is built. Written by the session that profiled the
owner's report "玩游戏到第三十天混战一多怎么卡死了？root cause是啥" and cut the day's cost in
PRs #472, #473, #475, #476, #477, #479, #481; this is what is left of the stall.

## 1. What is left, measured

Scene for every number: seed 1, played to day 20, 20 crown land units each stood 1 km from a foe
(8-10 battles holding 31-43 units once reinforcements join), DEV MODE, clock 4x, M5 Pro.

| `TickEngine.resolve_day`, headless, ms a day | quiet | hosts marching | 8-10 battles |
|---|---|---|---|
| main 8a5d1904 (before the cuts) | 105-125 | 460-605 | 4200-12000 |
| with #472-#481 | ~200 | 230-345 | 700-2500 |

In the real window the whole of that is ONE frame at the day boundary (`Game.advance_day` =
`resolve_day` + under 5%): 0.85-2.8 s with the cuts, 4.1-10.3 s before. At 4x a day lasts 2 s.
Godot clamps a frame's delta to 8 physics ticks (133 ms), so the clock never banks the lost time
and never spirals; the game simply stands still for that frame.

More cuts will not reach a frame budget: a day with ten battles is ten tactical substeps of
marching, contact scans and rounds, 70-250 ms each in GDScript. The work has to be spread.

## 2. What already exists

`GameState.day_resolution` is a saved, resumable transaction (`DayResolution`): `phase_cursor` over
15 phases, `substep_index` over `battle_substeps` (10), `battle_index` inside a substep,
`processed_battle_ids`, the day's journal. `resolve_day` already returns before the day is done
(`status: "blocked"` on an encounter notice or a battle event), is called again, and finishes the
same day exactly once; a save taken while blocked loads and resumes at the cursor.
`GameRoot._process` already calls `Game.advance_day` again every frame while
`day_resolution` is not empty, and does not add clock time meanwhile.

So yielding is a second reason to return early, not a new mechanism.

## 3. Design

### 3.1 Engine (pure, no wall clock)

`TickEngine.resolve_day(state, close_month := false, units := 0)`.

- `units == 0`: today's behaviour, the whole day (every tool, test and `advance()` keeps this).
- `units > 0`: the call does at most that many UNITS of work, then returns
  `{"status": "yielded", "journal": ...}` with the cursor where it stopped. A unit is:
  one non-tactical phase; inside `FIXED_TACTICAL_SUBSTEPS`, (a) one substep's march + reconcile +
  king + host arrival + contact scan (`battle_step` "" → "contacted"), or (b) ONE battle's
  `step_battle` (`battle_index` already says which is next).
- The count is of units, never of milliseconds: the engine reads no clock, and the sequence of
  state changes is the one the whole-day call makes. Identical save + identical inputs ⇒ identical
  state whatever `units` each call passes (test: the same campaign resolved with 0, 1, 3 and 7
  units a call, `to_dict()` equal after every day, the RNG position included).
- No new saved field: a yield leaves exactly the transaction a block leaves, with an empty
  `pending_decision`. An old build loading such a save simply finishes the day in one call.

A day is then 14 + 10 + (rounds fought, ≤ battles) units: ~35 frames with ten battles, each
under ~100-250 ms on today's numbers, most under 30 ms.

### 3.2 Game (the only caller that yields)

- `Game.advance_day(units := 0)` passes `units` through. On `"yielded"` it returns
  `{"status": "yielded"}` and does NOTHING else: no `state_changed`, no `_sync_battle_decision`,
  no `day_progress` reset, no news. `Game.day_resolving` (not saved) is true from the first yield
  until the day completes or blocks.
- **Nothing else may see or change a half-resolved day.** Every entry point that reads the state
  for the player or mutates it first finishes the day in flight with a whole-day call:
  `try_execute`, `save_campaign`, `resolve_battle_decision`, `next_tick`, `set_clock_speed(0)`
  (pause), the WAR ROOM / LEDGER / LAWS opening (`hold_clock`), the pause menu. One private
  `_finish_day()` at the top of each. The player's order then lands on a whole day, as today, so
  a replay keyed by day stays valid, and no save is ever written mid-yield (a save while BLOCKED
  stays what it is today).
- `Game.advance_day()` with no argument (tools: `battle_stage`, `bench`, `snapshot_screen`,
  `sim_invasion`; tests) keeps resolving the whole day.

### 3.3 GameRoot (the clock)

- The clock loop passes `units := int(bal("time_day_units_per_frame"))` (new key in
  `data/screens/ui/balance.csv`, default 1; 0 restores today's one-frame day — the kill switch).
- On `"yielded"`: `break` out of the day loop for this frame; leave `_clock_acc` alone.
- `Game.day_progress` while `Game.day_resolving`: held at 1.0 (the day that is ending), not 0.0 as
  for a blocked day — see 3.4. When the day completes it returns to `_clock_acc / per_day`.
- Day-end news, milestones and reports stay where they are: they run on `"complete"` only.

### 3.4 The map must not draw the half-resolved day

While units yield, `x_m` / `y_m`, battle rows and the roster change substep by substep. Read live:

- `Map3DLayerUnits._roster_key()` hashes regiments, foes and battles every frame and calls
  `refresh()` on any change; `_day_of(code)` keys each piece's day plan on its whole entry and
  re-plans with `CourierSystem.day_ahead_of` on a COPY of the state — on a half-resolved state
  that copy carries an open transaction and plans the wrong day, ~35 times per piece per day.
- With `day_progress` 0 the pieces would also jump back to the start of the day just walked.

Rule: **while `Game.day_resolving`, the map holds the day it was showing.** Pieces stay on their
plan at share 1.0 (where the day ends, which is where the resolved day puts them); no roster
refresh, no re-plan, no courier re-ride, no supply re-read; animation, camera, picking, sound and
the duels' own clock run on. On completion one ordinary refresh runs, plans start from the drawn
point (`_shown_xz`), and nothing jumps.

Where it goes: `Map3DContext.holding_day()` (a Callable set by `map3d_view.gd`, the one bridge to
`Game`), read at the top of `Map3DLayerUnits.step` (skip the roster key and `_day_of`'s re-key),
`Map3DLayerCouriers.step`, `Map3DSupplyLines.step`, `Map3DKing.step`.

**This needs the owner's ruling in the editing session**: `map3d_context.gd` and
`map3d_layer_units.gd` are pinned sources (`Map3DRoyalCarrierSource._SOURCES`). A version that
touches no pinned file is possible — `Map3DView._process` skipping `_units.step`, `_couriers.step`,
`_supply.step` and `_king.step` while holding — but it also freezes the figures' lag springs,
turns and the duel driver for those frames, so marching figures step in place for ~0.5 s at 4x;
it is the fallback, not the design.

What a battle shows meanwhile: the saved rows change over several frames instead of one; the
battle walk (`Map3DBattleGroups.eased`) already eases every figure to a moved row, so a held map
is not needed for correctness there, only for the roster/plan cost above.

### 3.5 HUD and screens

The top bar's date is `state.day`, which turns in the CALENDAR phase (the second-last unit): no
change. Cards and panels refresh on `state_changed`, which fires once, on completion, as today.
A panel open over a running clock (the battle panel) keeps its last snapshot for ≤ 35 frames.

## 4. Tests (before any UI work)

1. Engine: unit-sliced days equal whole days (`to_dict()` and RNG) over 40 days of the invasion
   with every decision acknowledged, for `units` in {1, 3, 7}; a yielded day resumed after a JSON
   round trip equals the unbroken one; `units` larger than the day's work returns `complete`.
2. Engine: a yield never returns with `pending_decision` set; a block inside a yielded day returns
   `blocked`, and after the acknowledgement the next call yields again.
3. Game: every entry point of 3.2 called mid-yield leaves `day_resolution` empty or blocked before
   it acts (table-driven); `state_changed` fires once per day; a save requested mid-yield holds a
   whole day.
4. GameRoot: with `time_day_units_per_frame` 1 a day of the staged scene takes N frames and the
   news lines come out once, in the old order; with 0 the frame count is 1.
5. Map (after the ruling): pieces' drawn XZ over a day boundary of the staged scene never moves
   backwards along their route (real window, `tools/snapshot_screen.gd --resolution`), and the
   roster refresh count per day is 1.

## 5. Real-window check owed

`visual-review` on the day boundary at 1x and 4x in the staged scene and in a quiet march:
(a) no piece steps back or pops at the boundary; (b) the sun and compass do not stutter;
(c) the worst frame of a day against the tier's `bench_budget_ms`, before/after in one table.

## 6. Rulings wanted

1. The pinned-source edit of 3.4 (two files, one read of a new context Callable each), or the
   no-pinned-file fallback.
2. `time_day_units_per_frame` default 1 (smoothest, a day's end spread over ~35 frames) or 2-3
   (a shorter spread, bigger hitches).
3. Whether a player order issued while a day yields should wait for the day (3.2, proposed) or be
   refused with a word in the news bar.

## 7. Also found, also pinned

- The log line `Lambda capture at index 0 was freed. Passed "null" instead.` (14 in a 70 s run)
  is `Map3DClipChain._guard`'s rest timer: its `timeout` lambda captures the figure's
  `AnimationPlayer`, and a figure freed before the timer fires (a fallen man, a rebuilt piece)
  makes the engine log the freed capture before `_on()` returns false. Harmless, noisy. Fix:
  capture `anim.get_instance_id()` and resolve it with `instance_from_id` inside the lambda.
  `map3d_clip_chain.gd` is a pinned source: owner's ruling needed.
- Between day boundaries, with 180-260 battle figures: `Map3DLayerUnits.step`'s per-piece loop
  18-39 ms and `_roster_key()` 1-2.3 ms a frame (both in the pinned `map3d_layer_units.gd`); the
  duel driver 22-25 ms, of which `Map3DScrum.separate` was 10-13 ms (cut in #482).
