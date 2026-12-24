class_name Regiment
extends StateRecord
## One regiment in the field: a row of GameState.regiments (the crown's) or GameState.foes
## (everyone else's), the same class in both; the table says the side, the roster row
## (Units.row) the realm. The save keeps the row flat, so the groups that belong together are
## flat parts (StateRecord, FLAT PARTS): the march, the ties to a battle, the provisions, the
## desertion and the house's service. The camp and the gait are parts under keys of their own.
## Fields whose presence says something (the order ids) are held when written at rest.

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
var host := ""
## The town a garrison was left to hold, or the militia's town.
var garrison_of := ""
var militia_town := ""
## The crown's laws a foe has heard of: {law: {value, decree_id}}.
var received_laws: Dictionary = {}
## Why a split made this regiment: a message.
var organization_reason: Variant = null
var order_id := 0
var stance_order_id := 0
var carry_order_id := 0
var facing_deg := 0
var stance_next := ""
## The foe this regiment follows.
var follow_foe := ""
## What it does once its march is over: {stance, facing, id}.
var hold_after: Dictionary = {}
## Days it has held its ground in camp (CampSystem.ensure_legacy).
var hold_days := 0
## A battle event keeps it from marching before this day.
var event_march_after := -1
var camp_state: Camp = null
var gait: Gait = null

var march: March = null
var tie: BattleTie = null
var provisions: Provisions = null
var desertion: Deserters = null
var house_service: HouseService = null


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


## READING A GROUP. `<group>_read()` is the group, or one at rest when the regiment has none: for
## reading only, never stored. `<group>_part()` is the one to write, made and kept when missing.

func march_read() -> March:
	return march if march != null else March.new()


func tie_read() -> BattleTie:
	return tie if tie != null else BattleTie.new()


func provisions_read() -> Provisions:
	return provisions if provisions != null else Provisions.new()


func desertion_read() -> Deserters:
	return desertion if desertion != null else Deserters.new()


func service_read() -> HouseService:
	return house_service if house_service != null else HouseService.new()


## The march's group, made when the regiment first needs one.
func march_part() -> March:
	if march == null:
		march = March.new()
	return march


func tie_part() -> BattleTie:
	if tie == null:
		tie = BattleTie.new()
	return tie


func provisions_part() -> Provisions:
	if provisions == null:
		provisions = Provisions.new()
	return provisions


func desertion_part() -> Deserters:
	if desertion == null:
		desertion = Deserters.new()
	return desertion


func service_part() -> HouseService:
	if house_service == null:
		house_service = HouseService.new()
	return house_service


func camp_part() -> Camp:
	if camp_state == null:
		camp_state = Camp.new()
		camp_state.site = {"x_m": x_m, "y_m": y_m}
	return camp_state


## The camp: its phase and the days of building, standing and packing.
class Camp:
	extends StateRecord
	const ALWAYS: Array[String] = ["phase", "idle_days", "build_progress", "pack_start_day",
		"move_not_before_day", "last_updated_day", "site"]
	var phase := "none"
	var idle_days := 0
	var build_progress := 0
	var pack_start_day := -1
	var move_not_before_day := -1
	var last_updated_day := -1
	var site: Dictionary = {}

	func _always() -> Array[String]:
		return ALWAYS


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
		"moved_day", "arrival_told", "travel_task_id", "run_supply_rem"]
	var route_m: Array = []
	var waypoints_m: Array = []
	## The order it marches under: {dest_x_m, dest_y_m, waypoints_m, received_day}.
	var departure: Dictionary = {}
	var halted_by := ""
	var road_blocked_by := ""
	var wait_on := ""
	var halt_day := -1
	var halt_aim_m: Array = []
	var waited := 0
	var waited_day := -1
	var moved_day := -1
	## What the king was told of its arrival: {order_id, before, x_m, y_m}.
	var arrival_told: Dictionary = {}
	var travel_task_id := ""
	var run_supply_rem := 0

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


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
	## {ready_day}.
	var charge: Dictionary = {}
	var captured := false
	var living_hold_battle := -1
	## {foe_code: day}.
	var contact_declined: Dictionary = {}
	var disengaged_until := 0

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What it eats: the forage, the days fed and dry, the warning, and the month's figures.
class Provisions:
	extends StateRecord
	const SOMETIMES: Array[String] = ["forage", "forage_days", "supply_fed", "supply_dry",
		"supply_warn", "buy_milli"]
	var forage := ""
	var forage_days := 0
	var supply_fed := ""
	var supply_dry := ""
	var supply_warn := ""
	var buy_milli := 0
	var month: Month = null

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _flat() -> Array[String]:
		return ["month"]

	func _new_part(_field: String) -> StateRecord:
		return Month.new()

	func month_part() -> Month:
		if month == null:
			month = Month.new()
		return month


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
	var free_days := 0
	## Present while it serves: {from_day, warned}.
	var service: Dictionary = {}
	var going_home := false
	var cut_off := 0
	var crown_raised := false
	## {crown_home, crown_field, house_home, house_field}.
	var pay_days: Dictionary = {}
	var owed := 0
	var owed_months := 0

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES
