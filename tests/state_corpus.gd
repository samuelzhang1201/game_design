extends RefCounted
## A fixed set of game states for checks that every change to how GameState is
## held in memory must pass (docs/architecture/KERNEL_INTERNALS.md §9, "State
## corpus"): the save round trip, and later copy() and StateTx. Each state is
## built from scratch, deterministically, from the repository it is given.
##
## - opening: a new campaign (seed 42).
## - day20: the opening after 20 resolved days.
## - battle: a field battle under way (tests/fixtures/battle_scenario.gd).
## - paused_day: a day transaction stopped on an encounter decision, saved
##   mid-day (the setup of test_king_system's encounter-pause test).

const SuiteData := preload("res://tests/suite_data.gd")
const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")

const NAMES: Array[String] = ["opening", "day20", "battle", "paused_day"]


static func build(name: String) -> GameState:
	match name:
		"opening":
			return SuiteData.campaign(SuiteData.repo(), 42)
		"day20":
			var repo := SuiteData.repo()
			var s := SuiteData.campaign(repo, 42)
			var engine := TickEngine.new(repo)
			for i in 20:
				engine.resolve_day(s)
			return s
		"battle":
			var repo := SuiteData.repo()
			var s := BattleScenario.contact(repo, 10)
			var engine := TickEngine.new(repo)
			for i in 5:
				engine.resolve_day(s)
				if not s.battles.is_empty():
					break
			return s
		"paused_day":
			return paused_day(SuiteData.open_country(SuiteData.repo()))
	push_error("StateCorpus: unknown state " + name)
	return null


## The repository a corpus state was built against, for running it on.
static func repo_for(name: String) -> DataRepository:
	return SuiteData.open_country(SuiteData.repo()) if name == "paused_day" else SuiteData.repo()


static func paused_day(repo: DataRepository) -> GameState:
	var state := SuiteData.campaign(repo, 994)
	state.day = 16
	var host: Dictionary = repo.raid_hosts[0]
	var mine := String(state.regiments.keys()[0])
	var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state,
		Units.row(repo, mine, state)))
	var home_px := ArmyRoute.metres_to_pack(repo, at)
	var foe_px := Vector2(home_px.x + 0.2, home_px.y)
	var foe_m := ArmyRoute.pack_to_metres(repo, foe_px)
	host["appear_day"] = state.absolute_day() - 10
	host["start_x"] = int(round(foe_px.x))
	host["start_y"] = int(round(foe_px.y))
	EnemyAi.spawn(repo, state, host)
	for code: String in state.foes:
		Regiment.edit_of(state, code).x_m = foe_m.x
		Regiment.edit_of(state, code).y_m = foe_m.y
		Regiment.edit_of(state, code).dest_x_m = foe_m.x
		Regiment.edit_of(state, code).dest_y_m = foe_m.y
		Regiment.edit_of(state, code).camp_town = ""
	TickEngine.new(repo).resolve_day(state)
	return state


## The state as the save file holds it: JSON text, parsed back.
static func through_save_text(state: GameState) -> GameState:
	return GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict(), "\t", true, true)))
