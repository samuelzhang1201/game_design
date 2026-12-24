class_name ManorFocus
extends RefCounted
## The chief good a manor works at: which focuses its land allows, its
## default, a change of focus and its ramp, and the rent, defence and output
## that follow (docs/design/MANOR_SYSTEM.md).

# ---- focus: the chief good a manor works at ---------------

## Whether a manor touches the sea — what a fishery needs.
static func is_coastal(repo: DataRepository, cell_id: int) -> bool:
	var row: Dictionary = repo.cells.get(cell_id, {})
	for n: int in (row.get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
		if MapTerrain.is_sea(repo.cells.get(n, {})):
			return true
	return false

## Whether a focus may be worked on a manor: its biome is listed (or the
## row says any) and, for a coastal focus, the sea is next door.
static func focus_allowed(repo: DataRepository, cell_id: int, focus_code: String) -> bool:
	var row: Dictionary = repo.manor_focus.get(focus_code, {})
	if row.is_empty() or not MapManors.is_manor(repo, cell_id):
		return false
	if int(float(row.get("coast", 0))) > 0 and not is_coastal(repo, cell_id):
		return false
	var biomes := String(row.get("biomes", "")).strip_edges()
	if biomes == "any":
		return true
	var mine := str(int((repo.cells.get(cell_id, {}) as Dictionary).get("biome_id", -1)))
	return mine in biomes.split("|")

## The focuses a manor may work, in manor_focus.csv order — the choices
## its card offers. Geometry, cached per repo: worked out once for each kind of
## land (its biome, and whether the sea is next door), which is all focus_allowed asks of a manor.
static func focuses_for(repo: DataRepository, cell_id: int) -> Array:
	var c := MapManors.repo_cache(repo)
	if not c.has("focuses"):
		c["focuses"] = {}
		c["land_focuses"] = {}
	if not c["focuses"].has(cell_id):
		var out: Array = []
		if MapManors.is_manor(repo, cell_id):
			var land := _land(repo, cell_id)
			if not c["land_focuses"].has(land):
				for code: String in repo.manor_focus:
					if focus_allowed(repo, cell_id, code):
						out.append(code)
				c["land_focuses"][land] = out
			out = c["land_focuses"][land]
		c["focuses"][cell_id] = out
	return c["focuses"][cell_id]

## The kind of land a cell is, for its focuses: (biome id, 1 with the sea next door).
static func _land(repo: DataRepository, cell_id: int) -> Vector2i:
	return Vector2i(int((repo.cells.get(cell_id, {}) as Dictionary).get("biome_id", -1)),
		1 if is_coastal(repo, cell_id) else 0)

## What a manor works at when nobody has chosen (it
## follows the terrain): the first focus in file order whose default_on
## claims the cell — a biome id, `coast` for a sea neighbour, `high` for
## height at/above manor_focus_high_height, `peak` for
## manor_focus_peak_height — and that the land allows; else the first
## focus the land allows; "" for land that allows none. Cached per repo, and
## worked out once for each kind of land and class of height.
static func default_focus(repo: DataRepository, cell_id: int) -> String:
	var c := MapManors.repo_cache(repo)
	if not c.has("default_focus"):
		c["default_focus"] = {}
		c["land_default"] = {}
		c["claims"] = {}   # every token a default_on names
		for code: String in repo.manor_focus:
			for token: String in _claims(repo, code):
				c["claims"][token] = true
	if c["default_focus"].has(cell_id):
		return c["default_focus"][cell_id]
	var allowed := focuses_for(repo, cell_id)
	var pick := ""
	if not allowed.is_empty():
		var height := float((repo.cells.get(cell_id, {}) as Dictionary).get("height", 0.0))
		var peak: bool = c["claims"].has("peak") and height >= repo.bal("manor_focus_peak_height")
		var high: bool = c["claims"].has("high") and height >= repo.bal("manor_focus_high_height")
		var land := _land(repo, cell_id)
		var kind := Vector3i(land.x, land.y, (2 if peak else 0) + (1 if high else 0))
		if not c["land_default"].has(kind):
			c["land_default"][kind] = _claimed_focus(repo, allowed, str(land.x), land.y == 1, peak, high)
		pick = c["land_default"][kind]
	c["default_focus"][cell_id] = pick
	return pick

## What a focus claims by default: the tokens of its default_on.
static func _claims(repo: DataRepository, focus_code: String) -> PackedStringArray:
	var out := PackedStringArray()
	for token: String in String((repo.manor_focus[focus_code] as Dictionary).get("default_on", "")).split("|"):
		if not token.strip_edges().is_empty():
			out.append(token.strip_edges())
	return out

## Of the focuses `allowed` on a land, the one whose default_on claims it, else the first.
static func _claimed_focus(repo: DataRepository, allowed: Array, biome: String, coastal: bool, peak: bool, high: bool) -> String:
	var pick := String(allowed[0])
	# A claim on the coast outranks one on a peak, a peak the high ground,
	# and any of those a biome; ties go to file order.
	var best_rank := -1
	for code: String in repo.manor_focus:
		if not code in allowed:
			continue
		var rank := -1
		for t: String in _claims(repo, code):
			var r := -1
			match t:
				"coast":
					r = 3 if coastal else -1
				"peak":
					r = 2 if peak else -1
				"high":
					r = 1 if high else -1
				_:
					r = 0 if t == biome else -1
			rank = maxi(rank, r)
		if rank > best_rank:
			best_rank = rank
			pick = code
	return pick

## The focus a manor works at now: the one set, else the default.
static func focus_of(repo: DataRepository, state: GameState, cell_id: int) -> String:
	if state != null and state.manor_focus.has(str(cell_id)):
		return String((state.manor_focus[str(cell_id)] as Dictionary).get("focus", ""))
	return default_focus(repo, cell_id)

## How far a set focus has settled in, 0..1: a switch yields nothing on
## the tick it is made and everything transition_ticks later, linearly
## between. A default (never switched) focus is 1.
static func focus_ramp(repo: DataRepository, state: GameState, cell_id: int) -> float:
	if state == null or not state.manor_focus.has(str(cell_id)):
		return 1.0
	var entry: Dictionary = state.manor_focus[str(cell_id)]
	var row: Dictionary = repo.manor_focus.get(String(entry.get("focus", "")), {})
	var ticks := float(row.get("transition_ticks", 0))
	if ticks <= 0.0:
		return 1.0
	return clampf(float(state.tick - int(entry.get("since", state.tick))) / ticks, 0.0, 1.0)

## Set a manor's focus. Refuses an unknown manor or focus, one the land
## does not allow, the focus it already works, and an empty reason; logs
## into manor_log with a "focus" field.
static func set_focus(repo: DataRepository, state: GameState, cell_id: int, focus_code: String,
		reason: Variant) -> bool:
	if not focus_allowed(repo, cell_id, focus_code) or MapManors.no_reason(reason):
		return false
	if focus_of(repo, state, cell_id) == focus_code:
		return false
	state.manor_focus[str(cell_id)] = {"focus": focus_code, "since": state.tick}
	ChangeLog.add(state.manor_log, Change.Entry.of(state.tick, str(cell_id), MapManors.FOCUS, reason).between("", focus_code))
	return true

## The manor's month of tax, for the card: whole
## gold, the tariff of its town included, as ManorEconomy figures it. ONE
## manor — a table of them goes through RealmEconomy.tax_table, which reads
## a whole province's cached lines at a time.
static func rent_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	return float(ManorEconomy.line_of(repo, state, cell_id, state.tick)["tax"])

static func defence_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	return repo.bal("manor_defence_base") + ManorBuildings.building_bonus(repo, state, cell_id, "defence_bonus")

## Units of goods a working manor makes (MapEconomy.manors), 0 otherwise.
static func output_of(repo: DataRepository, cell_id: int) -> float:
	return float((MapEconomy.manors(repo).get(cell_id, {}) as Dictionary).get("total", 0.0))
