class_name Units
extends RefCounted
## One unit's records, read one way everywhere (docs/architecture/ARCHITECTURE_CHANGES.md,
## step 10). A unit — a regiment of the crown, a foe's host, a fleet — has a
## ROW (the roster: what it is) and, once it has acted, a RECORD in the state
## (GameState.regiments for the crown's, GameState.foes for a foe's: where it
## stands, its order, its stance, its supplies). Ask here:
##
##   row(repo, code, state)              the roster row; {} when there is none
##   record(state, code)                 the stored record, the state's own dict
##                                       (writes stick); {} when it has none
##   record_or_start(repo, state, code)  the stored record, or for a crown unit
##                                       without one the record it would start
##                                       with — a FRESH dict: read it, never write it
##   at_m(repo, state, code)             where it stands, in whole metres
##   can_fight(repo, state, code)        a live land unit with men fit to fight
##
## within(a, b, metres) is the whole-metre distance test the battle rules use.

static func row(repo: DataRepository, code: String, state: GameState = null) -> Dictionary:
	return ArmySystem.roster(repo, state).get(code, {})

## A foe's stored record, else the crown's; {} when it has none. Never seeds.
static func record(state: GameState, code: String) -> Dictionary:
	if state.foes.has(code):
		return state.foes[code]
	return state.regiments.get(code, {})

## A foe's stored record (spec 2026-10-07-enemy-ai-and-battle §2), else the
## crown's stored one, else what a crown unit would start with. Never writes.
## {} for a unit that is neither a foe's nor the crown's.
static func record_or_start(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	if ArmySystem.is_foe(state, code):
		return state.foes[code]
	var reg := row(repo, code, state)
	if reg.is_empty() or String(reg["kingdom_code"]) != repo.resolve_realm("player_realm"):
		return {}
	if state != null and state.regiments.has(code):
		return state.regiments[code]
	return ArmySystem.starting_state(repo, reg)

## Where a unit stands, in whole metres: its record's point, else where its
## row places it.
static func at_m(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var e := record(state, code)
	if e.has("x_m"):
		return Vector2i(int(e["x_m"]), int(e["y_m"]))
	return ArmySystem.pack_to_metres(repo, ArmySystem.position_of(repo, state, row(repo, code, state)))

## Every live land unit can be contacted, including a withdrawing host: a
## row that is not a fleet, a record, and men fit to fight.
static func can_fight(repo: DataRepository, state: GameState, code: String) -> bool:
	var reg := row(repo, code, state)
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
		return false
	if record(state, code).is_empty():
		return false
	return ArmySystem.fit_count(repo, state, code) > 0

## True when two points are no more than `metres` apart (whole numbers).
static func within(a: Vector2i, b: Vector2i, metres: int) -> bool:
	var dx := int(b.x) - int(a.x)
	var dy := int(b.y) - int(a.y)
	return dx * dx + dy * dy <= metres * metres
