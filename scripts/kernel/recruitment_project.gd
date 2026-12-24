class_name RecruitmentProject
extends StateRecord
## A levy the crown has paid for: the order as it was given, the price it was given at, and how
## far its people have mustered. `state.recruitment_projects`, by the id of its request; a new
## record for each payment, none is ever taken out, so an order sent twice is known by its id.
## RecruitmentSystem quotes, takes the payment and passes the days.

const ASSEMBLING := "assembling"
const PAUSED := "paused"        ## something that can still change stops it
const COMPLETE := "complete"
const ENDED := "ended"          ## it could never be finished

const ALWAYS: Array[String] = ["request", "quote", "cohort_ids", "worked_days", "last_processed_day", "status",
	"pause_reason", "issued_day", "payment"]
const SOMETIMES: Array[String] = ["unit_codes", "equipment_by_unit", "completed_day", "completion_composition",
	"completion_reason", "ended_day", "action_outcome"]
## What the save says a second time, from the request and the quote.
const REPEATED: Array[String] = ["unit_code", "commander_id", "equipment", "build_days", "result"]


## Who comes, or who is there: the commander is one of the nobles and counted apart from the troops.
class People:
	extends StateRecord
	const ALWAYS: Array[String] = ["commoners", "noble_troops", "commander"]
	const SOMETIMES: Array[String] = ["error"]

	var commoners := 0
	var noble_troops := 0
	var commander := 0
	## Why no such company can be raised (MilitaryRoster.composition); Msg.ok() when it can.
	var error := Msg.ok()


	static func of(p_commoners: int, p_noble_troops: int, p_commander: int) -> People:
		var people := People.new()
		people.commoners = p_commoners
		people.noble_troops = p_noble_troops
		people.commander = p_commander
		return people


	static func refused(why: Dictionary) -> People:
		var people := People.new()
		people.error = why
		return people


	func nobles() -> int:
		return noble_troops + commander


	func total() -> int:
		return commoners + nobles()


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


## The form the crown fills in.
class Request:
	extends StateRecord
	const NEW := "new"
	const REINFORCE := "reinforce"
	const TEXTS: Array[String] = ["request_id", "mode", "arm", "unit_code", "source_province", "source_population_field",
		"assembly_town", "commander_id"]
	const COUNTS: Array[String] = ["total", "noble_permille"]
	const SOMETIMES: Array[String] = ["error"]

	var request_id := ""
	var mode := NEW
	var arm := ""                       ## "" for a regiment that has its own
	var unit_code := ""                 ## the regiment they join; "" for a new one
	var source_province := ""
	var source_population_field := ""   ## one of MilitaryPopulation.FIELDS
	var assembly_town := ""
	var commander_id := ""
	var total := 0                      ## people, the commander among them
	var noble_permille := 0
	## Why the form is refused as it is written; Msg.ok() when it can be read, as every paid one can.
	var error := Msg.ok()


	## The form in an order's parameters.
	static func of(params: Dictionary) -> Request:
		var form := Request.new()
		form.error = form.__fill(params)
		return form


	func _always() -> Array[String]:
		var fields := TEXTS.duplicate()
		fields.append_array(COUNTS)
		return fields


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func is_new() -> bool:
		return mode == NEW


	func says_the_same_as(other: Request) -> bool:
		return to_dict() == other.to_dict()


	func __fill(params: Dictionary) -> Dictionary:
		for field in TEXTS:
			var value: Variant = params.get(field, get(field))
			if not value is String:
				return Msg.make("order.refused.recruit_field_not_text", {"field": field})
			set(field, value)
		for field in COUNTS:
			var value: Variant = params.get(field)
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floor(float(value)):
				return Msg.make("order.refused.recruit_field_not_whole", {"field": field})
			set(field, int(value))
		if request_id.strip_edges().is_empty() or not mode in [NEW, REINFORCE]:
			return Msg.make("order.refused.recruit_no_request")
		if total <= 0:
			return Msg.make("order.refused.recruit_no_people")
		if is_new() and unit_code != "":
			return Msg.make("order.refused.recruit_new_unit_named")
		return Msg.ok()


## What the levy costs and brings (RecruitmentSystem.quote).
class Quote:
	extends StateRecord
	const ALWAYS: Array[String] = ["gold", "unit_code", "arm", "equipment", "needs_commander", "composition",
		"final_composition", "build_days", "earliest_completion_day", "quality", "food_per_month", "available_population"]
	const SOMETIMES: Array[String] = ["error"]

	var gold := 0                         ## the whole price, paid at once; 0 where the order has none
	var unit_code := ""
	var arm := ""
	var equipment := 0                    ## pieces of `arm` bought; saved under the arm
	var needs_commander := false          ## the levy brings the regiment's commander
	var composition := People.new()       ## those who come
	var final_composition := People.new() ## the regiment once they have joined
	var build_days := 0
	var earliest_completion_day := 0
	var quality := {}                     ## MilitaryQuality's row of the regiment once they have joined
	var food_per_month := 0
	var available_population := 0         ## who could be called up where they come from
	## Why the crown cannot have it, priced or not; Msg.ok() when it can, so at every payment.
	var error := Msg.ok()


	static func refused(why: Dictionary) -> Quote:
		var quote := Quote.new()
		quote.error = why
		return quote


	## Whether there is a price to show: an order the crown cannot afford has one.
	func is_priced() -> bool:
		return gold > 0


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func to_dict() -> Dictionary:
		var row := super()
		row["equipment"] = {arm: equipment}
		row["added_nobles"] = composition.nobles()
		return row


	func read(row: Dictionary) -> void:
		var typed := row.duplicate()
		typed.erase("added_nobles")
		typed["equipment"] = int(row.get("equipment", {}).get(row.get("arm", ""), 0))
		super(typed)


