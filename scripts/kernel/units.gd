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
##   position_of, at_m                   where it stands, in pack pixels, in whole metres
##   arm_of, piece_of                    its chief arm, the piece it is drawn with
##   regiments_of(repo, realm, state)    every unit of a realm
##   can_fight(repo, state, code)        a live land unit with men fit to fight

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
	if is_foe(state, code):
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
	return MapCoords.pack_to_metres(repo, position_of(repo, state, row(repo, code, state)))

## Every live land unit can be contacted, including a withdrawing host: a
## row that is not a fleet, a record, and men fit to fight.
static func can_fight(repo: DataRepository, state: GameState, code: String) -> bool:
	var reg := row(repo, code, state)
	if reg == null or reg.is_naval:
		return false
	if record(state, code) == null:
		return false
	return ArmySystem.fit_count(repo, state, code) > 0


## Where a regiment IS, in pack pixels: its marched position when it has one,
## else the pack's own row. Everything that draws or measures a regiment goes
## through this — the counters, the 3D pieces, the terrain it fights on — so
## a regiment on the road is somewhere else on every one of them at once.
## No unit (a code with no row) stands at the origin.
static func position_of(repo: DataRepository, state: GameState, reg: Unit) -> Vector2:
	if reg == null:
		return Vector2.ZERO
	var home := Vector2(float(reg.x), float(reg.y))
	if state == null:
		return home
	var code := reg.regiment_code
	var entry := Regiment.of(state, code)   # a foe's live place is its own
	if entry == null:
		return home
	return MapCoords.metres_to_pack(repo, entry.at())


## The arm a regiment is mostly made of — what its map marker wears. Ties go
## to the earlier arm in unit_types, so the choice is data-ordered.
static func arm_of(repo: DataRepository, regiment: Unit) -> String:
	var assigned := regiment.organization_arm
	if repo.arms.has(assigned):
		return assigned
	var best := ""
	var most := -1.0
	for unit: String in repo.arms:
		var n := float(regiment.men(unit))
		if n > most:
			most = n
			best = unit
	return best


## The painted piece a regiment is drawn with, whose painting heads its card
## (data/screens/map3d/army_art.csv): the fleet for a naval regiment, the
## royal piece for the crown's household (the roster's `is_royal`), else its
## chief arm.
static func piece_of(repo: DataRepository, regiment: Unit) -> String:
	if regiment.is_naval:
		return "fleet"
	if regiment.is_royal:
		return "royal"
	return arm_of(repo, regiment)


## Every unit of a kingdom (ArmySystem.roster), in code order.
static func regiments_of(repo: DataRepository, kingdom_code: String, state: GameState = null) -> Array[Unit]:
	var out: Array[Unit] = []
	var all := ArmySystem.roster(repo, state)
	var codes := all.keys()
	codes.sort()
	for c: String in codes:
		if all[c].kingdom_code == kingdom_code:
			out.append(all[c])
	return out


## True for a regiment of the raider realm in the field (GameState.foes).
static func is_foe(state: GameState, code: String) -> bool:
	return state != null and state.foes.has(code)


## Whether the unit is free to march: in no battle, or withdrawing from one.
static func may_withdraw(state: GameState, code: String) -> bool:
	var battle := Battle.of(state, code)
	return battle == null or record(state, code).tie.battle_retreat


## The province a regiment has REACHED (position_of), not the one
## the pack seeded it in.
static func province_now(repo: DataRepository, state: GameState, reg: Unit) -> String:
	var at := position_of(repo, state, reg)
	return MapManors.province_at(repo, MapTarget.point(at), state)


## province_now of the regiment `code`: where its record stands, or its row's place when it has
## no record; the pack's origin when it has neither.
static func province_of_code(repo: DataRepository, state: GameState, code: String) -> String:
	var reg := row(repo, code, state)
	if reg != null:
		return province_now(repo, state, reg)
	var entry := Regiment.of(state, code)
	var at := MapCoords.metres_to_pack(repo, entry.at()) if entry != null else Vector2.ZERO
	return MapManors.province_at(repo, MapTarget.point(at), state)


## Where every unit of the player's realm stands now: code -> province_now, in code order.
static func provinces_now(repo: DataRepository, state: GameState) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for reg: Unit in regiments_of(repo, repo.resolve_realm("player_realm"), state):
		out[reg.regiment_code] = province_now(repo, state, reg)
	return out
