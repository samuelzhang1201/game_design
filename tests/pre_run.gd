extends GutHookScript
## GUT pre-run hook (run_tests.sh -gpre_run_script): the suite's settings
## that are not a session's. Each test file's session gets its own settings
## where it is made (tests/session_test.gd).

const RunDir := preload("res://tests/run_dir.gd")


func run() -> void:
	# the suite runs at high, today's look (Ruling 7)
	Map3DQuality.forced = "high"
	# never a frame-rate cap: it would slow every wait in a headless run
	FrameCap.forced = 0
	# The player's settings (music on/off) live in user://; the suite reads
	# its own file so a developer's choice never reaches a test — in this
	# run's own directory (tests/run_dir.gd), which no other suite running
	# at the same time can delete.
	RunDir.sweep()  # a crashed run with this pid may have left it
	# the overlays are made in _ready, not a frame apiece (a test reads them at once)
	GameShell.stepwise_overlays = false
	GameSettings.path = RunDir.dir("suite").path_join("test_settings.cfg")
	gut.end_script.connect(free_finished)


## Frees the test file that has just finished, at the end of the frame. GUT
## keeps every file's instance until the run ends, and with it the repository
## and the campaign in its fields (~35 MB a file, gigabytes over a whole run);
## nothing reads a finished instance (tests/test_suite_memory.gd). Not at once:
## a file whose last test ended in an await is still inside the signal that
## woke it (GUT's awaiter), and freeing it there leaves the engine returning
## into freed memory, which crashes the next file.
func free_finished() -> void:
	var finished: Variant = gut.get_current_script_object()   # untyped: it may be freed already
	if is_instance_valid(finished):
		(finished as Object).free.call_deferred()
