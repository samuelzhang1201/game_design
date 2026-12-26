class_name CourierOrder
extends StateRecord
## What a courier carries, one of Courier.orders: an order for the unit or the place he rides to, a
## battle report for the king, or a letter. This class is the order that needs no more than its name
## (ARMY_GARRISON, ARMY_SEAT, SPY_SEND); every other kind has a class of its own. A saved order
## becomes its own kind again in of_row.

const ALWAYS: Array[String] = ["action_code"]

var action_code := ""


func _init(p_action_code := "") -> void:
	action_code = p_action_code


func _always() -> Array[String]:
	return ALWAYS


## Whether it needs a courier of its own: no other order rides with it.
func rides_alone() -> bool:
	return false


## The order a saved row tells, its own kind.
static func of_row(row: Dictionary) -> CourierOrder:
	var order: CourierOrder
	match String(row.get("action_code", "")):
		"ARMY_MARCH":
			order = March.new()
		"ARMY_STANCE":
			order = Stance.new()
		"SUPPLY_POINT_SET", "SUPPLY_POINT_CLEAR":
			order = Supply.new()
		"SUPPLY_CARRY_SET":
			order = Carry.new()
		"BATTLE_ORDER":
			order = BattleWarrant.new()
		"BATTLE_TASK":
			order = UnitWarrant.new()
		"ARMY_TASK":
			order = AreaWarrant.new()
		"SIEGE_PLAN":
			order = SiegePlan.new()
		"SIEGE_ASSAULT":
			order = Assault.new()
		Decree.ACTION:
			order = Decree.new()
		Summons.ACTION:
			order = Summons.new()
		"KING_REPORT":
			order = Report.new()
		Letter.ACTION:
			order = Letter.new()
		_:
			order = CourierOrder.new()
	order.read(row)
	return order


static func of_rows(rows: Array) -> Array[CourierOrder]:
	var orders: Array[CourierOrder] = []
	for row: Dictionary in rows:
		orders.append(of_row(row))
	return orders


## ARMY_MARCH: where to, through which waypoints, or after which foe.
class March:
	extends CourierOrder
	const TO: Array[String] = ["action_code", "dest_x_m", "dest_y_m"]
	const SOMETIMES: Array[String] = ["waypoints_m", "foe"]
	var dest_x_m := 0
	var dest_y_m := 0
	var waypoints_m: Array = []   ## [x_m, y_m] each
	var foe := ""

	func _init(to := Vector2i.ZERO, p_foe := "", through: Array = []) -> void:
		super("ARMY_MARCH")
		dest_x_m = to.x
		dest_y_m = to.y
		foe = p_foe
		waypoints_m = StateRecord.to_pairs(through)

	func _always() -> Array[String]:
		return TO

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func dest() -> Vector2i:
		return Vector2i(dest_x_m, dest_y_m)

	func dest_px(repo: DataRepository) -> Vector2:
		return MapCoords.metres_to_pack(repo, dest())

	func waypoints() -> Array:
		return StateRecord.from_pairs(waypoints_m)

	func waypoints_px(repo: DataRepository) -> Array:
		return waypoints().map(func(at: Vector2i) -> Vector2: return MapCoords.metres_to_pack(repo, at))


## ARMY_STANCE: how it fights, and on a front which way it faces and whether it waits for its march
## to end.
class Stance:
	extends CourierOrder
	const HOW: Array[String] = ["action_code", "stance"]
	const SOMETIMES: Array[String] = ["facing", "on_arrival", "march_order_id"]
	var stance := ""
	var facing := -1   ## degrees; -1: its own
	var on_arrival := false
	## The march it waits for the end of; -1: the one this courier carries.
	var march_order_id := -1

	func _init(p_stance := "", p_facing := -1, p_on_arrival := false) -> void:
		super("ARMY_STANCE")
		stance = p_stance
		facing = p_facing
		on_arrival = p_on_arrival

	func _always() -> Array[String]:
		return HOW

	func _sometimes() -> Array[String]:
		return SOMETIMES


## SUPPLY_POINT_SET and SUPPLY_POINT_CLEAR: the town a regiment draws on, or no longer does. `to_town`
## is that town when the order rides there; "" when it rides to the column.
class Supply:
	extends CourierOrder
	const FROM: Array[String] = ["action_code", "town"]
	const SOMETIMES: Array[String] = ["rate", "to_town"]
	var town := ""
	var rate := 0   ## per mille of what it eats; 0 for an order to stop
	var to_town := ""

	func _init(p_action_code := "", p_town := "", p_rate := 0) -> void:
		super(p_action_code)
		town = p_town
		rate = p_rate

	func _always() -> Array[String]:
		return FROM

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func rides_alone() -> bool:
		return to_town != ""

	## An older save names the town only where the order rides to it, and no usual rate.
	func read(row: Dictionary) -> void:
		super(row)
		if town == "":
			town = to_town
		if rate == 0 and action_code == "SUPPLY_POINT_SET":
			rate = 1000


## SUPPLY_CARRY_SET: how many days of stores it carries.
class Carry:
	extends CourierOrder
	const LOAD: Array[String] = ["action_code", "days"]
	var days := 0

	func _init(p_days := 0) -> void:
		super("SUPPLY_CARRY_SET")
		days = p_days

	func _always() -> Array[String]:
		return LOAD


