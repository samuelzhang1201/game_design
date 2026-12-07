extends GutTest
## No class reaches into another's privates (docs/architecture/ARCHITECTURE_CHANGES.md,
## step 10): `SomeClass._name` from outside SomeClass's own file is refused, in
## the game's scripts, the tests and the tools alike. A member another class
## needs is public (no leading underscore); one only its own class uses keeps
## `_` (or `__`, root CLAUDE.md). A comment may mention a private; code may not.
## A script reached through a preload alias (`const _Math := preload(...)`)
## counts as another class too.

const ROOTS := ["res://scripts", "res://tests", "res://tools"]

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

## The line with its comment cut off.
static func _code_of(line: String) -> String:
	var hash_at := line.find("#")
	return line if hash_at < 0 else line.substr(0, hash_at)

func test_no_class_calls_or_reads_another_class_private() -> void:
	var paths := PackedStringArray()
	for root: String in ROOTS:
		_scripts_under(root, paths)
	assert_gt(paths.size(), 300, "the scripts, tests and tools are found")
	var name_re := RegEx.create_from_string("(?m)^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)")
	var own: Dictionary = {}   # path -> its class_name
	var classes: Dictionary = {}
	for path in paths:
		var m := name_re.search(FileAccess.get_file_as_string(path))
		if m != null:
			own[path] = m.get_string(1)
			classes[m.get_string(1)] = true
	var alias_re := RegEx.create_from_string("(?m)^(?:static\\s+)?(?:const|var)\\s+(\\w+)\\s*(?::\\s*\\w+\\s*)?:?=\\s*(?:preload|load)\\(\"([^\"]+\\.gd)\"\\)")
	var reach := RegEx.create_from_string("\\b(_?[A-Z][A-Za-z0-9_]*)\\.(_+[a-z][A-Za-z0-9_]*)")
	var offences: Array = []
	for path in paths:
		var text := FileAccess.get_file_as_string(path)
		var aliases: Dictionary = {}   # alias -> the script it preloads
		for a in alias_re.search_all(text):
			if a.get_string(2) != path:
				aliases[a.get_string(1)] = true
		var n := 0
		for line in text.split("\n"):
			n += 1
			for m in reach.search_all(_code_of(line)):
				var cls := m.get_string(1)
				var foreign: bool = classes.has(cls) and String(own.get(path, "")) != cls
				if foreign or aliases.has(cls):
					offences.append("%s:%d  %s.%s" % [path.trim_prefix("res://"), n, cls, m.get_string(2)])
	assert_eq(offences, [], "make the member public, or keep the call inside its class")
