class_name Regiment
extends StateRecord
## One regiment in the field: a row of GameState.regiments (the crown's) or GameState.foes
## (everyone else's), the same class in both; the table says the side, the roster row
## (Units.row) the realm. The save keeps the row flat, so the groups that belong together are
## flat parts (StateRecord, FLAT PARTS): the march, the ties to a battle, the provisions, the
## desertion and the house's service. The camp and the gait are parts under keys of their own.
## A field saved only sometimes is held from its first write, at rest too, until it is cleared:
## as a key of the Dictionary row stayed once set (each such field's setter holds it).

const ALWAYS: Array[String] = ["morale", "wounded", "dead", "supplies", "carry_days", "training",
	"x_m", "y_m", "dest_x_m", "dest_y_m", "order", "stance", "camp_town"]
const SOMETIMES: Array[String] = ["host", "garrison_of", "militia_town", "received_laws",
	"organization_reason", "order_id", "stance_order_id", "carry_order_id", "facing_deg",
	"stance_next", "follow_foe", "hold_after", "camp_state", "gait", "hold_days", "event_march_after"]
const FLAT: Array[String] = ["march", "tie", "provisions", "desertion", "house_service"]

var morale := 0
var wounded := 0
var dead := 0
var supplies := 0
var carry_days := 0
var training := 0
var x_m := 0
var y_m := 0
var dest_x_m := 0
var dest_y_m := 0
var order := ""
var stance := ""
var camp_town := ""

## The raid host a foe marches with; "" for a garrison or a militia.
var host := "":
	set(value):
		host = value
		_hold("host")
## The town a garrison was left to hold, or the militia's town.
var garrison_of := "":
	set(value):
		garrison_of = value
		_hold("garrison_of")
var militia_town := "":
	set(value):
		militia_town = value
		_hold("militia_town")
## The crown's laws a foe has heard of: {law: {value, decree_id}}.
var received_laws: Dictionary = {}:
	set(value):
		received_laws = value
		_hold("received_laws")
## Why a split made this regiment: a message.
var organization_reason: Variant = null:
	set(value):
		organization_reason = value
		_hold("organization_reason")
var order_id := 0:
	set(value):
		order_id = value
		_hold("order_id")
var stance_order_id := 0:
	set(value):
		stance_order_id = value
		_hold("stance_order_id")
var carry_order_id := 0:
	set(value):
		carry_order_id = value
		_hold("carry_order_id")
var facing_deg := 0:
	set(value):
		facing_deg = value
		_hold("facing_deg")
var stance_next := "":
	set(value):
		stance_next = value
		_hold("stance_next")
## The foe this regiment follows.
var follow_foe := "":
	set(value):
		follow_foe = value
		_hold("follow_foe")
## What it does once its march is over, or null.
var hold_after: HoldAfter = null
## Days it has held its ground in camp (CampSystem.ensure_legacy).
var hold_days := 0:
	set(value):
		hold_days = value
		_hold("hold_days")
## A battle event keeps it from marching before this day.
var event_march_after := -1:
	set(value):
		event_march_after = value
		_hold("event_march_after")
var camp_state: Camp = null
var gait: Gait = null

var march := March.new()
var tie := BattleTie.new()
var provisions := Provisions.new()
var desertion := Deserters.new()
var house_service := HouseService.new()


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _flat() -> Array[String]:
	return FLAT


func _new_part(field: String) -> StateRecord:
	match field:
		"camp_state":
			return Camp.new()
		"gait":
			return Gait.new()
		"march":
			return March.new()
		"tie":
			return BattleTie.new()
		"provisions":
			return Provisions.new()
		"desertion":
			return Deserters.new()
		"house_service":
			return HouseService.new()
		"hold_after":
			return HoldAfter.new()
	return super._new_part(field)


static func from_dict(d: Dictionary) -> Regiment:
	var r := Regiment.new()
	r.read(d)
	return r


## The stored regiment `code`, a foe's first, else the crown's; null for neither.
static func of(state: GameState, code: String) -> Regiment:
	if state.foes.has(code):
		return state.foes[code]
	return state.regiments.get(code)


