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


## Whether the script at `path` names the session in code (comments cut):
## `Session`, or a `session` member or variable. The layers that must not
## reach it scan with this (CLAUDE.md, "Layers").
static func reaches_session(path: String) -> bool:
	var re := RegEx.create_from_string("\\b(Session|session)\\b")
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		var hash_at := line.find("#")
		var code := line if hash_at < 0 else line.substr(0, hash_at)
		if re.search(code) != null:
			return true
	return false
