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
