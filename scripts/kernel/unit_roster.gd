class_name UnitRoster
extends StateRecord
## One unit's personnel roster: which cohorts serve in it and who commands it.
## `state.military_rosters` holds unit code -> UnitRoster; the save holds
## `to_dict()`. Fields are read directly and written only through
## the methods below (test_unit_roster.gd guards it), which the owners call:
## MilitaryRoster, MilitaryCommanders, MilitaryReorganization, MilitaryBootstrap.
##
## A roster is edited in place, so what keys a cache on the table adds StateRecord.revision_of.

const ALWAYS: Array[String] = ["commander_id", "cohort_ids"]
const SOMETIMES: Array[String] = ["commander_cohort_id", "living_cap_men", "appointments", "vacancy_reason"]

var commander_id := ""
var cohort_ids: Array = []
## The cohort holding the commander's own place; "" with no commander.
var commander_cohort_id := ""
## The cap the unit was enlisted under (MilitaryRoster.mobilize).
var living_cap_men := 0
## Each change of command: {day, from, to, reason}.
var appointments: Array = []
## Why a split-off unit has no commander yet.
var vacancy_reason: Variant = ""


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## The commander of unit `code`, "" for none or no roster.
static func commander_of(state: GameState, code: String) -> String:
	var roster: UnitRoster = state.military_rosters.get(code)
	return roster.commander_id if roster != null else ""


## The cohort ids of unit `code`, [] for no roster. Read only.
static func cohort_ids_of(state: GameState, code: String) -> Array:
	var roster: UnitRoster = state.military_rosters.get(code)
	return roster.cohort_ids if roster != null else []


## The roster of unit `code`, to be written (StateRecord.edit).
static func edit_of(state: GameState, code: String) -> UnitRoster:
	return edit(state.military_rosters, code) as UnitRoster


func add_cohort(id: String) -> void:
	touch()
	cohort_ids.append(id)


func remove_cohort(id: String) -> void:
	touch()
	cohort_ids.erase(id)


func set_cohorts(ids: Array) -> void:
	touch()
	cohort_ids = ids.duplicate()


## Record a change of command (MilitaryCommanders): an appointment entry, then
## the new commander and his cohort ("" and "" for a vacancy).
func appoint(day: int, person: String, cohort_id: String, reason: Variant) -> void:
	touch()
	appointments.append({"day": day, "from": commander_id, "to": person, "reason": reason})
	commander_id = person
	commander_cohort_id = cohort_id
	_hold("commander_cohort_id")


## The commander's cohort, set without an appointment (an opening plan, an import).
func set_commander_cohort(cohort_id: String) -> void:
	touch()
	commander_cohort_id = cohort_id
	_hold("commander_cohort_id")


func set_living_cap(men: int) -> void:
	touch()
	living_cap_men = men
	_hold("living_cap_men")


## A split-off unit's fresh roster: no cohorts, no commander, an empty history,
## and why it waits ("" for none).
func vacate(reason: Variant) -> void:
	touch()
	cohort_ids = []
	commander_id = ""
	commander_cohort_id = ""
	_hold("commander_cohort_id")
	appointments = []
	_hold("appointments")
	vacancy_reason = "" if Msg.is_blank(reason) else reason.duplicate(true) if reason is Dictionary else reason
	_let_go("vacancy_reason")


func clear_vacancy() -> void:
	touch()
	vacancy_reason = ""
	_let_go("vacancy_reason")


static func from_dict(d: Dictionary) -> UnitRoster:
	var r := UnitRoster.new()
	r.read(d)
	return r


func clone() -> UnitRoster:
	return super() as UnitRoster
