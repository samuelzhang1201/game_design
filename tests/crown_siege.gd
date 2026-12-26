extends RefCounted
## The king's own siege for a test: a quiet land with no enemy in the field, two of his regiments near
## an enemy town that the crown has a report of, and he beside them, so his orders need no courier.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

var repo: DataRepository
var state: GameState
var engine: TickEngine
var town := ""
var near := ""   ## 26 km from the town
var far := ""    ## 60 km from it


## `works`: "town" (an open one), "walls" or "citadel". No regiment stands in it. `data`: a session's own,
## when its kernel is to hold the siege.
func _init(works := "town", data: DataRepository = null) -> void:
	repo = SuiteData.open_country(data if data != null else SuiteData.repo())
	state = SuiteData.campaign(repo, 7)
	state.ai_hosts.clear()
	state.foes.clear()
	state.battles.clear()
	engine = TickEngine.new(repo)
	var kings := Play.land_regiments(repo, 200).filter(func(c: String) -> bool: return HouseMen.is_kings(repo, state, c))
	near = kings[0]
	far = kings[1]
	__stand_before(__enemy_town(func(code: String) -> bool:
		return TownWalls.works_of(repo, state, code) == works and __garrison(code).is_empty() \
			and not SiegeSystem.taken_cells(repo, state, code).is_empty()))
	repo.balance["king_command_radius_m"] = 100000.0
	state.metrics["treasury"] = 1000


## The same, but before a town that a regiment of its realm stands by.
func at_a_garrisoned_town() -> void:
	__stand_before(__enemy_town(func(code: String) -> bool: return not __garrison(code).is_empty()))


func __garrison(code: String) -> Array:
	return TownMilitia.standing_at(repo, state, code, repo.resolve_realm("raider_realm"))


func __stand_before(code: String) -> void:
	town = code
	report(town)
	var at := Play.town_m(repo, town)
	Play.park_army(repo, state, at)
	Play.place(repo, state, near, at + Vector2i(26000, 0), ArmySystem.ORDER_GARRISON)
	Play.place(repo, state, far, at + Vector2i(60000, 0), ArmySystem.ORDER_GARRISON)
	state.king_state.x_m = at.x + 40000
	state.king_state.y_m = at.y


## The first town of the raiders, in code order, that is `wanted`.
func __enemy_town(wanted: Callable) -> String:
	var raider := repo.resolve_realm("raider_realm")
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		if MapOwnership.town_holder(repo, state, code) == raider and wanted.call(code):
			return code
	return ""


## A spy's report of the people of `code`, on the manor it stands in, as SpySystem files it.
func report(code: String) -> void:
	var facts: Array[Missive.Fact] = [Missive.Span.new("town_people", Msg.make("letter.label.siege"), 5000, 9000)]
	MissiveLog.add(repo, state, Missive.new("spy", "credible", state.absolute_day(),
		MapTargets.on_map(repo, MapTarget.manor(int(MapEconomy.burg_cells(repo)[code]))), Msg.make("letter.title.king_report"), facts))


## The order that `codes` besiege `target`.
func order(target: String, codes: Array) -> ActionRequest:
	var at := Play.town_m(repo, target)
	return ActionRequest.make("ARMY_TASK", {"request_id": "r%d" % state.army_tasks.size(), "kind": "siege",
		"unit_codes": codes, "center_x_m": at.x, "center_y_m": at.y, "radius_m": 1000, "known_target_id": target,
		"encounter_policy": ""})


## `request` given and paid; its refusal, Msg.ok() when there is none.
func give(request: ActionRequest) -> Dictionary:
	var actions := ActionSystem.new(repo)
	var why := actions.validate(request, state)
	if Msg.is_ok(why):
		actions.execute(request, state)
	return why


## The task by which `codes` besiege the town.
func besiege(codes: Array) -> ArmyTask:
	give(order(town, codes))
	return state.army_tasks[state.army_tasks.keys().back()]


func day() -> void:
	Play.day(engine, state, true)


func record() -> Siege:
	return Siege.at_town(state, town)


## Days until the siege has opened, ten at most.
func until_open() -> void:
	for _i: int in 10:
		if record() != null:
			return
		day()
