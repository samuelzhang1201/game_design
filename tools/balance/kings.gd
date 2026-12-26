extends SceneTree
## Whole reigns under eight kinds of king (tools/balance/king_play.gd, which says how each rules), one line
## of JSON a reign: the figures of every month, the fuller row at each year's end, the orders given and
## refused with what they moved, the battles, the towns, the treasury's lines by reason, the events. The lines
## go to `--out` (appended) or are printed; tools/balance/kings_table.py makes the tables of them.
##
##   Godot --headless --path . -s tools/balance/kings.gd -- [--kings quiet,steward] [--seeds 1,2,3,4,5]
##         [--months 36] [--out FILE] [--without ACTION,ACTION] [--only ACTION] [--bal key=value,key=value] [--answers MONTHS [--from 1]]
##
## `--answers 3` plays every event's answers too, each from the same save and three months on, and writes a line an
## event with the figures behind each answer in place of the reign's line: that takes ten times as long,
## and `--from 7 --months 12` tries only the events of those months, so that it can be split.
## `--without` leaves orders out: the same reign without them shows what they are worth; `--only` leaves out all but
## those. `--bal` overrides a
## balance value for the run. The same king, seed and data give the same line. Not a CI check: a reign of
## 36 months takes minutes, and reigns of different kings and seeds can run side by side.

const KingPlay := preload("res://tools/balance/king_play.gd")


## What the program ends with; a script error on the way leaves it at 1.
var __code := 1


func _initialize() -> void:
	__code = __run()


## _initialize has played everything or broken off: either way the program ends here.
func _process(_delta: float) -> bool:
	quit(__code)
	return true


## Plays what the arguments ask for; the exit code.
func __run() -> int:
	var repo := DataRepository.load_all("res://data")
	if repo == null:
		push_error("kings: %s" % DataRepository.last_error)
		return 1
	for pair: String in __arg("--bal", "").split(",", false):
		if not repo.balance.has(pair.get_slice("=", 0)):
			printerr("kings: no such value: ", pair)
			return 2
		repo.balance[pair.get_slice("=", 0)] = float(pair.get_slice("=", 1))
	var kings := __arg("--kings", ",".join(KingPlay.KINGS)).split(",", false)
	for king in kings:
		if not king in KingPlay.KINGS + KingPlay.PROBES:
			printerr("kings: no such king: ", king)
			return 2
	var reign := KingPlay.new(repo)
	reign.without.assign(Array(__arg("--without", "").split(",", false)))
	reign.only.assign(Array(__arg("--only", "").split(",", false)))
	var failed := false
	for seed_value in __arg("--seeds", "1,2,3,4,5").split(",", false):
		for king in kings:
			var began := Time.get_ticks_msec()
			var after := int(__arg("--answers", "0"))
			if after > 0:
				for row: Dictionary in reign.answers(king, int(seed_value), int(__arg("--from", "1")), int(__arg("--months", "36")), after):
					__write(JSON.stringify(row))
				print("%s, seed %s: answers played, %d s" % [king, seed_value, (Time.get_ticks_msec() - began) / 1000.0])
				continue
			var out := reign.play(king, int(seed_value), int(__arg("--months", "36")))
			failed = failed or out["error"] != ""
			out["bal"] = __arg("--bal", "")
			__write(JSON.stringify(out))
			print("%s, seed %s: %s, %d s" % [king, seed_value, "played" if out["error"] == "" else out["error"],
				(Time.get_ticks_msec() - began) / 1000.0])
	return 1 if failed else 0


func __arg(name: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else fallback


func __write(line: String) -> void:
	var path := __arg("--out", "")
	if path == "":
		print(line)
		return
	var file := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(line)
