extends SceneTree
## A town besieged and stormed by the main host, on many seeds, for tuning what works are worth:
##   Godot --headless --path . -s tools/balance/storm_sweep.gd [-- --seeds N --units 1,4,8
##       --works open,walls,citadel --feed --set battle_storm_columns=2 --defend walls=1500]
## The first `units` of the crown's three largest regiments garrison the town the host chose, the
## rest of the army far off, the host keeping its plan (tests/kernel/test_invasion_end_to_end.gd,
## "stormed"). Prints a line a seed (the days of the siege, the first storm, the fall and the
## lifting, why the host left, the storm's rounds, the dead and wounded of each side, the most
## columns of the besieging hosts that camped at the town, and how many did as the first storm
## began) and a line a case, which tells the sieges beaten off from those the host left for want of
## food. `--feed` gives the host food for the whole run, so that only the fighting decides. `--set`
## changes a value of a balance.csv, `--defend` the defend_permille of one works for every arm but
## the horse, both for this run only.

const Play := preload("res://tests/invasion_play.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const FEATURES: Dictionary[String, Array] = {"open": [], "walls": ["walls"], "citadel": ["walls", "citadel"]}
const DAYS := 60

var __args := OS.get_cmdline_user_args()


func _initialize() -> void:
	var sizes := __option("--units", "1,4,6,8,10").split(",")
	var works := __option("--works", "open,walls,citadel").split(",")
	for units: String in sizes:
		for work: String in works:
			__case(int(units), work, int(__option("--seeds", "10")))
	quit()


func __option(name: String, fallback: String) -> String:
	var at := __args.find(name)
	return __args[at + 1] if at >= 0 and at + 1 < __args.size() else fallback


func __repo(work: String) -> DataRepository:
	var repo := Play.open_on_invasion(SuiteData.with_standoff(SuiteData.repo()))
	for i: int in __args.size() - 1:
		var pair := __args[i + 1].split("=")
		if __args[i] == "--set":
			assert(repo.balance.has(pair[0]), "no such value: " + pair[0])
			repo.balance[pair[0]] = float(pair[1])
		elif __args[i] == "--defend":
			for key: String in repo.army_town_defence:
				if key.begins_with(pair[0] + "|") and key != pair[0] + "|cavalry":
					repo.army_town_defence[key]["defend"] = int(pair[1])
	repo.balance["ai_think_days"] = 999.0
	for town: String in repo.burgs:
		repo.burgs[town].features.assign(FEATURES[work])
	ArmyTerrain.forget_grids()
	Weather.forget()
	return repo


func __case(units: int, work: String, seeds: int) -> void:
	var name := "%d %s" % [units, work]
	var held := 0
	var beaten := 0
	var sums := {"ours": 0, "ours_dead": 0, "theirs": 0, "theirs_dead": 0, "men": 0, "host": 0, "rounds": 0,
		"camped": 0, "camped_storm": 0}
	for seed_value: int in range(11, 11 + seeds):
		var out := __play(__repo(work), units, seed_value)
		held += 1 if int(out["fell"]) < 0 else 0
		beaten += 1 if int(out["fell"]) < 0 and String(out["why"]).begins_with("beaten") else 0
		for key: String in sums:
			sums[key] += int(out[key])
		print("%s seed %d: town %s, siege %d, storm %d, fell %d, lifted %d (%s), rounds %d, garrison %d lost %d (%d dead), host %d lost %d (%d dead), columns at the town %d, at the storm %d" % [
			name, seed_value, out["town"], out["siege"], out["storm"], out["fell"], out["lifted"], out["why"], out["rounds"],
			out["men"], out["ours"], out["ours_dead"], out["host"], out["theirs"], out["theirs_dead"],
			out["camped"], out["camped_storm"]])
	print("== %s: held %d of %d (%d beaten off), garrison lost %.1f%% (%d of %d, %d dead), host lost %.1f%% (%d of %d, %d dead), rounds %.1f, columns at the town %.1f, at the storm %.1f" % [name, held, seeds, beaten,
		100.0 * sums["ours"] / maxi(1, sums["men"]), sums["ours"] / seeds, sums["men"] / seeds, sums["ours_dead"] / seeds,
		100.0 * sums["theirs"] / maxi(1, sums["host"]), sums["theirs"] / seeds, sums["host"] / seeds, sums["theirs_dead"] / seeds,
		float(sums["rounds"]) / seeds, float(sums["camped"]) / seeds, float(sums["camped_storm"]) / seeds])


## The town besieged from the host's crossing to DAYS, days in absolute days, -1 for never.
func __play(repo: DataRepository, units: int, seed_value: int) -> Dictionary:
	var out := {"town": "", "siege": -1, "storm": -1, "fell": -1, "lifted": -1, "why": "", "rounds": 0, "men": 0, "host": 0,
		"ours": 0, "ours_dead": 0, "theirs": 0, "theirs_dead": 0, "camped": 0, "camped_storm": 0}
	var garrison := Play.regiment_units(repo, false, 3).slice(0, units)
	var engine := TickEngine.new(repo)
	var state := Play.opened_summoned(repo, engine, seed_value)
	var main := Play.host(repo, "main")
	var cross := Play.first_appear(repo)
	while state.absolute_day() <= DAYS and int(out["fell"]) < 0:
		var today := state.absolute_day()
		Play.day(engine, state, true)
		if today == cross:
			var town: String = state.ai_hosts[main].target_id
			out["town"] = town
			Play.park_army(repo, state, Play.town_m(repo, town))
			for code: String in garrison:
				Play.arrive(repo, state, code, Play.town_m(repo, town))
				out["men"] += ArmySystem.fit_count(repo, state, code)
			for code: String in EnemyAi.live_regiments(repo, state, main):
				out["host"] += ArmySystem.fit_count(repo, state, code)
				if "--feed" in __args:
					Regiment.edit_of(state, code).supplies = 1000000
		if today > cross and out["why"] == "":
			out["why"] = EnemyAi.should_retreat(repo, state, main)
		for event: Dictionary in engine.day_siege:
			if String(event.get("town", "")) == out["town"]:
				__note(out, String(event.get("kind", "")), today)
		var here := 0
		for host: String in SiegeSystem.besiegers(repo, state, String(out["town"])):
			here += EnemyAi.live_regiments(repo, state, host).filter(func(code: String) -> bool:
				return SiegeSystem.deployed_at(repo, state, code, String(out["town"]))).size()
		out["camped"] = maxi(int(out["camped"]), here)
		for event: Dictionary in engine.day_battles:
			if String(event.get("kind", "")) == "round" and String(event["town"]) == out["town"]:
				if int(out["storm"]) < 0:
					out["storm"] = today
					out["camped_storm"] = here
				out["rounds"] += 1
				for code: String in event["results"]:
					var side := "ours" if code in garrison else "theirs"
					out[side + "_dead"] += int(event["results"][code]["dead"])
					out[side] += int(event["results"][code]["dead"]) + int(event["results"][code]["wounded"])
	return out


func __note(out: Dictionary, kind: String, today: int) -> void:
	var field: String = {"siege_begin": "siege", "siege_fallen": "fell", "siege_lifted": "lifted"}.get(kind, "")
	if field != "" and int(out[field]) < 0:
		out[field] = today
