class_name Regiment
extends StateRecord
## One regiment in the field: a row of GameState.regiments (the crown's) or GameState.foes
## (everyone else's), the same class in both; the table says the side, the roster row
## (Units.row) the realm. The save keeps the row flat, so the groups that belong together are
## flat parts (StateRecord, FLAT PARTS): the march, the ties to a battle, the provisions, the
## desertion and the house's service. The camp and the gait are parts under keys of their own.
## A field saved only sometimes is saved when it is not at rest. Where its value at rest would also
## be a real one (an order id of 0, a facing of 0 degrees, no free days left), its value at rest is
## one that never occurs: -1, or Provisions.UNFED.

const ALWAYS: Array[String] = ["morale", "wounded", "dead", "supplies", "carry_days", "training",
	"x_m", "y_m", "dest_x_m", "dest_y_m", "order", "stance", "camp_town"]
const SOMETIMES: Array[String] = ["host", "garrison_of", "militia_town", "received_laws",
	"organization_reason", "order_id", "stance_order_id", "carry_order_id", "facing_deg",
	"stance_next", "follow_foe", "hold_after", "camp_state", "gait", "hold_days", "event_march_after"]
## The fields that are the same on either side of the war (go_over).
const __GOES_OVER: Array[String] = ["morale", "wounded", "dead", "supplies", "carry_days", "training",
	"x_m", "y_m", "stance", "facing_deg"]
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
var host := ""
## The town a garrison was left to hold, or the militia's town.
var garrison_of := ""
var militia_town := ""
## The crown's laws a foe has heard of, by the law's code.
var received_laws: Dictionary[String, LawVersion] = {}
## Why a split made this regiment: a message.
var organization_reason: Variant = null
## The couriers' ids of the orders it was last given, -1 for none; 0 is an order placed on it
## with no courier (HouseLevies.on_its_own).
var order_id := -1
var stance_order_id := -1
var carry_order_id := -1
## Degrees, 0 to 359; -1 when it has no facing of its own.
var facing_deg := -1
var stance_next := ""
## The foe this regiment follows.
var follow_foe := ""
## What it does once its march is over, or null.
var hold_after: HoldAfter = null
## Days it has held its ground in camp (CampSystem.ensure_legacy).
var hold_days := 0
## A battle event keeps it from marching before this day.
var event_march_after := -1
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


## The town whose militia `code` is, "" for any other unit.
static func militia_town_of(state: GameState, code: String) -> String:
	var e := of(state, code)
	return e.militia_town if e != null else ""


## The regiment `code` to write, from whichever table holds it; null for neither. Its change key
## has moved already, so a plain assignment to a field after it is seen by every cache.
static func edit_of(state: GameState, code: String) -> Regiment:
	var table: Dictionary = state.foes if state.foes.has(code) else state.regiments
	if not table.has(code):
		return null
	var r := StateRecord.edit(table, code) as Regiment
	r.touch()
	return r


## Moves the regiment `code` to the other side of the war: from one table to the other, under
## `realm`, marching with `host` ("" on the crown's side). It stands where it stood, with its men's
## state, its stores, its camp and the house it is of. Every order, march and tie of its old side is
## gone; Revolts lets go first of what other records hold of it, and says what it does now.
static func go_over(state: GameState, code: String, realm: String, p_host: String) -> Regiment:
	var was := of(state, code)
	var r := Regiment.new()
	for field in __GOES_OVER:
		r.set(field, was.get(field))
	r.dest_x_m = was.x_m
	r.dest_y_m = was.y_m
	r.desertion = was.desertion.clone() as Deserters
	if was.camp_state != null:
		r.camp_state = was.camp_state.clone() as Camp
	r.house_service.house = was.house_service.house
	r.house_service.free_days = was.house_service.free_days
	r.host = p_host
	var ours := state.foes.has(code)   # it was a foe's and comes home
	state.foes.erase(code)
	state.regiments.erase(code)
	(state.regiments if ours else state.foes)[code] = r
	Unit.edit_of(state, code).kingdom_code = realm
	return r


