extends SceneTree
## A wave of the raider realm's war played whole on many seeds, on the pack's own dates, to weigh a
## change to how its hosts fight:
##   Godot --headless --path . -s tools/balance/war_sweep.gd -- --wave foray|invasion
##       [--crown houses|field] [--seeds 1,2,3] [--days N] [--saves DIR] [--prepare]
##       [--set host_beaten_permille=1,host_call_days=3] [--trace]
## `--crown houses`: nobody gives an order, the houses defend their land. `--crown field`: every
## house serves the king, and the ARMY strongest units stand together near the border when the wave
## crosses and strike in a body at the nearest column they see (__strike).
## The realm before the wave is the same whatever the hosts do later, so `--prepare` plays each seed
## to the day before the crossing and keeps it in DIR; a run with `--saves DIR` starts from there.
## Two checkouts read the same files, so both meet the same realm.
##
## A line a seed: whether the crown won (every host of the wave is gone and holds no town; the foray,
## which goes home by itself, must have left beaten), the towns that fell, the day and month it was
## decided (the last host turned for home), the battles won and lost, the men lost on each side and
## the plunder. "open" is a war not over when the run ends, `--days` after the crossing.
## A TURNED line tells when a host turned for home and why; `--trace` adds a line a battle.
## `--set` plays with other values of `data/battle/balance.csv` and the other balance tables.

