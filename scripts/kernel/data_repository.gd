class_name DataRepository
extends RefCounted

static var last_error: String = ""

var balance: Dictionary = {}
var traits: Dictionary = {}
var seats: Dictionary = {}
## The orders by action_code, the court's and the realm's.
var actions: Dictionary[String, ActionRule] = {}
var founding: Array[Dictionary] = []
var roles: Array[Dictionary] = []
## Explicit military eligibility, separate from a character's presentation category.
var commanders: Dictionary = {}
var recruitment: Dictionary = {}
var noble_quality: Dictionary = {}
var relationships: Array[Dictionary] = []
var regions: Dictionary = {}
var locations: Dictionary = {}
var templates: Array[Dictionary] = []
var signatures: Array[ActionSignature] = []
## data/realm/world_schema.csv: every field the world ledger can address, its type,
## range, polarity, and the cap the model may move it by (WorldLedger).
var world_schema: Array[Dictionary] = []
## path -> the world_schema row governing it, memoised by
## WorldLedger.schema_for (matching a path walks the whole
## table, splitting and realm-resolving every row: unmemoised, on EVERY ledger
## read, that is 75 of the 87 us a manor's month costs). Pure of game state: the pack's
## schema and realm bindings are loaded once and never rewritten. Code
## that does rewrite `world_schema` after load must clear this.
var schema_cache: Dictionary = {}
## MilitaryCommanders.pick's order of officers per "realm|arm" (a pure function of
## `commanders` and the realm bindings; sorting the pool on every pick was most of
## a new campaign's officer appointments). Checked against both on every use.
var commander_order_cache: Dictionary = {}
## data/realm/metric_polarity.csv: metric -> which direction is good for the crown
## (1, -1, or 0 for neutral rates). OrderCosts reads it to tell a cost from a gain.
var metric_polarity: Dictionary = {}
## data/realm/order_costs.csv by action_code.
var order_costs: Dictionary[String, OrderCost] = {}
## data/realm/summons_answers.csv in file order: {min_score, answer, delay_days, men_permille}.
## The first row whose min_score a house's score reaches is its answer (HouseSummons).
var summons_answers: Array[Dictionary] = []
## data/realm/standing_bands.csv in file order, highest min_standing first:
## {band, min_standing, seed, toll_permille}. A foreign realm's standing lies
## in the first band whose min_standing it reaches (ForeignCourts).
var standing_bands: Array[Dictionary] = []
## data/screens/ui/political_palette.csv: key -> "#rrggbb". Realm slots, other_N for the
## unbound kingdoms, and the named line colours (MapPalette). The render is
## terrain only; the game paints every political colour from this table.
var palette: Dictionary = {}
## data/screens/ui/chart_palette.csv: key -> "#rrggbb" for the dashboard's charts
## (cat_1.. in fixed order, sequential, track); validated CVD-safe.
var chart_palette: Dictionary = {}
## data/screens/ui/ui_table_palette.csv: key -> "#rrggbb[aa]" for the WAR TABLE chrome
## (paper ink, brass, wax, the tally board, the table's light).
var ui_table_palette: Dictionary = {}
## data/screens/ui/ui_fonts.csv: role -> the row (size_scale, title_case); the faces
## themselves are assets/fonts/roles/<role>.tres.
var ui_fonts: Dictionary = {}
## data/screens/ui/title_entrance.csv: the title's entrance after the black of launch,
## in file order, each {node, kind, delay_ms, duration_ms, lift_px, ease,
## step_ms} (MainMenu._enter).
var title_entrance: Array = []
## data/screens/ui/manor_card_sections.csv: the manor card's named sections in order,
## each {section, label, keys (Array), rates (bool), per_month (bool),
## drop_if_rates (Array)}.
var manor_card_sections: Array = []
## data/screens/ui/fact_card_sections.csv: a province's and a town's card
## fields under named headings, in order, each {section, label, fields
## (Array of field labels), list (bool), cards (Array of card kinds)}.
var fact_card_sections: Array = []
## data/screens/ui/talk_poses.csv: the talk sheet's poses, pose ->
## {falls_back_to (a pose, or "" for listening), shift (Vector2, design px)}.
var talk_poses: Dictionary = {}
## data/screens/ui/talk_pose_bands.csv: in order, each {pose, min_change,
## max_change}: the pose a beat's change of opinion shows.
var talk_pose_bands: Array = []
## data/screens/ui/talk_pose_traits.csv: in order, each {trait_code, pose,
## becomes}: a trait that turns one pose into another.
var talk_pose_traits: Array = []
## data/screens/ui/resource_icons.csv: key -> {label, icon, tooltip} for every resource
## and unit the UI shows as a glyph with a floating tooltip.
var resource_icons: Dictionary = {}
## data/screens/map3d/map3d_settlements.csv rows keyed by burg group: the 3D MAP's
## placeholder marker for each settlement (Map3DView).
var map3d_settlements: Dictionary = {}
## data/screens/map3d/map3d_aprons.csv rows keyed by kind (dirt / brick): the ground skirt
## round a house's foot. `map3d_settlements.apron` names the
## kind a burg group gets; `map3d_houses.apron` 1 marks the types that wear one.
var map3d_aprons: Dictionary = {}
## data/screens/map3d/map3d_fire_room.csv rows keyed by building type: how far a town's open fire
## keeps from it (Map3DTownFires). The row `default` is every type that has none of its own.
var map3d_fire_room: Dictionary = {}
## data/screens/map3d/map3d_ground_kinds.csv rows keyed by terrain texture id: what each
## ground wears up close, its relief (Map3DGroundGrain) and its blades (Map3DLayerSward), and
## what it gives a march: the dust that rises and the tread its footsteps sound (Map3DDustGround).
var map3d_ground_kinds: Dictionary = {}
## data/screens/map3d/map3d_sward.csv rows, nearest first: the blades' levels by distance.
var map3d_sward: Array = []
## data/screens/map3d/map3d_houses.csv rows keyed by type: the 3D MAP's house types, their
## role, weight, size and roof colour; the mesh each is
## drawn with is GameArt's HOUSE_MODELS.
var map3d_houses: Dictionary = {}
## data/screens/map3d/map3d_animation.csv rows by situation, each an Array of
## {situation, arm, action, priority, blend_s}: which clip the 3D map's figures
## play in each situation it resolves (Map3DSituations, Map3DAnimator.pick).
var map3d_animation: Dictionary = {}
## data/screens/map3d/tactic_places.csv: tactic -> its rows in the order of their slots,
## {file, rank, across, back, turn_deg} (Map3DBlock.place_of).
var tactic_places: Dictionary = {}
## data/screens/map3d/map3d_tree_crowns.csv rows (cell, kind, ...): which cell of the woods'
## crown atlas shows which kind of tree (0 broadleaf, 1 conifer, 2 lone) —
## the photo cards (tree_card.gdshader).
var map3d_tree_crowns: Array = []
## data/screens/map3d/map3d_tree_species.csv rows (kind, name, enabled, habit, form, cells,
## crowns, spread_m, size, tint_lo, tint_hi, ...): the woods' species, the
## kind column of the bake's trees.bin (tools/map3d/bake_trees.py picks one per
## clump by the ground; Map3DLayerTrees draws each by its own row).
var map3d_tree_species: Array = []
## data/screens/map3d/map3d_bake.csv as key -> number: the 3D build's own tuning. The bake
## (tools/map3d/bake_world.py) reads this file; the runtime reads
## it too for the settlements' house clusters, so the two can never disagree
## about where a cluster ends.
var map3d_bake: Dictionary = {}
## data/screens/ui/graphics_quality.csv rows keyed by tier (low/medium/high/ultra): the
## 3D map's graphics tiers (Map3DQuality).
var graphics_quality: Dictionary = {}
## data/screens/map3d/army_art.csv: piece -> {piece, stand_deg, size, stride_m, rank_depth, exact_pace, steps, spacing, chains, phase_map, duel, contact, reach, commander_gallops, pivot, torch} —
## how a regiment's 3D piece stands and walks (MapRegiments.army_piece); its
## model and its card's painting are GameArt's tables.
var army_art: Dictionary = {}
## data/army/army_terrain_biomes.csv: biome id -> the terrain a regiment on it
## stands on (ArmyTerrain.terrain_of).
var army_terrain_biomes: Dictionary = {}
## data/army/army_terrain.csv: "terrain|arm" -> {defend, attack} per mille.
var army_terrain: Dictionary = {}
## data/army/army_town_reach.csv: burg group -> km (float) a regiment stands IN a
## town of that group within (ArmyTerrain.town_of).
var army_town_reach: Dictionary = {}
## data/screens/war_room/war_marks.csv: marker type -> {glyph, layer, note} — which marks the
## WAR ROOM inks, how, and on which layer.
var war_marks: Dictionary = {}
## data/army/war_mark_hazards.csv: marker type -> {reach_km, permille} — the marks
## that take a share of a supply line passing within their reach.
var war_mark_hazards: Dictionary = {}
## data/army/war_works.csv: strategic good -> {family, glyph} — the goods that make
## a town a war works on the WAR ROOM's sheet, by family.
var war_works: Dictionary = {}
## data/army/hazard_kinds.csv: zone kind -> {label, months, public, wounds_permille,
## morale, supply_loss_permille, pace_permille, ink, yield_permille, goods (Array of
## good codes), unrest, contentment, opens_reign} (the yield, the realm's toll
## and whether a reign begins under it: PROLOGUE_ACTS.md §3.4).
var hazard_kinds: Dictionary = {}
## data/army/army_town_defence.csv: "works|arm" -> {defend, attack} per mille, works
## town / walls / citadel (ArmyTerrain.works_of).
var army_town_defence: Dictionary = {}
## data/army/army_ground_speed.csv: key -> per mille of a march's pace (road, trail,
## tier_<tier>, and each terrain of army_terrain_biomes).
var army_ground_speed: Dictionary = {}
## data/army/army_matchups.csv: arm -> [{vs, attack, defense}] per mille, in file order.
var army_matchups: Dictionary = {}
## data/army/army_training_grades.csv rows {above, label}, first match wins.
var army_training_grades: Array[Dictionary] = []
## data/army/army_orders.csv, IN ORDER: the rows of a regiment's right-click menu
## on the map, [{action_code, label, hint, params}] (ArmyOrderMenu); params is
## the row's `key=value|key=value` as a Dictionary of strings, sent with the
## regiment (ARMY_STANCE's stance). A list, not a dictionary, because the
## order of the entries is the order they are shown in.
var army_orders: Array = []
## data/army/army_carry_loads.csv: [{days, pace_permille, label}], days ascending.
var army_carry_loads: Array = []
## data/army/army_group_names.csv: the armies' default names in order of use
## ("1st Army", …; ArmyGroups.form takes the first not in use).
var army_group_names: Array = []
## data/army/army_hostile_stances.csv: the stances whose regiments cut supply lines.
var army_hostile_stances: Array[String] = []
## data/battle/battle_outcomes.csv: the five
## result tiers in ascending eff_min, {tier, eff_min, eff_max,
## attacker_loss_permille, defender_loss_permille, wounded_share_permille,
## attacker_morale, defender_morale, rout, siege} — whole numbers; rout is
## "attacker" / "defender" / "none"; siege (optional column) is what an
## assault's round of the tier does to the siege: "repulsed", "breach" or "".
var battle_outcomes: Array[Dictionary] = []
## data/battle/battle_stances.csv: stance -> {label, defence_permille,
## morale_decay_permille, retreat_odds_permille, retreats_on_contact (bool)}.
var battle_stances: Dictionary = {}
var parley_clauses: Dictionary = {}
## Duel fates for the loser, in file order: {fate, weight}.
var duel_fates: Array = []
var prisoner_terms: Dictionary = {}
var battle_formations: Dictionary = {}
var battle_orders: Dictionary = {}
var battle_behaviors: Dictionary = {}
## data/battle/tactics.csv: tactic -> its row, in the order they are offered.
var battle_tactics: Dictionary = {}
## data/battle/tactic_matchups.csv: tactic -> foe's tactic -> its attack per mille.
var battle_tactic_matchups: Dictionary = {}
var battle_events: Dictionary = {}
var battle_event_choices: Array[Dictionary] = []
## data/battle/ai_doctrines.csv: host role -> {greed_permille, caution_permille,
## dist_cost, engage_odds_permille, retreat_morale, town_bonus, target_kinds (the
## kinds of target it may take), leave_after_days (0: never), hold_days and
## garrison_permille (EnemyGarrison)} and the siege's
## per-tactic shares SIEGE_DOCTRINE (SiegeTactics.plan).
var ai_doctrines: Dictionary = {}
const SIEGE_DOCTRINE := ["siege_blockade_permille", "siege_mine_permille", "siege_bombard_permille",
	"siege_ladders_permille", "siege_engines_permille"]
