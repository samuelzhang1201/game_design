extends SceneTree
## Even field battles, six units a side, to weigh who wins them: the side that attacks or the one that
## holds, the crown or the enemy, and how many nobody wins:
##   Godot --headless --path . -s tools/balance/even_sweep.gd [-- --seeds N --from N
##       --mix mixed,foot,horse --set battle_tactic_stance_permille=40,battle_max_rounds=15
##       --turned --flat --no-king --lines --rite pray --foe-men 750 --morale 50 --noble]
## Every unit has 600 men of one arm and 80 morale, other units and commanders each seed; each side
## fights by its commanders' picks. Every seed is played twice a mix, with the crown attacking and
## holding. The crown comes from the west, whose ground lies lower: `--turned` has it come from the
## east, `--flat` makes all ground alike; `--no-king` leaves the king, whose presence lifts the crown's
## men, at home. `--rite` is what the king does before each battle (an answer of BattleKingsRite; "raise" for
## the first man who may be; `--noble` puts one at the head of a unit), and the last figure says in how
## many he did it; `--foe-men` and `--morale` give the enemy other numbers and the crown's men
## another heart. `--set` plays with other values of the balance tables, `--lines` adds a line of JSON a battle.

const SuiteData := preload("res://tests/suite_data.gd")
const Field := preload("res://tests/battle_field.gd")
const Play := preload("res://tests/invasion_play.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")
const MEN := 600
const MORALE := 80
const UNITS := 6
const LAST_DAY := 30
## Mix -> the arm of each unit, in the order the units take their cells.
const MIXES := {"mixed": ["infantry", "infantry", "cavalry", "archers", "infantry", "cavalry"],
	"foot": ["infantry", "infantry", "infantry", "archers", "archers", "infantry"],
	"horse": ["cavalry", "infantry", "cavalry", "cavalry", "archers", "infantry"]}

var __args := OS.get_cmdline_user_args()
var __repo: DataRepository
var __spot := Vector2i.ZERO   # the ground they all fight on
var __land: Array = []   # the crown's units to draw from


func _initialize() -> void:
	__repo = DataRepository.load_all("res://data")
	for pair: String in __option("--set", "").split(",", false):
		__repo.balance[pair.get_slice("=", 0)] = int(pair.get_slice("=", 1))
	if "--flat" in __args:
		__repo.army_terrain.clear()
		__repo.balance["army_height_bonus_permille_per_100m"] = 0
	__spot = Field.ground(__repo)
	__land = Play.land_regiments(__repo, 100)
	var from := int(__option("--from", "1"))
	var sum := {}
	for mix: String in __option("--mix", ",".join(MIXES.keys())).split(","):
		var here := {}
		for seed_value: int in range(from, from + int(__option("--seeds", "18"))):
			for crown: String in Battle.SIDES:
				var out := __battle(mix, crown, seed_value)
				for tally: Dictionary in [here, sum]:
					__count(tally, out, crown)
				if "--lines" in __args:
					print("LINE ", JSON.stringify(out.merged({"mix": mix, "crown": crown, "seed": seed_value})))
		print("%-6s %s" % [mix, __told(here)])
	print("%-6s %s" % ["all", __told(sum)])
	quit()


func __option(name: String, fallback: String) -> String:
	var at := __args.find(name)
	return __args[at + 1] if at >= 0 and at + 1 < __args.size() else fallback


func __count(tally: Dictionary, out: Dictionary, crown: String) -> void:
	var won := String(out["winner"])
	for key: String in ["battles", "drawn"] if won == "" else ["battles", won, "crown" if won == crown else "foe"]:
		tally[key] = int(tally.get(key, 0)) + 1
	tally["rites"] = int(tally.get("rites", 0)) + int(out["rite"])


func __told(tally: Dictionary) -> String:
	return "attackers %d, holders %d | crown %d, enemy %d | drawn %d of %d | rites %d" % [tally.get("att", 0), tally.get("def", 0),
		tally.get("crown", 0), tally.get("foe", 0), tally.get("drawn", 0), tally["battles"], tally.get("rites", 0)]


## One battle to its end: `{winner ("att", "def" or ""), why, rounds, units}`. `units`: a row each, as
## it stood after the first round.
func __battle(mix: String, crown: String, seed_value: int) -> Dictionary:
	var state := __field(mix, crown, seed_value)
	var engine := TickEngine.new(__repo)
	var first := state.absolute_day()
	var main := -1
	var out := {"winner": "", "why": "never", "rounds": 0, "units": [], "falls": [], "rite": false}
	while state.absolute_day() - first < LAST_DAY:
		var day := __day(engine, state)
		if day.status != "complete":
			push_error("even_sweep: the day waits: %s" % day.error)
			return out
		for event: Dictionary in day.journal.battles:
			if event["kind"] == "start" and main < 0:
				main = int(event["battle_id"])
			if int(event.get("battle_id", -1)) != main:
				continue
			if event["kind"] == BattleKingsRite.STEP:
				out["rite"] = true
			if event["kind"] == "round":
				(out["falls"] as Array).append((event["pairs"] as Array).map(func(p: Dictionary) -> Array:
					return [p["kind"], p["tier"], p["att_power"], p["def_power"]]))
			if event["kind"] == "end":
				var held := String(event["winner"])
				out["why"] = event["why"]
				out["rounds"] = event["rounds"]
				out["winner"] = "" if event["why"] in ["rounds", "withdrawn"] or (event.get(held, []) as Array).is_empty() else held
				return out
		var battle := Battle.by_id(state, main)
		if battle != null and battle.rounds == 1 and (out["units"] as Array).is_empty():
			for side: String in Battle.SIDES:
				for code: String in battle.side(side).units:
					out["units"].append(__row(state, battle, side, code))
	return out


