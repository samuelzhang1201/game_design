class_name MarchGround
extends RefCounted
## Who holds ground today: every land unit with men under arms, the crown's,
## the foes' and the roster's others at their pack places. A march keeps clear
## of them (`MarchClearance.clearance`). A fleet holds none, and with the rule
## off (army_clearance_on 0) nobody does. Made once for all the columns of a
## day; whoever moves a column writes its new place with `moved`.

class Holder extends RefCounted:
	var code := ""
	var realm := ""
	## Where it stands, whole metres.
	var at := Vector2i.ZERO
	## The ground it holds round itself, metres (CampSlots.unit_radius; its block in a battle).
	var radius := 0
	## Whether it is on the march itself.
	var marching := false
	## The live battle it is in, -1 for none.
	var battle_id := -1

## In code order.
var units: Array[Holder] = []
## The widest radius among them.
var widest := 0
var __by_code: Dictionary = {}
var __feuds: RealmFeuds
## The foes the crown sees today, one array for all the columns asked about; put here by who first asks
## (ArmyMarch.day_walk_of), null until then.
var seen_foes: Variant = null


static func of(repo: DataRepository, state: GameState) -> MarchGround:
	var out := MarchGround.new()
	if not CampSlots.clearance_on(repo) or state == null:
		return out
	out.__feuds = RealmFeuds.new(repo)
	var all := ArmySystem.roster(repo, state)
	var kept := __kept(repo, state, all)
	var codes: Array = kept["codes"]
	var by_code: Dictionary = kept["units"]
	for foe: Variant in state.foes:
		if not all.has(foe):
			codes = codes + [foe]
	codes.sort()
	var fighting := __battle_ids(state)
	for code: String in codes:
		if by_code.has(code):
			out.__add(__today(repo, state, by_code[code], fighting))
	return out


## What a forecast of `code`'s march goes round: the units of its own side that stand in their
## camps, and itself. A foe is left out, for a longer way would tell where he is, and so is a
## friend on the march, who will be elsewhere by then.
static func camps_beside(repo: DataRepository, state: GameState, code: String) -> MarchGround:
	var out := MarchGround.new()
	if not CampSlots.clearance_on(repo) or state == null:
		return out
	var kept := __kept(repo, state, ArmySystem.roster(repo, state))
	var plain: Holder = (kept["units"] as Dictionary).get(code)
	var fighting := __battle_ids(state)
	var own := __today(repo, state, plain, fighting) if plain != null else null
	if own == null:
		return out
	out.__feuds = RealmFeuds.new(repo)
	for one: Holder in kept["of_realm"][own.realm]:  # its own side alone: this is asked at every move of the pointer
		if one.code == code:
			out.__add(own)
		elif not fighting.has(one.code) and not __marches(__entry_of(state, one.code)):
			out.__add(__today(repo, state, one, fighting))
	return out


## `plain` (__kept) as it stands today, null when nobody of it lives. `fighting`: __battle_ids.
static func __today(repo: DataRepository, state: GameState, plain: Holder, fighting: Dictionary) -> Holder:
	if ArmySystem.living_count(repo, state, plain.code) <= 0:
		return null
	var entry := __entry_of(state, plain.code)
	var u := Holder.new()
	u.code = plain.code
	u.realm = plain.realm
	u.at = entry.at() if entry != null else plain.at
	u.radius = plain.radius
	u.marching = __marches(entry)
	u.battle_id = int(fighting.get(plain.code, -1))
	# In a battle its block is the ground it holds; a retreating column is leaving that ground.
	if u.battle_id >= 0 and not (entry != null and entry.tie.battle_retreat):
		@warning_ignore("integer_division")
		u.radius = maxi(u.radius, int(repo.bal("battle_cell_m")) / 2)
	return u


static func __entry_of(state: GameState, code: String) -> Regiment:
	return Regiment.of(state, code)


## Takes `u` in; null is nobody.
func __add(u: Holder) -> void:
	if u == null:
		return
	widest = maxi(widest, u.radius)
	units.append(u)
	__by_code[u.code] = u


## The unit of that code, null when it holds no ground.
func unit(code: String) -> Holder:
	return __by_code.get(code)


## A unit that moved, settled or halted: its place and whether it marches, from its row.
func moved(code: String, entry: Regiment) -> void:
	var u := unit(code)
	if u == null or entry == null:
		return
	u.at = entry.at()
	u.marching = __marches(entry)


## Whether two of them are at war: their kingdoms are (the raider realm's
## standing units too, not only its hosts). False when either holds no ground.
func enemies(a: String, b: String) -> bool:
	var ua := unit(a)
	var ub := unit(b)
	return ua != null and ub != null and __feuds.at_war(ua.realm, ub.realm)


## The units but `code` standing in the box `lo`..`hi` widened by `margin`,
## without those of battle `free_of` and those named in `without`.
func near(code: String, lo: Vector2i, hi: Vector2i, margin: int, free_of := -1, without: Array = []) -> Array[Holder]:
	var out: Array[Holder] = []
	var x0 := lo.x - margin
	var y0 := lo.y - margin
	var x1 := hi.x + margin
	var y1 := hi.y + margin
	for u: Holder in units:
		var at := u.at
		if at.x < x0 or at.x > x1 or at.y < y0 or at.y > y1:
			continue
		if u.code != code and (free_of < 0 or u.battle_id != free_of) and not u.code in without:
			out.append(u)
	return out


static func __marches(entry: Regiment) -> bool:
	return entry != null and entry.order == ArmySystem.ORDER_MARCH


## The units in a live battle, code -> its id.
static func __battle_ids(state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for b: Battle in state.battles:
		for code: String in b.att.units + b.def.units:
			out[code] = b.id
	return out


## What a roster unit is, wherever it stands today, {units: code -> Holder at its pack place (a fleet has
## none), codes: the roster's, sorted, of_realm: realm -> its Units by code}, kept on the state
## (StateCache, bucket &"army_units") for the roster it was made from. A row is
## written when a regiment goes over to the other side of the war or takes recruits, so the key counts that.
static func __kept(repo: DataRepository, state: GameState, all: Dictionary) -> Dictionary:
	var kept := StateCache.of(state, &"army_units")
	var key := [StateRecord.revision_of(all), repo.get_instance_id(), int(repo.bal("army_clearance_on"))]
	if kept.get("key", []) == key and is_same(kept.get("all"), all):
		return kept
	var by_code: Dictionary = {}
	var of_realm: Dictionary[String, Array] = {}
	var codes: Array = all.keys()
	codes.sort()
	for code: String in codes:
		var reg: Unit = all[code]
		if reg.is_naval:
			continue
		var u := Holder.new()
		u.code = code
		u.realm = reg.kingdom_code
		u.at = MapCoords.pack_to_metres(repo, Units.position_of(repo, null, reg))
		u.radius = CampSlots.unit_radius(repo, reg)
		by_code[code] = u
		of_realm.get_or_add(u.realm, []).append(u)
	kept["key"] = key
	kept["all"] = all
	kept["units"] = by_code
	kept["codes"] = codes
	kept["of_realm"] = of_realm
	return kept
