class_name UnitRoster
extends RefCounted
## One unit's personnel roster: which cohorts serve in it and who commands it.
## `state.military_rosters` holds unit code -> UnitRoster; the save holds
## `to_dict()` (#490, M3). Fields are read directly and written only through
## the methods below (test_unit_roster.gd guards it), which the owners call:
## MilitaryRoster, MilitaryCommanders, MilitaryReorganization, MilitaryBootstrap.
##
## A roster is edited in place, so the table's hash (object ids) does not see
## an edit; every write method (and a restore) bumps the roster's `revision`,
## and the map views add revision_of(a state's rosters) to their cache keys.
## A change key only: never saved, never read by the simulation.
## Every write method first tells an open StateTx (touch), which keeps the
## roster as it was so a rollback can restore it.

var revision := 0


## One change key for a table of rosters: moves when any of them is edited,
## added or removed.
static func revision_of(rosters: Dictionary) -> int:
	var h := rosters.size()
	for code: Variant in rosters:
		h = hash([h, code, (rosters[code] as UnitRoster).revision])
	return h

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
## Any other saved key, kept as saved.
var extra: Dictionary = {}

# Which optional keys the saved record has; only those are saved back.
var __has_commander_cohort := false
var __has_cap := false
var __has_appointments := false
var __has_vacancy := false


## The commander of unit `code`, "" for none or no roster.
static func commander_of(state: GameState, code: String) -> String:
	var roster: UnitRoster = state.military_rosters.get(code)
	return roster.commander_id if roster != null else ""


## The cohort ids of unit `code`, [] for no roster. Read only.
static func cohort_ids_of(state: GameState, code: String) -> Array:
	var roster: UnitRoster = state.military_rosters.get(code)
	return roster.cohort_ids if roster != null else []


func add_cohort(id: String) -> void:
	StateTx.touch(self)
	cohort_ids.append(id)
	revision += 1


func remove_cohort(id: String) -> void:
	StateTx.touch(self)
	cohort_ids.erase(id)
	revision += 1


func set_cohorts(ids: Array) -> void:
	StateTx.touch(self)
	cohort_ids = ids.duplicate()
	revision += 1


## Record a change of command (MilitaryCommanders): an appointment entry, then
## the new commander and his cohort ("" and "" for a vacancy).
func appoint(day: int, person: String, cohort_id: String, reason: Variant) -> void:
	StateTx.touch(self)
	appointments.append({"day": day, "from": commander_id, "to": person, "reason": reason})
	__has_appointments = true
	commander_id = person
	commander_cohort_id = cohort_id
	__has_commander_cohort = true
	revision += 1


## The commander's cohort, set without an appointment (an opening plan, an import).
func set_commander_cohort(cohort_id: String) -> void:
	StateTx.touch(self)
	commander_cohort_id = cohort_id
	__has_commander_cohort = true
	revision += 1


func set_living_cap(men: int) -> void:
	StateTx.touch(self)
	living_cap_men = men
	__has_cap = true
	revision += 1


## A split-off unit's fresh roster: no cohorts, no commander, an empty history,
## and why it waits ("" for none).
func vacate(reason: Variant) -> void:
	StateTx.touch(self)
	cohort_ids = []
	commander_id = ""
	commander_cohort_id = ""
	__has_commander_cohort = true
	appointments = []
	__has_appointments = true
	vacancy_reason = reason.duplicate(true) if reason is Dictionary else reason
	__has_vacancy = not Msg.is_blank(reason)
	revision += 1


func clear_vacancy() -> void:
	StateTx.touch(self)
	vacancy_reason = ""
	__has_vacancy = false
	revision += 1


## Take back every field of `snapshot` (a clone kept by StateTx.touch); the
## roster stays the same object.
func restore(snapshot: UnitRoster) -> void:
	var r := snapshot.clone()
	commander_id = r.commander_id
	cohort_ids = r.cohort_ids
	commander_cohort_id = r.commander_cohort_id
	__has_commander_cohort = r.__has_commander_cohort
	living_cap_men = r.living_cap_men
	__has_cap = r.__has_cap
	appointments = r.appointments
	__has_appointments = r.__has_appointments
	vacancy_reason = r.vacancy_reason
	__has_vacancy = r.__has_vacancy
	extra = r.extra
	revision += 1


func has_living_cap() -> bool:
	return __has_cap


## The keys a roster record names itself; any other goes to `extra`.
const KNOWN := {"commander_id": 0, "cohort_ids": 0, "commander_cohort_id": 0, "living_cap_men": 0,
	"appointments": 0, "vacancy_reason": 0}


static func from_dict(d: Dictionary) -> UnitRoster:
	var r := UnitRoster.new()
	r.commander_id = String(d.get("commander_id", ""))
	var ids: Variant = d.get("cohort_ids", [])
	r.cohort_ids = (ids as Array).duplicate() if ids is Array else []
	if d.has("commander_cohort_id"):
		r.commander_cohort_id = String(d["commander_cohort_id"])
		r.__has_commander_cohort = true
	if d.has("living_cap_men"):
		r.living_cap_men = int(d["living_cap_men"])
		r.__has_cap = true
	if d.has("appointments"):
		var a: Variant = d["appointments"]
		r.appointments = (a as Array).duplicate(true) if a is Array else []
		r.__has_appointments = true
	if d.has("vacancy_reason"):
		var v: Variant = d["vacancy_reason"]
		r.vacancy_reason = v.duplicate(true) if v is Dictionary else String(v)
		r.__has_vacancy = true
	for key: Variant in d:
		if not KNOWN.has(key):
			var v: Variant = d[key]
			r.extra[key] = v.duplicate(true) if v is Dictionary or v is Array else v
	return r


## The saved record: commander and cohorts, the optional keys only when present,
## then `extra`.
func to_dict() -> Dictionary:
	var d := {"commander_id": commander_id, "cohort_ids": cohort_ids.duplicate()}
	if __has_commander_cohort:
		d["commander_cohort_id"] = commander_cohort_id
	if __has_cap:
		d["living_cap_men"] = living_cap_men
	if __has_appointments:
		d["appointments"] = appointments.duplicate(true)
	if __has_vacancy:
		d["vacancy_reason"] = vacancy_reason.duplicate(true) if vacancy_reason is Dictionary else vacancy_reason
	for k: Variant in extra:
		d[k] = extra[k].duplicate(true) if extra[k] is Dictionary or extra[k] is Array else extra[k]
	return d


## A hash of every saved field, read in place (GameState.fingerprints).
func fingerprint() -> int:
	return hash([commander_id, cohort_ids, commander_cohort_id, living_cap_men, appointments,
		vacancy_reason, extra, __has_commander_cohort, __has_cap, __has_appointments, __has_vacancy])


func clone() -> UnitRoster:
	var r := UnitRoster.new()
	r.commander_id = commander_id
	r.cohort_ids = cohort_ids.duplicate()
	r.commander_cohort_id = commander_cohort_id
	r.__has_commander_cohort = __has_commander_cohort
	r.living_cap_men = living_cap_men
	r.__has_cap = __has_cap
	if not appointments.is_empty():
		r.appointments = appointments.duplicate(true)
	r.__has_appointments = __has_appointments
	r.vacancy_reason = vacancy_reason.duplicate(true) if vacancy_reason is Dictionary else vacancy_reason
	r.__has_vacancy = __has_vacancy
	if not extra.is_empty():
		r.extra = extra.duplicate(true)
	r.revision = revision
	return r
