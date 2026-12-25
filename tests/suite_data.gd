extends RefCounted
## The suite's game data and campaigns, made once and handed out as copies.
##
## `DataRepository.load_all("res://data")` parses every table and the whole
## map pack (~200 ms) and `CampaignFactory.new_campaign` seeds the roster, the
## economy and the realm's wealth tiers (~2 s): too much for every test to
## pay in before_each.
##
## `repo()` parses once per run and gives every caller its OWN deep copy
## (~110 ms: 154 tables), so a test may change any table it likes without reaching another
## test. `campaign(repo, seed)` keys a pristine campaign by the repository's
## CONTENT (one recursive hash) and the seed, and keeps the last
## CAMPAIGN_CACHE_SIZE of them for the whole run: a campaign is built once
## (~2 s, most of it MilitaryBootstrap) and every later test of the same data
## and seed gets its own `GameState.copy()`, records and all (~40 ms), so a test that tuned its
## repository first gets a campaign of that repository, never the pristine one.
## Most builds are real variants (a test's own tuning or seed); the cache
## saves the ones several scripts share.

static var _pristine: DataRepository
## Each entry is one campaign state (~12 MB): 12 hold ~150 MB.
const CAMPAIGN_CACHE_SIZE := 12
static var _campaigns := {}   # key -> pristine GameState, least recently used first
static var _fields := {}   # a row's script -> its fields' names
static var _grids := {}   # water_open -> the pristine pack's MarchPath (null: none)


## A deep copy of the game's data, parsed once per run, with the battle
## stand-off off (with_standoff turns it on) and every raid host at its camp
## from the first day.
static func repo() -> DataRepository:
	var out := loaded()
	out.balance["battle_standoff_days"] = 0   # the stand-off is off unless a test asks: with_standoff
	for host: RaidHost in out.raid_hosts:   # every host stands at its camp from the first day: loaded() has the pack's camp days
		host.camp_day = 1
	return out


## A deep copy of the game's data as the game loads it, but for one value: nothing
## waits for what is left of a frame (frame_share_ms 0), so a test that steps one
## frame sees the day done; tests/ui/test_day_over_frames.gd spreads it. What a
## test file's session starts on (tests/session_test.gd).
static func loaded() -> DataRepository:
	if _pristine == null:
		_pristine = DataRepository.load_all("res://data")
	DataRepository.forget_derived()  # the last tests' copies' caches, else the run holds them all
	var out := _copy(_pristine)
	out.balance["frame_share_ms"] = 0.0
	_install_grids(out)
	return out


## A copy of `src` that counts the balance values read from it (`asked`), for a test that
## holds a reader to how much it reads: a time would depend on what else the machine runs.
static func counting(src: DataRepository) -> CountingRepository:
	var out := CountingRepository.new()
	_copy(src, out)
	_install_grids(out)
	return out


class CountingRepository extends DataRepository:
	var asked := 0

	func bal(key: String) -> float:
		asked += 1
		return super(key)


## The battle stand-off on:
## 1 day, lines 3000 m apart, the data's values. Returns `data`.
static func with_standoff(data: DataRepository) -> DataRepository:
	data.balance["battle_standoff_days"] = 1
	data.balance["battle_standoff_gap_m"] = 3000
	return data


## The pack's two march grids (land and water-open) are read and their A*
## built once per run, not once per test: forget_derived dropped them with the
## rest, and each test that asks a courier for a road would read the PNG and
## build the grid again (~200 ms). The grid is geometry only; the road graph
## on it (costs from road_speed, which a test may tune) is built per test.
static func _install_grids(data: DataRepository) -> void:
	for water_open in [false, true]:
		if not _grids.has(water_open):
			_grids[water_open] = MarchPath.load_pack(_pristine, water_open) \
				if int(_pristine.bal("army_march_grid_px")) > 0 else null
		if _grids[water_open] != null:
			MarchPath.use(data, _grids[water_open], water_open)