## data/battle/town_militia.csv: a besieged town's militia by works, in file
## order: [{works, arm, men_permille, men_cap}].
var town_militia: Array[Dictionary] = []
## data/battle/siege_tactics.csv: works -> {stores_days, bombard_damage}.
var siege_tactics: Dictionary = {}
## data/battle/siege_entries.csv: route group (or "countryside") -> the
## raw share of a town's food an entry of it carries.
var siege_entries: Dictionary = {}
## The pack's military/raid_hosts.csv in file order: [{host_code,
## regiments (Array of regiment codes), camp_day, appear_day, role, start_x, start_y,
## stays_if_flag (optional column, "" when absent)}].
## Cleared by MapPackLoader.load_map.
var raid_hosts: Array[Dictionary] = []
## data/story/event_presenters.csv: an event id or an event category -> the council
## seat whose holder brings that event before the crown
## (every event waits on the table as a minister's matter); an id wins.
var event_presenters: Dictionary = {}
## data/army/army_formations.csv, by min_fit_permille: [{figures, min_fit_permille,
## slots: [Vector2]}] — how many tin figures a regiment's WAR ROOM piece and its
## folio's diagram show by its strength (WarFolio.figures).
var army_formations: Array = []
## data/army/army_split.csv: the arms a
## regiment splits into, in file order: [{arm, start_ring, code_word,
## label_word, pooled}]; a POOLED arm is one unit a kingdom, at its capital.
var army_split: Array = []
## data/army/army_scouting.csv:
## arm -> {scout_km, arc_deg}, the sector a marching crown unit sees ahead of it
## (Sighting.scout_shape).
var army_scouting: Dictionary = {}
## data/army/task_kinds.csv: kind -> {label, needs_target: bool,
## default_encounter, allowed_encounters: Array}.
var task_kinds: Dictionary = {}
## data/army/army_clearance.csv: arm -> the clearance radius in whole metres.
var army_clearance: Dictionary = {}
## data/army/unit_footprints.csv: arm -> its calibrated circles and fixed ten-home extents, in simulation metres.
var unit_footprints: Dictionary = {}
## data/army/army_camp_blocked.csv: terrain -> true where no unit makes camp (ArmyGround).
var army_camp_blocked: Dictionary = {}
## data/army/army_speed.csv: arm -> km a day (int), the arm's own march
## (ArmyRoute.base_pace_km).
var army_speed: Dictionary = {}
## data/army/army_height_supply.csv: [{tier, min_height, supply_permille}],
## highest min_height first (Elevation.tier_of reads the first it reaches).
var army_height_supply: Array = []
## data/army/army_morale_bands.csv: [{min_score, band}], highest min_score first
## (ArmyStores.morale_band reads the first it reaches). A band's words: locale
## army.morale.<band>.
var army_morale_bands: Array = []
## data/army/war_plan_kinds.csv: kind -> {label, tool_key, gesture, head, teeth,
## pen, name_default, cut} — the staff's stroke kinds (WAR ROOM plans), in file
## order.
var war_plan_kinds: Dictionary = {}
## data/screens/war_room/war_palette.csv: key -> Color (WAR ROOM).
var war_palette: Dictionary = {}
## data/screens/war_room/war_drills.csv, file order: [{key, clip, label, arms: PackedStringArray}].
var war_drills: Array = []
## data/screens/war_room/war_equipment.csv, file order: [{arm, part, label, note}].
var war_equipment: Array = []
## data/screens/war_room/war_folio_sections.csv, file order: [{key, label}].
var war_folio_sections: Array = []
## data/economy/workshop_rates.csv: [{rate_permille, word, ledger_label}], lowest
## rate first — the rates WORKSHOP_RATE accepts and how each is said
## (WorkshopSystem).
var workshop_rates: Array = []
## data/economy/building_inputs.csv: building code -> [{good, units}] in file order,
## what one standing building eats a month (IndustrySystem). A building with no rows
## eats nothing.
var building_inputs: Dictionary = {}
## data/intel/courier_kinds.csv: kind -> {speed_permille, fee_gold, offered}.
var courier_kinds: Dictionary = {}
## data/realm/laws.csv: law_code -> {law_code,
## tab, group, label, kind, values (a range's is [min, max] ints), default,
## scope, gold_cost, cooldown_ticks, cost_ops}; `law_order` is the file order.
var laws: Dictionary = {}
var law_order: Array = []
## data/realm/law_effects.csv: rows as read, in file order (law_code, value, channel,
## target, amount, timing, share, reason).
var law_effects: Array = []
## data/realm/development_axes.csv: rows
## as read (axis, tier, min_score, hysteresis, label).
var development_axes: Array = []
## data/realm/development_tier_effects.csv: rows as read (axis, tier, channel,
## target, amount, timing, reason); `amount` as `LawEffects.amount_of`.
var development_tier_effects: Array = []
## data/realm/honour_bound_options.csv: law_code -> [values] a realm at the
## `honour_bound` flag may not decree.
var honour_bound_options: Dictionary = {}
## The LEDGER's ontology:
## rows as read, in file order.
var ledger_lenses: Array = []
var ledger_types: Array = []
var ledger_links: Array = []
var ledger_actions: Array = []
var ledger_loops: Array = []
## data/ledger/ledger_clusters.csv, in file order: {cluster, label, colour (a
## ledger_palette.csv key), at (Vector3, the anchor), lens (the lens chip it
## answers to)}.
var ledger_clusters: Array = []
## key -> Color (data/screens/ledger/ledger_palette.csv).
var ledger_palette: Dictionary = {}
## data/ledger/ledger_governance.csv: flow_type -> {seat, skill, base_permille,
## skill_mid, skill_step_permille, min_permille, max_permille, label, books,
## ledger_type} (Governance). `books`: whether the flow keeps books
## an audit can read (LEDGER_AUDIT refuses one without);
## `ledger_type`: the LEDGER type its instances are drawn as (the flow's own
## name when empty; the works are drawn on the artisans).
var ledger_governance: Dictionary = {}
## data/ledger/ledger_static_nodes.csv:
## single nodes written down — {node_id, type_id, label, note}; the type's
## row names the instance list `static`.
var ledger_static_nodes: Array = []
## data/ledger/ledger_static_links.csv: single edges written down — {link_id, from,
## to, flow (-1 when blank), note}; the link type's row names the reader `static`.
var ledger_static_links: Array = []
## data/screens/map3d/courier_art.csv: kind -> its row (size, stride_m); its model and its
## painting are GameArt's tables.
var courier_art: Dictionary = {}
## data/intel/intel_facts.csv: key -> {label, round_to, tiers}.
var intel_facts: Dictionary = {}
## data/intel/spy_difficulty.csv: key -> per mille added to a spy's quality roll.
var spy_difficulty: Dictionary = {}
## data/economy/road_speed.csv: key -> per mille (road, trail, offroad, river, sea, tier_<tier>).
var road_speed: Dictionary = {}
## data/world/weather.csv: kind -> {speed_permille, icon, label, road_words, and the look: overcast,
## wet, mud, snow, rainfall, snowfall, gust (0..1)}, in the file's order.
var weather_kinds: Dictionary = {}
## data/world/weather_odds.csv: "season|tier" -> {kind: weight}, kinds in weather_kinds' order.
var weather_odds: Dictionary = {}
## data/world/landmark_names.csv: kind ("high"|"low") -> patterns in file order.
var landmark_names: Dictionary = {}
## data/economy/manor_buildings.csv: building_code -> {label, tier, land, prereq, cost_gold, civil_cost,
## build_days, tax_bonus, output_bonus, defence_bonus, church_bonus,
## *_per_tick, produce_good, produce_units} — what a manor can raise, what
## the work takes in civil goods, how long it takes and what it does once it
## stands.
var manor_buildings: Dictionary = {}
## data/economy/goods_economy.csv: good_code -> {pool, price_gold, growth_permille};
## goods_economy_defaults.csv: tag -> the same, for a
## good the table does not name.
var goods_economy: Dictionary = {}
var goods_economy_defaults: Dictionary = {}
## data/economy/manor_focus.csv: focus_code -> {label, good_code, biomes, coast,
## yield_per_1000, switch_cost_gold, transition_ticks} — the
## chief goods a manor may work at, in file order.
var manor_focus: Dictionary = {}
## data/economy/manor_estates.csv rows, in file order then ascending by min_people:
## the estate a manor is by its industry (focus_code) and its people 
## — the manor card's size; its painting is GameArt's.
var manor_estates: Array[Dictionary] = []
## data/screens/ui/goods_palette.csv: a good's first tag -> the colour its province wears
## in the ECONOMY view.
var goods_palette: Dictionary = {}
## data/screens/ui/terrain_palette.csv: key -> "#rrggbb" for the terrain the game draws
## itself (MapTerrain): land tints per biome, sea, lake, and line colours.
var terrain_palette: Dictionary = {}
var events: Array[Dictionary] = []
var events_by_id: Dictionary = {}
var event_choices: Array[Dictionary] = []
## The scripted chapters (data/story/chapter_events.csv). They are NOT in `events`
## — the random roll samples that pool by weight and a chapter beat must
## never be sampled; it is fired by id, off the chain. `events_by_id` holds
## both, because EventSystem._fire looks a beat up by id either way.
var chapter_events: Array[Dictionary] = []
var chapter_event_choices: Array[Dictionary] = []
## branch_id -> the ordered rules of data/story/chapter_branches.csv. The `branch:`
## effect op schedules the first rule whose `requires` holds.
var chapter_branches: Dictionary = {}
## The rules of data/story/chapter_arcs.csv in file order: how each of the chapter's
## stories ends (ChapterArcs).
var chapter_arcs: Array[Dictionary] = []
## The rows of data/story/chapter_cards.csv in file order: the chapter's full-screen cards
## (ChapterCards).
var chapter_cards: Array[Dictionary] = []
## The rows of data/council/concerns.csv in file order: when a minister worries about a
## figure (ConcernScanner).
var concerns: Array[Dictionary] = []
## The rows of data/story/arc_beats.csv: the branch an ended story brings before the
## council, and the first month it may come (ChapterArcs).
var arc_beats: Array[Dictionary] = []
## The factions (FactionSystem): faction_id -> its row of data/council/factions.csv;
## stage_code -> its row of faction_escalation.csv; the rows of faction_leverage.csv
## and of faction_beats.csv, the beats a faction brings before the council
## (one without a stage is an ending).
var factions: Dictionary = {}
var faction_stages: Dictionary = {}
var faction_leverage: Array[Dictionary] = []
## What each faction asks for, in its order (FactionOrders): the rows of faction_demands.csv.
var faction_demands: Array[Dictionary] = []
var faction_beats: Array[Dictionary] = []
var world_rules: Dictionary = {}
var claim_types: Dictionary = {}
## event_id -> scene prose from game_story/RANDOM_EVENTS.md (see StorySource), with
## {player_realm}-style tokens filled from the loaded pack. Read this one.
var event_scenes: Dictionary = {}
## event_id -> the title from its heading in the story document, shown on the
## audience window's banner. Authored like the scene, never a template key.
var event_titles: Dictionary = {}
## The same scenes exactly as authored, tokens unfilled — the source every
## re-fill starts from, so loading a second pack cannot compound substitutions.
var event_scenes_authored: Dictionary = {}
var facts: Array[Dictionary] = []
## Azgaar world import (tools/map_import/import_azgaar.gd), keyed by *_code. These
## belong to the LOADED MAP PACK, not to data/ — see MapPackLoader.load_map.
var kingdoms: Dictionary[String, Kingdom] = {}
var provinces: Dictionary[String, Province] = {}
var burgs: Dictionary[String, Burg] = {}
## kingdom_code -> Array of PackedVector2Array: each kingdom's closed border
## loops in native map coordinates (borders.csv, read by MapOwnership).
var borders: Dictionary = {}
## province_code -> Array[PackedVector2Array]: each province's own outline.
## A kingdom's CURRENT border is the merge of the ones it holds — see
## MapOwnership. `borders` above stays the pack's starting kingdom outlines.
var province_borders: Dictionary = {}
## Province.id -> the same objects as `provinces`. Hit-testing reads
## a province id out of the index bitmap on every mouse move, so this saves
## a linear scan there.
var provinces_by_id: Dictionary[int, Province] = {}
## Map objects, keyed by *_code. Route and river rows carry
## two derived fields set at load: polyline (PackedVector2Array) and bbox
## (Rect2), so hit-testing never re-parses text.
var routes: Dictionary = {}
var rivers: Dictionary = {}
var markers: Dictionary = {}
## biome_id (int) -> row.
var biomes: Dictionary = {}
## width/height/distance_unit/distance_scale/population_rate as strings.
var map_info: Dictionary = {}
## The pack's terrain geometry (geography/vertices.csv and
## cells.csv): vertex_id -> Vector2, and cell_id -> row with vertex_ids and
## neighbor_ids as PackedInt32Array, height as float, biome_id as int, water
## as "" (land) / "ocean" / "lake". MapTerrain builds the mesh from these.
var vertices: Dictionary = {}
var cells: Dictionary = {}
## geography/coasts.csv rows (kind land|lake, feature_id, loop, points) with
## polyline and bbox set at load, like routes and rivers.
var coasts: Array[Dictionary] = []
## Available map packs from data/world/maps.csv, keyed by map_id.
var maps: Dictionary = {}
## The currently loaded pack (MapPackLoader.load_map).
var map_id: String = ""
var index_texture_path: String = ""
var province_texture_path: String = ""
var biome_texture_path: String = ""
## data/world/maps.csv sea_texture: world_sea_distance.png, every pixel its
## distance to land in native px (MapIndex.bake_sea_distance); Map3DLayerSea.
var sea_texture_path: String = ""