## A save from before `deserters` was kept has every desertion's receipt as it was
## saved then, `rows` by event: each regiment's count is their sum (GameState.from_dict).
static func count_deserters(state: GameState, rows: Dictionary) -> void:
	var lost: Dictionary[String, int] = {}
	for id: String in rows:
		if not id.begins_with("desertion:"):
			continue
		for order: Dictionary in rows[id].get("request", {}).get("orders", []):
			var code := String(order.get("unit_code", ""))
			lost[code] = int(lost.get(code, 0)) + int(order.get("count", 0))
	for code: String in lost:
		var entry: Regiment = state.regiments.get(code)
		if entry != null and entry.desertion.deserters == 0:
			Regiment.edit_of(state, code).desertion.deserters = lost[code]


func at() -> Vector2i:
	return Vector2i(x_m, y_m)


## The id of the march order it is under as a courier names it: 0 when there is none.
func order_given() -> int:
	return maxi(order_id, 0)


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


## What a regiment does once its march ends (CourierArrivals): its stance, its facing, the order.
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
	var battle_id := 0
	var town := ""

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The march: its route, what halted or blocked it, the waiting, the day's walk.
class March:
	extends StateRecord
	const SOMETIMES: Array[String] = ["route_m", "waypoints_m", "departure", "halted_by",
		"road_blocked_by", "wait_on", "halt_day", "halt_aim_m", "waited", "waited_day",
		"moved_day", "arrival_told", "travel_task_id", "run_supply_rem", "gone_round"]
	var route_m: Array = []
	var waypoints_m: Array = []
	## The march ordered while its camp packs, or null.
	var departure: Departure = null
	var halted_by := ""
	var road_blocked_by := ""
	var wait_on := ""
	var halt_day := -1
	var halt_aim_m: Array = []
	var waited := 0
	var waited_day := -1
	var moved_day := -1
	## The last arrival the king was told of, or null.
	var arrival_told: ArrivalTold = null
	var travel_task_id := ""
	var run_supply_rem := 0
	## The units that stood when its road was bent round them on this march, by code: one it meets
	## again it goes through (MarchClearance.clearance). Dropped with the road (ArmyRoute.clear_route).
	var gone_round: Array = []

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
	var disengaging := 0
	var battle_retreat := false
	var withdrawal_cause := ""
	var withdrawal_reason: Variant = null
	var let_go: Array = []
	var let_go_until := -1
	## A charge being readied, or null.
	var charge: Charge = null
	var captured := false
	var living_hold_battle := -1
	## {foe_code: day}.
	var contact_declined: Dictionary = {}
	var disengaged_until := 0

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(_field: String) -> StateRecord:
		return Charge.new()


## What it eats: the forage, the days fed and dry, the warning, and the month's figures.
class Provisions:
	extends StateRecord
	const UNFED := "-"
	const SOMETIMES: Array[String] = ["forage", "forage_days", "supply_fed", "supply_dry",
		"supply_warn", "buy_milli"]
	var forage := ""
	var forage_days := 0
	## Where it was fed from last: the depot, or "" for the realm's other towns; UNFED for nowhere.
	var supply_fed := UNFED
	var supply_dry := ""
	var supply_warn := ""
	var buy_milli := 0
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
	var m_drawn := 0
	var m_arrived := 0
	var m_claimed := 0
	var m_skim := 0
	var m_fee := 0
	var m_buy := 0
	var m_bought: Dictionary = {}

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The men who left it: how many, the remainder carried, the day.
class Deserters:
	extends StateRecord
	const SOMETIMES: Array[String] = ["deserters", "desert_rem", "desert_day"]
	var deserters := 0
	var desert_rem := 0
	var desert_day := -1

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A crown regiment's house: the house that pays it, its free days, the service and the pay.
class HouseService:
	extends StateRecord
	const SOMETIMES: Array[String] = ["house", "free_days", "service", "going_home", "cut_off",
		"crown_raised", "pay_days", "owed", "owed_months"]
	var house := ""
	## Its free days left this year; -1 before it was given any.
	var free_days := -1
	## Its term while it serves, or null.
	var service: Service = null
	var going_home := false
	## The day an enemy shut its way home, -1 while it is open.
	var cut_off := -1
	var crown_raised := false
	## The month's days of pay, or null before the first.
	var pay_days: PayDays = null
	var owed := 0
	var owed_months := 0

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return Service.new() if field == "service" else PayDays.new()
