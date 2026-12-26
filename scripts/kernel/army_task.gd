class_name ArmyTask
extends StateRecord
## An area task of the crown's, in GameState.army_tasks under its id ("AT7"): everything it has been
## told to be, one Revision after another, and how far each of its units has got with it (ArmyTasks).

const ALWAYS: Array[String] = ["id", "revisions", "units", "history", "requests"]
## What an older save keeps beside the revisions: the last of them again, and what nothing reads.
const RETIRED: Array[String] = ["kind", "unit_codes", "center_x_m", "center_y_m", "radius_m", "known_target_id",
	"encounter_policy", "supply_floor", "return_target", "revision", "issued_day"]


## What the task is from one order on; or, with `cancel`, the recall that ends it.
class Revision:
	extends StateRecord
	const ALWAYS: Array[String] = ["kind", "center_x_m", "center_y_m", "radius_m", "known_target_id",
		"encounter_policy", "cancel", "issued_day", "sequence"]

	var kind := ""   ## one of data/army/task_kinds.csv
	var center_x_m := 0
	var center_y_m := 0
	var radius_m := 0
	var known_target_id := ""
	var encounter_policy := ""
	var cancel := false
	var issued_day := 0
	var sequence := 0   ## its place among the revisions of every task: a unit acts on the newest it received


	func _always() -> Array[String]:
		return ALWAYS


	func read(row: Dictionary) -> void:
		var known := row.duplicate()
		known.erase("supply_floor")
		super(known)


	func center() -> Vector2i:
		return Vector2i(center_x_m, center_y_m)


## One of its units.
class Member:
	extends StateRecord
	const ALWAYS: Array[String] = ["status", "received_revision", "received_day"]
	const SOMETIMES: Array[String] = ["released", "phase", "reason", "travel_day", "travel_revision"]
	const PENDING := "pending"
	const RECEIVED := "received"
	const CANCELLED := "cancelled"
	const TRAVELLING := "travelling"
	const PAUSED_BATTLE := "paused_battle"
	const AWAITING_SEARCH := "awaiting_search"
	const BESIEGING := "besieging"
	const DONE := "done"
	const FAILED := "failed"

	var status := PENDING         ## how it stands to the newest revision
	var received_revision := 0    ## the newest that reached it; 0: none yet
	var received_day := 0
	var released := false         ## it left the task: its house sent it home
	var phase := ""               ## how far its travel for `travel_revision` has got
	var reason: Variant = ""
	var travel_day := -1          ## the last day its travel was seen to
	var travel_revision := 0


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


## A line of its history: what became of revision `about` with one unit.
class Entry:
	extends StateRecord
	const ALWAYS: Array[String] = ["day", "about", "status", "unit", "reason"]

	var day := 0
	var about := 0
	var status := ""
	var unit := ""
	var reason: Variant = ""


	func _init(p_day := 0, p_about := 0, p_status := "", p_unit := "", p_reason: Variant = "") -> void:
		day = p_day
		about = p_about
		status = p_status
		unit = p_unit
		reason = p_reason


	func _always() -> Array[String]:
		return ALWAYS


	## An older save calls `about` its revision.
	func read(row: Dictionary) -> void:
		var known := row.duplicate()
		if known.has("revision"):
			known["about"] = known["revision"]
			known.erase("revision")
		super(known)


## An order that gave, changed or recalled it: the player's params (ActionRequest.params) and its receipt
## (OrderOutcome.to_dict), {} until the order is through.
class Request:
	extends StateRecord
	const ALWAYS: Array[String] = ["params", "outcome"]

	var params := {}
	var outcome := {}


	func _always() -> Array[String]:
		return ALWAYS


	func read(row: Dictionary) -> void:
		var known := row.duplicate()
		known.erase("task_id")
		super(known)


var id := ""
var revisions: Array[Revision] = []   ## revision n is the n-th of them (`numbered`)
var units: Dictionary[String, Member] = {}
var history: Array[Entry] = []
var requests: Dictionary[String, Request] = {}   ## by the request's id


func _init(p_id := "", codes: Array = []) -> void:
	id = p_id
	for code: String in codes:
		units[code] = Member.new()


func _always() -> Array[String]:
	return ALWAYS


## An older save numbers its revisions by key ("1", "2", …).
func read(row: Dictionary) -> void:
	var known := row.duplicate()
	for key in RETIRED:
		known.erase(key)
	if known.get("revisions") is Dictionary:
		var by_number: Dictionary = known["revisions"]
		known["revisions"] = range(1, by_number.size() + 1).map(func(n: int) -> Dictionary: return by_number[str(n)])
	super(known)


## The task `id`, for the one who writes it.
static func edit_of(state: GameState, p_id: String) -> ArmyTask:
	var task := edit(state.army_tasks, p_id) as ArmyTask
	task.touch()
	return task


## The number of its newest revision.
func newest() -> int:
	return revisions.size()


## Its revision `n`, null for one it never had.
func numbered(n: int) -> Revision:
	return revisions[n - 1] if n > 0 and n <= revisions.size() else null


## The name of what it is, its kind's label.
func label(repo: DataRepository) -> Variant:
	return TaskKind.name_of(repo, revisions[-1].kind)


## The units it still has, recalled or not: every unit but those it released, sorted. A revision
## names exactly these.
func held_units() -> Array[String]:
	return __codes(func(unit: Member) -> bool: return not unit.released)


## The units it still holds (not yet recalled), sorted.
func live_units() -> Array[String]:
	return __codes(func(unit: Member) -> bool: return unit.status != Member.CANCELLED)


func __codes(wanted: Callable) -> Array[String]:
	var out: Array[String] = []
	for code in units:
		if wanted.call(units[code]):
			out.append(code)
	out.sort()
	return out


## The next revision, pending on every unit it still has to reach (never a released one).
func revise(next: Revision, why: Variant, day: int) -> void:
	touch()
	revisions.append(next)
	for code in held_units():
		var unit := units[code]
		if unit.status == Member.CANCELLED and next.cancel:
			continue
		unit.status = Member.PENDING
		note(day, newest(), Member.PENDING, code, why)


## A line of the history, kept only when it says something new of `unit`: a unit that waits says
## the same every day.
func note(day: int, about: int, status: String, unit: String, reason: Variant) -> void:
	touch()
	for i in range(history.size() - 1, -1, -1):
		var last := history[i]
		if last.unit == unit:
			if last.about == about and last.status == status and last.reason == reason:
				return
			break
	history.append(Entry.new(day, about, status, unit, reason))
