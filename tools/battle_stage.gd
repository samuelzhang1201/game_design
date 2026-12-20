extends RefCounted
## A real battle staged through the kernel for a shot or a bench (no fake panel,
## no hand-written result): one hostile column put within contact range of an
## own unit, then the game day entry point. With `arm` (a code suffix, e.g.
## foot) it is a FIELD battle of that arm: the first own unit of it with open
## dry ground off its camp leaves it for there, the first such foe 1 km beyond.
## "Off its camp" is 3 km plus two for every km of `battle_standoff_gap_m`, so the
## unit's stand-off line (it falls back on it) stands clear of its camp's town. Shared by tools/snapshot_screen.gd (--battle-case / --battle-arm) and
## tools/map3d/bench.gd (--battle-arm). Returns the own unit's code ("" none).
## `foe_arm` (default `arm`) picks the foe by its own code suffix: an arm the
## realms do not field (the axemen) fights the foe's foot.
## stage_militia is the siege that raises a town militia (--battle-case militia).
## Each helper runs on the `session` it is given (the tool's own, or a test's).

const Play := preload("res://tests/invasion_play.gd")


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
		return String(session.kernel.data.burgs[t]["kingdom_code"]) == realm and ArmyGround.holds(session.kernel.data, session.kernel.state, realm, t))
	towns.sort()
	var officers := RecruitmentSystem.available_commanders(session.kernel.data, session.kernel.state, arm)
	if towns.is_empty() or officers.is_empty():
		push_error("raise %s: no held town or no commander" % arm)
		return ""
	var request := {"request_id": "raise_" + suffix, "mode": "new", "arm": arm, "total": 600,
		"source_province": String(session.kernel.data.burgs[towns[0]]["province_code"]), "source_population_field": "rural_population",
		"assembly_town": towns[0], "noble_permille": 0, "commander_id": officers[0]}
	var done: Dictionary = session.run(&"try_execute", [ActionRequest.make("ARMY_RECRUIT", request)])
	if not bool(done.get("ok", false)):
		push_error("raise %s: %s" % [arm, done.get("error", done)])
		return ""
	var code := "recruited:raise_" + suffix
	for day: int in 10:
		if MilitaryRoster.fit(session.kernel.state, code) > 0:
			break
		session.run(&"advance_day")
	print("raised %s: %s (%d fit)" % [arm, code, MilitaryRoster.fit(session.kernel.state, code)])
	return code


## `skip` passes over that many usable spots (--battle-skip N: other ground for a review shot).
static func stage(session: Session, arm: String, foe_arm := "", skip := 0) -> String:
	if foe_arm == "":
		foe_arm = arm
	var ours: Array = []
	for code: String in session.kernel.state.regiments:
		if not ArmyRoute.is_naval(session.kernel.data, session.kernel.state, code) and (arm == "" or code.ends_with("_" + arm)):
			ours.append(code)
	ours.sort()
	var foes := session.kernel.state.foes.keys().filter(func(c: String) -> bool: return foe_arm == "" or c.ends_with("_" + foe_arm))
	foes.sort()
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
			var at := Vector2i(int(session.kernel.state.regiments[code]["x_m"]), int(session.kernel.state.regiments[code]["y_m"]))
			for d: Vector2i in [Vector2i(1000, 0), Vector2i(-1000, 0), Vector2i(0, 1000), Vector2i(0, -1000)]:
				var spot := at + d * off_km
				if found or not grid.clear(spot, spot + d) or grid.is_water(grid.cell_of(spot)) \
						or grid.is_water(grid.cell_of(spot + d)) \
						or ArmyTerrain.town_at(session.kernel.data, ArmyRoute.metres_to_pack(session.kernel.data, spot)) != "" \
						or session.kernel.state.regiments.keys().any(func(o: String) -> bool: return o != code \
							and not ArmyRoute.is_naval(session.kernel.data, session.kernel.state, o) and Vector2(spot + d).distance_to(
							Vector2(int(session.kernel.state.regiments[o]["x_m"]), int(session.kernel.state.regiments[o]["y_m"]))) < 6000.0) \
						or not _fits(session, code, spot, String(foes[0]), spot + d):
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
		var mine: Dictionary = st.regiments[unit]
		if found:
			ArmyGround.leave(session.kernel.data, st, unit)
			mine = st.regiments[unit]
			for k: String in ["x_m", "dest_x_m"]:
				mine[k] = ground.x
			for k: String in ["y_m", "dest_y_m"]:
				mine[k] = ground.y
		var theirs: Dictionary = st.foes[foe_code]
		theirs["x_m"] = int(mine["x_m"]) + off.x
		theirs["y_m"] = int(mine["y_m"]) + off.y
		theirs["dest_x_m"] = theirs["x_m"]
		theirs["dest_y_m"] = theirs["y_m"]
		theirs["order"] = ArmySystem.ORDER_STANDBY)
	session.run(&"advance_day")
	print("battle staged: %s vs %s" % [ours[0], foes[0]])
	return String(ours[0])


