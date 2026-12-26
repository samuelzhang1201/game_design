class_name UnitTask
extends StateRecord
## A task given to one unit in its battle, one of its UnitTasks.orders: what was asked, how it stands
## and, once received, how far the unit has got with it (BattleTaskSystem).

const PENDING := "pending"
const RECEIVED := "received"
const BOUNDED := "bounded"   ## a pursuit that went as far as it may
const COMPLETED := "completed"
const SEARCH_FAILED := "search_failed"
const REPLACED := "replaced"
const CANCELLED := "cancelled"
const SUPERSEDED := "superseded"
const INVALID := "invalid"

const ALWAYS: Array[String] = ["request", "sequence", "status", "reason", "history"]
const SOMETIMES: Array[String] = ["pursuit", "flank", "track", "obstruction", "action_params", "action_outcome"]


## What a task asks: `task`, one of data/battle/battle_behaviors.csv or "cancel".
class Request:
	extends StateRecord
	const ALWAYS: Array[String] = ["id", "unit", "battle_id", "task", "formation", "target_unit", "source",
		"issuer", "max_route_m", "region"]
	const NUMBERS: Array[String] = ["battle_id", "max_route_m"]

	var id := ""
	var unit := ""
	var battle_id := -1
	var task := ""
	var formation := ""
	var target_unit := ""
	var source := "player"   ## or "general", with him in `issuer`
	var issuer := ""
	var max_route_m := 0     ## how far it may pursue; 0: no bound
	var region := ""         ## the provinces it may pursue in, sorted, "a|b"; "" names them all


	func _always() -> Array[String]:
		return ALWAYS


	func read(row: Dictionary) -> void:
		super(row)
		var codes: Array = []
		for code: String in region.split("|", false):
			if not code in codes:
				codes.append(code)
		codes.sort()
		region = "|".join(codes)


	static func of_row(row: Dictionary) -> Request:
		var request := Request.new()
		request.read(row)
		return request


	func regions() -> PackedStringArray:
		return region.split("|", false)


## A line of a task's history: how it stood from that day.
class Step:
	extends StateRecord
	const ALWAYS: Array[String] = ["status", "reason", "day", "source"]

	var status := ""
	var reason: Variant = ""
	var day := 0
	var source := ""


	func _init(p_status := "", p_reason: Variant = "", p_day := 0, p_source := "") -> void:
		status = p_status
		reason = p_reason
		day = p_day
		source = p_source


	func _always() -> Array[String]:
		return ALWAYS


## Where a pursuit began and how far it has gone.
class Pursuit:
	extends StateRecord
	const ALWAYS: Array[String] = ["start_x_m", "start_y_m", "route_m"]

	var start_x_m := 0
	var start_y_m := 0
	var route_m := 0


	func _init(from := Vector2i.ZERO) -> void:
		start_x_m = from.x
		start_y_m = from.y


	func _always() -> Array[String]:
		return ALWAYS


## The way to a foe's flank.
class Flank:
	extends StateRecord
	const SOMETIMES: Array[String] = ["phase", "known", "routed", "path_m"]

	var phase := ""           ## "contact" once it struck there
	var known: Foe = null     ## the foe as the unit last saw him
	var routed := false       ## the way round him is worked out: `path_m`, empty when there is none
	var path_m: Array = []


	func _always() -> Array[String]:
		return []


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func _new_part(_field: String) -> StateRecord:
		return Foe.new()


	func read(row: Dictionary) -> void:
		super(row)
		routed = row.has("path_m")


	## The foe is seen, elsewhere or turned another way: the way round him is to be found again.
	func sight(foe: Foe) -> void:
		if known != null and known.to_dict() == foe.to_dict():
			return
		known = foe
		routed = false
		path_m = []


	func take_road(road: Array) -> void:
		routed = true
		path_m = StateRecord.to_pairs(road)


## A foe as the unit that goes for his flank knows him.
class Foe:
	extends StateRecord
	const ALWAYS: Array[String] = ["x_m", "y_m", "facing_deg", "radius_m", "piece_radius_m", "own_radius_m", "points_m"]

	var x_m := 0
	var y_m := 0
	var facing_deg := 0
	var radius_m := 0         ## round all he has there
	var piece_radius_m := 0   ## round each of `points_m`
	var own_radius_m := 0     ## round the unit that goes for him
	var points_m: Array = []


	func _init(p_at := Vector2i.ZERO, p_facing_deg := 0, half := 0) -> void:
		x_m = p_at.x
		y_m = p_at.y
		facing_deg = p_facing_deg
		radius_m = half
		piece_radius_m = half
		own_radius_m = half
		points_m = [[p_at.x, p_at.y]]


	func _always() -> Array[String]:
		return ALWAYS


	func read(row: Dictionary) -> void:
		super(row)
		if not row.has("points_m"):
			points_m = [[x_m, y_m]]


	func at() -> Vector2i:
		return Vector2i(x_m, y_m)


## Where the unit last saw its foe while they were in no battle: it follows him, then searches there.
class Track:
	extends StateRecord
	const ALWAYS: Array[String] = ["x_m", "y_m", "day", "phase", "search_until_day", "done_day"]
	const FOLLOW := "follow"
	const SEARCH := "search"

	var x_m := 0
	var y_m := 0
	var day := 0
	var phase := FOLLOW
	var search_until_day := 0
	var done_day := -1   ## the last day it was seen to


	func _init(p_at := Vector2i.ZERO, today := -1) -> void:
		x_m = p_at.x
		y_m = p_at.y
		day = maxi(today, 0)
		done_day = today


	func _always() -> Array[String]:
		return ALWAYS


	func at() -> Vector2i:
		return Vector2i(x_m, y_m)


## The foes that stood in the way of a flank; `active` while they do.
class Obstruction:
	extends StateRecord
	const ALWAYS: Array[String] = ["active", "units", "battle_id", "day", "reason"]

	var active := false
	var units: Array = []
	var battle_id := -1
	var day := 0
	var reason: Variant = ""


	func _always() -> Array[String]:
		return ALWAYS


var request := Request.new()
var sequence := 0   ## its place among the tasks given to the unit
var status := ""
var reason: Variant = ""   ## how it stands, a message; an older save's may be a sentence
var history: Array[Step] = []
var pursuit: Pursuit = null          ## a received pursuit's
var flank: Flank = null              ## a received flank's, once its foe was seen
var track: Track = null              ## once it followed its foe outside a battle
var obstruction: Obstruction = null
## The player's order (ActionRequest.params) and its receipt (OrderOutcome.to_dict), {} until the order is through.
var action_params := {}
var action_outcome := {}


func _init(p_request: Request = null, p_sequence := 0) -> void:
	sequence = p_sequence
	if p_request != null:
		request = p_request


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	match field:
		"pursuit":
			return Pursuit.new()
		"flank":
			return Flank.new()
		"track":
			return Track.new()
	return Obstruction.new()


## From `day` on it stands so.
func turn(p_status: String, why: Variant, day: int) -> void:
	touch()
	status = p_status
	reason = why
	history.append(Step.new(p_status, why, day, request.source))


func is_flank() -> bool:
	return request.task == "flank"


## It struck the flank it went for.
func has_struck() -> bool:
	return flank != null and flank.phase == "contact"
