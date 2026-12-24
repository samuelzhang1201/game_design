extends SceneTree
## Whole field battles played on many seeds, for tuning the battle's values:
##   Godot --headless --path . -s tools/balance/battle_sweep.gd [-- --seeds N --case 6v6]
## Each case sets two hosts marching at each other (tests/battle_field.gd) and prints, a line a
## seed, the days of the contact, of the first fight between the lines and of the end, how it ended,
## who held the field and the dead and wounded of each side.

const Field := preload("res://tests/battle_field.gd")

## Case -> [our units, their units, beside water].
const CASES := {"1v1": [1, 1, false], "6v6": [6, 6, false], "1v6": [1, 6, false], "6v1": [6, 1, false],
	"river": [6, 6, true]}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := 20
	var at := args.find("--seeds")
	if at >= 0 and at + 1 < args.size():
		seeds = int(args[at + 1])
	var only := args.find("--case")
	var cases: Array = [args[only + 1]] if only >= 0 and only + 1 < args.size() else CASES.keys()
	var repo := DataRepository.load_all("res://data")
	for name: String in cases:
		var held := {}
		for seed_value: int in range(1, seeds + 1):
			var scene: Dictionary = Field.meet(repo, seed_value, CASES[name][0], CASES[name][1], CASES[name][2])
			var out: Dictionary = Field.play(repo, scene)
			print("%s seed %d: contact %d, lines %d, end %d (%s), longest %d days, rounds %d, held by %s, lost %d / %d" % [name, seed_value,
				out["contact"], out["joined"], out["end"], out["why"], out["longest"], out["rounds"], out["winner"], out["ours_lost"], out["theirs_lost"]])
			var end := "%s %s" % [out["why"], out["winner"]]
			held[end] = int(held.get(end, 0)) + 1
		print("%s: %s" % [name, held])
	quit()