## Every ground at the base pace (data/army/army_ground_speed.csv all 1000), for
## a test of the march's own mechanics — readiness, weather, the even step —
## that must not depend on the road or the terrain the pack puts under it,
## nor bend round it (open_country); the ground's pace has its own tests
## (test_army_towns.gd). Returns `data`.
static func flat_ground(data: DataRepository) -> DataRepository:
	for k: String in data.army_ground_speed:
		data.army_ground_speed[k] = 1000
	return open_country(data)


## No ground a column must go round (army_march_grid_px 0: MarchPath has no
## grid): every march walks its straight
## line, for a test whose march must not bend round the pack's scarps and
## water (a short hop from the capital to a town across its bay). The detour
## has its own tests (test_march_path.gd). Returns `data`.
static func open_country(data: DataRepository) -> DataRepository:
	data.balance["army_march_grid_px"] = 0
	return data

## No clearance between units (army_clearance_on 0), for a test that stacks
## units on one point on purpose (a siege, a battle fixture) or walks a column
## through another's place. The clearance has its own tests
## (test_army_clearance.gd). Returns `data`.
static func no_clearance(data: DataRepository) -> DataRepository:
	data.balance["army_clearance_on"] = 0
	return data


## A new campaign of `data` on `seed_value`, exactly as
## CampaignFactory.new_campaign(data, seed_value) would make it (null too).
static func campaign(data: DataRepository, seed_value: int) -> GameState:
	var key := "%d:%d" % [content_hash(data), seed_value]
	var snapshot: GameState
	if _campaigns.has(key):
		snapshot = _campaigns[key]
		_campaigns.erase(key)   # re-inserted below: most recently used last
	else:
		snapshot = CampaignFactory.new_campaign(data, seed_value)
		if snapshot == null:
			return null   # invalid data: CampaignFactory.last_error says why, as the game reads it
		while _campaigns.size() >= CAMPAIGN_CACHE_SIZE:
			_campaigns.erase(_campaigns.keys()[0])
	_campaigns[key] = snapshot
	return own_records(snapshot.copy())


## `state` with every record its own: a test may write a cohort's field where the kernel would
## take a clone (StateRecord), and must not reach the state the copy was made of.
static func own_records(state: GameState) -> GameState:
	for field in GameState.RECORDS:
		var held: Variant = state.get(field)
		if held is Dictionary:
			for key: Variant in held:
				StateRecord.edit(held, key)
		elif held is Array:
			for i in (held as Array).size():
				StateRecord.edit_at(held, i)
		elif held != null:
			state.set(field, (held as StateRecord).to_write())
	return state


## `state` with every house regiment of the player's realm summoned and come
## today and under the king's orders (ECONOMY_SYSTEM.md §5.4; an order of his
## has reached them, so they no longer defend their house's land by themselves): for a
## test of an order's own rules that gives the order to a house's regiment,
## or of the day loop moving one by hand, which a house's men at home would
## leave for home (HouseLevies.defend_day).
## A plain campaign state only; a kernel's state takes it inside `fixture`.
## Returns `state`.
static func summoned(data: DataRepository, state: GameState) -> GameState:
	HouseLevies.ensure(data, state)
	var player := data.resolve_realm("player_realm")
	for code: String in state.regiments:
		if ArmySystem.realm_of(data, code, state) == player \
				and not HouseLevies.is_kings(data, state, code):
			var stored := Regiment.edit_of(state, code)
			stored.house_service.service = Regiment.Service.new(state.absolute_day())
			if not stored.holds("order_id"):
				stored.order_id = 0
	return state


## How many campaigns the cache holds (tests of the cache itself).
static func cached_campaign_count() -> int:
	return _campaigns.size()

static func clear_campaigns() -> void:
	_campaigns.clear()


