class_name Courier
extends StateRecord
## One courier on the road, an entry of GameState.couriers: whom he rides to, by which road, how far
## he is and what he carries. CourierSystem sends him and rides him, CourierArrivals delivers for him; he is gone
## once he has. His id is the number of his orders too: of two orders the higher id is the newer.
## A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): a writer takes him with edit_of.

## Whom the courier of a prisoner's letter rides to (`target`): the king, or a foreign court, TO_REALM and
## the kingdom's code.
const TO_KING := "king"
const TO_REALM := "realm:"

const ALWAYS: Array[String] = ["id", "kind", "x_m", "y_m", "path", "target", "orders", "issued",
	"aim_x_m", "aim_y_m", "days", "day_m", "slow_spell"]
## Keys of older saves that nothing reads.
const __RETIRED: Array[String] = ["order", "tracking_king", "delivery_targets", "recipient_queue"]

var id := 0
var kind := ""  ## a row of courier_kinds: ordinary, secret, spy, king_report
var x_m := 0
var y_m := 0
## The road ahead: [x_m, y_m, the ground of the stretch into it] each (RoadGraph.ride_between).
var path: Array = []
## A regiment's code, a law's place, whom a prisoner letter is for; "" for a spy, a summons and a
## report to the king.
var target := ""
var orders: Array[CourierOrder] = []  ## run in this order when he arrives
var issued := 0  ## the absolute day he was sent
var aim_x_m := 0
var aim_y_m := 0
var days := 0  ## days ridden
var day_m := 0  ## metres ridden on the last of them
var slow_spell := -1  ## the spell of foul weather already told of


func _init(p_id := 0, p_kind := "", p_target := "", from := Vector2i.ZERO, to := Vector2i.ZERO, day := 0) -> void:
	id = p_id
	kind = p_kind
	target = p_target
	stand(from)
	aim_at(to)
	issued = day


func _always() -> Array[String]:
	return ALWAYS


static func from_dict(row: Dictionary) -> Courier:
	var c := Courier.new()
	c.read(row)
	return c


## An older save holds one `order` in place of his `orders`.
func read(row: Dictionary) -> void:
	var plain := row.duplicate()
	plain.erase("orders")
	for key in __RETIRED:
		plain.erase(key)
	super(plain)
	orders = CourierOrder.of_rows(row.get("orders", [row["order"]] if row.has("order") else []))


## Fills the empty `couriers` from a save. A rider of an older save who still had others to visit
## after his `target` becomes a rider to each of them from where he is, all with his id, which is the
## number of their orders.
static func load_all(rows: Array, couriers: Array[Courier]) -> void:
	for row: Dictionary in rows:
		couriers.append(from_dict(row))
		var others: Array = row.get("recipient_queue", []).duplicate()
		for code: String in row.get("delivery_targets", []):
			if code != row["target"]:
				others.append({"target": code, "orders": row["orders"]})
		for other: Dictionary in others:
			couriers.append(from_dict(row.merged(other, true)))


## The courier `id` of `state`, to be written (StateRecord.edit).
static func edit_of(state: GameState, id: int) -> Courier:
	var i := state.couriers.find_custom(func(c: Courier) -> bool: return c.id == id)
	var c := StateRecord.edit_at(state.couriers, i) as Courier
	c.touch()
	return c


## The courier `id`, or null.
static func find(state: GameState, id: int) -> Courier:
	for c in state.couriers:
		if c.id == id:
			return c
	return null


func clone() -> Courier:
	return super() as Courier


func at() -> Vector2i:
	return Vector2i(x_m, y_m)


func aim() -> Vector2i:
	return Vector2i(aim_x_m, aim_y_m)


func stand(where: Vector2i) -> void:
	x_m = where.x
	y_m = where.y


func aim_at(where: Vector2i) -> void:
	aim_x_m = where.x
	aim_y_m = where.y


## Whether he waits to set out on the day he was sent.
func waits(today: int) -> bool:
	return days == 0 and issued == today


## His first order: a spy's, a decree's, a supply order riding to its town, which are carried alone.
func first() -> CourierOrder:
	return orders[0] if not orders.is_empty() else null


## The last march or halt he carries, which stands once he has delivered them all; null for none.
func march_order() -> CourierOrder:
	for i in range(orders.size() - 1, -1, -1):
		if orders[i].action_code in ["ARMY_MARCH", "ARMY_GARRISON"]:
			return orders[i]
	return null


func is_spy() -> bool:
	return kind == CourierKind.SPY


func is_king_report() -> bool:
	return kind == CourierKind.KING_REPORT


func is_letter() -> bool:
	return first() is CourierOrder.Letter


## The town his supply order rides to; "" for any other.
func to_town() -> String:
	var supply := first() as CourierOrder.Supply
	return supply.to_town if supply != null else ""


## A decree riding to a place, a province or a camp's town, and not to a unit: his target is the
## place's scope key.
func place_bound() -> bool:
	return first() is CourierOrder.Decree \
		and (target.begins_with(LawsHeld.PROVINCE_PREFIX) or target.begins_with(LawsHeld.TOWN_PREFIX))


## A summons (HouseSummons) riding to its house's town.
func house_bound() -> bool:
	return first() is CourierOrder.Summons


## Whether he rides for a unit, and so is lost when it is gone.
func chases() -> bool:
	return not (is_letter() or is_spy() or is_king_report() or place_bound() or house_bound())


## Whether he rides for a fixed point and is never aimed anew at a column.
func fixed_point() -> bool:
	return is_spy() or is_king_report() or place_bound() or house_bound() or to_town() != ""


## Where the battle was whose report he carries, in words; "" for any other courier, and for one
## that set out before his order named it.
func report_place() -> Variant:
	return (first() as CourierOrder.Report).place if is_king_report() else ""
