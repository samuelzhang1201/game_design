class_name MilitaryCohort
extends StateRecord
## People enlisted together: one origin (province and population field), one
## identity, in one unit. `state.military_cohorts` holds id -> MilitaryCohort;
## the save holds `to_dict()`. Fields are read directly; writes go
## through MilitaryRoster, MilitaryReorganization, MilitaryBootstrap,
## PrisonerDisposition and TownMilitia (test_military_cohort.gd guards it).
##
## A cohort in the table is replaced, never edited in place: an owner edits a
## clone() and stores it. So the table's hash (object ids) moves with every
## change, which the map views key their caches on.
##
## The five counts partition `initial`: fit + wounded + captured_current + dead
## + released == initial (MilitaryRoster.cohort_error).

const ALWAYS: Array[String] = ["id", "unit_code", "source_province", "source_population_field",
	"identity", "family_name", "stage", "initial", "fit", "wounded", "captured_current", "dead", "released"]
const SOMETIMES: Array[String] = ["person_id", "civilian_promises"]
const COUNTS: Array[String] = ["fit", "wounded", "captured_current", "dead", "released"]

var id: String = ""
var unit_code: String = ""
var source_province: String = ""
var source_population_field: String = ""
var identity: String = ""  # "commoner" | "noble"
var family_name: String = ""
var stage: String = ""     # "assembling" | "active"
var initial: int = 0
var fit: int = 0
var wounded: int = 0
var captured_current: int = 0
var dead: int = 0
var released: int = 0
## The named person (an officer), "" for an anonymous cohort.
var person_id: String = ""
## Released civilians' promises: {count, until_day, reason, …}.
var civilian_promises: Array = []


## `count` fit people of one origin for unit `code`. A named officer has a cohort of his own.
static func of(p_id: String, code: String, province: String, field: String, p_identity: String, count: int,
		p_stage := "active", family := "", person := "") -> MilitaryCohort:
	var c := MilitaryCohort.new()
	c.id = p_id
	c.unit_code = code
	c.source_province = province
	c.source_population_field = field
	c.identity = p_identity
	c.initial = count
	c.fit = count
	c.stage = p_stage
	c.family_name = family
	c.person_id = person
	return c


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## Whether this cohort holds a named person (or was saved as one, with no name).
func has_person() -> bool:
	return person_id != "" or holds("person_id")


## The cohort as the request that enlists it says it (MilitaryRoster.mobilize).
func enlistment() -> Dictionary:
	return {"id": id, "unit_code": unit_code, "source_province": source_province,
		"source_population_field": source_population_field, "identity": identity, "family_name": family_name,
		"stage": stage, "person_id": person_id, "count": initial}


func add_promise(promise: Dictionary) -> void:
	civilian_promises.append(promise)


## Drop the promises (a split's other pieces carry none).
func clear_promises() -> void:
	civilian_promises = []
	_let_go("civilian_promises")


## Fit plus wounded plus captive: the people the cohort still holds in service.
func held() -> int:
	return fit + wounded + captured_current


func count_of(status: String) -> int:
	match status:
		"fit": return fit
		"wounded": return wounded
		"captured_current": return captured_current
		"dead": return dead
		"released": return released
	push_error("MilitaryCohort: no count " + status)
	return 0


func set_count(status: String, value: int) -> void:
	match status:
		"fit": fit = value
		"wounded": wounded = value
		"captured_current": captured_current = value
		"dead": dead = value
		"released": released = value
		_: push_error("MilitaryCohort: no count " + status)


## How many of a province's people its cohorts hold, of one `field` of them or of all.
static func held_from(state: GameState, province: String, field := "") -> int:
	var total := 0
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.source_province != province:
			continue
		if field != "" and cohort.source_population_field != field:
			continue
		total += cohort.held()
	return total


static func from_dict(d: Dictionary) -> MilitaryCohort:
	var c := MilitaryCohort.new()
	c.read(d)
	return c


func clone() -> MilitaryCohort:
	return super() as MilitaryCohort
