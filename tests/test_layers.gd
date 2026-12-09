extends GutTest
## The layer guard (#513, "The guard"; CLAUDE.md, "Layers"): a script under
## scripts/ may name classes and scripts of its own layer and of the layers
## below it, never above. Generalises SessionTest.session_route from "reaches
## the session" to "names a higher layer".
##
## - The layer of a script is the layer of its first folder under scripts/
##   (LAYERS); a folder missing from LAYERS fails the test. tests/, tools/
##   and scenes/ are not checked: they may name anything.
## - What a script names (comments cut, as session_route cuts them): every
##   class_name declared under scripts/ that its code mentions; every
##   preload/load of a res://scripts/….gd path; every preload/load of a
##   .tscn/.tres, followed to the scripts its ext_resource lines attach, and
##   on through the scenes and resources those lines name.
## - A violation is one entry per pair, "<path under scripts/> -> <target>",
##   where the target is the class_name of the named script, or its path
##   under scripts/ when it declares none.
## - Ratchet: KNOWN holds today's violations, sorted. The test fails on a
##   violation not in KNOWN and on an entry of KNOWN that no longer occurs, so a
##   fix deletes its entry in the same PR. Nothing joins KNOWN; it is empty
##   when #513 is done.

## The layer of each folder under scripts/ (#513, "Design").
const LAYERS := {
	"kernel": 0,
	"common": 1,
	"llm": 1,
	"map3d": 2,
	"war_room": 2,
	"ledger3d": 2,
	"ui": 3,
	"app": 4,
}

## Today's violations, sorted. Only ever delete from this list.
const KNOWN: Array[String] = [
	"ledger3d/ledger_hud.gd -> UiPalette",
	"ledger3d/ledger_view_3d.gd -> UiPalette",
	"llm/template_voicer.gd -> Words",
	"map3d/map3d_hud.gd -> CompassLayer",
	"map3d/map3d_hud.gd -> ScaleBar",
	"map3d/map3d_hud_armies.gd -> ArmyCounters",
	"map3d/map3d_hud_armies.gd -> MapRuler",
	"map3d/map3d_hud_badges.gd -> ManorBadges",
	"map3d/map3d_hud_couriers.gd -> MapRuler",
	"map3d/map3d_hud_couriers.gd -> ResourceIcon",
	"map3d/map3d_hud_heat_legend.gd -> UiPalette",
	"map3d/map3d_hud_labels.gd -> MapLettering",
	"map3d/map3d_hud_labels.gd -> UiPalette",
	"map3d/map3d_hud_landmarks.gd -> UiPalette",
	"map3d/map3d_hud_manor_bars.gd -> UiPalette",
	"map3d/map3d_hud_needle.gd -> UiPalette",
	"map3d/map3d_hud_ruler.gd -> MapRuler",
	"map3d/map3d_hud_scale_bar.gd -> ScaleBar",
	"map3d/map3d_unit_symbols.gd -> MapRuler",
	"map3d/map3d_view.gd -> ArmyOrderMenu",
	"map3d/map3d_view.gd -> CountryPanel",
	"map3d/map3d_view.gd -> GameSettings",
	"map3d/map3d_view.gd -> MapDetailPanel",
	"map3d/map3d_view.gd -> Session",
	"map3d/map3d_view.gd -> UiPalette",
	"war_room/war_hud.gd -> MapRuler",
	"war_room/war_ink_figure.gd -> ResourceIconSet",
	"war_room/war_intel_ink.gd -> Words",
	"war_room/war_pennants.gd -> Words",
	"war_room/war_plan_pieces.gd -> Words",
	"war_room/war_room_view.gd -> GameSettings",
]


func test_every_script_folder_has_a_layer() -> void:
	var missing: Array = []
	var d := DirAccess.open("res://scripts")
	for sub in d.get_directories():
		if not LAYERS.has(sub):
			missing.append(sub)
	assert_eq(missing, [], "a folder under scripts/ with no layer in LAYERS")
	assert_eq(Array(d.get_files()).filter(func(f: String) -> bool: return f.ends_with(".gd")), [],
		"a script directly in scripts/ has no layer")


func test_known_is_sorted_and_unique() -> void:
	var sorted: Array = KNOWN.duplicate()
	sorted.sort()
	assert_eq(Array(KNOWN), sorted, "KNOWN is sorted")
	var seen := {}
	for e: String in KNOWN:
		assert_false(seen.has(e), "KNOWN lists %s once" % e)
		seen[e] = true