## The day, with the parley refused and every other question answered as the commanders would.
func __day(engine: TickEngine, state: GameState) -> TickEngine.Day:
	var out := engine.resolve_day(state)
	while out.status == "blocked":
		var asked := out.decision
		var answer := Play.unattended_choice(__repo, state, asked)
		if String(asked["kind"]) == BattleParley.KIND:
			answer = __parley_answer(asked)
		elif answer == "":
			answer = String(asked["choices"][0])
		if engine.resolve_decision(state, String(asked["token"]), answer).status != "accepted":
			break
		out = engine.resolve_day(state)
	return out


## The rite asked for where it is the king's to give; the envoys and the champions are sent back.
func __parley_answer(asked: Dictionary) -> String:
	var choices: Array = asked["choices"]
	if String(asked["step"]) == BattleKingsRite.STEP and "--rite" in __args:
		for choice: String in choices:
			if choice.begins_with(__option("--rite", "")):
				return choice
	return "pass" if "pass" in choices else "refuse"


func __field(mix: String, crown: String, seed_value: int) -> GameState:
	var state := SuiteData.summoned(__repo, SuiteData.campaign(__repo, seed_value))
	for host: RaidHost in __repo.raid_hosts:
		for code: String in ArmySystem.host_units(__repo, null, host):
			if not state.foes.has(code) and not Units.is_naval(__repo, code):
				state.foes[code] = ArmySystem.starting_state(__repo, Units.row(__repo, code, state), state)
	var ours := __drawn(state, __land, seed_value)
	var foes := __drawn(state, state.foes.keys(), seed_value)
	for code: String in state.foes.keys():
		if not code in foes:
			state.foes.erase(code)
	Play.park_army(__repo, state, __spot)
	var west := 1 if "--turned" in __args else -1
	__stand(state, ours, MIXES[mix], west, crown == "att", MEN, int(__option("--morale", str(MORALE))))
	if "--noble" in __args:
		__give_a_noble(state, ours[0])
	__stand(state, foes, MIXES[mix], -west, crown == "def", int(__option("--foe-men", str(MEN))), MORALE)
	for code: String in foes:
		var column := Regiment.edit_of(state, code)
		column.extra["battle_plan"] = "attack" if crown == "def" else "hold"
		column.host = ""   # of no host: nobody weighs the fight each morning and draws off (EnemyAnswer)
	state.ai_hosts.clear()
	state.town_seat.clear()   # a unit that keeps its town's seat would fight in the field as if behind its walls (ArmySeats.seated_in)
	if not "--no-king" in __args:
		var king := King.edit_of(state)
		king.stand(__spot + Vector2i(west * 4000, 0))
		king.travel_state = King.FOLLOWING
		king.follow_code = ours[0]
	return state


## The first noble who may command `code` does: its men were raised anew, under soldiers of their own.
func __give_a_noble(state: GameState, code: String) -> void:
	var ids := state.characters.keys()
	ids.sort()
	for id: String in ids:
		if id != "you" and MilitaryCommanders.assign(__repo, state, code, id, Msg.make("test")).is_ok():
			return
	push_error("even_sweep: nobody may command %s" % code)


## Six of `codes` that can fight under a commander, other ones each seed.
func __drawn(state: GameState, codes: Array, seed_value: int) -> Array:
	var able := codes.filter(func(code: String) -> bool:
		return not Units.is_naval(__repo, code) and Units.can_fight(__repo, state, code) and UnitRoster.commander_of(state, code) != "")
	able.sort()
	var dice := RandomNumberGenerator.new()
	dice.seed = seed_value * 7919
	for i: int in range(able.size() - 1, 0, -1):
		var j := dice.randi_range(0, i)
		var kept: String = able[i]
		able[i] = able[j]
		able[j] = kept
	return able.slice(0, UNITS)


## `codes` of `arms` on their side of the ground (`way` -1 or 1), marching through it or waiting at it.
func __stand(state: GameState, codes: Array, arms: Array, way: int, marches: bool, men: int, morale: int) -> void:
	for i: int in codes.size():
		Drawn.set_arm(__repo, state, codes[i], arms[i], men)
		var from := __spot + Vector2i(way * (6000 if marches else 1500), (i * 2 - 5) * 600)
		Play.place(__repo, state, codes[i], from, ArmySystem.ORDER_MARCH if marches else ArmySystem.ORDER_GARRISON)
		var unit := Regiment.edit_of(state, codes[i])
		if marches:
			unit.dest_x_m = __spot.x - way * 12000
			unit.dest_y_m = from.y
		unit.supplies = 400000
		unit.morale = morale
		unit.stance = ArmySystem.STANCE_DEFAULT


func __row(state: GameState, battle: Battle, side: String, code: String) -> Dictionary:
	var person: Character = state.characters.get(UnitRoster.commander_of(state, code)) as Character
	var row := {"code": code, "side": side, "crown": not Units.is_foe(state, code), "arm": BattleTacticUse.arm_of(__repo, state, code),
		"tactic": BattleTacticUse.of(battle, code), "boldness": person.attributes.get("boldness", 50) if person != null else -1,
		"training": Units.record(state, code).training}
	var foe := BattleLines.opposite(battle, code)
	var strength := BattleRounds.unit_strength(__repo, state, code, func(c: String) -> String: return BattleSystem.stance_of(state, c),
		BattleRounds.unit_action(__repo, state, battle, code).kind == "attack", [foe] if foe != "" else [])
	row["base"] = strength.get("base", 0)
	row["power"] = strength.get("power", 0)
	row["foe"] = foe
	for factor: Dictionary in strength.get("factors", []):
		var source := String(factor["source"])
		row["tactic:own" if source.begins_with("tactic") else source] = factor["permille"]
	return row
