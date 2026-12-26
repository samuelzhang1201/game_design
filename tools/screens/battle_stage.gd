extends RefCounted
## A real battle staged through the kernel for a shot or a bench (no fake panel,
## no hand-written result): one hostile column put within contact range of an
## own unit, then the game day entry point. With `arm` (a code suffix, e.g.
## foot) it is a FIELD battle of that arm: the first own unit of it with open
## dry ground off its camp leaves it for there, the first such foe 1 km beyond.
## "Off its camp" is 3 km plus two for every km of `battle_standoff_gap_m`, so the
## unit's stand-off line (it falls back on it) stands clear of its camp's town. Shared by tools/screens/snapshot_screen.gd (--battle-case / --battle-arm) and
## tools/map3d/bench.gd (--battle-arm). Returns the own unit's code ("" none).
## `foe_arm` (default `arm`) picks the foe by its own code suffix: an arm the
## realms do not field (the axemen) fights the foe's foot.
## stage_militia is the siege that raises a town militia (--battle-case militia).
## Each helper runs on the `session` it is given (the tool's own, or a test's).

const Play := preload("res://tests/invasion_play.gd")
const CrownSiege := preload("res://tests/crown_siege.gd")


## Answers the decision the day waits on, if any, as a run with nobody giving orders
## would (Play.unattended_choice: a face-off goes on, a parley is the commander's).
static func answer_pending(session: Session) -> void:
	var pending: Dictionary = session.kernel.query(&"pending_decision")
	var choice := Play.unattended_choice(session.kernel.data, session.kernel.state, pending) if not pending.is_empty() else ""
	if choice != "":
		session.run(&"resolve_battle_decision", [String(pending["token"]), choice])


## Raises a unit of `arm` through the recruitment panel's own order (ARMY_RECRUIT)
## at the crown's first town, from its rural folk, and plays the days until it
## stands. Its code ends in `_<suffix>` so `stage` finds it. Returns it ("" none).
static func raise(session: Session, arm: String, suffix: String) -> String:
	var realm := session.kernel.data.resolve_realm("player_realm")
	var towns := session.kernel.data.burgs.keys().filter(func(t: String) -> bool:
		return session.kernel.data.burgs[t].kingdom_code == realm and ArmySeats.holds(session.kernel.data, session.kernel.state, realm, t))
	towns.sort()
	var officers := RecruitmentSystem.available_commanders(session.kernel.data, session.kernel.state, arm)
	if towns.is_empty() or officers.is_empty():
		push_error("raise %s: no held town or no commander" % arm)
		return ""
	var request := {"request_id": "raise_" + suffix, "mode": "new", "arm": arm, "total": 600,
		"source_province": session.kernel.data.burgs[towns[0]].province_code, "source_population_field": "rural_population",
		"assembly_town": towns[0], "noble_permille": 0, "commander_id": officers[0]}
	var done: OrderOutcome = session.run(&"try_execute", [ActionRequest.make("ARMY_RECRUIT", request)])
	if not done.ok:
		push_error("raise %s: %s" % [arm, done.error])
		return ""
	var code := "recruited:raise_" + suffix
	for day: int in 10:
		if MilitaryRoster.fit(session.kernel.state, code) > 0:
			break
		session.run(&"advance_day")
	print("raised %s: %s (%d fit)" % [arm, code, MilitaryRoster.fit(session.kernel.state, code)])
	return code


## Stands every host of the pack at its camp today, whatever its camp_day, so a stage has every arm to fight.
static func __all_hosts(session: Session) -> void:
	session.fixture(func(st: GameState) -> void:
		for host in session.kernel.data.raid_hosts:
			if not st.ai_hosts.has(host.host_code):
				EnemyAi.spawn(session.kernel.data, st, host))


