extends SessionTest
## The engine is the simulation and must run headless (CLAUDE.md invariant
## 3; docs/architecture/KERNEL_INTERNALS.md §1): nothing under
## scripts/kernel/ may name a class declared under scripts/ui/,
## scripts/llm/ or scripts/common/ (the art, colours and terrain paint the
## views share), nor touch the Game autoload. This is the "sim/ must not
## import presentation/ or llm/" rule as a test — a comment may mention
## them, code may not.

const ENGINE_DIR := "res://scripts/kernel"
const FORBIDDEN_DIRS := ["res://scripts/ui", "res://scripts/llm", "res://scripts/common"]

static func _scripts_in(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	out.sort()
	return out

## The class_name of every script in `dirs`.
static func _class_names(dirs: Array) -> PackedStringArray:
	var names := PackedStringArray()
	var re := RegEx.create_from_string("^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)")
	for dir: String in dirs:
		for path in _scripts_in(dir):
			for line in FileAccess.get_file_as_string(path).split("\n"):
				var m := re.search(line)
				if m != null:
					names.append(m.get_string(1))
	return names

## The line with its comment cut off; "" for a comment-only line.
static func _code_of(line: String) -> String:
	var s := line.strip_edges()
	if s.begins_with("#") or s.begins_with("##"):
		return ""
	var hash_at := line.find("#")
	return line if hash_at < 0 else line.substr(0, hash_at)

func test_the_engine_names_no_ui_or_llm_class_and_no_autoload() -> void:
	var names := _class_names(FORBIDDEN_DIRS)
	assert_gt(names.size(), 10, "the ui and llm folders declare classes")
	var alternation := "|".join(names)
	var re := RegEx.create_from_string("\\b(%s)\\b|\\bGame\\." % alternation)
	var offences: Array = []
	var engine := _scripts_in(ENGINE_DIR)
	assert_gt(engine.size(), 20, "the engine folder is populated")
	for path in engine:
		var n := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			var code := _code_of(line)
			if code == "":
				continue
			var m := re.search(code)
			if m != null:
				offences.append("%s:%d  %s" % [path.get_file(), n, m.get_string(0)])
	assert_eq(offences, [], "engine code reaching into ui/llm or the Game autoload")


## The war's classes (spec 2026-10-07-enemy-ai-and-battle §1, §7) by name:
## each is a script the scan above reads (top level of scripts/kernel, which
## it does not recurse), RefCounted, and names no ui/llm class, no
## scripts/ui or scripts/llm path and not the Game autoload, even in a string.
const WAR_CLASSES := ["BattleSystem", "EnemyAi", "SiegeSystem", "RaidSystem", "DefeatSystem"]

func test_the_war_classes_are_engine_pure() -> void:
	var scanned := _scripts_in(ENGINE_DIR)
	var names := _class_names(FORBIDDEN_DIRS)
	var re := RegEx.create_from_string("\\b(%s)\\b|\\bGame\\.|scripts/ui|scripts/llm" % "|".join(names))
	var decl := RegEx.create_from_string("^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)")
	var found := {}
	var offences: Array = []
	for path in scanned:
		var text := FileAccess.get_file_as_string(path)
		var m := decl.search(text.split("\n")[0])
		if m == null or not m.get_string(1) in WAR_CLASSES:
			continue
		found[m.get_string(1)] = path
		assert_true(text.contains("extends RefCounted"), path + " is RefCounted")
		var n := 0
		for line in text.split("\n"):
			n += 1
			var code := _code_of(line)
			if code != "" and re.search(code) != null:
				offences.append("%s:%d  %s" % [path.get_file(), n, code.strip_edges()])
	assert_eq(offences, [], "a war class reaching out of the engine")
	var missing: Array = WAR_CLASSES.filter(func(c: String) -> bool: return not found.has(c))
	assert_eq(missing, [], "every war class is a script the engine scan reads")


# --- The kernel's own rules (KERNEL_INTERFACE.md §1–§3) --------------------------

## Every .gd under `dir`, recursively.
static func _scripts_under(dir: String) -> PackedStringArray:
	var out := _scripts_in(dir)
	var d := DirAccess.open(dir)
	if d != null:
		for sub in d.get_directories():
			out.append_array(_scripts_under(dir + "/" + sub))
	return out

## The lines of every script under `dirs` matching `pattern` (comments cut),
## but those in `except` (file names).
static func _offences(dirs: Array, pattern: String, except: Array = []) -> Array:
	var re := RegEx.create_from_string(pattern)
	var out: Array = []
	for dir: String in dirs:
		for path in _scripts_under(dir):
			if path.get_file() in except:
				continue
			var n := 0
			for line in FileAccess.get_file_as_string(path).split("\n"):
				n += 1
				var code := _code_of(line)
				if code != "" and re.search(code) != null:
					out.append("%s:%d  %s" % [path.trim_prefix("res://"), n, code.strip_edges()])
	return out

const OUTSIDE := ["res://scripts/ui", "res://scripts/llm", "res://scripts/common",
	"res://scripts/map3d", "res://scripts/war_room", "res://scripts/ledger3d"]

## Nothing outside the kernel writes what the kernel holds: no assignment to,
## and no mutating call on, anything reached through session.state / session.data or
## a kernel's state / data. (A write through a local variable is what the
## write seal catches at runtime; this scan catches the direct forms.)
func test_nothing_outside_the_kernel_writes_its_state() -> void:
	var reach := "\\b(Game|session|kernel)\\.(state|data)\\b"
	# the target of the assignment starts with the reach (not `local[session.state.x] = …`)
	var assign := "^\\s*" + reach + "[^=!<>\\n]*[^=!<>+\\-*/]=(?!=)|^\\s*" + reach + "[^\\n=]*(\\+=|-=|\\*=|/=)"
	var mutate := reach + "[\\w\\[\\]\"'.()]*\\.(append|append_array|erase|clear|merge|push_back|push_front|pop_back|pop_front|remove_at|insert|sort|sort_custom|resize|fill|assign)\\("
	assert_eq(_offences(OUTSIDE, assign), [], "a direct write to kernel state outside scripts/kernel/")
	assert_eq(_offences(OUTSIDE, mutate), [], "a mutating call on kernel state outside scripts/kernel/")

## The kernel runs on the main thread only.
func test_the_kernel_starts_no_thread() -> void:
	assert_eq(_offences([ENGINE_DIR], "\\b(Thread|Mutex|Semaphore|WorkerThreadPool)\\b"), [],
		"a thread primitive in scripts/kernel/")

## Two places step the kernel: Session.pump and Session.run; in scripts/, only the
## play clock calls session.run. The fixture command is for tests and tools.
func test_only_game_and_the_clock_step_the_kernel() -> void:
	assert_eq(_offences(OUTSIDE, "\\.(post|step|drain_outbox)\\(", ["session.gd"]).filter(
		func(o: String) -> bool: return o.contains("kernel.")), [], "the kernel's queues used past Game")
	assert_eq(_offences(OUTSIDE, "\\b(Game|session)\\.run\\(", ["play_clock.gd"]), [],
		"run in scripts/: use session.send or session.ask")
	assert_eq(_offences(OUTSIDE, "\\b(Game|session)\\.fixture\\(|&\"fixture\"", ["session.gd"]), [],
		"the fixture command in scripts/")

## Only the test suite pumps on every send (Session.pump_on_send).
func test_scripts_never_pump_on_send() -> void:
	assert_eq(_offences(OUTSIDE, "\\bpump_on_send\\s*=", ["session.gd"]), [], "pump_on_send set in scripts/")
