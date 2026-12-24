class_name WarDraft
extends StateRecord
## An order pencilled on the WAR ROOM's table for one regiment: a march or a halt, no fee and no
## courier until the council seals it (WarDrafts). `state.war_drafts`, saved, in whole metres.

const MARCH := "march"
const GARRISON := "garrison"

const ALWAYS: Array[String] = ["order", "dest_x_m", "dest_y_m", "tick", "day", "refused"]
const SOMETIMES: Array[String] = ["hold", "front", "waypoints_m", "carry_days", "supply_town", "supply_rate"]


## The stance taken where the march arrives, or at once for a halt.
class Hold extends StateRecord:
	const ALWAYS: Array[String] = ["stance", "facing"]
	var stance := WarFront.HOLD_STANCE
	var facing := 0          # a whole degree, 0 east, 90 south

	func _always() -> Array[String]:
		return ALWAYS


var order := GARRISON                    ## MARCH or GARRISON
var dest_x_m := 0                        ## where a march goes; 0, 0 for a halt
var dest_y_m := 0
var tick := 0                            ## when it was pencilled
var day := 0
var refused: Variant = Msg.ok()          ## why the last seal left it here, a message; Msg.ok() while it may run
var hold: Hold = null                    ## null: it takes no stance
var front := ""                          ## the front's stroke it was pencilled for, "" none
var waypoints_m: Array[Vector2i] = []    ## in order; saved as pairs
var carry_days := -1                     ## the load it should carry, -1 leaves it alone
var supply_town := ""                    ## the town to supply it from, "" leaves its line alone
var supply_rate := 1000                  ## the per-mille asked of that town; saved with it


## A march to `to_px` by `way_px` (pack px, in order).
static func march(repo: DataRepository, to_px: Vector2, way_px: Array = []) -> WarDraft:
	var d := WarDraft.new()
	d.order = MARCH
	var to := ArmyRoute.pack_to_metres(repo, to_px)
	d.dest_x_m = to.x
	d.dest_y_m = to.y
	for p: Vector2 in way_px:
		d.waypoints_m.append(ArmyRoute.pack_to_metres(repo, p))
	return d


static func halt() -> WarDraft:
	return WarDraft.new()


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Hold.new()


func clone() -> WarDraft:
	return super() as WarDraft


func to_dict() -> Dictionary:
	var d := super()
	if d.has("waypoints_m"):
		d["waypoints_m"] = MarchRoute.to_pairs(waypoints_m)
	return d


func read(d: Dictionary) -> void:
	var typed := d.duplicate()
	if d.has("waypoints_m"):
		typed["waypoints_m"] = MarchRoute.from_pairs(d["waypoints_m"])
	super(typed)
	if d.get("refused") is String:   # an older save's sentence stays as written
		refused = d["refused"]


# --- Writing ---------------------------------------------------------------------

## The draft of `code` in `state`, to be written (StateRecord.edit).
static func edit_of(state: GameState, code: String) -> WarDraft:
	return StateRecord.edit(state.war_drafts, code) as WarDraft


## Carry `days` of bread on the march.
func carry(days: int) -> void:
	touch()
	carry_days = days


## Draw on `town` for the march, at `rate` per mille.
func supply_from(town: String, rate: int) -> void:
	touch()
	supply_town = town
	supply_rate = rate
	_hold("supply_rate")


## Hold facing `facing` degrees, as a post of the front `stroke_id`.
func take_post(facing: int, stroke_id: String) -> void:
	touch()
	hold = Hold.new()
	hold.facing = facing
	front = stroke_id


## Take over the hold and the front of `other`, the draft this one replaces.
func keep_post_of(other: WarDraft) -> void:
	touch()
	hold = other.hold.clone() if other.hold != null else null
	front = other.front


## Pencilled now.
func date(state: GameState) -> void:
	touch()
	tick = state.tick
	day = state.day


func refuse(why: Dictionary) -> void:
	touch()
	refused = why


# --- Reading ---------------------------------------------------------------------

func is_march() -> bool:
	return order == MARCH


## A halt that asks for nothing more: a regiment that stands has no use for it.
func only_halts() -> bool:
	return order == GARRISON and hold == null


## Where a march goes, in pack px.
func dest_px(repo: DataRepository) -> Vector2:
	return ArmyRoute.metres_to_pack(repo, Vector2i(dest_x_m, dest_y_m))


## Its waypoints in pack px, in order.
func waypoints_px(repo: DataRepository) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in waypoints_m:
		out.append(ArmyRoute.metres_to_pack(repo, p))
	return out


## Whether two drafts say the same; null is no draft.
static func same(a: WarDraft, b: WarDraft) -> bool:
	if a == null or b == null:
		return a == b
	return a.fingerprint() == b.fingerprint()


## Every real order it stands for, in the order they run: the supply
## point (SUPPLY_POINT_SET, only for a town its line does not draw on
## already), the load (SUPPLY_CARRY_SET, only when it changes the
## regiment's), the march or the halt, then the stance — one courier carrying
## all of them to the regiment (CourierSystem.joinable).
func orders(repo: DataRepository, state: GameState, code: String) -> Array[ActionRequest]:
	var out: Array[ActionRequest] = []
	if is_march() and supply_town != "" and String(SupplyLines.line(state, code).get("town", "")) != supply_town:
		# the warrant rides with the march's courier to the column
		out.append(ActionRequest.make("SUPPLY_POINT_SET", {"regiment": code, "town": supply_town,
			"rate": supply_rate, "with_column": true}))
	if is_march() and carry_days >= 0 \
			and carry_days != ArmyStores.carry_of(repo, Units.record_or_start(repo, state, code)):
		out.append(ActionRequest.make("SUPPLY_CARRY_SET", {"regiment": code, "days": carry_days}))
	out.append(__march_or_halt(repo, code))
	# the hold rides the same courier, taken where the march arrives; a halt's at once
	if hold != null:
		var params := {"regiment": code, "stance": hold.stance, "facing": hold.facing}
		if is_march():
			params["on_arrival"] = true
		out.append(ActionRequest.make("ARMY_STANCE", params))
	return out


func __march_or_halt(repo: DataRepository, code: String) -> ActionRequest:
	if not is_march():
		return ActionRequest.make("ARMY_GARRISON", {"regiment": code})
	var to := dest_px(repo)
	var params := {"regiment": code, "x": to.x, "y": to.y}
	if not waypoints_m.is_empty():
		params["waypoints"] = Array(waypoints_px(repo)).map(func(w: Vector2) -> Array: return [w.x, w.y])
	return ActionRequest.make("ARMY_MARCH", params)
