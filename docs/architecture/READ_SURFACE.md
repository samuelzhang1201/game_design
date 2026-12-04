# The read surface: what the 3D map and the war room read from the engine

Generated 2026-12-03 from the working tree after step 4 of `ARCHITECTURE_CHANGES.md`, by a regex scan
of `scripts/map3d/` and `scripts/war_room/` (comments excluded). Line numbers drift as code changes;
treat it as a starting inventory for a presentation-facing query API, not as a spec.

Neither folder writes a `GameState` field (the scan found no assignment). They read state two ways:
`GameState` fields directly, and engine `static func`s. A third way, `GameRoot` pushing
`KingMapBridge` / `BattlePresentation` snapshots, lives in `scripts/ui/` and is not listed here.

## What the numbers say

- 81 direct field reads across 24 fields; about 61 only build a redraw key (`[st.tick, st.manor_owner.hash(), …]`),
  about 20 use the contents. The views hash raw fields because nothing tells them which part of the state changed
  (`SignalHub.state_changed` carries no data).
- The content reads cluster in a few places: `war_plans` (11, the war room's own drawing data), `couriers`,
  `supply_lines`, `military_rosters`, `army_groups`, `hazards`, `missives`, and `regiments`/`foes` in `Map3DSight`.
- Everything else goes through engine `static func`s: 44 engine classes, led by `ArmySystem` (27 files).
  About a third of those classes are stateless utilities (geometry, coordinates, palette, art tables).

## 1. Direct `GameState` field reads

"Change key" = the read only feeds a cache key or hash to decide whether to redraw. "Data" = the
field's contents are used to draw.

| Field | Reads | Change key | Data | Where (file:lines) |
|---|---|---|---|---|
| `war_plans` | 12 | 1 | 11 | `war_room/war_plan_ink.gd`:15; `war_room/war_plan_input.gd`:297,358,379,422,426,443,473,480,559,663,679 |
| `province_owner` | 9 | 9 | 0 | `map3d/map3d_city_flags.gd`:60,65; `map3d/map3d_hud_armies.gd`:83; `map3d/map3d_hud_labels.gd`:27; `map3d/map3d_layer_borders.gd`:28; `map3d/map3d_layer_themes.gd`:152; `map3d/map3d_layer_units.gd`:141; `map3d/map3d_sight.gd`:45; `war_room/war_sheet_ink.gd`:18 |
| `manor_province` | 7 | 7 | 0 | `map3d/map3d_hud_manor_bars.gd`:67; `map3d/map3d_layer_borders.gd`:28; `map3d/map3d_layer_themes.gd`:154; `map3d/map3d_layer_weather.gd`:99; `map3d/map3d_weather_field.gd`:173; `war_room/war_intel_ink.gd`:15; `war_room/war_sheet_ink.gd`:18 |
| `manor_owner` | 6 | 6 | 0 | `map3d/map3d_hud_armies.gd`:83; `map3d/map3d_hud_manor_bars.gd`:67; `map3d/map3d_layer_themes.gd`:153; `map3d/map3d_layer_units.gd`:141; `map3d/map3d_sight.gd`:45; `war_room/war_intel_ink.gd`:15 |
| `regiments` | 5 | 5 | 0 | `map3d/map3d_hud_armies.gd`:81; `map3d/map3d_layer_units.gd`:139,382; `map3d/map3d_sight.gd`:40; `war_room/war_intel_ink.gd`:14 |
| `tick` | 4 | 4 | 0 | `map3d/map3d_hud_armies.gd`:67; `map3d/map3d_hud_badges.gd`:26; `map3d/map3d_hud_landmarks.gd`:35; `map3d/map3d_hud_manor_bars.gd`:67 |
| `couriers` | 4 | 2 | 2 | `map3d/map3d_context.gd`:134; `map3d/map3d_layer_units.gd`:382; `war_room/war_intel_ink.gd`:13,23 |
| `supply_lines` | 4 | 2 | 2 | `map3d/map3d_supply_broken.gd`:78; `map3d/map3d_supply_lines.gd`:89,90,210 |
| `foes` | 4 | 3 | 1 | `map3d/map3d_hud_armies.gd`:81; `map3d/map3d_layer_units.gd`:139; `map3d/map3d_sight.gd`:27,40 |
| `military_rosters` | 3 | 2 | 1 | `map3d/map3d_commander_rider.gd`:49; `map3d/map3d_hud_armies.gd`:82; `map3d/map3d_layer_units.gd`:140 |
| `day` | 3 | 3 | 0 | `map3d/map3d_hud_armies.gd`:67; `map3d/map3d_hud_badges.gd`:26; `map3d/map3d_hud_landmarks.gd`:35 |
| `next_missive_id` | 2 | 2 | 0 | `map3d/map3d_hud_manor_bars.gd`:67; `war_room/war_intel_ink.gd`:14 |
| `rng` | 2 | 2 | 0 | `map3d/map3d_layer_weather.gd`:98,98 |
| `sightings` | 2 | 2 | 0 | `map3d/map3d_hud_armies.gd`:81; `map3d/map3d_layer_units.gd`:139 |
| `army_roster` | 2 | 2 | 0 | `map3d/map3d_hud_armies.gd`:82; `map3d/map3d_layer_units.gd`:140 |
| `military_cohorts` | 2 | 2 | 0 | `map3d/map3d_hud_armies.gd`:82; `map3d/map3d_layer_units.gd`:140 |
| `ai_hosts` | 2 | 2 | 0 | `map3d/map3d_hud_armies.gd`:83; `map3d/map3d_layer_units.gd`:141 |
| `hazards` | 2 | 1 | 1 | `war_room/war_intel_ink.gd`:15,59 |
| `army_groups` | 1 | 0 | 1 | `map3d/map3d_selection.gd`:191 |
| `battles` | 1 | 1 | 0 | `map3d/map3d_layer_units.gd`:140 |
| `next_courier_id` | 1 | 1 | 0 | `map3d/map3d_layer_units.gd`:382 |
| `hazards_rev` | 1 | 1 | 0 | `war_room/war_intel_ink.gd`:15 |
| `forage_stripped` | 1 | 1 | 0 | `war_room/war_intel_ink.gd`:15 |
| `missives` | 1 | 0 | 1 | `war_room/war_intel_ink.gd`:85 |

`GameState` methods called: absolute_day(): map3d/map3d_hud_armies.gd:81; map3d/map3d_hud_ruler.gd:28,96; map3d/map3d_layer_couriers.gd:160; map3d/map3d_layer_dust.gd:105; map3d/map3d_layer_units.gd:139,382; map3d/map3d_layer_weather.gd:96; map3d/map3d_sight.gd:29; map3d/map3d_supply_broken.gd:73; map3d/map3d_supply_lines.gd:205; map3d/map3d_volleys.gd:49; war_room/war_intel_ink.gd:14,30

## 2. Engine functions called

Per class: functions and how many files call each. Classes marked *stateless* never take a `GameState`
(geometry, coordinates, palette and art tables); they are utilities rather than simulation queries.

| Class | Files | Functions (files) |
|---|---|---|
| `ArmySystem` | 27 | metres_to_pack(12), regiment(10), position_of(5), metres_per_pack_px(5), pack_to_metres(4), curve_px(4), order_of(4), fit_count(2), day_march_m(2), facing_of(2), is_foe(1), town_reach_px(1), route_px(1), destination_of(1), march_days_between(1), heading_of(1), roster(1), waypoints_of(1), piece_heading(1) |
| `GameArt` *stateless* | 14 | path(8), table(6) |
| `MapPalette` *stateless* | 12 | color_of(9), named(3), table_key(1) |
| `MapObjects` | 10 | label_of(3), army_piece(3), regiment_arm(2), regiments_of(2), min_burg_pop_for_scale(1), burg_visible(1), landmark_lines(1), regiment_personnel(1) |
| `MapGeometry` *stateless* | 9 | smooth_open(4), smooth_closed_through(2), stop_outside(2), tick_across(2), nice_step(1), bounds(1) |
| `WarSheets` *stateless* | 9 | series(5), px_per_unit(3), union(2), sheet_of(1), column_letters(1), neighbours(1) |
| `MarchRoute` *stateless* | 7 | legs(3), along(3), point(1), distinct(1) |
| `MapOwnership` | 6 | owner_of(3), outline_of(2), seams_of(2), outline_pins(1), label_anchor(1), province_loops(1) |
| `BattleSystem` | 6 | battle_of(4), stance_of(2) |
| `WarRoom` | 6 | on_sheet(3), hint_of(2), pennant_of(2), pieces(1), tag_text(1), pose_action(1), group(1), intel_hints(1), believed_position(1) |
| `MapManors` | 5 | province_of(3), label_of(2), home_province(1) |
| `CourierSystem` | 5 | march_order(2), waypoints_px(2), ride_ahead(1), day_path_of(1), carries_orders(1), eta_days(1), pending_for(1) |
| `Elevation` *stateless* | 5 | landmarks(3), metres_of_height(1), landmark_at(1) |
| `MapCoords` *stateless* | 5 | cell_rect(3), px_per_deg(2), grid_size(2), lon_lat(1), cell_of(1) |
| `WarFront` *stateless* | 4 | facing_vector(4) |
| `MapTerrain` *stateless* | 4 | cell_center(3), palette_color(1), is_water(1) |
| `Sighting` | 4 | ghosts(1), men_of(1), about(1), model_unit(1), scout_shape(1), seen_foes(1) |
| `Intel` | 4 | num(3), level(1) |
| `DataRepository` *stateless* | 4 | map3d_scene_of(1), parse_csv(1), map3d_dir_of(1), load_all(1) |
| `CourierCard` *stateless* | 3 | date_of(2), title(1) |
| `WarMarks` *stateless* | 3 | km_per_px(2), inked(2) |
| `WarPlans` | 3 | pieces_in(2), points_px(2), radius_px(2), strokes_in(2), facing_flip(1), at_px(1) |
| `ManorBars` | 2 | words_of(1), row_of(1), rows(1), scale_of(1) |
| `Weather` | 2 | of(2), spell_of(1), label_of(1) |
| `BattleGroups` | 2 | saved_size(1), counts(1) |
| `MapEconomy` | 2 | manors(1), contains_land(1) |
| `SupplySystem` | 2 | route_px(2) |
| `SupplyLines` | 2 | drawn_broken(1), line(1) |
| `WarEconomy` | 2 | works(2), trade_segments(1), market_of_town(1), good_label(1) |
| `MarchPath` | 2 | of_pack(2), blocked_runs(1) |
| `WarDrafts` | 2 | of(2), dest_px(2), waypoints_px(1) |
| `WarFolio` | 2 | figures(1), modelled(1), kit_of(1) |
| `MapIndex` *stateless* | 1 | id_at(1) |
| `ManorPalette` *stateless* | 1 | theme_color(1), edges(1) |
| `BattleRanged` | 1 | counts(1) |
| `KingSystem` | 1 | initial_state(1) |
| `BattleFormation` | 1 | slots(1) |
| `GameState` | 1 | new(1) |
| `ArmyGroups` | 1 | group_of(1), eligible(1) |
| `MilitaryRoster` | 1 | living(1) |
| `HouseArms` | 1 | resolved_path(1), key_of_house(1), royal_family(1) |
| `Forage` | 1 | stripped_bare(1) |
| `Hazards` | 1 | active_ids(1), known(1), kind_of(1), months_left(1) |
| `WarGround` | 1 | arm_word(1) |