## The regiment `code` to write, from whichever table holds it; null for neither. Its change key
## has moved already, so a plain assignment to a field after it is seen by every cache.
static func edit_of(state: GameState, code: String) -> Regiment:
	var table: Dictionary = state.foes if state.foes.has(code) else state.regiments
	if not table.has(code):
		return null
	var r := StateRecord.edit(table, code) as Regiment
	r.touch()
	return r


func at() -> Vector2i:
	return Vector2i(x_m, y_m)


## The order ids say by being there that an order was given (HouseLevies.on_its_own): each is held
## when it is written, at 0 too.
func set_order_id(id: int) -> void:
	touch()
	order_id = id
	_hold("order_id")


func set_stance_order_id(id: int) -> void:
	touch()
	stance_order_id = id
	_hold("stance_order_id")


func set_carry_order_id(id: int) -> void:
	touch()
	carry_order_id = id
	_hold("carry_order_id")


## A foe's host and its facing are saved once written, "" and 0 too: a militia or a garrison has
## a host of "", and 0 degrees is a direction.
func set_host(code: String) -> void:
	touch()
	host = code
	_hold("host")


func set_facing_deg(deg: int) -> void:
	touch()
	facing_deg = deg
	_hold("facing_deg")


## A group is always there, made with the regiment; the save leaves out what is at rest.

func camp_part() -> Camp:
	if camp_state == null:
		camp_state = Camp.new()
		camp_state.site = Site.new(at())
	return camp_state


## A march ordered while the camp packs: where to, by which waypoints, on which day it came.
class Departure:
	extends StateRecord
	const ALWAYS: Array[String] = ["dest_x_m", "dest_y_m", "waypoints_m", "received_day"]
	var dest_x_m := 0
	var dest_y_m := 0
	var waypoints_m: Array = []
	var received_day := -1

	func _init(dest := Vector2i.ZERO, waypoints: Array = [], day := -1) -> void:
		dest_x_m = dest.x
		dest_y_m = dest.y
		waypoints_m = waypoints
		received_day = day

	func dest() -> Vector2i:
		return Vector2i(dest_x_m, dest_y_m)

	func _always() -> Array[String]:
		return ALWAYS


## What a regiment does once its march ends (CourierSystem): its stance, its facing, the order.
class HoldAfter:
	extends StateRecord
	const ALWAYS: Array[String] = ["stance", "facing", "id"]
	var stance := ""
	var facing := 0
	var id := 0

	func _init(stance_code := "", facing_deg := 0, order_id := 0) -> void:
		stance = stance_code
		facing = facing_deg
		id = order_id

	func _always() -> Array[String]:
		return ALWAYS


## The last arrival reported: under which order, before whom, where (ArmyMarch.untold_arrivals).
class ArrivalTold:
	extends StateRecord
	const ALWAYS: Array[String] = ["order_id", "before", "x_m", "y_m"]
	var order_id := 0
	var before := ""
	var x_m := 0
	var y_m := 0

	func _init(order := 0, blocker := "", at := Vector2i.ZERO) -> void:
		order_id = order
		before = blocker
		x_m = at.x
		y_m = at.y

	func _always() -> Array[String]:
		return ALWAYS


## A charge being readied: the day it can ride (BattleCharge).
class Charge:
	extends StateRecord
	const ALWAYS: Array[String] = ["ready_day"]
	var ready_day := 0

	func _init(day := 0) -> void:
		ready_day = day

	func _always() -> Array[String]:
		return ALWAYS


## A house levy's term: the day its service began, and whether the house was warned of its end.
class Service:
	extends StateRecord
	const ALWAYS: Array[String] = ["from_day"]
	const SOMETIMES: Array[String] = ["warned"]
	var from_day := 0
	var warned := false

	func _init(day := 0) -> void:
		from_day = day

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The days of the month a regiment was paid, by payer and by where it stood (ArmyPay).
class PayDays:
	extends StateRecord
	const ALWAYS: Array[String] = ["crown_home", "crown_field", "house_home", "house_field"]
	var crown_home := 0
	var crown_field := 0
	var house_home := 0
	var house_field := 0

	func _always() -> Array[String]:
		return ALWAYS


