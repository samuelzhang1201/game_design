extends GutTest
## The 3D map's structure (docs/architecture/MAP3D.md): no part of the map
## holds the view; no script reaches the view's parts; no script calls a map
## view by a member's name in a string; a part reads the tier, the game and the
## camera from what it was given, never through the context; each part of a unit
## piece is written by its writers only. Comments and
## strings are cut before the scan.

const SourceCode := preload("res://tests/source_code.gd")

const VIEW := "res://scripts/map3d/map3d_view.gd"
const ORDER_VIEW := "res://scripts/map3d/map3d_order_view.gd"


static func _scripts_under(dir: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		if not sub.begins_with("."):
			_scripts_under(dir + "/" + sub, out)


## The code with its strings blanked.
static func _code(path: String) -> String:
	var src := SourceCode.of(path)
	src = RegEx.create_from_string("(?s)\"\"\".*?\"\"\"").sub(src, "\"\"", true)
	return RegEx.create_from_string("\"(?:[^\"\\\\\\n]|\\\\.)*\"").sub(src, "\"\"", true)


## Names declared in `path` by `pattern` (one capture group).
static func _names(path: String, pattern: String) -> PackedStringArray:
	var out := PackedStringArray()
	for m: RegExMatch in RegEx.create_from_string(pattern).search_all(SourceCode.of(path)):
		out.append(m.get_string(1))
	return out


func _scripts() -> PackedStringArray:
	var paths := PackedStringArray()
	_scripts_under("res://scripts", paths)
	assert_gt(paths.size(), 300, "the scripts are found")
	return paths


func test_no_part_of_the_map_holds_the_view() -> void:
	var bad := PackedStringArray()
	for path in _scripts():
		if path.begins_with("res://scripts/map3d/") and path != VIEW \
				and RegEx.create_from_string("\\bMap3DView\\b").search(_code(path)) != null:
			bad.append(path)
	assert_eq(bad, PackedStringArray(), "a part gets the owners it reads at bind, never the view")


func test_no_script_reaches_the_views_parts() -> void:
	var parts := _names(VIEW, "(?m)^(?:@onready )?var (_[a-z_]+)\\s*(?::\\s*Map3D|:=\\s*Map3D)")
	parts.erase("_ctx")  # a name many parts use for their own context
	assert_gt(parts.size(), 15, "the view's parts are found")
	var re := RegEx.create_from_string("\\.(" + "|".join(parts) + ")\\b")
	var bad := PackedStringArray()
	for path in _scripts():
		if path != VIEW and re.search(_code(path)) != null:
			bad.append(path)
	assert_eq(bad, PackedStringArray(), "scripts call the view's commands, never its parts")


func test_no_script_calls_a_map_view_by_name() -> void:
	var members := PackedStringArray()
	for path: String in [VIEW, ORDER_VIEW]:
		members.append_array(_names(path, "(?m)^(?:static )?(?:@abstract )?func ([a-z][a-z_0-9]*)"))
		members.append_array(_names(path, "(?m)^signal ([a-z_]+)"))
	# the aim's fields are read typed through `aim`; the names the menus once set
	# by string are refused (the aim's own field names are too common to scan)
	members.append_array(["aiming", "aim_code", "aim_dest", "aim_waypoints", "aim_group", "supply_pick",
		"supply_preview", "position_of", "hover_cleared"])
	var re := RegEx.create_from_string("\\.(?:call|callv|call_deferred|has_method|has_signal|set|get|connect|emit_signal)\\(\\s*&?\"("
		+ "|".join(members) + ")\"")
	var bad := PackedStringArray()
	for path in _scripts():
		for m: RegExMatch in re.search_all(SourceCode.of(path)):
			bad.append("%s: %s" % [path, m.get_string(0)])
	assert_eq(bad, PackedStringArray(), "the order menus and screens call the views typed")


## The context assembles the narrow views (qual, game, cam); a part is given the ones
## it reads. Only the assemblers reach them through it: the view, the preview, the
## feed, the context itself, and an editor preview building itself (preview_build,
## set_preview) from the preview's context.
func test_no_part_reads_a_narrow_view_through_the_context() -> void:
	const ASSEMBLERS := ["map3d_view.gd", "map3d_preview.gd", "map3d_feed.gd", "map3d_context.gd"]
	var reach := RegEx.create_from_string("\\b(?:ctx|p_ctx|context|_ctx)\\.(?:qual|game|cam)\\b")
	var func_re := RegEx.create_from_string("(?m)^(?:static )?func (\\w+)\\(")
	var bad := PackedStringArray()
	for path in _scripts():
		if not path.begins_with("res://scripts/map3d/") or path.get_file() in ASSEMBLERS:
			continue
		var src := _code(path)
		var starts: Array = func_re.search_all(src)
		for m: RegExMatch in reach.search_all(src):
			var owner_name := ""
			for f: RegExMatch in starts:
				if f.get_start() < m.get_start():
					owner_name = f.get_string(1)
			if owner_name not in ["preview_build", "set_preview"]:
				bad.append("%s (%s): %s" % [path.get_file(), owner_name, m.get_string(0)])
	assert_eq(bad, PackedStringArray(), "a part gets the views it reads at bind")


## Who may write each part of a unit piece (MAP3D.md, "A unit piece"): `part` or `part.field`
## to the files that write it. A write is an assignment through the part's name
## (`piece.seat.key = …`, `walk.t0 = …`, `piece.turn = …`).
const PIECE_WRITERS := {
	"seat": ["map3d_unit_walk.gd", "map3d_unit_rig.gd"],
	"clip": ["map3d_unit_action.gd", "map3d_unit_settle.gd"],
	"lag": ["map3d_unit_rig.gd"],
	"lag.slot_of": ["map3d_march_men.gd"],
	"lag.retaken": ["map3d_march_men.gd"],
	"turn": ["map3d_unit_turn.gd"],
	"rally": ["map3d_rally.gd"],
	"build": ["map3d_formation.gd", "map3d_battle_groups.gd"],
	"battle": ["map3d_battle_groups.gd", "map3d_fall.gd"],
	"figure": ["map3d_battle_groups.gd", "map3d_fall.gd"],
	"battle.ride": ["map3d_battle_rides.gd"],
	"battle.parted": ["map3d_battle_rides.gd"],
	"battle.aside": ["map3d_battle_rides.gd"],
	"battle.yields": ["map3d_battle_rides.gd"],
	"battle.hurried": ["map3d_battle_rides.gd"],
	"figure.rider": ["map3d_battle_groups.gd", "map3d_battle_rides.gd"],
	"figure.look": ["map3d_battle_rides.gd"],
	"walk": ["map3d_battle_groups.gd", "map3d_fall.gd"],
	"figure.ease": ["map3d_unit_turn.gd"],
	"figure.pivot": ["map3d_unit_turn.gd"],
	"figure.posed": ["map3d_unit_turn.gd"],
	"figure.duels": ["map3d_duel_driver.gd"],
	"figure.duels_for": ["map3d_duel_driver.gd"],
	"looks.glow_key": ["map3d_unit_glow.gd"],
	"looks.worn": ["map3d_unit_build.gd"],
	"looks.tint": ["map3d_unit_dress.gd"],
	"looks.has_tint": ["map3d_unit_dress.gd"],
	"looks.signal_dimensions": ["map3d_battle_signals.gd"],
}


func test_each_part_of_a_unit_piece_has_its_writers_only() -> void:
	var field := RegEx.create_from_string("(?:\\.|\\b)(seat|clip|lag|rally|battle|figure|walk|looks|build)\\.(\\w+)\\s*(?:=|\\+=|-=|/=)(?!=)")
	var whole := RegEx.create_from_string("\\.(turn|rally|battle|figure)\\s*=(?!=)")
	var bad := PackedStringArray()
	var seen := 0
	for path in _scripts():
		if not path.begins_with("res://scripts/map3d/"):
			continue  # other modules' fields of these names (a kernel battle's, a war-room figure's)
		var file := path.get_file()
		var code := _code(path)
		var writes: Array = []
		for m: RegExMatch in field.search_all(code):
			writes.append([m.get_string(1), m.get_string(1) + "." + m.get_string(2)])
		for m: RegExMatch in whole.search_all(code):
			writes.append([m.get_string(1), m.get_string(1)])
		for w: Array in writes:
			var allowed: Array = PIECE_WRITERS.get(w[1], PIECE_WRITERS.get(w[0], []))
			seen += 1
			if file not in allowed:
				bad.append("%s writes %s" % [file, w[1]])
	assert_gt(seen, 30, "the pieces' writes are found")
	assert_eq(bad, PackedStringArray(), "a file asks a part's writer (MAP3D.md, \"A unit piece\")")
