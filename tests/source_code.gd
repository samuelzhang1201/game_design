extends RefCounted
## A script or shader as a scanning test reads it: the code with its comments taken out. A test
## that reads source text reads it here and never the file itself, so no comment can pass or fail
## it, and CI runs no scan for a change to comments alone (docs/architecture/CI.md, "Which tests run").

## A string is passed over before a comment is looked for, so a # or // inside one is code. The
## repeats give nothing back (possessive): a shader held in a string is thousands of characters long.
const GDSCRIPT := "(?s)(?:\"\"\"(?:[^\\\\\"]|\\\\.|\"(?!\"\"))*+\"\"\"|'''(?:[^\\\\']|\\\\.|'(?!''))*+'''" \
	+ "|\"(?:[^\\\\\"]|\\\\.)*+\"|'(?:[^\\\\']|\\\\.)*+')(*SKIP)(*FAIL)|[ \\t]*+#[^\\n]*+"
const SHADER := "(?s)\"(?:[^\\\\\"\\n]|\\\\.)*+\"(*SKIP)(*FAIL)|[ \\t]*+(?://[^\\n]*+|/\\*.*?\\*/)"
const COMMENTS := {"gd": GDSCRIPT, "gdshader": SHADER, "gdshaderinc": SHADER, "glsl": SHADER}

static var _read := {}   # path -> its code
static var _classes := {}   # script under scripts/ -> its class_name, "" for one without
static var _named := {}   # script under scripts/ -> {script it names: true}


## The code of the file at `path`; a file of another kind (a scene, a table) comes as it is.
static func of(path: String) -> String:
	if not _read.has(path):
		_read[path] = strip(FileAccess.get_file_as_string(path), path.get_extension())
	return _read[path]


## `text` without its comments, each line at its own number.
static func strip(text: String, extension: String) -> String:
	if not COMMENTS.has(extension):
		return text
	var out := PackedStringArray()
	var at := 0
	for m: RegExMatch in RegEx.create_from_string(COMMENTS[extension]).search_all(text):
		out.append(text.substr(at, m.get_start() - at))
		out.append("\n".repeat(m.get_string().count("\n")))
		at = m.get_end()
	out.append(text.substr(at))
	return "".join(out)


## The scripts under scripts/ that the one at `path` names, by path: every class_name its code
## mentions, every preload/load of a script, and the scripts attached to a scene or a resource it
## preloads, on through those that one names.
static func named_by(path: String) -> Array:
	__read_names()
	return _named[path].keys()


## Every script under scripts/, by path.
static func scripts() -> Array:
	__read_names()
	return _classes.keys()


## A script as a guard's list shows it: its class_name, or its path under scripts/ when it has none.
static func shown(path: String) -> String:
	__read_names()
	return _classes[path] if _classes.get(path, "") != "" else path.trim_prefix("res://scripts/")


static func __read_names() -> void:
	if not _classes.is_empty():
		return
	var path_of := {}   # class_name -> path
	var declared := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)")
	for path in __scripts_under("res://scripts"):
		var m := declared.search(of(path))
		_classes[path] = m.get_string(1) if m != null else ""
		if m != null:
			path_of[m.get_string(1)] = path
	var names: Array = path_of.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	var name_re := RegEx.create_from_string("\\b(%s)\\b" % "|".join(names))
	var load_re := RegEx.create_from_string("\\b(?:pre)?load\\(\\s*\"(res://[^\"]+)\"")
	for path: String in _classes:
		var code := of(path)
		var targets := {}
		for m in name_re.search_all(code):
			targets[path_of[m.get_string(1)]] = true
		for m in load_re.search_all(code):
			var target := m.get_string(1)
			if target.ends_with(".gd"):
				targets[target] = true
			elif target.ends_with(".tscn") or target.ends_with(".tres"):
				for script: String in __scripts_of(target, {}):
					targets[script] = true
		targets.erase(path)
		for target: String in targets.keys():
			if not target.begins_with("res://scripts/"):
				targets.erase(target)
		_named[path] = targets


## The scripts a scene or resource attaches through its ext_resource lines,
## following the scenes and resources it names in turn.
static func __scripts_of(res_path: String, seen: Dictionary) -> Array:
	if seen.has(res_path) or not FileAccess.file_exists(res_path):
		return []
	seen[res_path] = true
	var out: Array = []
	var ext := RegEx.create_from_string("(?m)^\\[ext_resource[^\\]]*\\bpath=\"([^\"]+)\"")
	for m in ext.search_all(of(res_path)):
		var p := m.get_string(1)
		if p.ends_with(".gd"):
			out.append(p)
		elif p.ends_with(".tscn") or p.ends_with(".tres"):
			out.append_array(__scripts_of(p, seen))
	return out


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
