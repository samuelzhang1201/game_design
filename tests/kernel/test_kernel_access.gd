extends GutTest
## The kernel's own access rules (KERNEL_INTERFACE.md §1–§3), as source scans:
## nothing outside scripts/kernel/ writes its state or steps it, the kernel
## starts no thread, and the war's classes are RefCounted. What the kernel may
## name is the layer guard's (tests/test_layers.gd, #513).

const ENGINE_DIR := "res://scripts/kernel"

## Every.gd directly in `dir`, sorted.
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

## The line with its comment cut off; "" for a comment-only line.
static func _code_of(line: String) -> String:
	var s := line.strip_edges()
	if s.begins_with("#") or s.begins_with("##"):
		return ""
	var hash_at := line.find("#")
	return line if hash_at < 0 else line.substr(0, hash_at)


## The war's classes by name:
## each is a script at the top of scripts/kernel and RefCounted.
const WAR_CLASSES := ["BattleSystem", "EnemyAi", "SiegeSystem", "RaidSystem", "DefeatSystem"]

func test_the_war_classes_are_refcounted() -> void:
	var decl := RegEx.create_from_string("^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)")
	var found := {}
	for path in _scripts_in(ENGINE_DIR):
		var text := FileAccess.get_file_as_string(path)
		var m := decl.search(text.split("\n")[0])
		if m == null or not m.get_string(1) in WAR_CLASSES:
			continue
		found[m.get_string(1)] = path
		assert_true(text.contains("extends RefCounted"), path + " is RefCounted")
	var missing: Array = WAR_CLASSES.filter(func(c: String) -> bool: return not found.has(c))
	assert_eq(missing, [], "every war class is a script at the top of scripts/kernel")


# --- The kernel's own rules (KERNEL_INTERFACE.md §1–§3) --------------------------

## Every.gd under `dir`, recursively.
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
const TESTS_AND_TOOLS := ["res://tests", "res://tools"]

## Nothing outside the kernel writes what the kernel holds: no assignment to,
## and no mutating call on, anything reached through session.kernel.state / session.kernel.data or
## a kernel's state / data. (A write through a local variable is what the
## write seal catches at runtime; this scan catches the direct forms.) Tests and
## tools may tune a kernel's data, but write its state only with `fixture`; a
## GameState that no kernel holds is a test's own, and the scan does not name it.
func test_nothing_outside_the_kernel_writes_its_state() -> void:
	_no_direct_write(OUTSIDE, "\\b(session|kernel)\\.(state|data)\\b")
	_no_direct_write(TESTS_AND_TOOLS, "\\bkernel\\.state\\b")


func _no_direct_write(dirs: Array, reach: String) -> void:
	# the target of the assignment starts with the reach (not `local[session.kernel.state.x] = …`),
	# behind any owner (`session.kernel.state`, `view.session.kernel.state`)
	var target := "^\\s*(\\w+\\.)*" + reach
	var assign := target + "[^=!<>\\n]*[^=!<>+\\-*/]=(?!=)|" + target + "[^\\n=]*(\\+=|-=|\\*=|/=)"
	var mutate := reach + "[\\w\\[\\]\"'.()]*\\.(append|append_array|erase|clear|merge|push_back|push_front|pop_back|pop_front|remove_at|insert|sort|sort_custom|resize|fill|assign)\\("
	assert_eq(_offences(dirs, assign), [], "a direct write to kernel state outside scripts/kernel/")
	assert_eq(_offences(dirs, mutate), [], "a mutating call on kernel state outside scripts/kernel/")

## The kernel runs on the main thread only.
func test_the_kernel_starts_no_thread() -> void:
	assert_eq(_offences([ENGINE_DIR], "\\b(Thread|Mutex|Semaphore|WorkerThreadPool)\\b"), [],
		"a thread primitive in scripts/kernel/")

## Two places step the kernel: Session.pump and Session.run; in scripts/, only the
## play clock calls session.run. The fixture command is for tests and tools.
func test_only_game_and_the_clock_step_the_kernel() -> void:
	assert_eq(_offences(OUTSIDE, "\\.(post|step|drain_outbox)\\(", ["session.gd"]).filter(
		func(o: String) -> bool: return o.contains("kernel.")), [], "the kernel's queues used past the session")
	assert_eq(_offences(OUTSIDE, "\\bsession\\.run\\(", ["play_clock.gd"]), [],
		"run in scripts/: use session.send or session.ask")
	assert_eq(_offences(OUTSIDE, "\\bsession\\.fixture\\(|&\"fixture\"", ["session.gd"]), [],
		"the fixture command in scripts/")

## Only the test suite pumps on every send (Session.pump_on_send).
func test_scripts_never_pump_on_send() -> void:
	assert_eq(_offences(OUTSIDE, "\\bpump_on_send\\s*=", ["session.gd"]), [], "pump_on_send set in scripts/")
