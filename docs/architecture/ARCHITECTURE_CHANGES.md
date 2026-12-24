# Architecture changes

The running log of structural changes: what each step **removed**, what it **moved** and
**where to**, and what a branch in progress must do to catch up. Read it before changing
structure. The rules those steps set are stated in `CLAUDE.md` and the architecture
documents (`KERNEL_INTERFACE.md`, `KERNEL_INTERNALS.md`, `MAP3D.md`); this log keeps why
they changed and the old → new names.

Each section is one structural step, in the order it landed, with its issue. A section
goes once every open branch already carries its step; git keeps it
(`git log -p -- docs/architecture/ARCHITECTURE_CHANGES.md`). The cleanup that started on
2026-12-03, up to the GameShell split of 2026-12-19, was removed this way.

## The 3D map starts every clip through `Map3DAnimator`

**Date:** 2026-12-19. Issue #740 (part 1 of #739).

The map's figures were put into clips in about twenty places across thirteen scripts,
each with its own `AnimationPlayer.play` / `seek` / `stop`. What a figure does is now
started in one static class, `Map3DAnimator` (`scripts/map3d/`, layer 2), so #739's
situation table has one seam to drive:

| Before | After |
|---|---|
| `Map3DUnits.clip_named(anim, action)` | `Map3DAnimator.clip_named(anim, action)` |
| `Map3DUnitRig.play(anims, action, blend_s, code, chain)` | `Map3DAnimator.act(...)`, same arguments; `Map3DUnitRig.play_piece` calls it |
| `anim.play(clip, blend)` | `Map3DAnimator.play(anim, clip, blend)` |
| `anim.play(clip, blend)` then `anim.seek(t, true)` | `Map3DAnimator.play_at(anim, clip, blend, t)` |
| `anim.play(clip, blend)` then `anim.seek(share * length, true)` | `Map3DAnimator.play_from(anim, clip, blend, share)` |
| `Map3DPivotProvider.seek`'s play, seek and stop | `Map3DAnimator.pose(anim, clip, time_s)` |

Callers still decide when a figure changes clip; blends, seeks and fallbacks are
unchanged, so nothing plays differently. A figure's pace (`speed_scale`) stays with the
clock and the gait. `tests/map3d/test_map3d_animator.gd` scans `scripts/map3d/` and fails
on a player's `play`, `seek` or `stop` anywhere but the animator. The war room's figures
(`scripts/war_room/`) are not in this move. The rewrite was made by a script attached
to #740.

### Breaking changes for anyone with work in progress

- `Map3DUnits.clip_named` is `Map3DAnimator.clip_named`; `Map3DUnitRig.play` is
  `Map3DAnimator.act`.
- A new `anim.play(...)` in `scripts/map3d/` fails the guard: call `Map3DAnimator`.

## The 3D map's figures pick their clip from `map3d_animation.csv`

**Date:** 2026-12-19. Issue #741 (part 2 of #739).

Which clip a regiment's figures played was decided in code in several places:
`Map3DUnitRig.action_for` (MARCH, then the stance's `stand_clip`, then GARRISON or STANDBY),
`Map3DBattleSignals.action_for`'s whitelist of battle actions, the battle groups' and the
duel's step-or-halt, the volleys' loose-or-aim, and the struck and fallen figures' clip
kinds, each with its blend written in code. Now:

- **Situations.** `Map3DSituations` (layer 2) lists every situation code and holds the
  resolvers: `regiment` (walking, the battle projection's action, the stance, the
  order), `figure` (a battle figure stepping or halted), `volley`; a struck or fallen
  figure is in `arrow_struck` or `fallen`.
- **The table.** `data/screens/map3d/map3d_animation.csv` (situation, arm, action,
  priority, blend_s), read once into `DataRepository.map3d_animation`.
  `Map3DAnimator.pick(rows, situations, arm)` takes the row of highest priority, the arm's
  own before `all`; `row_of` reads one situation's.
- **The guard.** `tests/map3d/test_map3d_animation_table.gd`: every required situation
  has an `all` row, every row is a situation a resolver emits, and every action is a clip
  a model carries or a clip kind its art lists.

Rows reproduce the old choices and blends exactly. `battle_stances.csv` loses
`stand_clip`: Hold's DEFEND is the `stance_hold` row. The duel's strikes, replies and
their timing stay with its schedule (`Map3DDuel`). Who strikes and whether a blow is
blocked are schedule logic, the `hit` share is already in `balance.csv`, and each clip's
contact timing is tied to its kind. The king, the couriers, the commander rider, the
rally and the turn are #742.

### Breaking changes for anyone with work in progress

- `Map3DUnitRig.action_for` is gone: `Map3DAnimator.pick(repo.map3d_animation,
  Map3DSituations.regiment(...))`.
- `Map3DBattleSignals.action_for(code, fallback)` is `action_of(code)`: the projection's
  raw action, "" outside a battle.
- `battle_stances.csv` has no `stand_clip` column, and `repo.battle_stances[...]` no
  `stand_clip` key.
- `Map3DBattleGroups.pace_walk` takes the rows first; `Map3DDuelDriver.fall` and the
  volleys read `tune["rows"]` (`tune_of` puts them there). A hand-built tune passes
  `"rows": repo.map3d_animation`.

## The rest of the 3D map's figures pick their clip from the table

**Date:** 2026-12-19. Issue #742 (part 3 of #739).

The figures #741 left out now read `map3d_animation.csv` as well. Each one below gets
situations in `Map3DSituations` and rows in the table:

| Figure | Situations | Was |
|---|---|---|
| the king (`Map3DKing`) | `king_riding`, `king_commanding`, `king_observing`, `king_standing` (`Map3DSituations.king`) | `Map3DKing.action_for`, its `blend_s` export |
| a courier (`Map3DLayerCouriers`) | `courier_galloping`, `courier_waiting` (`Map3DSituations.courier`) | `Map3DLayerCouriers.action_for`, `GALLOP` / `IDLE`, the units layer's blend |
| a mounted commander (`Map3DCommanderRider`) | `commander_gallop`, `commander_walk`, `commander_fighting`, `commander_standing` (`Map3DSituations.commander`) | `Map3DCommanderRider.clip_for`, `WALK`, the units layer's blend |
| a rallying man, a beaten unit leaving | `rally_closing`, `leaving_field` | `"MARCH"` and 0.15 in `Map3DRally` |
| a battle figure's turn ending | `turn_walking_off`, `turn_settled` (`Map3DSituations.turn_end`) | `Map3DUnitTurn._release`'s MARCH / GARRISON, its blend from `map3d_battle_pivot_blend_s` |
| a ghost piece, a battle's herald and standard-bearer | `ghost_standing`, `signal_herald`, `signal_standard` | `STANDBY`, `"IDLE"` / `"GARRISON"` in code |
| a duellist's guard, a chain's guard, a figure let go | `duel_guard`, `chain_guard`, `figure_released` | `"GARRISON"` with 0.15, 0.25 or 0.2 in `Map3DDuelDriver`, `Map3DClipChain` and `Map3DVolleys` |

Rows reproduce the old choices and blends. `map3d_battle_pivot_blend_s` stays: it times
the bone ease into a turn, which is a pose and not a clip. Settling out of the turn is the
`turn_settled` row. The guard test now looks for each action among every figure the map
draws (`scenes/models/units`, `characters`, `signals`), not only the army's models.

Three things still name a clip in code, and stay. A duel's strike and reply (#741). A
chain's strike blend, because its clips are the art's list and their timing is the
chain's. A clip read to measure something, not to choose it: a MARCH's length for a
stride, the pose solvers' sampled clips, or an "is it marching" check.

### Breaking changes for anyone with work in progress

- `Map3DKing.action_for(moving)` is `row_for(moving)` (a row), and its `blend_s` export is
  gone.
- `Map3DLayerUnits.blend_s` (the export) is gone: every piece plays at its row's blend.
- `Map3DLayerCouriers.action_for`, `GALLOP` and `IDLE` are gone: `Map3DSituations.courier`.
- `Map3DCommanderRider.clip_for` and `WALK` are gone: `Map3DSituations.commander`. Its
  `_gait` and `_clip_s` take situation codes.
- `Map3DClipChain.start(anim, action, chain, code, index, blend_s)` takes the chain
  dictionary, which carries its `guard` row. `Map3DVolleys._hand_back` takes the rows.
- `Map3DUnitTurn._release` takes the rows in place of a blend.

## Drawn text goes through `DrawText`, and the language guard reads it

**Date:** 2026-12-19. Issue #729 (part of #596).

The language guard (`test_marked_language`) could read a control's text and a 3D label,
but not text a view draws itself. 54 calls in 21 scripts drew it directly
(`draw_string`, `draw_string_outline`, `draw_char`, a font's own `draw_string`). Each
now calls `DrawText` (`scripts/common/draw/draw_text.gd`, layer 1), whose functions take
the canvas item (or the font and its RID) and then the engine call's own arguments.
While a test sets `DrawText.listening`, the strings drawn are kept in `DrawText.heard`.
Lettering laid out glyph by glyph (`MapLettering.draw_tracked`, the war room's river
names) passes its whole word to `DrawText.note`. The two static vars are listed as
instruments in `test_static_state`.

`tests/ui/test_drawn_text.gd` refuses a direct draw of text under `scripts/`. The guard
now also opens an event in the audience window, a man's record, the missive board over
the war room and a battle's encounter and panel. It reads the strings drawn there, and
treats the story's prose as its own documents'. It found no new offence.

### Breaking changes for anyone with work in progress

- A view that draws text calls `DrawText.line` / `halo` / `glyph` / `glyph_halo` /
  `on_item` / `halo_on_item` in place of the engine's draw (the arguments after the
  canvas item are unchanged); a direct call fails `test_drawn_text`.

## Credit and diplomacy — `CrownLoans`, `ForeignCourts`, `RealmCards`

**Date:** 2026-12-20. Issue #691, stage 3 (`docs/design/ECONOMY_SYSTEM.md` §6, §7, §8 step 5).

| Before | After |
|---|---|
| the crown had no way to borrow | `CrownLoans` (`scripts/kernel/crown_loans.gd`, new) alone writes `GameState.loans` and `loan_next_id`: `LOAN_BORROW` from a house, the guilds or a foreign realm, answered at once; `LOAN_REPAY`; at the month's end, before the ministers' salaries, the lender's letters, payment or default, the security taken or a town's revenue (its whole month of tax, security kind code `tariff`) paid down, and the chaplain's frown at debt |
| a foreign realm's stance was the pack's, read by `Intel.stance_of(repo, kingdom)` | `ForeignCourts` (`scripts/kernel/foreign_courts.gd`, new) alone writes `GameState.realms`: each realm's standing and the band it shows (`data/realm/standing_bands.csv`, new), the lock after its host crosses (`step_day`, in `DAILY_ECONOMY`), trade drift, gifts (`REALM_GIFT`), tribute (`TRIBUTE_SET`, paid after the men's pay), plots and the treasury's refill (`settle_month`); `Intel.stance_of(repo, state, kingdom)` reads the band |
| tolls on a route were the same whoever bought | `MarketSystem.routes` scales a route's toll by the buyer realm's band (`ForeignCourts.toll_permille`) |
| every enemy host crossed on its `appear_day` | `EnemyAi` asks `ForeignCourts.keeps_home`: a host whose `raid_hosts.csv` `stays_if_flag` is set, or a reserve whose realm has had three months of full tribute, stays assembled for good, its columns at its assembly point; its mind records `kept_home` |
| the houses gave dues only | `HouseContract.ask_aid` (`AID_ASK`): the aid by custom, once a reign per occasion (`GameState.aids_asked`), or outside custom at a cost in memory |
| a kingdom had no page | `RealmCards` (`scripts/kernel/realm_cards.gd`, new): a foreign realm's page (standing and its orders) and the crown's own credit page, opened from a province card's `stance` field (`MapDetailPanel.show_realm`); the house page shows what the crown owes it with [Borrow] and [Repay] |

