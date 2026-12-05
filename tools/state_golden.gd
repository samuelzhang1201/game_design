extends SceneTree
## Golden hashes of the state corpus (tests/state_corpus.gd) after N resolved
## days, for a refactor that must not change behaviour: run it on the base and
## on the branch and compare. Not a CI check (any rule change moves the hashes).
##
##   Godot --headless --path . -s tools/state_golden.gd [-- --days N] > golden.txt
##
## Prints one line per state: name, then the state hash at day 0 and day N.

const Corpus := preload("res://tests/state_corpus.gd")


func _initialize() -> void:
	var days := 10
	var args := OS.get_cmdline_user_args()
	var at := args.find("--days")
	if at >= 0 and at + 1 < args.size():
		days = int(args[at + 1])
	for name: String in Corpus.NAMES:
		var repo := Corpus.repo_for(name)
		var s := Corpus.build(name)
		var h0 := SaveLoad.state_hash(s)
		var engine := TickEngine.new(repo)
		if not s.day_resolution.is_empty():
			engine.resolve_decision(s, String(s.day_resolution["pending_decision"]["token"]), "continue")
		for i in days:
			engine.resolve_day(s)
		print("%s\t%s\t%s" % [name, h0, SaveLoad.state_hash(s)])
	quit()