## `skip` passes over that many usable spots (--battle-skip N: other ground for a review shot).
## `apart_km` (with `arm`; --battle-apart KM) puts the foe that far off instead of 1 km, and the unit
## marches toward him: no day is run, so a shot shows how the two come in sight of each other.
static func stage(session: Session, arm: String, foe_arm := "", skip := 0, apart_km := 1) -> String:
	if foe_arm == "":
		foe_arm = arm
	var ours: Array = []
	for code: String in session.kernel.state.regiments:
		if not ArmyRoute.is_naval(session.kernel.data, session.kernel.state, code) and (arm == "" or code.ends_with("_" + arm)):
			ours.append(code)
	ours.sort()
	__all_hosts(session)
	var foes := session.kernel.state.foes.keys().filter(func(c: String) -> bool: return foe_arm == "" or c.ends_with("_" + foe_arm))
	foes.sort()
	if apart_km > 1:  # the strongest of each: neither commander turns away from the other
		for codes: Array in [ours, foes]:
			codes.sort_custom(func(a: String, b: String) -> bool:
				return ArmySystem.fit_count(session.kernel.data, session.kernel.state, a) > ArmySystem.fit_count(session.kernel.data, session.kernel.state, b))
	if ours.is_empty() or foes.is_empty():
		push_error("battle encounter showcase needs two real armies")
		return ""
	var off := Vector2i(1000, 0)
	var ground := Vector2i.ZERO
	var found := false
	if arm != "":  # a field battle: the unit leaves its camp for open dry ground, the foe 1 km beyond
		var grid := MarchPath.of_pack(session.kernel.data)
		@warning_ignore("integer_division")
		var off_km := 3 + int(session.kernel.data.bal("battle_standoff_gap_m")) / 500
		for code: String in ours:
			var at: Vector2i = session.kernel.state.regiments[code].at()
			for way: Vector2i in [Vector2i(1000, 0), Vector2i(-1000, 0), Vector2i(0, 1000), Vector2i(0, -1000)]:
				var spot := at + way * off_km
				var d := way * apart_km
				if found or not grid.clear(spot, spot + d) or grid.is_water(grid.cell_of(spot)) \
						or grid.is_water(grid.cell_of(spot + d)) \
						or ArmyTerrain.town_at(session.kernel.data, MapCoords.metres_to_pack(session.kernel.data, spot)) != "" \
						or session.kernel.state.regiments.keys().any(func(o: String) -> bool: return o != code \
							and not ArmyRoute.is_naval(session.kernel.data, session.kernel.state, o) and Vector2(spot + d).distance_to(
							Vector2(session.kernel.state.regiments[o].at())) < 6000.0) \
						or not _fits(session, spot, spot + d):
					continue  # no other unit of ours in the battle's reach, and room for both lines
				skip -= 1
				if skip >= 0:
					continue
				ground = spot
				ours = [code]
				off = d
				found = true
	# the staging is a kernel write like any other (KERNEL_INTERFACE.md §1)
	var unit := String(ours[0])
	var foe_code := String(foes[0])
	session.fixture(func(st: GameState) -> void:
		if found:
			ArmyGround.leave(session.kernel.data, st, unit)
			var placed := Regiment.edit_of(st, unit)
			placed.x_m = ground.x
			placed.dest_x_m = ground.x
			placed.y_m = ground.y
			placed.dest_y_m = ground.y
		var mine: Regiment = st.regiments[unit]
		var theirs := Regiment.edit_of(st, foe_code)
		theirs.x_m = mine.x_m + off.x
		theirs.y_m = mine.y_m + off.y
		theirs.dest_x_m = theirs.x_m
		theirs.dest_y_m = theirs.y_m
		theirs.order = ArmySystem.ORDER_STANDBY
		if apart_km > 1:
			ArmyRoute.set_march_m(session.kernel.data, st, unit, theirs.at()))
	if apart_km <= 1:
		session.run(&"advance_day")
	print("battle staged: %s vs %s" % [ours[0], foes[0]])
	return String(ours[0])


## A LATE reinforcement for each side of `own`'s battle: the nearest
## land unit of each allegiance not in a battle (`arm` suffix first) stood ABREAST of its side's
## first unit, one cell to the side (BattleCells.pitch_m), on the first side whose
## ground is open, at a stand. The kernel's contact scan joins it on the next day: it lies within
## `battle_contact_km` of a friend who stands in the line. Returns the codes placed.
static func reinforce(session: Session, own: String, arm: String) -> Array:
	var battle := Battle.of(session.kernel.state, own)
	if battle == null:
		push_error("reinforce: %s is in no battle" % own)
		return []
	var grid := MarchPath.of_pack(session.kernel.data)
	var placed: Array = []
	var where := func(c: String) -> Vector2:
		return Vector2(Units.record(session.kernel.state, c).at())
	for side: String in ["att", "def"]:
		var mine := String(battle.side(side).units[0])
		var at: Vector2 = where.call(mine)
		var them: Vector2 = where.call(String(battle.side("def" if side == "att" else "att").units[0]))
		var hostile := Units.is_foe(session.kernel.state, mine)
		var pool: Array = (session.kernel.state.foes if hostile else session.kernel.state.regiments).keys().filter(func(c: String) -> bool:
			return Battle.of(session.kernel.state, c) == null and not ArmyRoute.is_naval(session.kernel.data, session.kernel.state, c))
		pool.sort_custom(func(p: String, q: String) -> bool:
			var pa := p.ends_with("_" + arm)
			var qa := q.ends_with("_" + arm)
			if pa != qa:
				return pa
			var dp := at.distance_to(where.call(p))
			var dq := at.distance_to(where.call(q))
			return dp < dq if dp != dq else p < q)
		if pool.is_empty():
			push_error("reinforce: no free unit for %s" % side)
			continue
		var code := String(pool[0])
		var step := (them - at).normalized().orthogonal() * BattleCells.pitch_m(session.kernel.data)
		var spot := Vector2i((at + step).round())
		if grid.is_water(grid.cell_of(spot)):
			spot = Vector2i((at - step).round())
		session.fixture(func(st: GameState) -> void:
			if not hostile:
				ArmyGround.leave(session.kernel.data, st, code)
			var e := Regiment.edit_of(st, code)
			e.x_m = spot.x
			e.dest_x_m = spot.x
			e.y_m = spot.y
			e.dest_y_m = spot.y
			e.order = ArmySystem.ORDER_STANDBY)
		placed.append(code)
	print("reinforcements placed (day %d): %s" % [session.kernel.state.absolute_day(), placed])
	return placed