## data/world/maps.csv relief_texture:
## the pack's baked height field (MapIndex.bake_relief, tools/bake_relief.gd);
## the war room's table and its chart read the land from it. "" when unbaked.
var relief_path: String = ""
## data/world/maps.csv cell_texture: world_cell_index.png, R | G<<8 = the land
## cell under a pixel (white = water) — how a click finds its manor.
var cell_texture_path: String = ""
## realm slot -> this map's kingdom_code (maps/<id>/realm_bindings.csv).
var realm_bindings: Dictionary = {}
## province_code -> the authored house holding it (maps/<id>/house_bindings.csv,
## hand-maintained like realm_bindings). Unbound provinces are held by a house
## named after their capital town — see MapObjects.house_of.
var house_bindings: Dictionary = {}
## arms key -> the art it wears, as maps/<id>/arms_bindings.csv writes it (a
## res:// path or the <pack>/<key> shorthand; optional, hand-maintained): pins
## a kingdom or a house to a chosen coat of arms, from this pack or any other.
## HouseArms (scripts/common/) turns the value into a path and reads it first.
var arms_bindings: Dictionary = {}
## maps/<id>/political/manors.csv: cell_id (int) -> {manor_code, label,
## province_code, burg_code, culture_code} — one named manor per land cell,
## forged by tools/bake_manors.gd (ManorNames); maps/<id>/manor_name_overrides.csv
## (cell_id,label), hand-maintained, replaces labels last. MANOR_SYSTEM.md §1.
var manors: Dictionary = {}
## manor_code -> cell_id, and lower-cased label -> cell_id, for orders that
## name a manor ("buy Ashcombe").
var manor_by_code: Dictionary = {}
var manor_by_label: Dictionary = {}
## maps/<id>/landmark_name_overrides.csv (optional): cell id -> name.
var landmark_name_overrides: Dictionary = {}
## Every pack table by domain and area: world_tables[domain][area][code] -> row.
## The named fields above (routes, rivers, markers, biomes) are the SAME
## Dictionary objects. Kingdoms, provinces and towns are not here: each is one object of
## all its tables (Kingdom, Province, Burg).
var world_tables: Dictionary = {}
## economy/deals.csv:
## the export's trade flows in FILE order, {seller_type, seller, buyer_type,
## buyer, good, units (float), price (float)} — a month's units, read by
## MarketSystem through live ownership. Cleared by MapPackLoader.load_map.
var deals: Array = []