## Where a camp stands.
class Site:
	extends StateRecord
	const ALWAYS: Array[String] = ["x_m", "y_m"]
	var x_m := 0
	var y_m := 0

	func _init(at := Vector2i.ZERO) -> void:
		x_m = at.x
		y_m = at.y

	func at() -> Vector2i:
		return Vector2i(x_m, y_m)

	func _always() -> Array[String]:
		return ALWAYS


## The camp: its phase and the days of building, standing and packing.
class Camp:
	extends StateRecord
	const ALWAYS: Array[String] = ["phase", "idle_days", "build_progress", "pack_start_day",
		"move_not_before_day", "last_updated_day"]
	const SOMETIMES: Array[String] = ["site"]
	var phase := "none"
	var idle_days := 0
	var build_progress := 0
	var pack_start_day := -1
	var move_not_before_day := -1
	var last_updated_day := -1
	## Where it stands, or null before it has stood anywhere.
	var site: Site = null

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(_field: String) -> StateRecord:
		return Site.new()

	## Whether it stands at `at`: a camp is no shelter to a regiment away from it.
	func stands_at(at: Vector2i) -> bool:
		return site != null and site.at() == at


## The pace it keeps: walk, or a run with its reason and how long it lasts.
class Gait:
	extends StateRecord
	const ALWAYS: Array[String] = ["mode", "reason", "until"]
	const SOMETIMES: Array[String] = ["battle_id", "town"]
	var mode := ""
	var reason := ""
	var until := ""
	var battle_id := 0:
		set(value):
			battle_id = value
			_hold("battle_id")
	var town := "":
		set(value):
			town = value
			_hold("town")

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The march: its route, what halted or blocked it, the waiting, the day's walk.
class March:
	extends StateRecord
	const SOMETIMES: Array[String] = ["route_m", "waypoints_m", "departure", "halted_by",
		"road_blocked_by", "wait_on", "halt_day", "halt_aim_m", "waited", "waited_day",
		"moved_day", "arrival_told", "travel_task_id", "run_supply_rem"]
	var route_m: Array = []:
		set(value):
			route_m = value
			_hold("route_m")
	var waypoints_m: Array = []:
		set(value):
			waypoints_m = value
			_hold("waypoints_m")
	## The march ordered while its camp packs, or null.
	var departure: Departure = null
	var halted_by := "":
		set(value):
			halted_by = value
			_hold("halted_by")
	var road_blocked_by := "":
		set(value):
			road_blocked_by = value
			_hold("road_blocked_by")
	var wait_on := "":
		set(value):
			wait_on = value
			_hold("wait_on")
	var halt_day := -1:
		set(value):
			halt_day = value
			_hold("halt_day")
	var halt_aim_m: Array = []:
		set(value):
			halt_aim_m = value
			_hold("halt_aim_m")
	var waited := 0:
		set(value):
			waited = value
			_hold("waited")
	var waited_day := -1:
		set(value):
			waited_day = value
			_hold("waited_day")
	var moved_day := -1:
		set(value):
			moved_day = value
			_hold("moved_day")
	## The last arrival the king was told of, or null.
	var arrival_told: ArrivalTold = null
	var travel_task_id := "":
		set(value):
			travel_task_id = value
			_hold("travel_task_id")
	var run_supply_rem := 0:
		set(value):
			run_supply_rem = value
			_hold("run_supply_rem")

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return Departure.new() if field == "departure" else ArrivalTold.new()


## What ties it to a battle: breaking off, the retreat, the withdrawal, those let go, the
## capture, the contacts it declined.
class BattleTie:
	extends StateRecord
	const SOMETIMES: Array[String] = ["disengaging", "battle_retreat", "withdrawal_cause",
		"withdrawal_reason", "let_go", "let_go_until", "charge", "captured", "living_hold_battle",
		"contact_declined", "disengaged_until"]
	## 1 while it breaks off.
	var disengaging := 0:
		set(value):
			disengaging = value
			_hold("disengaging")
	var battle_retreat := false:
		set(value):
			battle_retreat = value
			_hold("battle_retreat")
	var withdrawal_cause := "":
		set(value):
			withdrawal_cause = value
			_hold("withdrawal_cause")
	var withdrawal_reason: Variant = null:
		set(value):
			withdrawal_reason = value
			_hold("withdrawal_reason")
	var let_go: Array = []:
		set(value):
			let_go = value
			_hold("let_go")
	var let_go_until := -1:
		set(value):
			let_go_until = value
			_hold("let_go_until")
	## A charge being readied, or null.
	var charge: Charge = null
	var captured := false:
		set(value):
			captured = value
			_hold("captured")
	var living_hold_battle := -1:
		set(value):
			living_hold_battle = value
			_hold("living_hold_battle")
	## {foe_code: day}.
	var contact_declined: Dictionary = {}:
		set(value):
			contact_declined = value
			_hold("contact_declined")
	var disengaged_until := 0:
		set(value):
			disengaged_until = value
			_hold("disengaged_until")

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(_field: String) -> StateRecord:
		return Charge.new()


