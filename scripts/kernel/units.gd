class_name Units
extends RefCounted
## One unit's records, read one way everywhere. A unit — a regiment of the crown, a foe's host, a fleet — has a
## ROW (the roster: what it is) and, once it has acted, a RECORD in the state
## (GameState.regiments for the crown's, GameState.foes for a foe's: where it
## stands, its order, its stance, its supplies). Ask here:
##
##   row(repo, code, state)              the roster row (Unit); null when there is none
##   label_of, realm_of, province_of,    one field of the row, read safely: "" or false
##   is_naval, is_royal                  when there is none
##   record(state, code)                 the stored record, the state's own dict
##                                       (writes stick); {} when it has none
##   record_or_start(repo, state, code)  the stored record, or for a crown unit
##                                       without one the record it would start
##                                       with — a FRESH dict: read it, never write it
##   at_m(repo, state, code)             where it stands, in whole metres
##   can_fight(repo, state, code)        a live land unit with men fit to fight
##
## within(a, b, metres) is the whole-metre distance test the battle rules use.

static func row(repo: DataRepository, code: String, state: GameState = null) -> Unit:
	return ArmySystem.roster(repo, state).get(code)


## The unit's name; `missing` when it has no row.
static func label_of(repo: DataRepository, code: String, state: GameState = null, missing := "") -> String:
	var u := row(repo, code, state)
	return u.label if u != null else missing

## The unit's realm (kingdom code); "" when it has no row.
static func realm_of(repo: DataRepository, code: String, state: GameState = null) -> String:
	var u := row(repo, code, state)
	return u.kingdom_code if u != null else ""

## The unit's home province; "" when it has no row.
static func province_of(repo: DataRepository, code: String, state: GameState = null) -> String:
	var u := row(repo, code, state)
	return u.province_code if u != null else ""

## Whether the unit is a fleet; false when it has no row.
static func is_naval(repo: DataRepository, code: String, state: GameState = null) -> bool:
	var u := row(repo, code, state)
	return u != null and u.is_naval

## Whether the unit is the royal household; false when it has no row.
static func is_royal(repo: DataRepository, code: String, state: GameState = null) -> bool:
	var u := row(repo, code, state)
	return u != null and u.is_royal

## A foe's stored record, else the crown's; null when it has none. Never seeds. To write it:
## Regiment.edit_of.
static func record(state: GameState, code: String) -> Regiment:
	return Regiment.of(state, code)

## A foe's stored record, else the
## crown's stored one, else what a crown unit would start with. Never writes.
## null for a unit that is neither a foe's nor the crown's.
static func record_or_start(repo: DataRepository, state: GameState, code: String) -> Regiment:
	if ArmySystem.is_foe(state, code):
		return state.foes[code]
	var reg := row(repo, code, state)
	if reg == null or reg.kingdom_code != repo.resolve_realm("player_realm"):
		return null
	if state != null and state.regiments.has(code):
		return state.regiments[code]
	return ArmySystem.starting_state(repo, reg)

## Where a unit stands, in whole metres: its record's point, else where its
## row places it.
static func at_m(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var e := record(state, code)
	if e != null:
		return e.at()
	return ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, row(repo, code, state)))

## Every live land unit can be contacted, including a withdrawing host: a
## row that is not a fleet, a record, and men fit to fight.
static func can_fight(repo: DataRepository, state: GameState, code: String) -> bool:
	var reg := row(repo, code, state)
	if reg == null or reg.is_naval:
		return false
	if record(state, code) == null:
		return false
	return ArmySystem.fit_count(repo, state, code) > 0

## True when two points are no more than `metres` apart (whole numbers).
static func within(a: Vector2i, b: Vector2i, metres: int) -> bool:
	var dx := int(b.x) - int(a.x)
	var dy := int(b.y) - int(a.y)
	return dx * dx + dy * dy <= metres * metres
