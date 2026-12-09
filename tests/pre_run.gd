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
