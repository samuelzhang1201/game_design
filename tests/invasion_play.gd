extends RefCounted
## The invasion played on the real day loop, for the tests that drive it
## (test_enemy_invasion, test_siege, test_invasion_end_to_end): a campaign
## opened as GameRoot opens it, a day played as the kernel's advance_day plays it, the
## pack's hosts and the player's regiments looked up by role and size, and
## the save's no-float walk. Nothing here names a map pack.

const SuiteData := preload("res://tests/suite_data.gd")


## A campaign of `repo` on `seed_value` after its opening tick (GameRoot's):
## tick 1, day 1.
static func opened(repo: DataRepository, engine: TickEngine, seed_value: int = 11) -> GameState:
	var s := SuiteData.campaign(repo, seed_value)
	engine.advance(s)
	return s


## The same with every house's regiments serving the king (SuiteData.summoned),
## so each stands where the test puts it: for a run of one host against one
## garrison. Free ones would march on the host or go home (HouseLevies.defend_day).
static func opened_summoned(repo: DataRepository, engine: TickEngine, seed_value: int = 11) -> GameState:
	return SuiteData.summoned(repo, opened(repo, engine, seed_value))


## The raid hosts of a campaign that opens on the invasion, as [host_code,
## regiments, appear_day]: whole regiments of every arm,
## over the border in the first month. A test that fights the hosts sets these
## (open_on_invasion), so the pack's calendar and the size of its foray are free
## to change; a test of the pack's own waves reads the pack's rows.
const OPENING_HOSTS := [
	["raid_main", ["corwyn_8th_blandbury_regiment", "corwyn_3rd_horstony_regiment", "corwyn_5th_cocking_regiment"], 15],
	["raid_raiders", ["corwyn_10th_lympsdon_regiment", "corwyn_4th_oshamia_regiment"], 15],
	["raid_reserve", ["corwyn_1st_witham_regiment", "corwyn_7th_chister_regiment"], 18],
]


## Sets `repo`'s raid hosts to OPENING_HOSTS, at their camps from the first day, before a campaign is made of it,
## and lets every host take towns and manors and stay as long as it likes.
## Returns `repo`.
static func open_on_invasion(repo: DataRepository) -> DataRepository:
	for row: RaidHost in repo.raid_hosts:
		for h: Array in OPENING_HOSTS:
			if row.host_code == h[0]:
				row.regiments.assign(h[1])
				row.camp_day = 1
				row.appear_day = h[2]
	for role: String in repo.ai_doctrines:
		repo.ai_doctrines[role].target_kinds = [HostMind.KIND_TOWN, HostMind.KIND_MANOR]
		repo.ai_doctrines[role].leave_after_days = 0
	return repo


## The day's battle events of a storm that took `town`: its defenders have broken and leave, and
## its besiegers kept the field. The sieges' day run on them takes the town.
static func storm_won(repo: DataRepository, s: GameState, town: String) -> Array:
	var guards := ArmyGround.defenders_of(repo, s, town)
	for code: String in guards:
		Regiment.edit_of(s, code).tie.battle_retreat = true
	return [{"kind": "end", "town": town, "winner": "att", "att": SiegeGround.stationed(repo, s, Siege.of_town(s, town)),
		"def": guards, "left": []}]


## Every host waits `days` days of siege before its first storm, and between two.
static func storm_rest(repo: DataRepository, days: int) -> void:
	for role: String in repo.ai_doctrines:
		repo.ai_doctrines[role].storm_rest_days = days


## One day, exactly as the kernel's advance_day plays it: the thirtieth is the tick.
## Unattended (`acknowledge_encounters`), each decision is answered by unattended_choice.
static func day(engine: TickEngine, s: GameState, acknowledge_encounters := false) -> TickEngine.Day:
	var out := engine.resolve_day(s)
	while out.status == "blocked" and acknowledge_encounters:
		var decision := out.decision
		var choice := unattended_choice(engine.data, s, decision)
		if choice == "":
			break
		var answer := engine.resolve_decision(s, String(decision["token"]), choice)
		if answer.status != "accepted":
			push_error("Play.day: %s answered %s: %s %s" % [decision["kind"], choice, answer.status, answer.error])
			break
		out = engine.resolve_day(s)
	return out


