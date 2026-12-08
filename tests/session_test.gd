class_name SessionTest
extends GutTest
## A test file with a session of its own (docs/architecture/KERNEL_INTERFACE.md
## §3): every test file that runs the kernel or puts a view in the tree extends
## this, not GutTest.
##
## The session is made when the test enters the tree, before `before_all`, and
## the test node provides it (`Session.provide`), so every view the test adds
## under itself finds it, a GameRoot included. It is made then, not on first
## read, because a view looks for its provider as it enters the tree: a test
## that adds a GameRoot before it reads `session` must already provide one.
## The tests of one file share it, as they shared the one global before;
## it is freed when the file's tests are done (GUT takes the test out of the
## tree).
##
## The session node itself stands under the tree's root, not under the test:
## GUT warns about children a test leaves behind.
##
## The suite's settings for a session, which tests/pre_run.gd set on the
## global before:
## - its data is the game's (SuiteData.loaded) with the 3D map held unloaded
##   (map3d_default 0): a machine with a built scene would otherwise load
##   Terrain3D into every GameRoot a test makes, and a headless run cannot
##   render it (tests/map3d/test_map3d_tab.gd lifts this for itself);
## - every start_campaign copies a cached campaign of the same data
##   (SuiteData.campaign);
## - every send pumps at once (Session.pump_on_send), so a test reads the
##   state right after a click; the queue's own timing: test_game_queue.gd;
## - the pause menu's Save / Load Game use the run's own directory, never the
##   player's save.

## This test file's session.
var session: Session


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and session == null:
		session = make_session()
		get_tree().root.add_child(session)
		Session.provide(self, session)
	elif what == NOTIFICATION_EXIT_TREE and session != null:
		remove_meta(Session.PROVIDES)
		session.queue_free()
		session = null


## A session with the suite's settings (see the header), not yet in the tree.
## (Its preloads are local: test files declare their own RunDir and SuiteData.)
static func make_session() -> Session:
	const RunDir := preload("res://tests/run_dir.gd")
	const SuiteData := preload("res://tests/suite_data.gd")
	var data := SuiteData.loaded()
	data.balance["map3d_default"] = 0.0
	var s := Session.new(data)
	s.kernel.campaign_maker = SuiteData.campaign
	s.pump_on_send = true
	s.save_path = RunDir.dir("suite").path_join("save.json")
	return s


## The route by which the script at `path` reaches the session, through the
## classes its code names, transitively: [its path, a class, ..., the class
## that names `Session` or a `session`]. Empty when it never does. Comments
## are cut; Map3DView is not followed, since it is the one map3d class that
## reads the session and hands the rest a Map3DContext (CLAUDE.md, "Layers").
## The layers that must not reach it scan with this.
static func session_route(path: String) -> PackedStringArray:
	if __graph.is_empty():
		__build_graph()
	var start: Array = __graph_names_in(__code_of(path))
	if __names_session(__code_of(path)):
		return PackedStringArray([path])
	var came: Dictionary = {}
	var queue: Array = []
	for n: String in start:
		if n != "Map3DView" and not came.has(n):
			came[n] = ""
			queue.append(n)
	while not queue.is_empty():
		var n: String = queue.pop_front()
		if n == "Session" or __graph[n]["direct"]:
			var route := PackedStringArray([n])
			while String(came[route[0]]) != "":
				route.insert(0, came[route[0]])
			route.insert(0, path)
			return route
		for d: String in __graph[n]["deps"]:
			if d != "Map3DView" and not came.has(d):
				came[d] = n
				queue.append(d)
	return PackedStringArray()


# class_name -> {path, deps (the classes its code names), direct (it names the session)}
static var __graph: Dictionary = {}
static var __class_re: RegEx


static func __build_graph() -> void:
	var paths := __scripts_under("res://scripts")
	var name_re := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)")
	for p in paths:
		var m := name_re.search(FileAccess.get_file_as_string(p))
		if m != null:
			__graph[m.get_string(1)] = {"path": p}
	var names: Array = __graph.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	__class_re = RegEx.create_from_string("\\b(%s)\\b" % "|".join(names))
	for n: String in __graph:
		var code := __code_of(__graph[n]["path"])
		var deps: Array = __graph_names_in(code)
		deps.erase(n)
		__graph[n]["deps"] = deps
		__graph[n]["direct"] = n != "Session" and __names_session(code)


static func __graph_names_in(code: String) -> Array:
	var out: Array = []
	for m in __class_re.search_all(code):
		var n := m.get_string(1)
		if not out.has(n):
			out.append(n)
	return out


static func __names_session(code: String) -> bool:
	return RegEx.create_from_string("\\b(Session|session)\\b").search(code) != null


## The script's code with its comments cut.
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