## [domain, area, required columns, key columns, key separator]. A table absent
## from a pack simply loads as {} (the ledger reads null for its paths).
const WORLD_TABLE_SPECS := [
	["political", "diplomacy", ["kingdom_code", "other_code", "stance"], ["kingdom_code", "other_code"], ">"],
	["political", "campaigns", ["kingdom_code", "label"], ["kingdom_code", "label"], ":"],
	["economy", "goods", ["good_code", "label"], ["good_code"], ""],
	["economy", "markets", ["market_id", "center_burg"], ["market_id"], ""],
	["economy", "market_goods", ["market_id", "good_code"], ["market_id", "good_code"], ":"],
	["economy", "production", ["burg_code", "good_code"], ["burg_code", "good_code"], ":"],
	["military", "regiments", ["regiment_code", "kingdom_code"], ["regiment_code"], ""],
	["military", "unit_types", ["unit_code"], ["unit_code"], ""],
	["society", "cultures", ["culture_code", "label"], ["culture_code"], ""],
	["society", "religions", ["religion_code", "label"], ["religion_code"], ""],
	["society", "zones", ["zone_code", "label", "type"], ["zone_code"], ""],
]

func world_table(domain: String, area: String) -> Dictionary:
	return (world_tables.get(domain, {}) as Dictionary).get(area, {})

