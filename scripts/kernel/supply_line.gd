class_name SupplyLine
extends StateRecord
## One regiment's supply line: a row of GameState.supply_lines, keyed by the regiment's code
## (SupplyLines runs it). A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): read its
## fields, write it on the record SupplyLine.edit_of hands out.
##
## `town` and `rate` (per mille of the column's use) are what it draws; `state` is one of
## SupplyLines' ORDERED, RIDING, FLOWING, CUT and FRONT; `order_id` is the courier's id it was
## last set by, and `ready_day` the day its first wagons arrive. A cut road keeps where it was
## cut (`cut_x_m`, `cut_y_m`, whole metres, -1 when not cut) and by whom (`cut_by`). The money
## and the stores carried as thousandths not yet whole: `fee_milli`, `buy_milli`,
## `arrive_milli`, `claim_milli`, `skim_milli`. `warned` is "town_low" while its town's stores
## run short (SupplyLines.warn_day). The month's figures are SupplyLines.MONTH_KEYS and
## `m_bought` (house -> units). A new point ordered while the line runs waits as `pending`.

const ALWAYS: Array[String] = ["town", "rate", "state", "order_id", "ready_day", "cut_x_m", "cut_y_m",
	"cut_by", "fee_milli", "buy_milli", "warned", "arrive_milli", "claim_milli", "skim_milli",
	"m_drawn", "m_arrived", "m_claimed", "m_skim", "m_fee", "m_buy", "m_bought"]
const SOMETIMES: Array[String] = ["pending"]

var town := ""
var rate := 0
var state := ""
var order_id := 0
var ready_day := 0
var cut_x_m := -1
var cut_y_m := -1
var cut_by := ""
var fee_milli := 0
var buy_milli := 0
var warned := ""
var arrive_milli := 0
var claim_milli := 0
var skim_milli := 0
var m_drawn := 0
var m_arrived := 0
var m_claimed := 0
var m_skim := 0
var m_fee := 0
var m_buy := 0
var m_bought: Dictionary = {}
## The point ordered while the line runs, or null.
var pending: Point = null


func _init(p_town := "", p_rate := 0, p_state := "", p_order_id := 0) -> void:
	town = p_town
	rate = p_rate
	state = p_state
	order_id = p_order_id


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Point.new()


## The line of regiment `code` to write, or null when it has none. Its change key has moved
## already, so a plain assignment to a field after it is seen by every cache.
static func edit_of(p_state: GameState, code: String) -> SupplyLine:
	if not p_state.supply_lines.has(code):
		return null
	var ln := StateRecord.edit(p_state.supply_lines, code) as SupplyLine
	ln.touch()
	return ln


## Its road is no longer cut: no point, no foe.
func clear_cut() -> void:
	touch()
	cut_x_m = -1
	cut_y_m = -1
	cut_by = ""


## A supply point ordered: its town, its rate and the courier's id.
class Point:
	extends StateRecord
	const ALWAYS: Array[String] = ["town", "rate", "order_id"]
	var town := ""
	var rate := 0
	var order_id := 0

	func _init(p_town := "", p_rate := 0, p_order_id := 0) -> void:
		town = p_town
		rate = p_rate
		order_id = p_order_id

	func _always() -> Array[String]:
		return ALWAYS