var request := Request.new()
var quote := Quote.new()
var cohort_ids: Array[String] = []
var issued_day := 0
var worked_days := 0
var last_processed_day := 0
var status := ASSEMBLING
## Why it is paused or was ended, a message; "" while it goes on.
var pause_reason: Variant = ""
## The regiments they join and the equipment each gets, once a full one was split
## (MilitaryReorganization); empty for the one regiment of the quote (units, equipment_of).
var unit_codes: Array[String] = []
var equipment_by_unit: Dictionary[String, int] = {}
var completed_day := 0
## Regiment code -> who was in it as the levy joined: losses since the payment show here.
var completion_composition: Dictionary[String, People] = {}
var completion_reason: Variant = ""
var ended_day := 0
## The gold that left the treasury for it, and why; the save has it in `result`.
var payment := Change.OfMetric.new()
## The order's receipt (OrderOutcome.to_dict), {} until the order is through.
var action_outcome := {}


static func of(p_request: Request, p_quote: Quote, cohorts: Array, day: int, p_payment: Change.OfMetric) -> RecruitmentProject:
	var project := RecruitmentProject.new()
	project.request = p_request.clone()   # the form stays with whoever filled it in
	project.quote = p_quote
	project.cohort_ids.assign(cohorts)
	project.issued_day = day
	project.last_processed_day = day - 1
	project.payment = p_payment
	return project


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## Whether its people are still mustering.
func is_open() -> bool:
	return not status in [COMPLETE, ENDED]


## The regiments its people join.
func units() -> Array[String]:
	if unit_codes.is_empty():
		return [quote.unit_code]
	return unit_codes


## The equipment regiment `code` gets.
func equipment_of(code: String) -> int:
	if equipment_by_unit.is_empty():
		return quote.equipment if code == quote.unit_code else 0
	return equipment_by_unit.get(code, 0)


func to_dict() -> Dictionary:
	var row := super()
	row.erase("payment")
	if row.has("equipment_by_unit"):
		var by_unit := {}
		for code: String in equipment_by_unit:
			by_unit[code] = {quote.arm: equipment_by_unit[code]}
		row["equipment_by_unit"] = by_unit
	row["unit_code"] = quote.unit_code
	row["commander_id"] = request.commander_id
	row["equipment"] = {quote.arm: quote.equipment}
	row["build_days"] = quote.build_days
	row["result"] = {"status": ASSEMBLING, "request_id": request.request_id, "unit_code": quote.unit_code,
		"gold": quote.gold, "effects": [payment.to_dict()]}
	return row


func read(row: Dictionary) -> void:
	var typed := row.duplicate()
	for field in REPEATED:
		typed.erase(field)
	typed.erase("equipment_by_unit")
	for effect: Dictionary in row.get("result", {}).get("effects", []):
		typed["payment"] = effect
	super(typed)
	if row.has("equipment_by_unit"):
		_hold("equipment_by_unit")
	for code: String in row.get("equipment_by_unit", {}):
		equipment_by_unit[code] = int(row["equipment_by_unit"][code].get(quote.arm, 0))


func clone() -> RecruitmentProject:
	return super() as RecruitmentProject


# --- Writing ---------------------------------------------------------------------

## The levy `id` of `state`, to be written (StateRecord.edit).
static func edit_of(state: GameState, id: String) -> RecruitmentProject:
	return edit(state.recruitment_projects, id) as RecruitmentProject


## Day `day` is over for it: it goes on, or waits for `why` to pass.
func close_day(day: int, why: Variant) -> void:
	touch()
	last_processed_day = day
	status = ASSEMBLING if Msg.is_ok(why) else PAUSED
	pause_reason = "" if Msg.is_ok(why) else why


func work_a_day() -> void:
	touch()
	worked_days += 1


## Its people stand in their regiments, `there` as they were on day `day`.
func complete(day: int, there: Dictionary[String, People]) -> void:
	touch()
	status = COMPLETE
	pause_reason = ""
	last_processed_day = day
	completed_day = day
	_hold("completed_day")
	completion_composition = there
	completion_reason = Msg.make("army.assembly.completed_with_survivors")


## It is over on day `day` with nobody joined, for `why`.
func end(day: int, why: Dictionary) -> void:
	touch()
	status = ENDED
	pause_reason = why
	last_processed_day = day
	ended_day = day
	_hold("ended_day")


## Its regiment was split into `codes`: they share its people and its equipment.
func split(codes: Array[String], cohorts: Array[String], equipment: Dictionary[String, int]) -> void:
	touch()
	unit_codes = codes
	cohort_ids = cohorts
	equipment_by_unit = equipment


func file_receipt(outcome: OrderOutcome) -> void:
	touch()
	action_outcome = outcome.to_dict()
