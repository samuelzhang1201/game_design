extends GutTest
## The layer guard (CLAUDE.md, "Layers"): a script under
## scripts/ may name classes and scripts of its own layer and of the layers
## below it, never above.
##
## - The layer of a script is the layer of its first folder under scripts/
##   (LAYERS); a folder missing from LAYERS fails the test. tests/, tools/
##   and scenes/ are not checked: they may name anything.
## - What a script names: SourceCode.named_by.
## - A violation is one entry per pair, "<path under scripts/> -> <target>",
##   where the target is the class_name of the named script, or its path
##   under scripts/ when it declares none.
## - Ratchet: KNOWN lists the violations still to remove, sorted; it is empty,
##   so there is no exception. The test fails on a violation
##   not in KNOWN and on an entry of KNOWN that no longer occurs. Nothing joins
##   KNOWN.

const SourceCode := preload("res://tests/source_code.gd")

## The layer of each folder under scripts/.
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

## The violations still to remove, sorted (none). Nothing joins it.
const KNOWN: Array[String] = []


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
	assert_gt(SourceCode.scripts().size(), 300, "the scan reads the scripts")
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
	var out: Array = []
	for path: String in SourceCode.scripts():
		for named: String in SourceCode.named_by(path):
			if layer_of(named) > layer_of(path):
				out.append("%s -> %s" % [path.trim_prefix("res://scripts/"), SourceCode.shown(named)])
	out.sort()
	return out


## The layer of a script under scripts/ (-1 for a folder with none).
static func layer_of(path: String) -> int:
	return LAYERS.get(path.trim_prefix("res://scripts/").get_slice("/", 0), -1)
