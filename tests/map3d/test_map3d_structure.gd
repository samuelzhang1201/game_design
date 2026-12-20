extends GutTest
## The 3D map's structure (docs/architecture/MAP3D.md): no part of the map
## holds the view; no script reaches the view's parts; no script calls a map
## view by a member's name in a string; a part reads the tier, the game and the
## camera from what it was given, never through the context. Comments and
## strings are cut before the scan.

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


## The source with its strings blanked and its comments cut.
static func _code(path: String) -> String:
	var src := FileAccess.get_file_as_string(path)
	src = RegEx.create_from_string("(?s)\"\"\".*?\"\"\"").sub(src, "\"\"", true)
	src = RegEx.create_from_string("\"(?:[^\"\\\\\\n]|\\\\.)*\"").sub(src, "\"\"", true)
	return RegEx.create_from_string("(?m)#.*$").sub(src, "", true)


## Names declared in `path` by `pattern` (one capture group).
static func _names(path: String, pattern: String) -> PackedStringArray:
	var out := PackedStringArray()
	for m: RegExMatch in RegEx.create_from_string(pattern).search_all(FileAccess.get_file_as_string(path)):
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
		var src := RegEx.create_from_string("(?m)#.*$").sub(FileAccess.get_file_as_string(path), "", true)
		for m: RegExMatch in re.search_all(src):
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
