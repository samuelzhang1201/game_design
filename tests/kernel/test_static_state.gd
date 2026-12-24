extends GutTest
## Every `static var` under scripts/ is listed here with the reason it may be
## process-wide (docs/architecture/KERNEL_INTERNALS.md §4, "Static state"). What
## depends on a campaign's state is never one: it lives on the state
## (StateCache), and a screen's state on the session or its screen. A new
## `static var` fails until it is added to the one list its reason fits; a
## listed one that is gone fails too, so the lists stay true.

const SourceCode := preload("res://tests/source_code.gd")

## Derived only from the repository or the map pack, and keyed by it (or by the
## repository's derived_generation): right for every state.
const DATA := [
	"common/art/game_art.gd:_tables",
	"common/art/house_arms.gd:_seats", "common/art/house_arms.gd:_textures",
	"common/art/house_arms.gd:_borrowed", "common/art/house_arms.gd:__generation",
	"common/art/manor_palette.gd:_edges", "common/art/manor_palette.gd:__generation",
	"common/words/words.gd:__stories",
	"common/art/map_palette.gd:_color_cache", "common/art/map_palette.gd:__generation",
	"common/art/terrain_paint.gd:_mesh_cache", "common/art/terrain_paint.gd:__generation",
	"kernel/army_split.gd:_cache",
	"kernel/army_terrain.gd:_town_grid_cache", "kernel/army_terrain.gd:_road_grid_cache",
	"kernel/data_csv.gd:_index_cache", "kernel/data_repository.gd:derived_generation",
	"kernel/elevation.gd:_landmarks", "kernel/elevation.gd:_landmarks_map",
	"kernel/elevation.gd:_landmarks_computed",
	"kernel/enemy_targets.gd:_town_cells",
	"kernel/forage.gd:cache",
	"kernel/law_effects.gd:_cache",
	"kernel/manor_economy.gd:_growth",
	"kernel/map_economy.gd:_output_cache", "kernel/map_economy.gd:_burg_cell_cache",
	"kernel/map_economy.gd:_manor_cache", "kernel/map_economy.gd:_land_grid_cache",
	"kernel/map_manors.gd:_cache",
	"kernel/map_objects.gd:_estate_rows_cache",
	"kernel/march_path.gd:_cached",
	"kernel/market_system.gd:_goods_by_market", "kernel/market_system.gd:_goods_key",
	"kernel/road_graph.gd:_cached", "kernel/road_graph.gd:_cached_map",
	"kernel/road_graph.gd:_courier", "kernel/road_graph.gd:_courier_key",
	"kernel/war_economy.gd:_cache",
	"kernel/war_sheets.gd:_cache",
	"kernel/weather.gd:_tiers", "kernel/weather.gd:_tiers_map",
	"map3d/map3d_layer_trees.gd:_kept_key", "map3d/map3d_layer_trees.gd:_kept",
	"map3d/map3d_preview.gd:_repos", "map3d/map3d_preview.gd:_worlds",
	"map3d/map3d_preview.gd:_authored_tex",
	"map3d/map3d_supply_road.gd:_index",
	"map3d/map3d_world_loader.gd:_packed",
	"common/theme/ui_palette.gd:__look",
	"war_room/war_bake.gd:_opened",
	"war_room/war_pictures.gd:_pictures", "war_room/war_pictures.gd:__generation",
]

## Loaded resources and memos of pure functions of constants: scenes, materials,
## textures, decoded animation plans, solved turns, the loaded world lent to
## the view, the files the boot asked for.
const ASSETS := [
	"map3d/map3d_asset_cache.gd:_scenes", "map3d/map3d_asset_cache.gd:_models",
	"map3d/map3d_asset_cache.gd:_houses_key", "map3d/map3d_asset_cache.gd:_houses_ground",
	"map3d/map3d_asset_cache.gd:_houses", "map3d/map3d_asset_cache.gd:_farms",
	"map3d/map3d_asset_cache.gd:_streets_key", "map3d/map3d_asset_cache.gd:_streets",
	"map3d/map3d_asset_cache.gd:_quays_key", "map3d/map3d_asset_cache.gd:_quays",
	"map3d/map3d_commander_figure.gd:_cloths", "map3d/map3d_commander_figure.gd:_dyed",
	"kernel/state_record.gd:__plans",
	"common/draw/map3d_declutter.gd:_spirals", "common/draw/map3d_declutter.gd:_grids",
	"map3d/map3d_duel.gd:_spacings",
	"map3d/map3d_figure_front.gd:_fronts",
	"map3d/map3d_foot_pivot.gd:_plans",
	"map3d/map3d_locomotion_policy.gd:_cache",
	"map3d/map3d_national_flag.gd:_cloth_materials",
	"map3d/map3d_horse_pivot.gd:_plans",
	"map3d/map3d_unit_turn.gd:solved",
	"map3d/map3d_world_cache.gd:_path", "map3d/map3d_world_cache.gd:_world",
	"map3d/map3d_world_cache.gd:_lent",
	"ui/audience_backdrop.gd:_vignette", "ui/audience_backdrop.gd:_glow",
	"app/boot_loads.gd:_lanes", "app/boot_loads.gd:_held", "app/boot_loads.gd:_world",
	"common/draw/manor_badges.gd:_textures",
	"common/draw/resource_icon_set.gd:_shared",
	"common/theme/ui_palette.gd:art_cache", "common/theme/ui_palette.gd:_art_lru",
	"common/theme/ui_palette.gd:_art_bytes", "common/theme/ui_palette.gd:_art_total",
]

