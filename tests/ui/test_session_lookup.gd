extends SessionTest
## A view finds its session in the scene tree, and there is no global one
## (docs/architecture/KERNEL_INTERFACE.md §3, #508): `Session.of(node)` walks
## up to the nearest provider; GameRoot provides the game's; a test or a tool
## provides its own. The scans below keep it that way.


## The nearest provider wins, and a node under no provider has no session.
func test_a_node_finds_the_nearest_provider_or_none() -> void:
	var outer := Node.new()
	var inner := Node.new()
	var leaf := Node.new()
	outer.add_child(inner)
	inner.add_child(leaf)
	autofree(outer)
	assert_null(Session.of(leaf), "no provider above it: no session, no fallback")
	var a := autofree(Session.new(session.kernel.data)) as Session
	var b := autofree(Session.new(session.kernel.data)) as Session
	Session.provide(outer, a)
	assert_same(Session.of(leaf), a)
	Session.provide(inner, b)
	assert_same(Session.of(leaf), b, "the nearest provider wins")
	assert_same(Session.of(outer), a, "a provider is its own nearest")


## Two sessions run side by side: each subtree reaches its own kernel.
func test_two_sessions_run_side_by_side() -> void:
	var other := autofree(Session.new(session.kernel.data)) as Session
	var mine := Node.new()
	var theirs := Node.new()
	add_child_autofree(mine)
	add_child_autofree(theirs)
	Session.provide(theirs, other)
	assert_same(Session.of(mine), session, "under the test: the test's session")
	assert_same(Session.of(theirs), other)
	assert_ne(Session.of(mine).kernel, Session.of(theirs).kernel)


## A GameRoot under a provider runs that session, and provides it on.
func test_a_game_root_runs_the_session_provided_above_it() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	assert_same(root.session, session)
	assert_same(Session.of(root), session)


## A tool's root makes its own (Session.make_on): a child provided on it.
func test_make_on_provides_a_new_session_on_the_node() -> void:
	var host := Node.new()
	add_child_autofree(host)
	var s := Session.make_on(host, session.kernel.data)
	assert_same(s.get_parent(), host)
	assert_same(Session.of(host), s)
	assert_ne(s, session)


## No code names the old `Game` autoload: not as a global, not by its path.
## (A `Game.` that remained would not compile; a path in a string would.)
func test_no_code_names_the_game_autoload() -> void:
	var re := RegEx.create_from_string("\\bGame\\s*\\.|/root/Game\\b|\\^\"Game\"|NodePath\\(\"Game\"\\)")
	var offences: Array = []
	for root: String in ["res://scripts", "res://tests", "res://tools"]:
		for path in _scripts_under(root):
			if path == "res://tests/ui/test_session_lookup.gd":
				continue
			var n := 0
			for line in FileAccess.get_file_as_string(path).split("\n"):
				n += 1
				if not line.strip_edges().begins_with("#") and re.search(line) != null:
					offences.append("%s:%d  %s" % [path.trim_prefix("res://"), n, line.strip_edges()])
	assert_eq(offences, [], "code naming the session")
	assert_false(FileAccess.get_file_as_string("res://project.godot").contains("\nGame="),
		"project.godot registers no Game autoload")


## In scripts/, only GameRoot makes or provides a session (and Session itself,
## for a tool's make_on): a view finds its session from the tree, never makes
## its own.
func test_only_game_root_makes_a_session_in_scripts() -> void:
	var re := RegEx.create_from_string("\\bSession\\.(new|provide|make_on)\\(")
	var offences: Array = []
	for path in _scripts_under("res://scripts"):
		if path.get_file() in ["session.gd", "game_root.gd"]:
			continue
		var n := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			if not line.strip_edges().begins_with("#") and re.search(line) != null:
				offences.append("%s:%d  %s" % [path.trim_prefix("res://"), n, line.strip_edges()])
	assert_eq(offences, [], "a script under scripts/ making or providing a session")




## A view finds its session once, as it enters the tree: `var session: Session`
## set by `session = Session.of(self)` in `_enter_tree` (#508's design). No
## getter calls Session.of: a lookup walks the tree, and a getter would walk it
## on every read.
func test_a_view_finds_its_session_once_as_it_enters_the_tree() -> void:
	var getter := RegEx.create_from_string("get:\\s*return\\s+Session\\.of\\(")
	var field := RegEx.create_from_string("(?m)^var session: Session\\s*$")
	var cached := RegEx.create_from_string("(?m)^func _enter_tree\\(\\) -> void:\\n(\\t.*\\n)*?\\tsession = Session\\.of\\(self\\)")
	var offences: Array = []
	for path in _scripts_under("res://scripts"):
		var src := FileAccess.get_file_as_string(path)
		if getter.search(src) != null:
			offences.append("%s: a getter calls Session.of" % path.trim_prefix("res://"))
		if field.search(src) != null and cached.search(src) == null \
				and not path.get_file() in ["game_root.gd", "game_shell.gd"]:   # the flow sets the shell's, as it provides it
			offences.append("%s: `session` is not set in _enter_tree" % path.trim_prefix("res://"))
	assert_eq(offences, [], "a view that does not find its session once, as it enters the tree")

## A session keeps no forwards to its kernel's members: a view reads
## `session.kernel.state`, not `session.state` (owner 2026-12-08). The parser
## does not reject the old form on a typed Session, so a scan does.
func test_a_session_has_no_forwards_to_its_kernel() -> void:
	const KERNEL_MEMBERS := ["state", "data", "engine", "current_report", "last_error_detail", "campaign_maker"]
	for m: String in KERNEL_MEMBERS:
		assert_false(m in session, "Session.%s" % m)
	var re := RegEx.create_from_string("\\b(session|__session|Session\\.of\\([^()]*\\))\\.(%s)\\b" % "|".join(KERNEL_MEMBERS))
	var offences: Array = []
	for root: String in ["res://scripts", "res://tests", "res://tools"]:
		for path in _scripts_under(root):
			var n := 0
			for line in FileAccess.get_file_as_string(path).split("\n"):
				n += 1
				if not line.strip_edges().begins_with("#") and re.search(line) != null:
					offences.append("%s:%d  %s" % [path.trim_prefix("res://"), n, line.strip_edges()])
	assert_eq(offences, [], "a read of a kernel member on the session")

static func _scripts_under(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out.append_array(_scripts_under(dir + "/" + sub))
	return out