## The answer a run with nobody giving orders gives `decision` (the day's pending one):
## a face-off goes on, a parley is answered as the crown's commander would answer it
## (BattleParley.commander_choice), each unit fights as its commander picks; "" for any other kind, which the caller answers.
## The tools that play unattended (sim_invasion, chapter0_numbers, battle_stage, the
## map bench) answer through it too.
static func unattended_choice(repo: DataRepository, s: GameState, decision: Dictionary) -> String:
	match String(decision.get("kind", "")):
		"encounter":
			return "continue"
		BattleParley.KIND:
			return BattleParley.commander_choice(repo, s, Battle.by_id(s, int(decision["battle_id"])), decision)
		BattleTacticChoice.KIND:
			return BattleTacticChoice.AS_PICKED
	return ""


## The caller explicitly chooses whether these unattended trials acknowledge encounters.
static func play_through(engine: TickEngine, s: GameState, last: int, acknowledge_encounters := false) -> void:
	while s.absolute_day() <= last:
		if day(engine, s, acknowledge_encounters).status == "blocked":
			return


## The first raid host of `role` in the pack's table; "" for none.
static func host(repo: DataRepository, role: String) -> String:
	for h: RaidHost in repo.raid_hosts:
		if h.role == role:
			return h.host_code
	return ""


## The earliest appear_day among the pack's hosts; -1 for none.
static func first_appear(repo: DataRepository) -> int:
	var first := -1
	for h: RaidHost in repo.raid_hosts:
		var d := h.appear_day
		first = d if first < 0 else mini(first, d)
	return first


## The letters of `kind` filed so far.
static func letters(s: GameState, kind: String) -> Array:
	return s.missives.filter(func(m: Missive) -> bool: return m.kind == kind)


## The actual campaign's commandable land units of at least
## `min_heads` men, in code order.
static func land_regiments(repo: DataRepository, min_heads: int = 1) -> Array:
	var out: Array = []
	var state := SuiteData.campaign(repo, 42)
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if not r.is_naval and MilitaryRoster.living(state, r.regiment_code) >= min_heads \
				and MilitaryCommanders.eligible_for_unit(repo, state, r.regiment_code, UnitRoster.commander_of(state, r.regiment_code)):
			out.append(r.regiment_code)
	out.sort()
	return out


## `codes` by pack headcount, the smallest first (`smallest`) else the
## largest first; code order on ties.
static func by_size(repo: DataRepository, codes: Array, smallest: bool) -> Array:
	var out := codes.duplicate()
	var state := SuiteData.campaign(repo, 42)
	out.sort_custom(func(a: String, b: String) -> bool:
		var ha := MilitaryRoster.living(state, a)
		var hb := MilitaryRoster.living(state, b)
		return (ha < hb if smallest else ha > hb) or (ha == hb and a < b))
	return out


## The units of the player's `n` smallest (`smallest`) or largest pack
## regiments — by the men of their units (ArmySplit: a regiment's units share
## its `parent_code`), code order on ties — in code order. The pick of
## tools/balance/sim_invasion.gd's defences, but for the opening militia regiments
## (data/army/game_arm_starts.csv), which are left out: these scenarios were
## built on a line regiment as the weakest garrison, and a militia one a
## quarter its size gives way before the assault they check.
static func regiment_units(repo: DataRepository, smallest: bool, n: int) -> Array:
	var men: Dictionary = {}
	var units: Dictionary = {}
	var state := SuiteData.campaign(repo, 42)
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		var parent := r.parent_code
		if parent == "" or r.is_naval or Units.arm_of(repo, r) == "militia":
			continue
		men[parent] = int(men.get(parent, 0)) + MilitaryRoster.living(state, r.regiment_code)
		if not units.has(parent):
			units[parent] = []
		(units[parent] as Array).append(r.regiment_code)
	var parents := men.keys()
	parents.sort_custom(func(a: String, b: String) -> bool:
		var ha := int(men[a])
		var hb := int(men[b])
		return (ha < hb if smallest else ha > hb) or (ha == hb and a < b))
	var out: Array = []
	for parent: String in parents.slice(0, n):
		out.append_array(units[parent])
	out.sort()
	return out


