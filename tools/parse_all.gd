extends SceneTree
## Loads every GDScript under scripts/, tests/ and tools/ and exits 1 if any
## does not compile. run_tests.sh runs it before GUT: GUT only parses the test
## scripts it was asked to run (and what they load), so a narrow local run
## (--test, --category) never meets a parse error elsewhere, while CI's full
## matrix does. This finds them all in one pass, in seconds.
## Run: Godot --headless --path . -s tools/parse_all.gd
## Folders holding a .gdignore are skipped (Godot does not import them), and so
## is a script that extends an Editor* class (it runs only inside the editor).

const ROOTS: Array[String] = ["res://scripts", "res://tests", "res://tools"]


## _initialize, not _init: the autoloads (Game, SignalHub, ...) are only
## registered as global names once the tree is set up, and a script naming one
## does not compile before that.
func _initialize() -> void:
	var paths: Array[String] = []
	for root: String in ROOTS:
		__collect(root, paths)
	var broken: Array[String] = []
	for path: String in paths:
		var script: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
		if script == null or not (script as Script).can_instantiate():
			broken.append(path)
	if broken.is_empty():
		print("parse_all: %d scripts compile" % paths.size())
		quit(0)
		return
	print("FATAL: %d of %d scripts do not compile:" % [broken.size(), paths.size()])
	for path: String in broken:
		print("  " + path)
	quit(1)


static func __collect(dir: String, out: Array[String]) -> void:
	if FileAccess.file_exists(dir + "/.gdignore"):
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f: String in d.get_files():
		if f.ends_with(".gd") and not __editor_only(dir + "/" + f):
			out.append(dir + "/" + f)
	for sub: String in d.get_directories():
		if not sub.begins_with("."):
			__collect(dir + "/" + sub, out)


static func __editor_only(path: String) -> bool:
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("extends "):
			return line.trim_prefix("extends ").strip_edges().begins_with("Editor")
	return false
