class_name MilitaryCohort
extends RefCounted
## People enlisted together: one origin (province and population field), one
## identity, in one unit. `state.military_cohorts` holds id -> MilitaryCohort;
## the save holds `to_dict()` (#490, M3). Fields are read directly; writes go
## through MilitaryRoster, MilitaryReorganization, MilitaryBootstrap,
## PrisonerDisposition and TownMilitia (test_military_cohort.gd guards it).
##
## A cohort in the table is replaced, never edited in place: an owner edits a
## clone() and stores it. So the table's hash (object ids) moves with every
## change, which the map views key their caches on.
##
## The five counts partition `initial`: fit + wounded + captured_current + dead
## + released == initial (MilitaryRoster.cohort_error).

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
## The named person (an officer), "" for an anonymous cohort. Saved only when
## the cohort is named (has_person): a cohort with no "person_id" key is not.
var person_id := "":
	set(v):
		person_id = v
		__named = v != ""
## Released civilians' promises ({count, until_day, reason, …}); saved only once
## a promise has been given (has_promises).
var civilian_promises: Array = []
## Any other saved key (a migration's "historical_identity"), kept as saved.
var extra: Dictionary = {}

var __named := false        # the saved record has a "person_id" key
var __promised := false     # the saved record has a "civilian_promises" key


## Whether this cohort holds a named person (the saved record has "person_id").
func has_person() -> bool:
	return __named


## Whether a promise has ever been recorded on this cohort.
func has_promises() -> bool:
	return __promised


func add_promise(promise: Dictionary) -> void:
	civilian_promises.append(promise)
	__promised = true


## Drop the promises (a split's other pieces carry none).
func clear_promises() -> void:
	civilian_promises = []
	__promised = false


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


## The keys a cohort record names itself; any other goes to `extra`.
const KNOWN := {"id": 0, "unit_code": 0, "source_province": 0, "source_population_field": 0,
	"identity": 0, "family_name": 0, "stage": 0, "initial": 0, "fit": 0, "wounded": 0,
	"captured_current": 0, "dead": 0, "released": 0, "person_id": 0, "civilian_promises": 0}


static func from_dict(d: Dictionary) -> MilitaryCohort:
	var c := MilitaryCohort.new()
	c.id = String(d.get("id", ""))
	c.unit_code = String(d.get("unit_code", ""))
	c.source_province = String(d.get("source_province", ""))
	c.source_population_field = String(d.get("source_population_field", ""))
	c.identity = String(d.get("identity", ""))
	c.family_name = String(d.get("family_name", ""))
	c.stage = String(d.get("stage", ""))
	c.initial = int(d.get("initial", 0))
	c.fit = int(d.get("fit", 0))
	c.wounded = int(d.get("wounded", 0))
	c.captured_current = int(d.get("captured_current", 0))
	c.dead = int(d.get("dead", 0))
	c.released = int(d.get("released", 0))
	var known := 0
	for k: String in KNOWN:
		if d.has(k):
			known += 1
	if d.has("person_id"):
		c.person_id = String(d["person_id"])
		c.__named = true     # a saved "" keeps its key
	if d.has("civilian_promises"):
		var v: Variant = d["civilian_promises"]
		c.civilian_promises = (v as Array).duplicate(true) if v is Array else []
		c.__promised = true
	if known < d.size():
		for key: Variant in d:
			if not KNOWN.has(key):
				var v: Variant = d[key]
				c.extra[key] = v.duplicate(true) if v is Dictionary or v is Array else v
	return c


## The saved record: every text and count field, the optional keys only when
## present, then `extra`.
func to_dict() -> Dictionary:
	var d := {"id": id, "unit_code": unit_code, "source_province": source_province,
		"source_population_field": source_population_field, "identity": identity,
		"family_name": family_name, "stage": stage, "initial": initial, "fit": fit,
		"wounded": wounded, "captured_current": captured_current, "dead": dead, "released": released}
	if __named:
		d["person_id"] = person_id
	if __promised or not civilian_promises.is_empty():
		d["civilian_promises"] = civilian_promises.duplicate(true)
	for k: Variant in extra:
		d[k] = extra[k].duplicate(true) if extra[k] is Dictionary or extra[k] is Array else extra[k]
	return d


## A hash of every saved field, read in place (GameState.fingerprints).
func fingerprint() -> int:
	return hash([id, unit_code, source_province, source_population_field, identity, family_name,
		stage, initial, fit, wounded, captured_current, dead, released, person_id,
		civilian_promises, extra, __named, __promised])


func clone() -> MilitaryCohort:
	var c := MilitaryCohort.new()
	c.id = id
	c.unit_code = unit_code
	c.source_province = source_province
	c.source_population_field = source_population_field
	c.identity = identity
	c.family_name = family_name
	c.stage = stage
	c.initial = initial
	c.fit = fit
	c.wounded = wounded
	c.captured_current = captured_current
	c.dead = dead
	c.released = released
	c.person_id = person_id
	c.__named = __named
	if not civilian_promises.is_empty():
		c.civilian_promises = civilian_promises.duplicate(true)
	c.__promised = __promised
	if not extra.is_empty():
		c.extra = extra.duplicate(true)
	return c
