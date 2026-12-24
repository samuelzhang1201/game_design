extends RefCounted
## A field battle on open ground whose units are of the arms a test names, laid on its cells: for the
## suites that ask who shoots, charges, flanks or defends once two lines stand face to face.

const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")

const ID := 9463
const PLACE := Vector2i(100000, 100000)
const START_DAY := 5
const APART_M := 4000  ## from the crown's first unit to the foe's
const RANK_STEP_M := 20  ## how much farther from its cell each next unit begins, so the arms fill the cells in order


## The crown's units, one for each arm of `att`, attack the foe's, one for each of `def`, who hold.
## Every arm is one man a piece, `people` men a unit. The cells are given in the order of the arms:
## foot and horse to the front (the middle, then files -1 and 1), shooters behind them. Nobody has
## moved yet: `{repo, state, battle, att, def}`, the last two the codes in order.
static func field(repo: DataRepository, seed_value: int, att: Array, def: Array, people := 50) -> Dictionary:
	SuiteData.open_country(repo)
	var state := SuiteData.campaign(repo, seed_value)
	state.day = START_DAY
	state.town_seat.clear()
	state.ai_hosts.clear()
	for arm: Dictionary in repo.world_table("military", "unit_types").values():
		arm["crew"] = "1"
	var battle := Battle.from_dict({"id": ID, "att": __units(repo, state, state.regiments, att, 1, people),
		"def": __units(repo, state, state.foes, def, -1, people), "rounds": 0, "start_day": state.absolute_day(), "town": "",
		"actions": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}})
	state.battles.assign([battle])
	for side: String in BattleSystem.SIDES:
		for code: String in battle.side(side).units:
			BattleBreak.bring(battle, side, code)
	BattleFormation.ensure(battle)
	BattleRules.freeze(repo, state, battle)
	BattleDeployment.choose_ground(repo, state, battle)
	return {"repo": repo, "state": state, "battle": battle, "att": battle.att.units.duplicate(), "def": battle.def.units.duplicate()}


static func __units(repo: DataRepository, state: GameState, table: Dictionary, arms: Array, side: int, people: int) -> Array:
	var codes: Array = table.keys().filter(func(code: String) -> bool:
		return not ArmyRoute.is_naval(repo, state, code) and ArmySystem.living_count(repo, state, code) > 0)
	codes.sort()
	codes = codes.slice(0, arms.size())
	for i: int in arms.size():
		set_arm(repo, state, codes[i], arms[i], people)
		@warning_ignore("integer_division")
		stand(state, codes[i], PLACE + Vector2i(side * (APART_M / 2 - i * RANK_STEP_M), 0))
		var drawn := Regiment.edit_of(state, codes[i])
		drawn.supplies = 100000
		drawn.morale = 100
		drawn.stance = "hold"
	return codes


## `code` is `people` fit men of one arm.
static func set_arm(repo: DataRepository, state: GameState, code: String, arm: String, people: int) -> void:
	var row: Dictionary = state.army_roster[code]
	row["is_royal"] = "0"
	for other: String in repo.world_table("military", "unit_types"):
		row[other] = "0"
	row[arm] = str(people)
	var raised := Personnel.replace(repo, state, code, people)
	if not raised.is_ok():
		push_error("battle_drawn_up: %s" % raised["error"])


static func stand(state: GameState, code: String, at: Vector2i) -> void:
	var entry := Regiment.edit_of(state, code)
	entry.x_m = at.x
	entry.y_m = at.y
	entry.dest_x_m = at.x
	entry.dest_y_m = at.y
	entry.order = ArmySystem.ORDER_STANDBY
	for key: String in ["camp_town", "camp_state", "facing_deg"]:
		entry.unset(key)
	entry.march.departure = null
## The next day's deployment.
static func next_day(f: Dictionary) -> void:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)


## Deployment days, the day of contact the first, until every holder of a cell stands in it.
static func draw_up(f: Dictionary) -> Dictionary:
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	for i: int in 4:
		if f.battle.ground.cells.keys().all(func(code: String) -> bool: return BattleDeployment.formed(f.battle, code)):
			return f
		next_day(f)
	push_error("battle_drawn_up: the lines never formed")
	return f


static func pairs(f: Dictionary) -> Array[LinePair]:
	return BattleEngagement.pairs(f.repo, f.state, f.battle)


## The fight `code` is in today, null when it is in none.
static func pair_of(f: Dictionary, code: String) -> LinePair:
	return BattleEngagement.pair_of(pairs(f), code)


## What scales `code`'s losses today, null when nobody strikes it.
static func context(f: Dictionary, code: String) -> PendingRound.Context:
	var pair := pair_of(f, code)
	return null if pair == null else BattleEngagement.context(f.repo, f.state, f.battle, pair, code)


## The battle's day: its round event, {} when nobody fought.
static func fight(f: Dictionary) -> Dictionary:
	var out := BattleSystem.step_battle(f.repo, f.state, int(f.battle["id"]))
	if out.status != "complete":
		push_error("battle_drawn_up: %s" % out.error)
	for event: Dictionary in out.events:
		if event["kind"] == "round":
			return event
	return {}


## Every fight costs both blocks `permille` of their men, all of them dead, no morale, and routs nobody.
static func fixed_losses(repo: DataRepository, permille: int) -> void:
	for tier: Dictionary in repo.battle_outcomes:
		tier.merge({"attacker_loss_permille": permille, "defender_loss_permille": permille, "attacker_morale": 0,
			"defender_morale": 0, "wounded_share_permille": 0, "rout": "none"}, true)


## A received task of `code` in the battle.
static func order(f: Dictionary, id: String, code: String, task: String, target := "") -> void:
	var issued := BattleTaskSystem.issue_task(f.repo, f.state, {"id": id, "unit": code,
		"battle_id": int(f.battle["id"]), "task": task, "target_unit": target})
	if issued["status"] != "pending" or BattleTaskSystem.deliver_task(f.repo, f.state, id)["status"] != "received":
		push_error("battle_drawn_up: %s refused" % id)


## A cohort of `code` with fit men, spoilt so that the round's losses cannot be written: `{id, origin}`.
static func spoil(state: GameState, code: String) -> Dictionary:
	for id: String in state.military_rosters[code].cohort_ids:
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.fit > 0:
			var origin := cohort.source_population_field
			cohort.source_population_field = "invalid"
			return {"id": id, "origin": origin}
	push_error("battle_drawn_up: %s has no fit cohort" % code)
	return {}


static func mend(state: GameState, spoilt: Dictionary) -> void:
	state.military_cohorts[spoilt["id"]].source_population_field = spoilt["origin"]


static func roundtrip(state: GameState) -> GameState:
	return GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