func world_row(domain: String, area: String, code: String) -> Dictionary:
	return world_table(domain, area).get(code, {})

## A good's pool, whole-gold price and monthly growth per mille: its own
## row, else its first tag's default row, else civil at 1 gold growing 0.
func goods_economy_of(good_code: String) -> Dictionary:
	var row: Dictionary = goods_economy.get(good_code, {})
	if row.is_empty():
		var tags := String(world_row("economy", "goods", good_code).get("tags", "")).split("|", false)
		if not tags.is_empty():
			row = goods_economy_defaults.get(String(tags[0]), {})
	if row.is_empty():
		return {"pool": "civil", "price_gold": 1, "growth_permille": 0}
	return {"pool": String(row.get("pool", "civil")),
		"price_gold": int(float(row.get("price_gold", 1))),
		"growth_permille": int(float(row.get("growth_permille", 0)))}

func register_table(domain: String, area: String, table: Dictionary) -> void:
	if not world_tables.has(domain):
		world_tables[domain] = {}
	world_tables[domain][area] = table

## The default map pack's id straight from data/world/maps.csv (is_default = 1,
## else the first row) — for tools that run before any repository loads,
## so none of them names a pack.
static func default_pack_id(maps_csv: String = "res://data/world/maps.csv") -> String:
	var first := ""
	for row: Dictionary in DataCsv.parse_csv(maps_csv, ["map_id"]):
		if first == "":
			first = String(row["map_id"])
		if String(row.get("is_default", "")) == "1":
			return String(row["map_id"])
	return first

## Where pack `id`'s 3D build lives ("" = the loaded map): its maps.csv
## `map3d_dir`, else res://assets/3D/terrain/<id>.
func map3d_dir(id: String = "") -> String:
	var key := id if id != "" else map_id
	var row: Dictionary = maps.get(key, {})
	var d := String(row.get("map3d_dir", ""))
	return d if d != "" else "res://assets/3D/terrain/%s" % key