func test_no_script_names_a_higher_layer() -> void:
	var found := violations()
	assert_gt(__scripts_under("res://scripts").size(), 300, "the scan reads the scripts")
	var diff := compare(found, Array(KNOWN))
	assert_eq(diff["new"], [], "a script names a higher layer: pass its data down instead (#513)")
	assert_eq(diff["gone"], [], "fixed: delete these entries from KNOWN")


## The ratchet fails both ways: a new violation, and a KNOWN entry gone.
func test_the_ratchet_fails_both_ways() -> void:
	var known := ["a/x.gd -> B", "a/y.gd -> C"]
	assert_eq(compare(["a/x.gd -> B", "a/y.gd -> C"], known), {"new": [], "gone": []})
	assert_eq(compare(["a/x.gd -> B", "a/y.gd -> C", "a/z.gd -> D"], known)["new"], ["a/z.gd -> D"])
	assert_eq(compare(["a/x.gd -> B"], known)["gone"], ["a/y.gd -> C"])


## {new: in found, not in known; gone: in known, not in found}, each sorted.
static func compare(found: Array, known: Array) -> Dictionary:
	var new: Array = found.filter(func(e: String) -> bool: return not known.has(e))
	var gone: Array = known.filter(func(e: String) -> bool: return not found.has(e))
	new.sort()
	gone.sort()
	return {"new": new, "gone": gone}


## Every upward reference under scripts/, sorted, one entry per pair.
static func violations() -> Array:
	var classes := {}  # class_name -> path
	var class_of := {}  # path -> class_name
	var paths := __scripts_under("res://scripts")
	var decl := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)")
	for p in paths:
		var m := decl.search(FileAccess.get_file_as_string(p))
		if m != null:
			classes[m.get_string(1)] = p
			class_of[p] = m.get_string(1)
	var names: Array = classes.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	var name_re := RegEx.create_from_string("\\b(%s)\\b" % "|".join(names))
	var load_re := RegEx.create_from_string("\\b(?:pre)?load\\(\\s*\"(res://[^\"]+)\"")
	var out := {}
	for p in paths:
		var layer := layer_of(p)
		var code := __code_of(p)
		var targets := {}
		for m in name_re.search_all(code):
			targets[classes[m.get_string(1)]] = true
		for m in load_re.search_all(code):
			var target := m.get_string(1)
			if target.ends_with(".gd"):
				targets[target] = true
			elif target.ends_with(".tscn") or target.ends_with(".tres"):
				for s in __scripts_of(target, {}):
					targets[s] = true
		for t: String in targets:
			if t == p or not t.begins_with("res://scripts/") or layer_of(t) <= layer:
				continue
			var shown: String = class_of.get(t, t.trim_prefix("res://scripts/"))
			out["%s -> %s" % [p.trim_prefix("res://scripts/"), shown]] = true
	var list: Array = out.keys()
	list.sort()
	return list


## The layer of a script under scripts/ (-1 for a folder with none).
static func layer_of(path: String) -> int:
	return LAYERS.get(path.trim_prefix("res://scripts/").get_slice("/", 0), -1)


## The scripts a scene or resource attaches through its ext_resource lines,
## following the scenes and resources it names in turn.
static func __scripts_of(res_path: String, seen: Dictionary) -> Array:
	if seen.has(res_path) or not FileAccess.file_exists(res_path):
		return []
	seen[res_path] = true
	var out: Array = []
	var ext := RegEx.create_from_string("(?m)^\\[ext_resource[^\\]]*\\bpath=\"([^\"]+)\"")
	for m in ext.search_all(FileAccess.get_file_as_string(res_path)):
		var p := m.get_string(1)
		if p.ends_with(".gd"):
			out.append(p)
		elif p.ends_with(".tscn") or p.ends_with(".tres"):
			out.append_array(__scripts_of(p, seen))
	return out


## The script's code with its comments cut (as SessionTest.session_route cuts them).
static func __code_of(path: String) -> String:
	var out := PackedStringArray()
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		var hash_at := line.find("#")
		out.append(line if hash_at < 0 else line.substr(0, hash_at))
	return "\n".join(out)


static func __scripts_under(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out.append_array(__scripts_under(dir + "/" + sub))
	return out