## Whether a battle between a unit at `at` and a foe at `foe_at` has open ground for its middle
## file on both lines, so a spot by the shore is passed over.
static func _fits(session: Session, at: Vector2i, foe_at: Vector2i) -> bool:
	var repo: DataRepository = session.kernel.data
	var gap := int(repo.bal("battle_standoff_gap_m"))
	var ground := BattleCells.ground(repo, foe_at, at, gap)
	var grid := MarchPath.of_pack(repo)
	return Battle.SIDES.all(func(side: String) -> bool:
		var spot := BattleCells.centre(repo, ground["place"], MapCoords.facing_vector(int(ground["axis_deg"])), side,
			BattleCells.FRONT, BattleCells.FILES[0], gap)
		return grid.clear(spot, spot) and not grid.is_water(grid.cell_of(spot)))


## A crown town with no defenders invested by the main raid host, so it raises
## its militia (SiegeOpening.ensure_for -> TownMilitia.raise): the host's columns
## stood at the first such town (code order, never the capital) and its mind
## set on the siege. With `fight` the days then run through the game's day
## entry point (each encounter notice acknowledged through the session) until the
## siege's assault is fought and the militia stands in its battle. Returns the
## militia's code ("" none).
static func stage_militia(session: Session, fight := false) -> String:
	__all_hosts(session)
	var repo: DataRepository = session.kernel.data
	var s: GameState = session.kernel.state
	var main := ""
	for h in repo.raid_hosts:
		if main == "" and h.role == "main":
			main = h.host_code
	var towns: Array = repo.burgs.keys()
	towns.sort()
	for town: String in towns:
		if MapOwnership.town_holder(repo, s, town) != repo.resolve_realm("player_realm") \
				or ArmySeats.seat_of(repo, s, town) != "" or repo.burgs[town].is_capital \
				or not ArmyGround.defenders_of(repo, s, town).is_empty() or not s.ai_hosts.has(main):
			continue
		var at := MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)
		var militia: Array = session.fixture(func(st: GameState) -> Variant:
			for c: String in HostMind.regiments_of(st, main):
				var e := Regiment.edit_of(st, c)
				e.x_m = at.x
				e.dest_x_m = at.x
				e.y_m = at.y
				e.dest_y_m = at.y
				e.order = ArmySystem.ORDER_GARRISON
			var mind := HostMind.edit_of(st, main)
			mind.enter(HostMind.MODE_SIEGE, true)
			mind.aim(HostMind.KIND_TOWN, town)
			var siege := SiegeOpening.ensure_for(repo, st, main)
			return siege.militia if siege != null else [])
		print("militia staged at %s: %s" % [town, militia])
		if militia.is_empty():
			return ""
		var code := String(militia[0])
		for _day in (repo.ai_doctrines["main"].storm_rest_days + 3 if fight else 0):
			if Battle.of(s, code) != null:
				break
			session.run(&"advance_day")
			answer_pending(session)
		if fight:
			var fought := Battle.of(s, code)
			print("militia battle on day %d: %s" % [s.absolute_day(), fought.id if fought != null else "none"])
		return code
	push_error("militia showcase: no empty crown town")
	return ""


## The king's own siege (tests/crown_siege.gd) put into the session: two of his regiments near a walled
## enemy town he has a report of, or, `laid`, lying before it for some days with the men divided.
## Returns the siege; its unit `near` is the one to look at.
static func stage_crown_siege(session: Session, laid: bool) -> CrownSiege:
	var siege := CrownSiege.new("walls", session.kernel.data)
	var data := session.kernel.data
	if laid:
		siege.besiege([siege.near, siege.far])
		siege.until_open()
		var id := Siege.of_town(siege.state, siege.town)
		for _day: int in 6:
			if SiegeGround.stationed(data, siege.state, id).size() < 2:
				siege.day()
		@warning_ignore("integer_division")  # whole men
		var tenth := SiegeTactics.pool(data, siege.state, id) / 10
		var why := siege.give(ActionRequest.make("SIEGE_PLAN", {"town": siege.town,
			"alloc": {"blockade": tenth * 6, "ladders": tenth * 2, "engines": tenth}}))
		if not Msg.is_ok(why):
			push_error("crown siege: the plan is refused: %s" % why)
		for _day: int in 3:
			siege.day()
	else:
		# on the town's own sheet of the WAR ROOM, so that one arrow reaches from the one to the other
		var town_px: Vector2 = data.burgs[siege.town].at
		var sheet: Rect2 = WarSheets.series(data)[WarSheets.sheet_of(data, town_px)]["rect"]
		Play.place(data, siege.state, siege.near, Play.town_m(data, siege.town) \
			+ Vector2i((sheet.get_center() - town_px).normalized() * 26000.0), ArmySystem.ORDER_GARRISON)
	session.run(&"adopt_state", [siege.state])
	print("crown siege: town %s at %s, near %s at %s" % [siege.town, data.burgs[siege.town].at, siege.near,
		Units.position_of(data, session.kernel.state, Units.row(data, siege.near, session.kernel.state))])
	return siege
