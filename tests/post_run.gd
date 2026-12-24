extends GutHookScript
## GUT post-run hook (run_tests.sh -gpost_run_script): the kept 3D world
## (Map3DWorldCache) is detached from every tree, so nothing frees it at exit
## — free it here, or the suite ends leaking a node. The ear for shared writes
## (tests/pre_run.gd) goes too: a static that holds a script's lambda crashes the engine as it
## exits. It also removes this run's own directory under user:// (tests/run_dir.gd).

const RunDir := preload("res://tests/run_dir.gd")


func run() -> void:
	Map3DWorldCache.clear()
	StateRecord.on_shared_write = Callable()
	RunDir.sweep()