## What it eats: the forage, the days fed and dry, the warning, and the month's figures.
class Provisions:
	extends StateRecord
	const SOMETIMES: Array[String] = ["forage", "forage_days", "supply_fed", "supply_dry",
		"supply_warn", "buy_milli"]
	var forage := "":
		set(value):
			forage = value
			_hold("forage")
	var forage_days := 0:
		set(value):
			forage_days = value
			_hold("forage_days")
	var supply_fed := "":
		set(value):
			supply_fed = value
			_hold("supply_fed")
	var supply_dry := "":
		set(value):
			supply_dry = value
			_hold("supply_dry")
	var supply_warn := "":
		set(value):
			supply_warn = value
			_hold("supply_warn")
	var buy_milli := 0:
		set(value):
			buy_milli = value
			_hold("buy_milli")
	var month := Month.new()

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _flat() -> Array[String]:
		return ["month"]

	func _new_part(_field: String) -> StateRecord:
		return Month.new()


## The month's supply figures (SupplyLines.MONTH_KEYS) and what it bought from each house.
class Month:
	extends StateRecord
	const SOMETIMES: Array[String] = ["m_drawn", "m_arrived", "m_claimed", "m_skim", "m_fee",
		"m_buy", "m_bought"]
	var m_drawn := 0:
		set(value):
			m_drawn = value
			_hold("m_drawn")
	var m_arrived := 0:
		set(value):
			m_arrived = value
			_hold("m_arrived")
	var m_claimed := 0:
		set(value):
			m_claimed = value
			_hold("m_claimed")
	var m_skim := 0:
		set(value):
			m_skim = value
			_hold("m_skim")
	var m_fee := 0:
		set(value):
			m_fee = value
			_hold("m_fee")
	var m_buy := 0:
		set(value):
			m_buy = value
			_hold("m_buy")
	var m_bought: Dictionary = {}:
		set(value):
			m_bought = value
			_hold("m_bought")

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The men who left it: how many, the remainder carried, the day.
class Deserters:
	extends StateRecord
	const SOMETIMES: Array[String] = ["deserters", "desert_rem", "desert_day"]
	var deserters := 0:
		set(value):
			deserters = value
			_hold("deserters")
	var desert_rem := 0:
		set(value):
			desert_rem = value
			_hold("desert_rem")
	var desert_day := -1:
		set(value):
			desert_day = value
			_hold("desert_day")

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A crown regiment's house: the house that pays it, its free days, the service and the pay.
class HouseService:
	extends StateRecord
	const SOMETIMES: Array[String] = ["house", "free_days", "service", "going_home", "cut_off",
		"crown_raised", "pay_days", "owed", "owed_months"]
	var house := "":
		set(value):
			house = value
			_hold("house")
	var free_days := 0:
		set(value):
			free_days = value
			_hold("free_days")
	## Its term while it serves, or null.
	var service: Service = null
	var going_home := false:
		set(value):
			going_home = value
			_hold("going_home")
	var cut_off := 0:
		set(value):
			cut_off = value
			_hold("cut_off")
	var crown_raised := false:
		set(value):
			crown_raised = value
			_hold("crown_raised")
	## The month's days of pay, or null before the first.
	var pay_days: PayDays = null
	var owed := 0:
		set(value):
			owed = value
			_hold("owed")
	var owed_months := 0:
		set(value):
			owed_months = value
			_hold("owed_months")

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return Service.new() if field == "service" else PayDays.new()