`SAVE_VERSION` stays: a save without `loans` or `aids_asked` owes nothing and has asked nothing; a save without `realms` is seeded from the pack's stances on load (`ForeignCourts.ensure`, from `Kernel`); a raider host already in the realm sets its realm's lock on the next day stepped (`ForeignCourts.step_day`).

### Breaking changes for anyone with work in progress

- `Intel.stance_of` takes the state: `Intel.stance_of(repo, state, kingdom)`. With `null` it answers the pack's stance.
- `MarketSystem.routes`' `toll` reads the buyer realm's band: none from an Enemy, so the foray ends the raider's tolls.
- `EnemyAi` reads `ForeignCourts.keeps_home` on a host's day; `EnemyAi.row_of` (was `_row_of`) and `MapCards.signed` (was `__signed`) are public.
- Bands Rival and Friendly are new stances: `Forage` counts their land as grey.

## `Map3DView`'s methods are no longer pinned

**Date:** 2026-12-20. Issue #770 (step 0 of the 3D map's structural cleanup).

`tests/map3d/test_map3d_api.gd` pinned every name and argument count of `Map3DView`
that the screens, tools and tests used, and required that a name moved into a layer
leave a forwarder of the same shape on the view. That rule is the opposite of the split
rule in #595 (no forwarders; every caller is rewritten in the same PR), and it is why the
view grew to 123 methods and 16 constant aliases. The method table and its test are
removed; the test keeps the view's seven signals and its entry points' behaviour on a
bare fixture world. A moved name is now found by the compiler at its typed callers;
the few untyped ones (the order menus' string calls) are replaced with typed access in
step 1.

### Breaking changes for anyone with work in progress

None: nothing is removed from the view in this step.

## The 3D map is one display module; `Map3DView` stops being a hub

**Date:** 2026-12-20. Issue #770 (step 1).

`Map3DView` forwarded about a hundred one-line methods to its parts. The parts
(Input, Picker, Selection, RouteEdit, the HUD pieces, the supply lines) held the
view and called back through it to reach one another, so any part could reach and
change any other and nothing showed who depended on whom. The order menus drove
both map views with `call` / `set` / `has_method` by name. The rule that replaces
this is `docs/architecture/MAP3D.md`; `tests/map3d/test_map3d_structure.gd`
guards it.

- **Owners.** `Map3DSelection` owns the selection, the drag box and what glows,
  and takes the clicks that change them; it has its own signals, which the view
  relays. `Map3DAim` (new) owns the order being aimed and the supply pick, one
  per map view. `Map3DDisplayMode` (new) owns whether the regiments show, symbols
  or figures, and the ground's theme. DEV MODE stays `Map3DContext.dev`.
- **Wiring.** Each part gets the owners it reads at `bind`; no part holds the
  view. The HUD's pieces read theirs through `Map3DHudSources`. `Map3DHud` has
  typed getters for its pieces; `Map3DHudArmies.unit_rects()` answers the
  regiments' click boxes and `stack_toggled` says a stack opened or shut.
- **The two views.** `Map3DOrderView` (new) is the base of `Map3DView` and
  `WarRoomView`: the shared signals, `aim`, and the methods the order menus call.
- **The view** keeps its signals, loading, `_process` and the screens' commands
  (listed in `MAP3D.md`); its parts are private.

### Breaking changes for anyone with work in progress

| Was | Now |
|---|---|
| `Map3DView.PRIORITY_*`, `SELECTED_RING_ALWAYS_M`, `CLICK_SLOP`, `TOOLTIP_OFFSET`, `FIELD_MAP_M_PER_TEXEL` | `Map3DPriority.*`, `Map3DLayerSettlements.`, `Map3DInput.`, `Map3DPicker.`, `Map3DLayerThemes.` |
| `view.aiming`, `aim_code`, `aim_dest`, `aim_waypoints`, `aim_group`, `supply_pick`, `supply_town`, `supply_preview` (both views) | `view.aim.aiming`, `.code`, `.dest`, `.waypoints`, `.group`, `.supply_towns`, `.supply_town`, `.supply_road` (`Map3DAim`) |
| `WarRoomView.position_of` read by the menu by name; `hover_cleared` emitted by the menu | `Map3DOrderView.believed_position`, `confirm_opened` |
| `ArmyOrderMenu.follow(map: Node)`, `SpyOrderMenu.follow(map: Node, …)`, `MapDetailPanel.follow(map: Control)`, `CountryPanel.follow(map: Control)` | typed: `Map3DOrderView`, `Map3DOrderView`, `Map3DView`, `Map3DView` |
| `view.unit_symbol_mode`, `military()`, `manor_theme()`, `heat_on()` | `Map3DDisplayMode.symbols`, `.military`, `.theme`, `.heat_on()` |
| `Map3DLayerThemes.set_theme`, `theme()`, `heat_on()` | the layer reads its `mode` (`Map3DDisplayMode`); the view's `set_manor_theme` sets it |
| `view.box_rect`, `box_add`, `lit_armies()`, `toggle_at`, `select_box`, `select_at`, `right_click`, `refresh_hud()` | `Map3DSelection.box_rect`, `.box_add`, `.lit()`, `.toggle_at`, `.select_box`, `.select_at`, `.right_click`, its `lit_changed` signal |
| `view.unit_rects()`, `army_markers()`, `route_ends()`, `manor_badges()`, `landmark_marks()`, `label_entries()`, `heat_legend_*()`, `compass_rect()` | `Map3DHud.armies().unit_rects()` / `.markers()` / `.route_ends()`, `.badges().badges()`, `.landmarks().marks()`, `.labels().entries()`, `.heat_legend()`, `.compass_rect()` |
| `view.unit_positions()`, `unit_has_piece`, `unit_count`, `unit_moves`, `courier_rects`, `courier_positions`, `king_rect`, `select_king`, `king_entry` | `Map3DLayerUnits.drawn_positions()`, `.has_piece`, `.drawn_count`, `.moves`; `Map3DLayerCouriers.screen_rects` / `.shown_positions`; `Map3DKing.screen_rect`, `.selected`, `Map3DKing.entry` |
| `view.target()`, `distance()`, `yaw()`, `ground_at`, `metres_per_pixel`, `pick_reach_px`, `water_normals`, `map_unit()`, `map_units_per_metre()` | `view.context().target` … ; `Map3DGeometry.map_unit(repo.map_info, ctx.meta)` |
| `view.hover_pick`, `hovered_kingdom`, `hover_tooltip`, `tooltip_rect`, `request_hover`, `clear_hover`, `kingdom_of_pick` | `Map3DPicker` (the view's `_picker` in tests) |
| `view.line_mesh`, `camera()`, `cloud_count()`, `sea_material()`, `river_material()`, `cell_lut()`, `bridges()`, `marker_counts()`, `world()`, `viewport()`, `notice()`, `component(key)`, `selected_province()` … | the part itself: in tests and tools `view._lines`, `view._rig`, `view._clouds`, `view._roads`, `view._world`, `view._selection.province` …; scripts never reach the parts |
| `Map3DPicker.bind`, `Map3DSelection.bind`, `Map3DInput.bind`, `Map3DRouteEdit.bind` / `control_points`, `Map3DSupplyLines.bind`, `Map3DHud.bind`, `Map3DHudPiece.view` | each takes the owners it reads (see the signatures); `Map3DRouteEdit` says `bent` |
| a test stand-in for the order map (a bare `Node` with the old names) | extends `tests/ui/fake_order_map.gd` (a `Map3DOrderView`) |

## The units layer and the duel driver split by job, each part owning its state

**Date:** 2026-12-20. Issue #770 (step 2).

`map3d_layer_units.gd` (487 lines) built the pieces, walked them, picked their clips
and kept their boxes in one class over one set of dictionaries. `map3d_duel_driver.gd`
(517) paired the duellists, stepped them, ran each pair's turns and kept the fallen.
Both now split by job under `MAP3D.md`'s rule: each part owns its state and another
part changes it only through its methods. Behaviour is unchanged. The pieces and
figures themselves are still dictionaries written by several parts, which is step 3.

| Was | Now |
|---|---|
| `Map3DLayerUnits._pieces`, `_live`, `_roster_was`, `_same_state`, `_leaving`, `_piece_of`, `_part`, `_drop`, `_build`, `_roster`, `_roster_key` | `Map3DUnitBuild.pieces`, `.live`, `.roster_was`, `.same_state`, `.leaving`, `.piece_of(ctx, code)`, `.part(ctx, code)`, `.drop`, `.build(ctx, …)`, `._cut(ctx)`, `Map3DUnitBuild.roster_key(ctx)`; signals `piece_ready`, `dropped` |
| `Map3DLayerUnits._shown_xz`, `_track`, `_want_yaw`, `_yaw`, `_days`, `_day_of`, `_target_xz` | `Map3DUnitWalk` (`put`, `position_of`, `has_position`, `yaw_of`, `wanted_yaw_of`, `has_day`, `day_of`, `reset`, `forget`, `Map3DUnitWalk.target_xz(ctx, reg)`) |
| `Map3DLayerUnits._settle`, the clip choice in `_sync_action` | `Map3DUnitAction.settle`, `.sync`, `Map3DUnitAction.play` |
| `Map3DDuelDriver.step_rate`, `hand_back`, `_claim`, `_guard`, `_release`, `_pace`, `_aim`, `_start`, `_length` | `Map3DDuelPace.step_rate`, `.hand_back`, `.claim`, `.guard`, `.release`, `.pace`, `.aim`, `.start`, `.length` |
| `Map3DDuelDriver._begin`, `_advance` | `Map3DDuelBout.begin`, `.advance(…, impacts, bursts, swings)` |
| `Map3DDuelDriver._bodies`, `_losses`, `_fade`, `_wait_for_bodies` | `Map3DDuelDriver.falls` (`Map3DDuelFalls`: `plan`, `fall`, `fade`, `wait_for_bodies`); the driver's `plan_falls` and `fall` stay its commands |
| the pairing inside `Map3DDuelDriver.run` | `Map3DDuelPairing.pair_up(battles, pairs, scrum, due, tune)` |

## The 3D map's screen footprints are typed records

**Date:** 2026-12-20. Issue #770 (step 3a).

What the HUD and the drawing parts hand the picker, the selection's box and one another
about their place on screen were dictionaries a reader had to know the keys of. Each is
now a class with typed fields, built where it is made and read by field. Picks and
selection entries keep their shape: it is the kernel's map-object reference and card
shape, shared with `MapObjects`, `MapCards` and the ledger.

| Was | Now |
|---|---|
| `ArmyCounters.layout` → `{code, pos, size, text, font_px, rect, icon, count, glyph, piece, color, naval, royal}` | `ArmyCounter` (extends `ArmyMark`, `scripts/common/draw/`); `ArmyCounters.draw` takes them |
| `Map3DUnitSymbols.marker` → `{code, codes, cards, pos, anchor, arm, frame, royal, ink, symbol_rect, rect}` | `Map3DSymbolMarker` (extends `ArmyMark`) |
| `Map3DHudArmies.route_ends()` → `{code, pos}` | `ArmyMark` |
| `Map3DPicker.army_pick(m: Dictionary)` | `army_pick(m: ArmyMark)` |
| `ManorBadges.place(repo, [{cell, burg, good, units, center}], …)` → the same dictionaries with `text, badge, label, ring, texture, glyph, rect` | `ManorBadge` in and out (`has_label` in place of a null `label`); `ManorBadges.draw` takes them |
| `Map3DHudLandmarks.marks()` → `{cell, kind, pos, rect, text}` | `Map3DLandmarkMark` |
| `Map3DLayerCouriers.screen_rects()` → `id -> {rect, counter, lead, waiting}` | `id -> Map3DCourierBox` |

## The graphics tier leaves `Map3DContext`

**Date:** 2026-12-20. Issue #770 (step 4a).

The first of the context's groups to come out, by what `docs/architecture/MAP3D.md`
says a part is given: the 15 parts whose look or cost follows the graphics tier now get
a `Map3DQualityView` at `bind` / `build` (unset: high's, today's look); the rest no longer
reach it.

| Was | Now |
|---|---|
| `Map3DContext.quality`, `q()`, `render_scale()`, `line_step()`, `road_step()`, `river_step()` | `Map3DQualityView.row`, `.q()`, `.render_scale()`, `.line_step()`, `.road_step()`, `.river_step()`; the context keeps `qual` for its own pixel scale |
| `bind(ctx, …)` / `build(ctx, …)` of the borders, roads, rivers, themes, sward, trees, houses, dust, units, selection and supply lines | each takes a trailing `p_qual: Map3DQualityView = null` |
| `Map3DEnvironment.follow_camera(repo, sky, sun, ctx)`, `Map3DLayerBake.build_layers(ctx, scene_path, …)` | `follow_camera(repo, sky, sun, ctx, qual)`, `build_layers(ctx, qual, scene_path, …)` |
| `Map3DSupplyLines.world(ctx, route)`, `road_of`, `roads_world`, `lines_world(ctx, shown)`; `Map3DLayerRivers.arrays_for(ctx, dir)`; `Map3DLayerRoads.plan_for(ctx, courses)`; `Map3DUnitCamps.sync(layer, ctx, code, …)` | each takes the step it resamples at: `world(ctx, route, step)`, `lines_world(ctx, step, shown)`, `arrays_for(ctx, dir, step)`, `plan_for(ctx, courses, step)`, `sync(layer, ctx, road_step, code, …)` |

## The game leaves `Map3DContext`

**Date:** 2026-12-20. Issue #770 (step 4b).

The second group: the live state, the clock, the day's share, the revision, DEV MODE and
what the map may see of the regiments are `Map3DGameView`. The 35 parts that draw the game
get it at `bind` / `build`, or as an argument right after the context; the others no longer
reach it. The context assembles it (`ctx.game`): the view, the feed and the preview fill it.

| Was | Now |
|---|---|
| `Map3DContext.state_fn`, `clock_fn`, `day_fn`, `revision_fn`, `dev`, `state()`, `clock_speed()`, `day_share()`, `per_revision()`, `regiments()`, `fogged()`, `ghosts()`, `couriers()` | the same on `Map3DGameView`; `ctx.game` holds the view's |
| `bind(ctx, …)` / `build(ctx, …)` of the units, king, couriers, dust, clouds, precipitation, weather, borders, themes, houses, national flags, picker, selection, supply lines and broken supply lines | each takes `p_game: Map3DGameView` right after the context |
| `Map3DHudSources.new(mode, units, selection, couriers, aim)` | `…, aim, game)`; the HUD pieces read `src.game` |
| `Map3DInput.bind(…, units)`, `Map3DRouteEdit.bind(aim, units, rig)` | `…, units, game)`, `bind(aim, units, rig, game)` |
| `Map3DBattleGroups.sample(ctx, code)`, `Map3DDuelDriver.gather(ctx, pieces)` / `step(ctx, pieces, …)`, `Map3DDuelScrum.line_back(ctx, battle, code)`, `Map3DRouteEdit.control_points(aim, ctx, units, …)`, `Map3DSupplyLines.roads_world` / `lines_world` / `to_piece(ctx, …)`, `Map3DUnitBuild.roster_key` / `recut` / `piece_of` / `part` / `_cut(ctx, …)`, `Map3DUnitWalk.target_xz` / `day_of` / `walking` / `seat` / `step_piece` / `turn_piece(ctx, …)`, `Map3DUnitAction.sync(ctx, …)`, `Map3DUnitCamps.sync(layer, ctx, …)`, `Map3DVolleys.step` / `shots_of(ctx, …)` | each takes the game right after the context: `sample(ctx, game, code)`, … |

## The camera leaves `Map3DContext`

**Date:** 2026-12-20. Issue #770 (step 4c).

The last group: the camera, the SubViewport, the view's size, the rig's pose and what the
camera makes of the ground and the settlements on screen are `Map3DCameraView`. The 42
parts that read the camera get it at `bind` / `build` (the HUD pieces through
`Map3DHudSources.cam`), or right after the context in a helper. What `Map3DContext` holds
now is the ground, and it assembles the three views (`qual`, `game`, `cam`); see
`docs/architecture/MAP3D.md`, "What a part is given".

| Was | Now |
|---|---|
| `Map3DContext.camera`, `viewport`, `view_size`, `target`, `distance`, `yaw`, `sea_natural`, `camera_moved`, `window_scale_fn`, `window_scale()`, `viewport_px_scale()`, `project()`, `ground_at()`, `metres_per_pixel()`, `px_per_dist()`, `projected_settlements()`, `settlement_rects()`, `pick_reach_px()` | the same on `Map3DCameraView`; `ctx.cam` holds the view's |
| `bind(ctx, …)` / `build(ctx, …)` of the camera rig, the units, king, couriers, dust, clouds, precipitation, weather, wind, sward, trees, houses, aprons, lines, settlements, picker and selection | each takes `p_cam: Map3DCameraView` right after the context (before the game, where both) |
| `Map3DHudSources.new(…, game)` | `…, game, cam)`; a HUD piece's `cam` |
| `Map3DBattleGroups.place(ctx, piece, …)` / `boxes(ctx, piece)`, `Map3DEnvironment.follow_camera(repo, sky, sun, ctx, qual)`, `Map3DUnitWalk.seat(ctx, game, …)`, `Map3DDuelDriver.step(ctx, game, …)`, `Map3DVolleys.step` / `shots_of(ctx, game, …)` | each takes the camera right after the context |

## The shell knows its screen's type: `ReignScreen`

**Date:** 2026-12-21. Issue #787.

`GameShell.current_screen` was a bare `Node`, and the shell, `GameRoot`, the table's landing
and the war room screen found out what it was by asking for method names (27
`has_method("map3d_view")`, `has_method("map_panel")`, …). The two screens that answered,
`CourtScreen` and `ConversationScene`, now extend the abstract `ReignScreen`, which holds the
code they had in two copies and declares what the shell needs from either. The shell asks
`reign_screen()`; the MANORS switch, which only the court has, is called as `CourtScreen`.
How classes call each other is in `CLAUDE.md`, "Code architecture".

| Was | Now |
|---|---|
| `GameShell.current_screen: Node` | `current_screen: Control`; `GameShell.reign_screen() -> ReignScreen` (null on the title) |
| `current_screen.has_method("map3d_view")` / `"map_panel"` / `"left_column"` / `"top_bar"` / `"council_handle"` / `"military_panel"` / `"set_military_view"` / `"set_map3d_view"` / `"set_map3d_theme"`, then the call | `reign_screen()`, then the typed call |
| `current_screen.has_method("set_manor_view")` | `current_screen is CourtScreen` |
| `session`, `_map3d`, `_map3d_theme`, `_map3d_military`, `_military`, `_military_view`, `set_military_view`, `set_map3d_view`, `set_map3d_theme`, `map3d_view`, `military_panel` on `CourtScreen` and on `ConversationScene` | once, on `ReignScreen` |
| `TableLanding.play(root, screen: Control, …)` | `screen: ReignScreen` |
| a stand-in screen in a test, a `Control` with `map3d_view()` | a `ReignScreen` |

## A language change reaches each node through Godot's notification

**Date:** 2026-12-21.

`GameRoot.reword_all` walked the whole tree and called `reword()` on every node that
`has_method("reword")`, the last call by name in the shell (#787). Godot already sends
`NOTIFICATION_TRANSLATION_CHANGED` to every node in the tree when the locale changes, a parent
before its children, so each class that writes its own words answers it in its own
`_notification`, and `GameRoot` answers first with the scene texts those words build on.
How a language change runs is in `docs/design/I18N.md`, "Changing the language".

| Was | Now |
|---|---|
| `GameRoot.reword_all()`, called on the `"language"` setting and by tests after `set_locale` | `GameRoot._notification` → `__reword_scenes()` (SceneWords and `GameSettings.reword`); setting the locale is enough |
| `n.has_method("reword")`, then `n.call("reword")` | each of `TopBar`, `BottomBar`, `MainMenu`, `ConversationScene`, `NewsTicker`, `LawRow`, `ManorMasterPanel`, `PrisonerPanel`, `ResourceIcon` calls its own `reword()` on the notification, once ready |
| a new node with words of its own: a `reword()` GameRoot would find | a `reword()` and the same `_notification` |

## The shell's overlay steps are methods, and the UI has its structure document

**Date:** 2026-12-21.

`GameShell.make_overlays` ran each step with `call(step)` from a list of method names; it now
runs the methods themselves, so the parser checks each name. The UI's structure (the flow, the
shell, the screens, the overlays, the map panel and who owns what) is written in
`docs/architecture/UI.md`, as the 3D map's is in `MAP3D.md`.

| Was | Now |
|---|---|
| `GameShell.OVERLAY_STEPS: Array[StringName]`, run by `call(step)` | `GameShell.overlay_steps() -> Array[Callable]`, run by `step.call()` |
| `GameShell.OVERLAY_SCENE_OF[step]` | `GameShell.overlay_scene_of(step)` ("" for a step that reads no big scene) |

## A unit piece is a typed `Map3DPiece`, each part with one writer

**Date:** 2026-12-21. Issue #783.

A unit piece and a battle group's figure were Dictionaries that every map3d file read and
wrote by key: a misspelt key went unseen by the parser, and several keys had more than one
writer. A piece is now a `Map3DPiece`: a `Map3DPieceBuild` made once (by `Map3DFormation`, or
by `Map3DBattleGroups` for a battle block) and one typed part per owner. `docs/architecture/MAP3D.md`,
"A unit piece", lists the parts, their writers and what the other files ask them.

| Was | Now |
|---|---|
| `piece["node"]`, `["anims"]`, `["height_m"]`, … | `piece.build.node`, `.anims`, `.height_m`, … |
| a battle block's drawn `piece["height_m"]` / `["extent"]` | `piece.height_m()` / `piece.extent()` (the block's this frame, else the build's) |
| `piece.get("layout") == "physical_groups"` | `piece.in_battle()` |
| `piece["groups"][i]["piece"]` | `piece.battle.groups[i].figure` (a `Map3DPiece` with a `figure` part) |
| `child["walking"]`, `["walk"]`, `["at"]` | `child.figure.walking`, `.walk`, `.at` |
| `child["duel_offset"]`, `["duel_yaw"]`, `["step_up"]`, … | `child.figure.steps.offset` (with `has_offset`), `.yaw` (NAN none), `.step_up`, … |
| `piece["camp_scale"]` written by battle groups | `Map3DUnitWalk.size_seat` |
| `piece["ground"]`, `["lift"]` written by battle groups | `Map3DUnitRig.planted` |
| `piece["action"]` written by the rig, the turn and the king | `Map3DUnitAction.set_action` |
| `piece["pace_key"] = []` in the rally; `["running"]` in `Map3DUnits.show_piece` | `Map3DUnitRig.drop_pace`, `Map3DUnitRig.run` |
| `piece["gap"]`, `["centre"]` from the layer; `["line_back"]` from the duel driver | `Map3DBattleGroups.stand_on`, `Map3DBattleGroups.line_at` |
| `child["walking"] = true / false` in the duel and the rally | `Map3DBattleGroups.walk_off`, `Map3DBattleGroups.halt` |
| `child.erase("step_facing")`, `child["step_up"] = true` in battle groups and the fall | `Map3DDuelPace.arrived`, `Map3DDuelPace.walk_up` |
| an empty piece `{}` from `built_piece`, `piece_of`, `of_regiment` | `null` |

Tests build pieces with `tests/map3d/piece_fixture.gd`.

## A unit on the map is a loose crowd, not ranks

**Date:** 2026-12-22. Issue #817.

Formations are no rule of combat (#315), but a unit outside a battle was still drawn in two
ranks, or in one line under Hold. Its figures now stand loosely, one per `battle_group_size`
fit men, each on a spot of its own (`Map3DFormation.crowd`). A foe last seen is drawn as
strong as it was reckoned then, one figure when nobody knew. The WAR ROOM's tin pieces keep
their three tiers.

| Was | Now |
|---|---|
| `Map3DFormation.fit_tier(repo, fit, layout)`, `tier_of(repo, permille)` | `Map3DFormation.figures_of(repo, men)` |
| `Map3DFormation.of_regiment(repo, reg, tier, gap, layout)` | `of_regiment(repo, reg, figures, gap)` |
| `Map3DFormation.piece(repo, scene, art, tier, gap, layout)` | `piece(repo, scene, art, code, figures, gap)` |
| `Map3DFormation.offsets(row, extent, gap, depth, layout)` | `offsets(row["slots"], extent, gap, depth)`, the WAR ROOM's |
| `Map3DFormation.layout_of`, `slots_of`, `BLOCK`, `LINE`; `battle_stances.csv` `formation`; `army_formations.csv` `line_slots` | gone |
| `piece.build.layout == "physical_groups"` | `piece.in_battle()` |
| `Map3DSituations.commander(action, layout, …)` | `commander(action, in_battle, …)` |
| `BattleFormation.slots(shape, figures, frontage)` | `BattleFormation.slots(figures)`, the two ranks groups are seeded in |

## The records inside a unit piece are typed

**Date:** 2026-12-22. Issue #796.

The parts of a `Map3DPiece` were typed, but what they held was still Dictionaries, handed from
file to file: a figure's walk, a duel's figures and turns, the fallen, the couriers.

| Was | Now |
|---|---|
| `figure.at`, `battle.starts`, `Map3DBattleWalk.eased` / `lanes`: `{xz, yaw, delay, turn}` | `Map3DPiece.Stand`; `figure.at` is null before the first placing |
| `figure.walk`: `{from, to, t0, s, need, charged}` | `Map3DPiece.Walk`; null before the first |
| `rally.men`: `{xz, yaw, moved, there}`, `{}` once in his place | `Map3DPiece.RallyMan`, null once in his place |
| a duel figure `{key, code, slot, anim, child, art, piece, xz, h, scrum, zone}` | `Map3DDuellist`; `scrum` is -1 for none |
| `Map3DDuelDriver.gather`'s `{id, rounds, across, a, b, scrum}` | `Map3DDuelPairing.Fight` |
| `Map3DDuelPairing.pair_up`'s `{wanted, waiting}` | `Map3DDuelPairing.Frame` |
| `Map3DDuel.pairs` returning `[{a, b}]`, keys | the pairs of duellists |
| a duel pair `{figs, t, n, turn, hold}`; its turn `{sf, df, s, d, …}` | `Map3DDuelBout.Pair`, with `current`; `Map3DDuelBout.Turn`, with `striker` and `target` |
| `take_impacts`, `sound.swings`: `{kind, at, striker, struck}` | `Map3DDuelBout.Blow` |
| a body `{child, t, clip_s, key}` | `Map3DFall.Body` |
| `Map3DDuelPace.hand_back(f, tune)` | `hand_back(anim, piece, key, tune)` |
| a courier's piece, a man leaving the field | `Map3DLayerCouriers.Courier`, `Map3DRally.Leaver`, both a `Map3DCourierRide.Fading` |

## Code nothing reads is gone

**Date:** 2026-12-23. Issue #885.

Functions, fields, a data column and a tool that no code outside their own tests reached.
A branch that adds a reader of one brings it back with it.

| Was | Now |
|---|---|
| `MapGeometry.ribbon`, `ArmySystem.fit_heads` | gone; a regiment's fit men are `ArmySystem.fit_count` |
| `DataRepository.biome_weights_path` | gone; the bakes and their pictures stay, and so does the `maps.csv` column |
| `DataRepository.settlement_path`, `maps.csv` `settlement_texture`, `tools/bake_settlements.gd`, `world_settlement_distance.png`, `map_town_halo_*` | gone: the 2D map's ground shader was their reader |
| `Voicer.parse_player_text`, `PromptBuilder.parse_prompts`, `ResponseValidator.parse`, the `model_parse` tier (`LLM_MODEL_PARSE`) | gone; typed words are one call, `Voicer.order` |
| `WarTable.report_style`, `slip_style`, `PaperStyle.make`, `WarScrollReveal.draw_roller` | gone; a paper's look is its `.tres` |
| `ui_paper_deckle_px`, `ui_paper_deckle_step_px`, `ui_pin_px`, `ui_table_shadow_soft_px`; colours `paper_rule`, `paper_lift` | gone with `PaperStyle.make` |
| the army menu's `_open_for` | `open_for` |

## Battles stand on cells and are fought in pairs

**Date:** 2026-12-23. Issue #920.

A unit in battle was split into rows of a hundred men, each with a place of its own in the save,
moved by a slot lattice and measured against every other row for contact, cones and flanks. One
draw settled the whole field, its losses spread by the share in contact. A unit now holds one of
twelve equal cells, fights the one opposite on a draw of its own, and breaks by itself. The rows
are the view's: it draws them round the point the kernel holds for the unit.

| Was | Now |
|---|---|
| `BattleGroups`, `BattleGroupGeometry`, `BattleGroupMigration` | gone; `BattleCells` (the ground), `BattleLines` (who holds which cell), `BattleDeployment` (the walk to them) |
| `BattleGroups.engaged_counts`, `BattleSystem.combat_context` | `BattleEngagement.pairs`, `BattleEngagement.context`, `BattlePairs` |
| one draw a battle | one draw a pair (`BattlePairs.resolve`); `round` events carry `pairs`, and the weighed verdict of them (`BattlePairs.verdict`) for the letters and the siege |
| a side collapses on its average morale | `BattleBreak`: a unit breaks by itself, a side is beaten at half of what it brought; ten rounds are a draw |
| `battle.groups`, `group_facing`, `group_anchor_m`, `group_size_*`, `geometry_*`, `line_slot_m` | `battle.cells`, `cells_version`, `joined_day`, `brought`, `broken` |
| a unit's `group_next_slot`; `charge {phase, target, …}` | gone; `charge {ready_day}`, and `let_go_until` |
| `Map3DBattleGroups` drawing the saved rows | it lays a block of figures round the unit's point |
| `battle_group_spacing_m`, `battle_group_depth_m`, `battle_deploy_ground_cells`, `battle_held_step_min_m`, `battle_storm_press_permille`, `battle_charge_runup_m`, `battle_ranged_cone_permille`, `battle_ranged_block_radius_m`, `battle_flank_front_half_deg`, `battle_context_withdrawal_permille` | gone |

`BattleCellsMigration` lays an older save's battle out in cells once, when its military state is
reconciled; one stopped in the middle of a round finishes that round first.

## A battle's units are drawn as blocks that meet front to front

**Date:** 2026-12-23. Issue #972 (package B of #908).

A joined battle was drawn as one crowd: every figure of two units went into a scrum between the
lines, paired across it, stepped to his foe and back, and stood on in the crowd when his unit had no
fight. The commander kept the corner of a line his men had left. A unit is now a compact block all
through its battle. `Map3DBlock` says where each man of it stands, and nobody leaves his place but to
step up for a man who fell, or to go with his block.

| Was | Now |
|---|---|
| a figure a hundred men, two ranks deep | twelve figures in four files by three ranks whatever the headcount, one fewer for every twelfth lost (`Map3DBlock.figures`) |
| `Map3DScrum`, `Map3DDuelScrum` | gone; the blocks close until their front ranks stand a weapon's length apart (`Map3DBlock.shape_of`) |
| the men step in to their blow's reach and back out: `figure.steps` (`Map3DPiece.Steps`), `Map3DDuelPace.walk_up` / `arrived` | gone; a man strikes only the foe his blow reaches from where he stands (`Map3DDuel.strikes_from`) |
| `Map3DDuel.pairs`, `drop_strikeless`, `strike_heading`; `Map3DDuelPairing.Frame` | `Map3DDuelPairing.pair_up` pairs the front men of the two units the kernel has fighting (`BattleEngagement.pairs`) |
| `Map3DFall.plan`, `fall_swap`, `rear_fall`, `extra_falls`; `battle.falls`, `fall_men` | `Map3DFall.step_up`: one figure lost is one fall, the front man of its file, and the men behind him step up |
| a battle block's clip from the battle's projection; `Map3DSituations.VOLLEY_AIM`, the `volley_aim` row | it stands ready, marches while it moves, and shoots while the kernel has it firing (`Map3DUnitAction`) |
| the commander at his line's left rear: `Map3DCommanderRider.left_rear_of`, `side_m`; `Map3DDuelScrum.line_back` | behind the middle of his rear rank as it is drawn (`rear_of`), carried along when it moves |
| a unit's figures file one by one from its piece into the battle | a piece of one figure breaks up into its whole block where it stood, and the blocks of one battle step off together (`Map3DBattleGroups.set_off_together`) |
| every unit its battle lists is drawn in its battle | one that has given up its cell and is struck by nobody is a piece on its road (`Map3DBattleGroups.sample`); the battle's fights of the day are asked once for it and the duels (`Map3DBattleGroups.fights`) |
| `map3d_melee_*` but `press_h` and `skin_m`, `map3d_duel_reach_h`, `map3d_duel_step_max_h`, `map3d_fall_men`, `map3d_commander_corner_back` | gone; `map3d_block_*`, `map3d_commander_flank_gap`, `map3d_commander_keep_share` |

## Everything the map's bake builds asks one map of taken ground

**Date:** 2026-12-23. Issue #1016.

Houses, landmarks, walls, piers and woods each had their own idea of what was in the way, and
none knew the roads. `tools/map3d/taken_ground.py` holds the drawn roads, the rivers and the
buildings, and all of them ask it. A branch that adds something the bake stands on the ground
asks it too.

| Was | Now |
|---|---|
| `bake_houses.place(…, wet=)`, `landmark_of(…, wet=)` | `place(…, ground=)`, `landmark_of(…, ground=)`: a `TakenGround` in offsets from the settlement's point |
| `bake_houses.fortify(…, land, wet, k, vw, vh, roads, height)` | `fortify(…, land, k, vw, vh, ground, height)` |
| `bake_houses._rects_too_close`, `_axes`, `half_extents`, `smooth_open`; `bake_world.smooth_open` | `taken_ground.rects_too_close`, `axes`, `half_extents`, `smooth_open` |
| `bake_houses.landmark_centre`, `_seg_cross`; `bake_trees.stamp_lines`, `stamp_course` | gone |
| the settlements inside `bake_world.sow_patchwork` | `bake_world.settle`, which `sow_patchwork` calls |
| `map3d_trees.csv` `lane_hedge_off_road_m`, `lane_hedge_off_trail_m`; `hedge_road_clear_road_m`, `hedge_road_clear_trail_m` | `lane_hedge_off_m`; `hedge_road_clear_m`: from the road's edge, not its middle, as the other clearances now are |
| a stale bake went unnoticed | each stage records its inputs in `bake/inputs.json`; `tools/map3d/bake_inputs.py` compares them, and CI runs it with the Python tests of `tools/map3d` |

## A unit outside a battle is one large piece

**Date:** 2026-12-23. Issue #927; it replaces what #817 chose.

A unit outside a battle is drawn as one figure (`map3d_piece_figures` 1), three times a battle
figure's height (`map3d_piece_size`), and so are its commander, the king and the couriers.
`Map3DUnits.height_m` is a battle figure's height; who draws a piece multiplies it. A unit that
marches nowhere is drawn on the open ground by its place (`Map3DUnitStands`), so
`shown_positions()` of a standing unit is no longer its kernel place.

| Was | Now |
|---|---|
| `Map3DUnitWalk.day_of(ctx, game, code)` | `day_of(ctx, cam, game, code, piece)` |
| `Map3DUnitWalk.step_piece(ctx, game, …)` | `step_piece(ctx, cam, game, …)` |
| `walk.put(code, target_xz(…))` for a new piece | `walk.settle(ctx, cam, game, code, piece)` |

## A battle shows the strength the crown knows, and its dead lie till it is over

**Date:** 2026-12-23. Issue #1090.

A block counted its unit's true men, a foe's too. The kernel now has one reading of what the crown
knows of a fighting unit's strength, `KnownStrength.of`, and the block and the new bar over it both
draw from that. The fallen are figures of the block that lie where they fell, in place of the living
men they were, so a battle never draws more figures than it began with.

| Was | Now |
|---|---|
| a block's figures from `ArmySystem.fit_count` | from `KnownStrength.of(repo, state, battle, code)`: a foe's in quarters of a full unit, an own unit's out of the king's reach by its last report |
| nothing floats over a piece | but `Map3DHudStrength`, the bar over each unit in a battle (`Map3DHud.strength()`) |
| `Map3DDuelDriver.fall(child, art, tune)` for each man lost | `lose(men, art, tune, battle)`: one after the other, each for his battle; `fall` takes the battle and a wait |
| a body fades after `map3d_fall_hold_s` | after its battle is over; `Map3DDuelFalls.watch(state)` lets it go |
| a block marched while any man who was not stepping up walked | until the walks it set out with end (`Map3DPiece.Battle.ends`), so its commander stays clear when it loses men in flight |

## A settlement is laid out by its streets, on gentler land

**Date:** 2026-12-23. Issue #1092.

The houses were scattered round a landmark and lanes were left between them, so no street
could be seen. `tools/map3d/bake_streets.py` lays the streets first and the houses along them.
The rivers' banks ended at a fixed reach, which left walls and round bowls in the hills, and
the erosion's water ran in the grid's eight directions. `tools/map3d/landform.py` holds the
land's shape now and does both another way.

| Was | Now |
|---|---|
| `bake_houses.place`, `landmark_of`, the lane network, `house_count`, `cluster_radius_m`, `footprint_radius_m` (also in `bake_world`) | `bake_streets.place` -> `Plan` (`rows`, `wall`, `streets`, `market`), `bake_streets.reach_m` |
| `bake_houses.port_plain`, `bake_world.green_cut` | gone: the ground under every settlement is eased (`bake_streets.ease_ground`) |
| `bake_world.carve`, `erode`, `fill_pits`, `d8_receivers`, `drainage_area`, `stream_power`, `thermal` | `landform.valley`, `erode`, `fill_pits`, `receivers`, `drainage_area`, `stream_power`, `slide` |
| erosion, then the rivers | the rivers' valleys, then erosion down to them |
| `Map3DHouses.house_radius_m`, `cluster_radius_m`, `footprint_radius_m` | `map3d_settlements.csv` `ground_m`, by kind |
| `Map3DCameraView.pick_reach_px(code, spec, dist_m)` | `pick_reach_px(spec, dist_m)` |
| — | `bake/streets.csv`: each settlement's streets and market |

## A battle's start and end are read on the map and in one window

**Date:** 2026-12-24. Issue #1111.

"Review deployment" opened the WAR ROOM on the capital's sheet, and a battle's end was one letter
among others, its totals behind a button of the military page. The deployment is now read on the 3D
map, each battle has a mark and a slip that lead to it, and the panel with the totals is the one
result window: it opens by itself, from a letter, or from the military page.

| Was | Now |
|---|---|
| `ShellBattles` opened the WAR ROOM for a deployment | it calls `Map3DView.look_at_battle(id)`, and `BattleStrip` carries the way back |
| `BattlePresentation.map_snapshot`: `map_units`, `battle_signals`, `duel_shows` | and `fields`, a row a battle: `id`, `place`, `at_pack`, `units` |
| `ShellReports` queued spies' reports | and the end of a battle the king attended (`ShellBattles.open_result_of_the_day`) |
| `BattleReportPanel.show_view(view)` | `show_view(view, only)`: one battle, or a menu of all; `closed(from)` tells where it stood |
| `BattleReport.for_realm` and `MissiveWriter` each estimated the foe's fallen | `KnownStrength.of_record` and `KnownStrength.fallen` |
| a record's `participants`: who each unit is | and `fled`, the fit men of a unit that broke, 0 for one that did not. An older save's record has none, and the window says "not reported" |

## One class for a thing on the map

**Date:** 2026-12-24. Issue #1184.

A click's pick, the selection, the card's target, a letter's subject and the subject of an intelligence
query were six shapes for one thing, and a regiment was "army" in one and "regiment" in another. They are
one class now, `MapTarget` (`scripts/kernel/map_target.gd`), and `null` is nothing. A letter still keeps the
five subject keys it always had, so no save changes.

| Was | Now |
|---|---|
| a pick `{kind, code \| cell \| id, codes}`, `{}` for none | `MapTarget`, `null` for none |
| `Map3DSelection.province`, `burg`, `manor`, `king`, `army`, `armies`, `snapshot` | `target`, and `armies()` for the regiments in it |
| the signals `object_selected({title, lines, ask, obj})` and `province_selected(code)` | `object_selected(target: MapTarget)` |
| `MapDetailPanel.show_entry` with an `obj` | `show_target(target)`; `show_entry` is a card of plain lines |
| `MissiveLog.subject(kind, code, cell, px)` | the constructors of `MapTarget`; `MissiveLog.subject_of(letter)` reads one back |
| `Intel.province_of(repo, state, subj)`, `Map3DPicker.kingdom_of_pick` | `target.province_in(repo, state)`, `target.realm_in(repo, state)` |
| `MapObjects.label_of(repo, obj, state)` | `target.label(repo, state)` |
| `MapObjects.describe(repo, {kind: "kingdom", state_id}, state)` | `MapObjects.kingdom_entry(repo, code, state)` |
| `Map3DKing.entry(snapshot, repo, state)` | `MapObjects.king_lines(repo, state)` |
| `LedgerCards.entry` for a star the map has a card for, `LedgerCards.subject_of` | `LedgerCards.carded`, `LedgerCards.place_of` |
| `LedgerResolvers.memo_subject`, `memo_subject_put` | a plain bucket under `MapTarget.key()` |

## The duels' and the arrow rain's records are typed

**Date:** 2026-12-24. Issue #1183, part of #1179.

Three functions put balance values into dictionaries of their own key names, two of them every
frame, and the duel, the rally and the unit rig each built the same chain of clips as another
dictionary. An arrow was a dictionary whose keys appeared as it flew, landed and was pinned.

| Was | Now |
|---|---|
| `Map3DDuelDriver.tune_of(repo)`, `Map3DImpact.tune_of(repo)` | `Map3DDuelTune.of(repo)`, with `fall` for the bodies |
| `Map3DVolleys.tune_of(repo)` | `Map3DVolleyTune.of(repo)`, with `flight`, `ground`, `body`, `hit`, `pierce` |
| `rows`, `chain_lo`, `chain_hi` in a tune, or made by hand (`Map3DRally`, `Map3DUnitRig.play_piece`) | `Map3DClipTune.of(repo)`; `chain(piece, action)` makes the chain, `row`, `action` and `blend_s` read a situation |
| `Map3DDuelPace.claim`, `guard`, `hand_back`, `act` took the whole tune | they take the `Map3DClipTune` |
| `Map3DClipChain.start(anim, action, chain, …)` with `{clips, lo, hi, guard}` | a `Map3DClipChain` is the chain: `chain.start(anim, action, …)`; `Map3DAnimator.act` takes one or `null` |
| `anim.get_meta("chain")["n"]` | `Map3DClipChain.playing(anim).strikes` |
| `tune["eye"]`, `tune["near_m"]` | `Map3DImpactBursts.eye`, `near_m`: the bursts say what is too far |
| `Map3DVolley.flight_s(dist, tune)` | `tune.flight.seconds(dist)` |
| `Map3DVolleys.pose(a, tune)`, `alpha(a, tune)`, an arrow's dictionary | `Map3DArrow.pose(tune)`, `alpha(tune)`, `fly(delta)`, `gone(tune)` |
| a shot's `targets` beside its `figs` | `Map3DVolleys.Shot.targets`, one `Map3DArrow.Target` a figure |
| `Map3DUnitSound.play_points` with `{kind, at}` | with `Map3DUnitSound.PointSound` |
| `Map3DImpact.held` | gone: only its test called it |

The driver and the volleys read their tune once for a repo, not every frame.

## Records in the state share one base, `StateRecord`, and are never changed once shared

**Date:** 2026-12-24. Issue #1180 (package 1 of #1179).

`MilitaryCohort` and `UnitRoster` each wrote their saving, reading, copying and fingerprint by
hand, and a transaction changed both tables in the live state and undid its writes from a
journal. A record now says which fields it saves and the base
(`scripts/kernel/state_record.gd`) does the rest. A copy of the state shares the records, and
a shared record is never written: the writer takes a clone. So a state that was handed out
stays as it was, and a rollback is letting the copy go. How a class is moved onto the base:
`KERNEL_INTERNALS.md` §4. The save is unchanged.

| Before | After |
|---|---|
| `StateTx.put(table, key, record)`, `drop`, `clear` | `table[key] = record`, `table.erase(key)`, `table.clear()` on `work` |
| `state.military_rosters[code].add_cohort(id)` and every other write method | `UnitRoster.edit_of(state, code).add_cohort(id)` |
| `StateTx.touch(self)` and `revision += 1` in a write method | `touch()` |
| `StateTx.JOURNALED`, `GameState.copy(share)` | `GameState.RECORDS`, `GameState.copy()` |
| the journal, `StateTx.__open`, the undo when a transaction is freed | gone |
| `GameState.cohorts_to_dict(t)`, `rosters_to_dict(t)` | `StateRecord.save_table(t)` |
| `GameState.cohorts_from_dict(d)`, `rosters_from_dict(d)` | `StateRecord.load_table(d, t)`, into an empty typed table |
| `UnitRoster.revision_of(t)` | `StateRecord.revision_of(t)` |
| `has_promises()`, `has_living_cap()` (unused) | gone; `holds(field)` says whether the save carries a field |

A commit puts a new table in the live state when a record in it was written, so a table held
in a variable across a command is the old one. New in the suite: `StateTx.check_shared`.

A branch in progress renames the calls above; one that writes a roster takes it with
`edit_of`.

## The march's records are classes

**Date:** 2026-12-24. Issue #1181.

A day's march passed a table of sixteen columns about who stands where, answered in Dictionaries whose
keys depended on the answer, and filled in arrays its caller handed it. Each is a class now, `null` when
there is none. None of them is saved, and every column walks as it did.

| Was | Now |
|---|---|
| `MarchClearance.clearance_blockers(repo, state)`: `codes`, `pos`, `r`, `side`, `realm`, `moving`, `battle`, ... | `MarchGround.of(repo, state)`: `units`, `unit(code)` with its `at`, `radius`, `realm`, `marching`, `battle_id` |
| `MarchClearance.note_place`, `enemies` | `ground.moved(code, entry)`, `ground.enemies(a, b)` |
| `MarchClearance.hostile(relations, a, b)`, and the same table built in `BattleMerge` | `RealmFeuds.at_war(a, b)` |
| `clearance(...)`: `{kind: "free" \| "halt" \| "detour" \| "wait", ...}` | `MarchClearance.Verdict`, its kind `FREE`, `HALT`, `ROUND` or `WAIT` |
| `first_entry` -> `{}`, `detour` -> `{kind: "route" \| "wait", ...}` | `Meeting` or `null`; `Detour`, `is_open()` |
| `MarchRoute.walk`, `BattleTaskSystem.pursuit_walk` -> `{at, path, passed, pursuit_reason, limited}` | `MarchWalk`: `at`, `ahead`, `passed`, `stopped_by`, `limited` |
| `ArmyMarch.march_one(..., passed_out, ..., travelled_out, held_out) -> bool` | `march_one(...) -> MarchWalk`: `arrived`, `passed`, `metres`, `held` |
| `ArmyMarch.march_ahead(..., passed) -> Vector2i` | `-> MarchWalk`, its `at` |
| `MarchPlan.carry_rows`, `group_rows` | `MarchLoad.of`, `MarchLoad.together` |
