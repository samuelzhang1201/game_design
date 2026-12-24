extends SceneTree
## Every tactic of a field battle against every other, for tuning data/battle/tactics.csv and
## tactic_matchups.csv:
##   Godot --headless --path . -s tools/balance/tactic_sweep.gd [-- --seeds N --tables DIR --arms]
## Two even units alone, foot, horse or archers, fight the kernel's own rounds (BattlePairs.resolve)
## until one breaks or battle_max_rounds is out, half the seeds with each of them the attacker. A side
## is open to both, so that every ride is ridden. Prints the wins in per cent, a draw as a half: a row a
## tactic, a column a foe's, then its mean over the other seven. --arms also counts what the arms are
## worth against one another (army_matchups.csv). --tables DIR reads the two tables from DIR instead.

const MEN := 600
const MORALE := 80
const ARM := {"foot": "infantry", "horse": "cavalry", "archers": "archers"}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[args.find("--seeds") + 1]) if args.has("--seeds") else 200
	var repo := DataRepository.load_all("res://data")
	if args.has("--tables"):
		__retable(repo, args[args.find("--tables") + 1])
	var names: Array = repo.battle_tactics.keys()
	print("%-14s" % "", " ".join(names.map(func(n: String) -> String: return "%7s" % n.left(7))), "    mean")
	var over := 0
	for own: String in names:
		var line := "%-14s" % own
		var sum := 0.0
		for foe: String in names:
			var share := __wins(repo, own, foe, seeds, args.has("--arms"))
			line += " %7.1f" % share
			if foe != own:
				sum += share
		var mean := sum / (names.size() - 1)
		over += int(mean > 60.0)
		print("%s %7.1f%s" % [line, mean, "  OVER 60" if mean > 60.0 else ""])
	print("tactics over 60 per cent: %d" % over)
	quit()


func __retable(repo: DataRepository, dir: String) -> void:
	repo.battle_tactic_matchups = {}
	for row: Dictionary in DataCsv.parse_csv(dir.path_join("tactics.csv"), ["tactic"]):
		for key: String in ["attack_permille", "defence_permille", "flanked_permille", "rest_days", "bold_lean"]:
			repo.battle_tactics[row["tactic"]][key] = int(row[key])
	for row: Dictionary in DataCsv.parse_csv(dir.path_join("tactic_matchups.csv"), ["tactic"]):
		repo.battle_tactic_matchups.get_or_add(row["tactic"], {})[row["vs_tactic"]] = int(row["attack_permille"])


## Per cent of `seeds` fights won by `own` against `foe`.
func __wins(repo: DataRepository, own: String, foe: String, seeds: int, arms: bool) -> float:
	var won := 0.0
	for number: int in seeds:
		var first := number % 2 == 0
		var result := __fight(repo, own if first else foe, foe if first else own, number, arms)
		won += 0.5 if result == "" else float((result == "att") == first)
	return 100.0 * won / seeds


## The side that stands when the other has broken, "" for a draw.
func __fight(repo: DataRepository, att: String, def: String, number: int, arms: bool) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = number
	var tactic := {"att": att, "def": def}
	var men := {"att": MEN, "def": MEN}
	var morale := {"att": MORALE, "def": MORALE}
	var ready := {"att": 0, "def": 0}
	var none: Array[String] = []
	var pair := {"kind": "line", "file": 0, "att": "att", "def": "def", "att_flank": none, "def_flank": none, "att_shots": none, "def_shots": none}
	for day: int in int(repo.bal("battle_max_rounds")):
		var acting := {}
		var powers := {}
		for side: String in BattleSystem.SIDES:
			acting[side] = BattleTactics.acts(repo, tactic[side], true, ready[side], day)
		for side: String in BattleSystem.SIDES:
			var other := "def" if side == "att" else "att"
			powers[side] = men[side] * BattleTactics.strength_permille(repo, tactic[side], tactic[other], acting[side])
			powers[side] = powers[side] * (int(repo.bal("army_morale_base_permille")) + morale[side] * int(repo.bal("army_morale_step_permille"))) / 1000
			if arms:
				powers[side] = powers[side] * __arms(repo, tactic[side], tactic[other], side == "att") / 1000
			if acting[side]:
				ready[side] = BattleTactics.ready_after(repo, tactic[side], day)
		var out := BattlePairs.resolve(repo, pair, powers, rng.randi_range(0, 999))
		var broken: Array[String] = []
		for side: String in BattleSystem.SIDES:
			men[side] -= men[side] * int(out["loss_permille"][side]) / 1000
			morale[side] += int(out["morale"][side])
			if morale[side] <= int(repo.bal("battle_break_morale")) or __routed(repo, out["tier"]) == side:
				broken.append(side)
		if broken.size() == 2:
			return ""
		if not broken.is_empty():
			return "def" if broken[0] == "att" else "att"
	return ""


func __arms(repo: DataRepository, own: String, foe: String, attacking: bool) -> int:
	return BattleMatchup.permille(repo, {ARM[repo.battle_tactics[own]["arm"]]: MEN}, [{ARM[repo.battle_tactics[foe]["arm"]]: MEN}], attacking)


func __routed(repo: DataRepository, tier: String) -> String:
	for row: Dictionary in repo.battle_outcomes:
		if row["tier"] == tier:
			return {"attacker": "att", "defender": "def"}.get(String(row["rout"]), "")
	return ""