## Process settings and test seams: how this run is configured, not a campaign (the sky's hour is
## a look, kept from one screen's map to the next).
const SWITCHES := [
	"kernel/intel.gd:dev_all",
	"kernel/kernel.gd:check_writes", "kernel/state_record.gd:on_shared_write",
	"common/settings/map3d_quality.gd:forced",
	"map3d/map3d_view.gd:world_override", "map3d/map3d_daylight.gd:_hour", "map3d/map3d_daylight.gd:__lamps",
	"map3d/map3d_fire_shadows.gd:on", "map3d/map3d_daylight.gd:mode", "map3d/map3d_daylight.gd:__held",
	"common/settings/frame_cap.gd:forced",
	"ui/game_shell.gd:stepwise_overlays",
	"common/settings/game_settings.gd:path",
	"war_room/war_explode.gd:overrides",
]

## Counters and warn-once flags: read by tests, benches and the log, never by
## the simulation.
const INSTRUMENTS := [
	"common/draw/draw_text.gd:heard", "common/draw/draw_text.gd:listening", "common/draw/draw_text.gd:places",
	"kernel/map_coords.gd:_warned",
	"kernel/realm_economy.gd:compute_count",
	"map3d/map3d_unit_turn.gd:spent",
	"map3d/map3d_world_loader.gd:_warned",
]

## The last error of a static loader, read right after the call that set it.
const ERRORS := [
	"kernel/campaign_factory.gd:last_error",
	"kernel/data_repository.gd:last_error",
	"kernel/save_load.gd:last_error",
]

## Scoped to one call that empties it at both ends: one Ledger.galaxy's memo.
const SCOPED := [
	"kernel/ledger_resolvers.gd:_memo", "kernel/ledger_resolvers.gd:_memo_on",
]

func test_every_static_var_is_listed_with_its_reason() -> void:
	var listed := _listed()
	var found := _found()
	var unlisted: Array = found.filter(func(k: String) -> bool: return not listed.has(k))
	assert_eq(unlisted, [], "a static var with no reason: state-derived data goes on the state "
		+ "(StateCache), a screen's on the session; else list it (KERNEL_INTERNALS.md §4)")
	var gone: Array = listed.keys().filter(func(k: String) -> bool: return not found.has(k))
	assert_eq(gone, [], "listed but no longer in the code: take it off the list")


func test_each_is_listed_once() -> void:
	var seen := {}
	var twice: Array = []
	for list: Array in [DATA, ASSETS, SWITCHES, INSTRUMENTS, ERRORS, SCOPED]:
		for k: String in list:
			if seen.has(k):
				twice.append(k)
			seen[k] = true
	assert_eq(twice, [])


func _listed() -> Dictionary:
	var out := {}
	for list: Array in [DATA, ASSETS, SWITCHES, INSTRUMENTS, ERRORS, SCOPED]:
		for k: String in list:
			out[k] = true
	return out


## "folder/file.gd:name" for every `static var` under scripts/.
func _found() -> Array:
	var out: Array = []
	var re := RegEx.create_from_string("(?m)^static var (\\w+)")
	for path in _scripts_under("res://scripts"):
		for m in re.search_all(SourceCode.of(path)):
			out.append("%s:%s" % [path.trim_prefix("res://scripts/"), m.get_string(1)])
	return out


static func _scripts_under(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out.append_array(_scripts_under(dir + "/" + sub))
	return out