const Play := preload("res://tests/invasion_play.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const ROLES := {"foray": RaidHost.ROLE_RAIDER, "invasion": RaidHost.INVASION}
const DAYS := {"foray": 45, "invasion": 150}
const ARMY := 8
const BODY := 4          # as many units together before they strike
const BODY_M := 12000    # together: within this of the first of them
const REACH_M := 70000   # as far as they go for a column

var __args := OS.get_cmdline_user_args()
var __repo: DataRepository
var __roles := ""
var __muster := Vector2i.ZERO
var __stopped := false


func _initialize() -> void:
	var wave := __option("--wave", "foray")
	__roles = ROLES[wave]
	__repo = SuiteData.repo()
	for seed_text: String in __option("--seeds", "7").split(","):
		var path := "%s/%s_%s.json" % [__option("--saves", "."), wave, seed_text]
		var state: GameState
		if "--saves" in __args and not "--prepare" in __args:
			state = SaveLoad.load_game(path)
		else:
			state = __before_the_wave(int(seed_text))
		if __stopped:
			quit(1)
			return
		if "--prepare" in __args:
			SaveLoad.save_game(state, path)
			print("%s: day %d" % [path, state.absolute_day()])
			continue
		print("%s %s seed %s: %s" % [wave, __option("--crown", "houses"), seed_text,
			__war(state, int(__option("--days", str(DAYS[wave]))))])
	quit()


func __option(name: String, fallback: String) -> String:
	var at := __args.find(name)
	return __args[at + 1] if at >= 0 and at + 1 < __args.size() else fallback


func __crossing() -> int:
	return __repo.raid_hosts.filter(func(row: Dictionary) -> bool: return String(row["role"]) in __roles.split("|")).map(
		func(row: Dictionary) -> int: return int(row["appear_day"])).min()


func __before_the_wave(seed_value: int) -> GameState:
	var engine := TickEngine.new(__repo)
	var state := Play.opened(__repo, engine, seed_value)
	while not __stopped and state.absolute_day() < __crossing() - 1:
		__day(engine, state)
	return state


## A day with nobody at the table: each question answered as the commanders would, each event by its first choice.
func __day(engine: TickEngine, state: GameState) -> void:
	var out := Play.day(engine, state, true)
	while out.status == "blocked":
		var token := String(out.decision["token"])
		engine.resolve_decision(state, token, BattleEvents.commander_choice(__repo, state, state.battle_events[token]))
		out = Play.day(engine, state, true)
	if out.status != "complete":   # a day that does not end would be played for ever
		push_error("war_sweep: day %d stopped: %s" % [state.absolute_day(), out.error])
		__stopped = true
	while state.pending_event != null:
		engine.events.apply_choice(state.pending_event.choices[0].choice_id, state)


func __war(state: GameState, days: int) -> String:
	for pair: String in __option("--set", "").split(",", false):
		__repo.balance[pair.get_slice("=", 0)] = float(pair.get_slice("=", 1))
	var engine := TickEngine.new(__repo)
	var last := __crossing() + days
	var army: Array = []
	if __option("--crown", "houses") == "field":
		army = __raise(state)
	var tally := {"towns": 0, "won": 0, "lost": 0, "drawn": 0, "beaten": 0}
	var turned := {}
	var men := [__men(state, false), __men(state, true)]
	while not __stopped and state.absolute_day() < last and not __over(state):
		if not army.is_empty():
			__strike(state, army)
		__day(engine, state)
		for event: Dictionary in engine.day_ai:
			if event.get("type", "") == "host_mode" and event["mode"] in HostMind.HOMEWARD \
					and HostMind.role_of(__repo, state, event["host"]) in __roles.split("|"):
				turned[event["host"]] = event["day"]
				print("TURNED day %d %s %s: %s" % [int(event["day"]) - __crossing(), event["host"], event["mode"], event["why"]])
				tally["beaten"] += 1 if String(event["why"]).begins_with("beaten") else 0
		for event: Dictionary in engine.day_siege:
			tally["towns"] += 1 if event.get("kind", "") == "siege_fallen" else 0
		for event: Dictionary in engine.day_battles:
			if event.get("kind", "") == "end" and int(event["rounds"]) > 0:
				tally[__result(state, event)] += 1
				if "--trace" in OS.get_cmdline_user_args():
					print("BATTLE day %d %s town=%s att %d def %d rounds %d why %s" % [state.absolute_day() - __crossing(), __result(state, event), event["town"], event["att"].size(), event["def"].size(), event["rounds"], event["why"]])
	var over := __over(state)
	var held := state.occupations.size()
	var won: bool = over and held == 0 and (tally["beaten"] > 0 or __option("--wave", "foray") == "invasion")
	var decided: int = turned.values().max() if over and not turned.is_empty() else -1
	return "%s, towns fell %d held %d, decided %s, beaten hosts %d, battles %d won %d lost %d drawn, men lost %d / %d, plunder %d" % [
		"won" if won else ("lost" if over else "open"), tally["towns"], held,
		"day %d month %d" % [decided - __crossing(), Calendar.tick_of_day(decided)] if decided >= 0 else "never",
		tally["beaten"], tally["won"], tally["lost"], tally["drawn"],
		men[0] - __men(state, false), men[1] - __men(state, true), EnemyAi.plunder_of(__repo, state, __roles)]


func __result(state: GameState, event: Dictionary) -> String:
	var winner := String(event["winner"])
	if winner == "":
		return "drawn"
	return "lost" if event[winner].any(func(c: String) -> bool: return ArmySystem.is_foe(state, c)) else "won"


func __over(state: GameState) -> bool:
	return HostMind.hosts_in(__repo, state, __roles).all(func(host: String) -> bool:
		return WarBeats.gone(__repo, state, host) or state.ai_hosts[host].kept_home != "")


## The living men of the crown's land units, or of the wave's hosts.
func __men(state: GameState, foes: bool) -> int:
	var codes: Array = []
	if foes:
		for host: String in HostMind.hosts_in(__repo, state, __roles):
			codes.append_array(HostMind.regiments_of(state, host))
	else:
		codes = state.regiments.keys().filter(func(c: String) -> bool: return TownMilitia.town_of(state, c) == "")
	return codes.reduce(func(sum: int, c: String) -> int: return sum + MilitaryRoster.living(state, c), 0)


## Every house serves; the strongest units stand at the crown's town nearest to where the wave crosses.
func __raise(state: GameState) -> Array:
	SuiteData.summoned(__repo, state)
	var home := HostMind.home_m(__repo, state, HostMind.hosts_in(__repo, state, __roles)[0])
	var towns: Array = TownStores.realm_towns(__repo, state).map(func(town: String) -> Array:
		return [MarchClearance.dist2(Play.town_m(__repo, town), home), town])
	towns.sort()
	__muster = Play.town_m(__repo, towns[0][1])
	var units: Array = state.regiments.keys().filter(func(c: String) -> bool:
		return not Units.is_naval(__repo, c, state) and Units.can_fight(__repo, state, c)).map(func(c: String) -> Array:
			return [-ArmyPower.power(__repo, state, c, "attack"), c])
	units.sort()
	var army: Array = units.slice(0, ARMY).map(func(row: Array) -> String: return row[1])
	for code: String in army:
		Play.arrive(__repo, state, code, __muster)
	return army


## The army's morning: those who are together and fit go for the nearest column in sight, each as an
## attack order sends it; the others come back to the muster town.
func __strike(state: GameState, army: Array) -> void:
	var free: Array = army.filter(func(c: String) -> bool:
		if not state.regiments.has(c) or not Units.can_fight(__repo, state, c) or BattleSystem.battle_of(state, c) != null:
			return false
		var unit: Regiment = state.regiments[c]
		return unit.tie.disengaging == 0 and unit.tie.let_go_until < 0 and unit.morale >= 40 and not unit.tie.captured)
	if free.is_empty() or free.any(func(c: String) -> bool: return ArmyAttack.foe_of(state, c) != ""):
		return
	var body: Array = []
	for first: String in free:
		var near: Array = free.filter(func(c: String) -> bool: return Units.within(Units.at_m(__repo, state, c), Units.at_m(__repo, state, first), BODY_M))
		if near.size() > body.size():
			body = near
	var foes: Array = Sight.seen_foes(__repo, state).filter(func(f: String) -> bool:
		return Units.can_fight(__repo, state, f) and not BattleRetreat.homeward(state, f)).map(func(f: String) -> Array:
			return [MarchClearance.dist2(Units.at_m(__repo, state, f), Units.at_m(__repo, state, body[0])), f])
	foes.sort()
	if body.size() >= BODY and not foes.is_empty() and foes[0][0] <= REACH_M * REACH_M:
		for code: String in body:
			ArmyRoute.set_march_m(__repo, state, code, Units.at_m(__repo, state, foes[0][1]))
			Regiment.edit_of(state, code).follow_foe = foes[0][1]
		return
	for code: String in free:
		if not Units.within(Units.at_m(__repo, state, code), __muster, BODY_M) and state.regiments[code].order != ArmySystem.ORDER_MARCH:
			ArmyRoute.set_march_m(__repo, state, code, __muster)