## Sends a unit of the player's to `at` (whole metres) as if its march had
## been carried out, through the kernel: ordered there (ArmyRoute.set_march_m:
## it leaves its camp and seat), standing on the point, then halted
## (set_garrison), so it settles as an arrival does (ArmyGround.settle: an
## empty seat of a town there, else a camp slot round it).
static func arrive(repo: DataRepository, s: GameState, code: String, at: Vector2i) -> void:
	ArmyRoute.set_march_m(repo, s, code, at)
	var e := Regiment.edit_of(s, code)
	e.x_m = at.x
	e.y_m = at.y
	ArmyRoute.set_garrison(repo, s, code)


## Takes the player's whole land army out of a test's way: every land unit
## leaves its seat and camp and stands by at the realm's town farthest from
## `away_from` (whole metres), so no camp round the test's ground joins its
## battles or garrisons its town; a test brings up the units it wants.
static func park_army(repo: DataRepository, s: GameState, away_from: Vector2i) -> void:
	var far := ""
	var far_d := -1.0
	for t: String in TownStores.realm_towns(repo, s):
		var d := Vector2(town_m(repo, t)).distance_to(Vector2(away_from))
		if d > far_d or (d == far_d and t < far):
			far = t
			far_d = d
	var at := town_m(repo, far)
	for c: String in s.regiments:
		if not Units.is_naval(repo, c, s):
			place(repo, s, c, at, ArmySystem.ORDER_STANDBY)


## A town's point in whole metres.
static func town_m(repo: DataRepository, town: String) -> Vector2i:
	return MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)


## Sets unit `code` `by` metres from where it stands, its orders and its road untouched.
static func shift(s: GameState, code: String, by: Vector2i) -> void:
	var entry := Regiment.edit_of(s, code)
	entry.x_m = entry.x_m + by.x
	entry.y_m = entry.y_m + by.y


## Stands a unit (the player's or a foe) at `at` under `order`, as an order
## already carried out. A unit of the player's leaves its camp and any seat it
## held (state.town_seat); under a garrison order within the reach of a town
## the crown holds whose seat is empty, it takes the seat (ArmyGround: one
## unit per town holds it), as an arrival there does.
static func place(repo: DataRepository, s: GameState, code: String, at: Vector2i, order: String) -> void:
	var e := Regiment.edit_of(s, code)
	if e == null:
		return
	e.x_m = at.x
	e.y_m = at.y
	e.dest_x_m = at.x
	e.dest_y_m = at.y
	e.order = order
	if Units.is_foe(s, code) or not s.regiments.has(code):
		return
	e.camp_town = ""
	for t: Variant in s.town_seat.keys():
		if String(s.town_seat[t]) == code:
			s.town_seat.erase(t)
	if order != ArmySystem.ORDER_GARRISON:
		return
	var town := ArmyTerrain.town_at(repo, MapCoords.metres_to_pack(repo, at))
	var k := Units.realm_of(repo, code, s)
	if town != "" and ArmySeats.holds(repo, s, k, town) and ArmySeats.seat_of(repo, s, town) == "":
		s.town_seat[town] = code
		e.camp_town = town


## Every float under `v`, by path (the save holds none in the war's state).
static func floats_in(v: Variant, path: String, out: Array) -> void:
	if typeof(v) == TYPE_FLOAT:
		out.append(path)
	elif v is Dictionary:
		for k: Variant in v:
			floats_in(v[k], path + "/" + str(k), out)
	elif v is Array:
		for i in (v as Array).size():
			floats_in(v[i], path + "[%d]" % i, out)