## Where a pack's built 3D WORLD SCENE lives (every scene is
## under scenes/, assets/ holds art): scenes/map3d/worlds/<id>.tscn. The build
## writes it there; its data — the Terrain3D regions, textures, bake, layers,
## rivers and manifest — stays in map3d_dir (Map3DWorldLoader.data_dir).
const MAP3D_WORLDS := "res://scenes/map3d/worlds"


func map3d_scene(id: String = "") -> String:
	return map3d_scene_of(id if id != "" else map_id)


static func map3d_scene_of(pack_id: String) -> String:
	return MAP3D_WORLDS.path_join(pack_id + ".tscn")


## map3d_dir straight from data/world/maps.csv, for tools that run before any
## repository loads.
static func map3d_dir_of(pack_id: String, maps_csv: String = "res://data/world/maps.csv") -> String:
	for row: Dictionary in DataCsv.parse_csv(maps_csv, ["map_id"]):
		if String(row["map_id"]) == pack_id and String(row.get("map3d_dir", "")) != "":
			return String(row["map3d_dir"])
	return "res://assets/3D/terrain/%s" % pack_id

## Only what the interface's LOOK reads — balance, the palettes, the font
## roles' sizes, the resource icons' words — for the editor, where the session is a placeholder and the @tool look classes (the war table's
## paper, brass and seal, the icons) still draw their scenes. Null on failure.
static func load_look(dir: String) -> DataRepository:
	var repo := DataRepository.new()
	if not DataCsv.check_index(dir):
		return null
	repo.balance = DataCsv.load_balance(dir)
	if repo.balance.is_empty():
		return null
	if not repo._load_look_tables(dir):
		return null
	if not repo.__read_word_rows(dir) or not repo.key_words(false):
		return null
	return repo

func _load_look_tables(dir: String) -> bool:
	if not load_if_present(DataCsv.table_path(dir, "political_palette"), ["key", "color"],
			func(r): palette[r["key"]] = r["color"]):
		return false
	if not load_if_present(DataCsv.table_path(dir, "chart_palette"), ["key", "color"],
			func(r): chart_palette[r["key"]] = r["color"]):
		return false
	if not load_if_present(DataCsv.table_path(dir, "ui_table_palette"), ["key", "color"],
			func(r): ui_table_palette[r["key"]] = r["color"]):
		return false
	if not load_if_present(DataCsv.table_path(dir, "ui_fonts"), ["role", "size_scale", "title_case"],
			func(r): ui_fonts[r["role"]] = r):
		return false
	if not load_if_present(DataCsv.table_path(dir, "title_entrance"), ["node", "kind", "delay_ms", "duration_ms", "lift_px", "ease", "step_ms"],
			func(r): title_entrance.append(r)):
		return false
	if not load_if_present(DataCsv.table_path(dir, "resource_icons"), ["key", "label", "icon", "tooltip"],
			func(r): resource_icons[r["key"]] = r):
		return false
	return true

static func load_all(dir: String) -> DataRepository:
	var repo := DataRepository.new()
	if not repo._load(dir):
		return null
	return repo

func _load(dir: String) -> bool:
	if not DataCsv.check_index(dir):
		return false
	balance = DataCsv.load_balance(dir)
	if balance.is_empty():
		return false
	if not DataLoad.court_and_story(self, dir):
		return false
	if not _load_look_tables(dir):
		return false
	if not DataLoad.cards_and_ground(self, dir):
		return false
	if not DataLoad.laws_and_ledger(self, dir):
		return false
	if not DataLoad.intel_and_battle(self, dir):
		return false
	if not DataLoad.army_and_world(self, dir):
		return false
	if not __read_word_rows(dir) or not key_words(false):
		return false
	# A campaign always has a world under it; which one is data, not code.
	if not maps.is_empty() and not MapPackLoader.load_map(self, default_map_id()):
		return false
	return true

## The map a fresh campaign opens on: the is_default row, else the first
## row in file order (Dictionary keeps insertion order, so this is stable).
func default_map_id() -> String:
	for id: String in maps:
		if String(maps[id].get("is_default", "")) == "1":
			return id
	return String(maps.keys()[0]) if not maps.is_empty() else ""

## The province with this Province.id, or null. Rebuilds the
## index when it has fallen out of step with `provinces` — a repo assembled
## by hand (test fixtures, a future mod loader) sets `provinces` wholesale
## and would otherwise silently look empty here.
func province_by_id(pid: int) -> Province:
	if provinces_by_id.size() != provinces.size():
		provinces_by_id.clear()
		for one: Province in provinces.values():
			provinces_by_id[one.id] = one
	return provinces_by_id.get(pid)


## A town's name; its code for one the pack lacks.
func burg_label(code: String) -> String:
	return burgs[code].label if burgs.has(code) else code


func province_label(code: String) -> String:
	return provinces[code].label if provinces.has(code) else code


## The province a town lies in as the pack has it, "" for no such town.
func province_of_burg(code: String) -> String:
	return burgs[code].province_code if burgs.has(code) else ""


## A kingdom's capital town, null when the pack gives it none.
func capital_of(kingdom_code: String) -> Burg:
	return burgs.get(kingdoms[kingdom_code].capital_burg) if kingdoms.has(kingdom_code) else null

## A realm slot resolved through the loaded map. Anything that is not a slot
## passes through unchanged — a literal kingdom_code, or facts.csv subjects
## like "world"/"realm"/a character id.
func resolve_realm(slot: String) -> String:
	return String(realm_bindings.get(slot, slot))

## The display name of the kingdom a slot binds to — "player_realm" ->
## "Kelvarn". Falls back to the kingdom_code, then to the slot itself, so an
## unbound slot degrades to something readable instead of blank.
func realm_label(slot: String) -> String:
	var code := resolve_realm(slot)
	if kingdoms.has(code) and kingdoms[code].label != "":
		return kingdoms[code].label
	return code if code != "" else slot

## Substitutes {player_realm}, {raider_realm}, ... in authored prose with the
## bound kingdom's label. Authored text never spells a kingdom's name, so a
## re-export that renames the world only touches realm_bindings.csv. Follows
## the {season}/{year} convention templates.csv already uses. Unknown tokens
## are left alone — nothing here can fail on a typo.
func fill_realms(text: String) -> String:
	if text.find("{") < 0:
		return text
	var out := text
	for slot: String in realm_bindings:
		out = out.replace("{%s}" % slot, realm_label(slot))
	return out