## A LATE reinforcement for each side of `own`'s battle (spec 2026-12-03 §3 review): the nearest
## land unit of each allegiance not in a battle (`arm` suffix first) stood ABREAST of its side's
## first unit, one unit's width plus `battle_line_gap_m` along the front (a battle's rows refuse a
## newcomer whose own rows overlap theirs: BattleGroups' occupied discs), on the first side whose
## ground is open, at a stand. The kernel's contact scan joins it on the next day IF it lies within
## `battle_contact_km` of a foe: one unit's width (unit_footprints.csv, ~9.6 km) is more than the
## data's 5 km, so a review run lifts it (`--bal battle_contact_km=15`). Returns the codes placed.
static func reinforce(session: Session, own: String, arm: String) -> Array:
	var battle := BattleSystem.battle_of(session.kernel.state, own)
	if battle.is_empty():
		push_error("reinforce: %s is in no battle" % own)
		return []
	var grid := MarchPath.of_pack(session.kernel.data)
	var placed: Array = []
	var where := func(c: String) -> Vector2:
		return Vector2(int(Units.record(session.kernel.state, c)["x_m"]), int(Units.record(session.kernel.state, c)["y_m"]))
	for side: String in ["att", "def"]:
		var mine := String(battle[side][0])
		var at: Vector2 = where.call(mine)
		var them: Vector2 = where.call(String(battle["def" if side == "att" else "att"][0]))
		var hostile := ArmySystem.is_foe(session.kernel.state, mine)
		var pool: Array = (session.kernel.state.foes if hostile else session.kernel.state.regiments).keys().filter(func(c: String) -> bool:
			return BattleSystem.battle_of(session.kernel.state, c).is_empty() and not ArmyRoute.is_naval(session.kernel.data, session.kernel.state, c))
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
		var wide := float(session.kernel.data.unit_footprints[String(BattleGroups.piece(session.kernel.data, session.kernel.state, code).get("piece", "infantry"))]["width_m"])
		var step := (them - at).normalized().orthogonal() * (wide + session.kernel.data.bal("battle_line_gap_m"))
		var spot := Vector2i((at + step).round())
		if grid.is_water(grid.cell_of(spot)):
			spot = Vector2i((at - step).round())
		session.fixture(func(st: GameState) -> void:
			if not hostile:
				ArmyGround.leave(session.kernel.data, st, code)
			var e := Units.record(st, code)
			for k: String in ["x_m", "dest_x_m"]:
				e[k] = spot.x
			for k: String in ["y_m", "dest_y_m"]:
				e[k] = spot.y
			e["order"] = ArmySystem.ORDER_STANDBY)
		placed.append(code)
	print("reinforcements placed (day %d): %s" % [session.kernel.state.absolute_day(), placed])
	return placed


## Whether the battle's rows can stand with `own` at `at` and `foe` at `foe_at`: the
## kernel's own layout rule (BattleGroups.refresh, which declines a contact with no open
## ground for a line) asked on a copy of the state, so a spot by the shore is passed over.
static func _fits(session: Session, own: String, at: Vector2i, foe: String, foe_at: Vector2i) -> bool:
	var probe := GameState.from_dict(session.kernel.state.to_dict())
	ArmyGround.leave(session.kernel.data, probe, own)
	for pair: Array in [[own, at], [foe, foe_at]]:
		var e := Units.record(probe, String(pair[0]))
		e["x_m"] = pair[1].x
		e["y_m"] = pair[1].y
		e["dest_x_m"] = pair[1].x
		e["dest_y_m"] = pair[1].y
	Units.record(probe, foe)["order"] = ArmySystem.ORDER_STANDBY
	var battle := BattleContacts.contact_skeleton_candidate(session.kernel.data, probe, own, foe)
	return BattleGroups.refresh(session.kernel.data, probe, battle, {})


## A crown town with no defenders invested by the main raid host, so it raises
## its militia (SiegeRecord.ensure_for -> TownMilitia.raise): the host's columns
## stood at the first such town (code order, never the capital) and its mind
## set on the siege. With `fight` the days then run through the game's day
## entry point (each encounter notice acknowledged through the session) until the
## siege's assault is fought and the militia stands in its battle. Returns the
## militia's code ("" none).
static func stage_militia(session: Session, fight := false) -> String:
	var repo: DataRepository = session.kernel.data
	var s: GameState = session.kernel.state
	var main := ""
	for h: Dictionary in repo.raid_hosts:
		if main == "" and String(h["role"]) == "main":
			main = String(h["host_code"])
	var towns: Array = repo.burgs.keys()
	towns.sort()
	for town: String in towns:
		if SiegeSystem.holder_of(repo, s, town) != repo.resolve_realm("player_realm") \
				or ArmyGround.seat_of(repo, s, town) != "" or String(repo.burgs[town].get("is_capital", "0")) == "1" \
				or not SiegeSystem.defenders_of(repo, s, town).is_empty() or not s.ai_hosts.has(main):
			continue
		var at := EnemyTargets.target_point_m(repo, EnemyAi.KIND_TOWN, town)
		var militia: Array = session.fixture(func(st: GameState) -> Variant:
			for c: String in EnemyAi.regiments_of(st, main):
				var e: Dictionary = st.foes[c]
				for k: String in ["x_m", "dest_x_m"]:
					e[k] = at.x
				for k: String in ["y_m", "dest_y_m"]:
					e[k] = at.y
				e["order"] = ArmySystem.ORDER_GARRISON
			var mind: Dictionary = st.ai_hosts[main]
			mind["mode"] = EnemyAi.MODE_SIEGE
			mind["target_kind"] = EnemyAi.KIND_TOWN
			mind["target_id"] = town
			return SiegeRecord.ensure_for(repo, st, main).get("militia", []))
		print("militia staged at %s: %s" % [town, militia])
		if militia.is_empty():
			return ""
		var code := String(militia[0])
		for _day in (int(repo.bal("siege_assault_days")) + 3 if fight else 0):
			if not BattleSystem.battle_of(s, code).is_empty():
				break
			session.run(&"advance_day")
			answer_pending(session)
		if fight:
			print("militia battle on day %d: %s" % [s.absolute_day(), BattleSystem.battle_of(s, code).get("id", "none")])
		return code
	push_error("militia showcase: no empty crown town")
	return ""