## One hash over every table the repository holds. Memos (`*_cache`, such as
## WorldLedger's schema_cache) are left out: they fill as a test reads, so the
## same data would hash differently after each test's first reads and never hit.
static func content_hash(data: DataRepository) -> int:
	var h := 0
	for p: Dictionary in data.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not String(p["name"]).ends_with("_cache"):
			var held: Variant = data.get(p["name"])
			h = hash([h, p["name"], __cells(held) if __holds_objects(held) else held])
	return h


## A table of row objects (Burg, ActionSignature, …), by its type.
static func __holds_objects(held: Variant) -> bool:
	return (held is Dictionary and (held as Dictionary).get_typed_value_script() != null) \
		or (held is Array and (held as Array).get_typed_script() != null)


## Every value of every row of a table of objects, in order: what two equal tables have in common.
static func __cells(table: Variant) -> Array:
	var out := []
	for key: Variant in (table if table is Dictionary else range(table.size())):
		out.append(key)
		__add_cells(table[key], out)
	return out


static func __add_cells(row: Object, out: Array) -> void:
	for field in __fields_of(row):
		var held: Variant = row.get(field)
		if held is Object:
			__add_cells(held, out)
		else:
			out.append(held)


## A row of the caller's own, with whatever it holds.
static func __own_row(row: Object) -> Object:
	var out: Object = (row.get_script() as GDScript).new()
	for field in __fields_of(row):
		var held: Variant = row.get(field)
		if held is Object:
			held = __own_row(held)
		elif __holds_objects(held):
			held = __own_rows(held)
		elif held is Dictionary or held is Array:
			held = held.duplicate(true)
		out.set(field, held)
	return out


## A table or a list of rows with rows of its own.
static func __own_rows(rows: Variant) -> Variant:
	var out: Variant = rows.duplicate()
	for key: Variant in (out if out is Dictionary else range(out.size())):
		out[key] = __own_row(out[key])
	return out


static func __fields_of(row: Object) -> Array:
	var script: Script = row.get_script()
	if not _fields.has(script):
		_fields[script] = row.get_property_list().filter(func(p: Dictionary) -> bool:
			return p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE).map(func(p: Dictionary) -> String: return p["name"])
	return _fields[script]


## `row` with the fields a test names, for a pack made by hand:
## `SuiteData.filled(Burg.new(), {"code": "a", "at": Vector2(2, 3)})`.
static func filled(row: Object, fields: Dictionary) -> Variant:
	for field: String in fields:
		var held: Variant = row.get(field)
		if held is Array or held is Dictionary:
			held.assign(fields[field])   # a typed one takes no untyped one in its place
		else:
			row.set(field, fields[field])
	return row


## Every round ends in `tier` of the table, whatever its eff.
static func only_tier(repo: DataRepository, tier: String) -> void:
	for row in repo.battle_outcomes:
		if row.tier == tier:
			row.eff_min = 0
			row.eff_max = 1000
			repo.battle_outcomes.assign([row])
			return
	push_error("no tier %s in battle_outcomes.csv" % tier)


static func _copy(src: DataRepository, out := DataRepository.new()) -> DataRepository:
	var names: Array[String] = []
	for p: Dictionary in src.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
			names.append(p["name"])
	for name in names:
		if name.ends_with("_cache"):
			continue   # memos start empty in every copy
		var v: Variant = src.get(name)
		if name == "provinces_by_id":
			continue   # the copy finds its own provinces again
		if __holds_objects(v):
			out.set(name, __own_rows(v))
		elif v is Dictionary or v is Array:
			out.set(name, v.duplicate(true))
		else:
			out.set(name, v)
	# The named tables (repo.routes, repo.markers, …) ARE world_tables' rows
	# in a loaded repository, one object under two names; copied one by one
	# they would come apart, and a test editing repo.routes would not reach
	# world_table("geography", "routes") as it does in the game.
	for domain: String in src.world_tables:
		for area: String in src.world_tables[domain]:
			var table: Variant = src.world_tables[domain][area]
			for name in names:
				if name != "world_tables" and is_same(src.get(name), table):
					out.set(name, out.world_tables[domain][area])
	return out