## The realm labels as format() vars, for template text that already goes
## through String.format (see TemplateVoicer).
func realm_vars() -> Dictionary:
	var out: Dictionary = {}
	for slot: String in realm_bindings:
		out[slot] = realm_label(slot)
	return out


## Authored content names slots (player_realm, raider_realm, ...) rather than
## the codes a particular Azgaar export happened to generate. Resolving once
## here keeps every consumer downstream seeing a concrete kingdom_code. The
## authored slot is kept alongside so re-resolving against a different map
## still works.
func resolve_realm_slots() -> void:
	for r in roles:
		r["kingdom_slot"] = r.get("kingdom_slot", r.get("kingdom", ""))
		r["kingdom"] = resolve_realm(String(r["kingdom_slot"]))
	for r in founding:
		r["kingdom_slot"] = r.get("kingdom_slot", r.get("kingdom", ""))
		r["kingdom"] = resolve_realm(String(r["kingdom_slot"]))
	for r in facts:
		r["subject_slot"] = r.get("subject_slot", r.get("subject", ""))
		r["subject"] = resolve_realm(String(r["subject_slot"]))
	# Any authored cell may name a realm by slot, so fill every table that
	# reaches the player rather than listing columns — a new prose column
	# should not have to be remembered here. Cells with no "{" are untouched,
	# so ids and numbers cannot be caught by this.
	for rows in [roles, founding, facts, relationships, templates, events,
			event_choices, chapter_events, chapter_event_choices, battle_event_choices]:
		for r: Dictionary in rows:
			_fill_row_realms(r)
	# game_story/RANDOM_EVENTS.md scenes are loaded before any map is, so they are filled
	# here rather than at parse time — and from the authored copy, so swapping
	# packs mid-session re-fills rather than compounding.
	for id: String in event_scenes_authored:
		event_scenes[id] = fill_realms(String(event_scenes_authored[id]))

## Every choice the kernel may resolve — the random pool's and the scripted
## chapters'. Concatenated on the spot rather than cached, so a test fixture
## that replaces `event_choices` wholesale is still the truth the kernel reads.
func event_choices_all() -> Array[Dictionary]:
	return event_choices + chapter_event_choices


## Whether one of the rules of `branch` opens `event_id`. A rule may open nothing (an empty
## event_id), and nothing is no event.
func branch_opens(branch: String, event_id: String) -> bool:
	return event_id != "" and (chapter_branches.get(branch, []) as Array).any(func(rule: Dictionary) -> bool:
		return String(rule["event_id"]) == event_id)


## Fills realm tokens in every string cell of one row, keeping the authored
## text under "_authored" so a second load_map re-fills from the original
## rather than substituting into already-substituted text.
func _fill_row_realms(r: Dictionary) -> void:
	var authored: Dictionary = r.get("_authored", {})
	if authored.is_empty():
		for col: String in r:
			if col == "_authored" or not (r[col] is String):
				continue
			if String(r[col]).find("{") >= 0:
				authored[col] = String(r[col])
		if authored.is_empty():
			return
		r["_authored"] = authored
	for col: String in authored:
		r[col] = fill_realms(String(authored[col]))

## A person's authored row (founding_council.csv, roles.csv), {} for an id neither holds.
func person_row(id: String) -> Dictionary:
	if __person_rows.is_empty():
		for rows: Array in [founding, roles]:
			for r: Dictionary in rows:
				__person_rows[String(r["id"])] = r
	return __person_rows.get(id, {})


var __person_rows: Dictionary = {}


## The authored columns the translation table mirrors (data/words/words.csv: table,
## field — the repository's member holding its rows, a list or a dictionary by
## code — key, columns, prefix; I18N.md §4, "Data"). Each row of a listed table gets
## its line's key under WORDS_KEY: the prefix, then each key column's value in
## lower case ("any" when empty) — `#` is the row's count among the rows
## before it with the same values — then a cell is that key + "." + column
## (Words.data_line). tools/words/data_words.py writes the same keys into
## locale/en.po. False with last_error when the manifest names a table or a
## column the repository does not hold. `pack` keys the map pack's tables (a
## `table` written "<domain>/<area>", load_map), else the tables under data/.
func key_words(pack: bool) -> bool:
	for m: Dictionary in word_rows:
		var table := String(m["table"])
		if table.contains("/") != pack:
			continue
		var rows: Variant = mirrored_rows(m)
		if not (rows is Array):
			last_error = "words.csv: %s is not a member holding rows" % m["field"]
			return false
		var seen := {}
		for r: Variant in rows:   # a table's dictionary, or a WordedRow
			var parts: Array = [String(m["prefix"])]
			for col: String in String(m["key"]).split("|"):
				if col == "#":
					var so_far := ".".join(parts)
					parts.append(str(int(seen.get(so_far, 0))))
					seen[so_far] = int(seen.get(so_far, 0)) + 1
				elif not col in r:
					last_error = "words.csv: %s has no column %s" % [table, col]
					return false
				else:
					parts.append(words_part(str(r[col])))
			if r is WordedRow:
				(r as WordedRow).words_key = ".".join(parts)
			else:
				r[WORDS_KEY] = ".".join(parts)
	return true


## The manifest's rows, data/words/words.csv.
var word_rows: Array = []


func __read_word_rows(dir: String) -> bool:
	word_rows = DataCsv.parse_csv(DataCsv.table_path(dir, "words"), ["table", "field", "key", "columns", "prefix", "ops"])
	return true


## The rows a manifest row mirrors: a map pack's table ("economy/goods"), else
## the member its `field` names; null when there is no such member.
func mirrored_rows(m: Dictionary) -> Variant:
	var table := String(m["table"])
	var held: Variant = world_table(table.get_slice("/", 0), table.get_slice("/", 1)) if table.contains("/") \
		else get(String(m["field"]))
	return (held as Dictionary).values() if held is Dictionary else held


## The row field holding a mirrored row's key (key_words).
const WORDS_KEY := "_words"


## A mirrored cell as the kernel hands it on: a message whose key is the
## cell's line (Words.text words it, realm names filled), so a saved message
## keeps the key and reads in the current language; the cell as it stands for
## a row with no key (a fixture's) or an empty cell.
static func authored(row: Dictionary, column: String) -> Variant:
	var key := String(row.get(WORDS_KEY, ""))
	var cell := String(row.get(column, ""))
	if key == "" or cell == "":
		return cell
	return Msg.make(key + "." + column)