## Word that a warrant kept elsewhere in the state has reached the unit it is for; it lapses when
## its courier never arrives.
class Warrant:
	extends CourierOrder


## BATTLE_ORDER: one of GameState.battle_orders.
class BattleWarrant:
	extends Warrant
	const WHICH: Array[String] = ["action_code", "battle_order_id"]
	var battle_order_id := ""

	func _init(id := "") -> void:
		super("BATTLE_ORDER")
		battle_order_id = id

	func _always() -> Array[String]:
		return WHICH


## BATTLE_TASK: one of a unit's tasks (GameState.unit_tasks).
class UnitWarrant:
	extends Warrant
	const WHICH: Array[String] = ["action_code", "unit_task_id"]
	var unit_task_id := ""

	func _init(id := "") -> void:
		super("BATTLE_TASK")
		unit_task_id = id

	func _always() -> Array[String]:
		return WHICH


## SIEGE_PLAN: how the men before `town` are divided, tactic -> men (SiegeOrders).
class SiegePlan:
	extends CourierOrder
	const WHICH: Array[String] = ["action_code", "town", "alloc"]
	var town := ""
	var alloc: Dictionary = {}

	func _init(p_town := "", p_alloc: Dictionary = {}) -> void:
		super("SIEGE_PLAN")
		town = p_town
		alloc = p_alloc

	func _always() -> Array[String]:
		return WHICH


## SIEGE_ASSAULT: the town `town` is to be stormed (SiegeOrders).
class Assault:
	extends CourierOrder
	const WHICH: Array[String] = ["action_code", "town"]
	var town := ""

	func _init(p_town := "") -> void:
		super("SIEGE_ASSAULT")
		town = p_town

	func _always() -> Array[String]:
		return WHICH


## ARMY_TASK: one revision of an area task (GameState.army_tasks).
class AreaWarrant:
	extends Warrant
	const WHICH: Array[String] = ["action_code", "army_task_id", "task_revision"]
	var army_task_id := ""
	var task_revision := 0

	func _init(id := "", p_revision := 0) -> void:
		super("ARMY_TASK")
		army_task_id = id
		task_revision = p_revision

	func _always() -> Array[String]:
		return WHICH

	## An older save calls the task's revision `revision`.
	func read(row: Dictionary) -> void:
		var plain := row.duplicate()
		if plain.has("revision"):
			plain["task_revision"] = plain["revision"]
			plain.erase("revision")
		super(plain)


## LAW_SET: the value a law has now, for the place or unit `scope_key`.
class Decree:
	extends CourierOrder
	const ACTION := "LAW_SET"
	const WHAT: Array[String] = ["action_code", "law", "value", "decree_id", "scope_key"]
	var law := ""
	var value := ""
	var decree_id := 0
	var scope_key := ""

	func _init(p_law := "", p_value := "", p_decree_id := 0, p_scope_key := "") -> void:
		super(ACTION)
		law = p_law
		value = p_value
		decree_id = p_decree_id
		scope_key = p_scope_key

	func _always() -> Array[String]:
		return WHAT

	func rides_alone() -> bool:
		return true


## HOUSE_SUMMON: the house called on. What it is asked for stands in the house's own record.
class Summons:
	extends CourierOrder
	const ACTION := "HOUSE_SUMMON"
	const WHOM: Array[String] = ["action_code", "house"]
	var house := ""

	func _init(p_house := "") -> void:
		super(ACTION)
		house = p_house

	func _always() -> Array[String]:
		return WHOM

	func rides_alone() -> bool:
		return true

	## An older save says here again which regiments the house's record names.
	func read(row: Dictionary) -> void:
		super(row)
		extra.erase("regiments")


## KING_REPORT: a battle's letter to the king, from where it is fought, or a `letter` of no battle
## (`battle_id` -1), whole.
class Report:
	extends CourierOrder
	const OF: Array[String] = ["action_code", "battle_id", "report"]
	const SOMETIMES: Array[String] = ["place", "letter"]
	var battle_id := 0
	var report := KingReport.new()   ## as BattleLetters writes it
	var place: Variant = ""   ## where the battle is, in words; "" in a report that set out before it was named
	var letter: Missive = null

	func _init(p_battle_id := 0, p_report: KingReport = null, p_place: Variant = "") -> void:
		super("KING_REPORT")
		battle_id = p_battle_id
		if p_report != null:
			report = p_report
		place = p_place

	func _always() -> Array[String]:
		return OF

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return Missive.new() if field == "letter" else super(field)


## A prisoner proposal's letter (PrisonerCommunications): which proposal, how far it is, and which
## court it is for or from.
class Letter:
	extends CourierOrder
	const ACTION := "PRISONER_LETTER"
	## The phases that ride to the king.
	const HOMEWARD: Array[String] = ["response", "offer_failure", "receipt"]
	const ABOUT: Array[String] = ["action_code", "proposal_id", "phase"]
	const SOMETIMES: Array[String] = ["realm"]
	var proposal_id := ""
	var phase := ""
	var realm := ""

	func _init(p_proposal_id := "", p_phase := "", p_realm := "") -> void:
		super(ACTION)
		proposal_id = p_proposal_id
		phase = p_phase
		realm = p_realm

	func _always() -> Array[String]:
		return ABOUT

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func rides_alone() -> bool:
		return true

	## Whether it rides to the king.
	func is_homeward() -> bool:
		return phase in HOMEWARD