## An order's name; its code for one the tables lack.
func action_named(code: String) -> Variant:
	return actions[code].named() if actions.has(code) else code


## The label of `code`'s row in `table` (code -> row, mirrored), as authored
## hands it on; the code itself for one the table lacks.
static func label_of_code(table: Dictionary, code: String) -> Variant:
	return authored(table[code], "label") if table.has(code) else code


## The key the reasons of a mirrored cell of effect ops stand under (words.csv's
## `ops` column; EventEffects.apply adds the op's place): "" for a row with no key.
static func ops_line(row: Dictionary, column: String) -> String:
	var key := String(row.get(WORDS_KEY, ""))
	return "" if key == "" else key + "." + column


## A key column's value as a part of a line's key: lower case, every other
## character than a-z, 0-9 and _ as _, "any" when empty.
static func words_part(value: String) -> String:
	if value == "":
		return "any"
	var out := ""
	for ch: String in value.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" else "_"
	return out


## Sink for data/army/army_matchups.csv: appends one {vs, attack, defense} row
## under its arm in army_matchups, in file order.
func add_matchup(r: Dictionary) -> void:
	if not army_matchups.has(String(r["arm"])):
		army_matchups[String(r["arm"])] = []
	(army_matchups[String(r["arm"])] as Array).append({"vs": String(r["vs_arm"]),
		"attack": int(r["attack_permille"]), "defense": int(r["defense_permille"])})

func add_weather_odds(r: Dictionary) -> void:
	var w: Dictionary = {}
	for kind: String in weather_kinds:
		w[kind] = int(r.get(kind, "0"))
	weather_odds["%s|%s" % [String(r["season"]), String(r["tier"])]] = w

## One laws.csv row: `values` is parsed by `kind` (a range's "min|max" becomes
## two ints; a toggle's and a choice's are the allowed names in order).
func add_law(r: Dictionary) -> void:
	var code := String(r["law_code"])
	var kind := String(r["kind"])
	var parts := String(r["values"]).split("|")
	var values: Array = []
	for p: String in parts:
		values.append((int(p) as Variant) if kind == "range" else p)
	laws[code] = {"law_code": code, "tab": String(r["tab"]), "group": String(r["group"]),
		"label": String(r["label"]), "kind": kind, "values": values,
		"default": String(r["default"]), "scope": String(r["scope"]),
		"gold_cost": int(r["gold_cost"]), "cooldown_ticks": int(r["cooldown_ticks"]),
		"cost_ops": String(r["cost_ops"])}
	law_order.append(code)

## Loads a live-gameplay CSV that is nonetheless allowed to be genuinely
## absent (future saves/mods may not ship it yet). A missing file is not an
## error. A present-but-malformed file is:
## a parse failure is never silently swallowed — it fails loud through
## parse_csv's required_cols/last_error contract, same as the always-required
## files above.
func load_if_present(path: String, required_cols: Array, sink: Callable) -> bool:
	if not FileAccess.file_exists(path):
		return true
	var rows := DataCsv.parse_csv(path, required_cols)
	if DataRepository.last_error != "":
		return false
	for r in rows:
		sink.call(r)
	return true

const LOCOMOTION_COLUMNS: Array[String] = ["arm", "turn_q", "contact_um", "radius_m", "clips",
	"all_turns", "march_stop_phases", "march_start_phases", "hold_clip", "hold_phases", "stride_m", "provider",
	"plan"]

## One unit_locomotion.csv row as the policy Dictionary the kernel and the consumer read:
## integers stay int, phase lists are `;`-separated floats, the provider and its plan become res:// paths.
## {} when a number or flag does not parse (a typo must not read as phase 0.0).
static func locomotion_row(r: Dictionary) -> Dictionary:
	var numbers: Array[String] = [String(r.stride_m)]
	for col: String in ["march_stop_phases", "march_start_phases", "hold_phases"]:
		numbers.append_array(String(r[col]).split(";", false))
	for t: String in numbers:
		if not t.is_valid_float(): return {}
	for col: String in ["turn_q", "contact_um", "radius_m"]:
		if not String(r[col]).is_valid_int(): return {}
	if not ["true", "false"].has(String(r.all_turns)): return {}
	var phases := func(text: String) -> Array:
		return Array(text.split(";", false)).map(func(t: String) -> float: return t.to_float())
	return {"turn_q": int(r.turn_q), "contact_um": int(r.contact_um),
		"radius_m": int(r.radius_m), "clips": Array(String(r.clips).split(";", false)),
		"all_turns": String(r.all_turns) == "true",
		"march_stop_phases": phases.call(String(r.march_stop_phases)),
		"march_start_phases": phases.call(String(r.march_start_phases)),
		"hold_clip": String(r.hold_clip), "hold_phases": phases.call(String(r.hold_phases)),
		"stride_m": String(r.stride_m).to_float(), "provider": "res://" + String(r.provider),
		"plan": "res://" + String(r.plan)}

## An order row's `key=value|key=value` params as a Dictionary of strings.
static func order_params(text: String) -> Dictionary:
	var out: Dictionary = {}
	for pair: String in text.split("|", false):
		var kv := pair.split("=", true, 1)
		if kv.size() == 2 and kv[0].strip_edges() != "":
			out[kv[0].strip_edges()] = kv[1].strip_edges()
	return out

func bal(key: String) -> float:
	assert(balance.has(key), "balance.csv missing key: " + key)
	return balance[key]


## Bumped by every forget_derived. Caches kept outside the kernel (the
## colours, arms and terrain paint in scripts/common/) compare it and drop
## what they hold when it moved, so the kernel never names them.
static var derived_generation: int = 0

## Drop every static cache derived from a repository's tables (most keyed by
## the repository's instance): a pack swap must not draw the old world, and a
## run that makes many repositories (the suite's SuiteData.repo per test) must
## not keep every one's derived tables alive.
static func forget_derived() -> void:
	derived_generation += 1
	MapManors.invalidate()
	MapEconomy.forget()
	ManorEconomy.forget()
	MarketSystem.forget()
	Elevation.forget()
	Weather.forget()
	RoadGraph.forget()
	MarchPath.forget()
	ArmyTerrain.forget_grids()
	ArmySplit.forget()
	LawEffects.forget()
	WarSheets.forget()
	WarEconomy.forget()
	MapObjects.forget()
	EnemyTargets.forget()
	Forage.forget()
