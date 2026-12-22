class_name BattleContacts
extends RefCounted
## How battles begin: contact between hostile units or with a town, who joins
## which side, reinforcements, and the day's contact scan before the battles
## step.

## The town a foe's host besieges while it waits for its assault: its host
## (GameState.ai_hosts) deploying or in an active siege without an assault; "" any
## other time. Such a foe does not fight that town's GARRISON (the garrison
## waits behind its walls for the assault, the ordinary town battle that
## SiegeSystem lets through with the flag), but meets any other regiment of
## the player's as ever — a relief force in the open is fought in the field.
static func siege_town_of(repo: DataRepository, state: GameState, code: String) -> String:
	var host := String((state.foes.get(code, {}) as Dictionary).get("host", ""))
	if host == "" or not state.ai_hosts.has(host):
		return ""
	var h: Dictionary = state.ai_hosts[host]
	if String(h.get("mode", "")) not in ["DEPLOYING", "SIEGE"] or (SiegeSystem.active(repo, state, host) and SiegeSystem.deployed_at(repo, state, code, String(h.get("target_id", ""))) and SiegeSystem.assault_armed(state, host)):
		return ""
	return String(h.get("target_id", ""))


## The town a foe assaults when it stands within the reach
## (data/army/army_town_reach.csv) of `town`, the held town a player unit
## garrisons (ArmyGround.garrison_town: its seat or camp); "" otherwise.
static func town_contact(repo: DataRepository, state: GameState, town: String, f: String) -> String:
	if town == "":
		return ""
	return town_contact_at(repo, state, town, f, ArmyRoute.position_of(repo, state, Units.row(repo, f, state)))


## town_contact with the foe's pack position `at` already read, and the reads
## that hold for a whole scan in `scan` (contact_scan): detect asks this of
## every garrisoned town for every foe, each tactical substep.
static func town_contact_at(repo: DataRepository, state: GameState, town: String, f: String, at: Vector2,
		scan: Dictionary = {}) -> String:
	if town == "":
		return ""
	if scan.is_empty():
		scan = contact_scan(repo)
	var b: Dictionary = repo.burgs[town]
	var reach: Dictionary = scan["reach_px"]
	if not reach.has(town):
		reach[town] = ArmyTerrain.town_reach_px(repo, b)
	var away := at.distance_to(Vector2(float(b["x"]), float(b["y"])))
	if away <= float(reach[town]):
		return town
	# a column halted before the unit on a village's point stands the two arms'
	# radii off it, outside the village's reach: it touches within a few metres of that
	if bool(scan["clearance"]):
		# beyond any two units' radii and the touch, no seat or arm can bring it
		# within (both radii are at most max_radius): most pairs end here
		if roundi(away * float(scan["metres_per_px"])) > int(scan["touch_bound_m"]):
			return ""
		var seat := Units.row(repo, ArmyGround.seat_of(repo, state, town), state)
		var r_seat := ArmyGround.max_radius(repo) if seat.is_empty() else ArmyGround.unit_radius(repo, seat)
		var limit := r_seat + ArmyGround.unit_radius(repo, Units.row(repo, f, state)) \
			+ int(repo.bal("army_clearance_touch_m"))
		if roundi(away * float(ArmyRoute.metres_per_pack_px(repo))) <= limit:
			return town
	return ""


## What town_contact_at reads that holds for a whole scan.
static func contact_scan(repo: DataRepository) -> Dictionary:
	var clearance := ArmyGround.clearance_on(repo)
	return {"clearance": clearance, "metres_per_px": ArmyRoute.metres_per_pack_px(repo),
		"touch_bound_m": 2 * ArmyGround.max_radius(repo) + int(repo.bal("army_clearance_touch_m")) if clearance else 0,
		"reach_px": {}}


## The battle fought at `town` (the earliest id), {} when none.
static func _battle_at(state: GameState, town: String) -> Dictionary:
	var out: Dictionary = {}
	for b: Dictionary in state.battles:
		if String(b["town"]) == town and (out.is_empty() or int(b["id"]) < int(out["id"])):
			out = b
	return out


## Halt a regiment where it stands: a column in a battle does not march. With
## `toward` (whole metres) a unit that faces nowhere yet turns to it (a halt
## in front of the enemy already faces it, and a held front keeps its own).
static func halt(state: GameState, code: String, toward := Vector2i(-1, -1)) -> void:
	var e := Units.record(state, code)
	if e.is_empty():
		return
	e["order"] = ArmySystem.ORDER_GARRISON
	e["dest_x_m"] = int(e.get("x_m", 0))
	e["dest_y_m"] = int(e.get("y_m", 0))
	ArmyRoute.drop_hold(e)   # caught on the road: no front
	if toward != Vector2i(-1, -1) and not e.has("facing_deg"):
		e["facing_deg"] = WarFront.facing_deg(Vector2(toward - Vector2i(int(e.get("x_m", 0)), int(e.get("y_m", 0)))))


## The side of battle `b` that `code` would fight on: the side already
## holding its own allegiance, else the free one; "" when neither fits.
static func side_for(state: GameState, b: Dictionary, code: String) -> String:
	var foe := ArmySystem.is_foe(state, code)
	for side: String in BattleSystem.SIDES:
		for c: Variant in b[side]:
			if ArmySystem.is_foe(state, String(c)) == foe:
				return side
	for side: String in BattleSystem.SIDES:
		if (b[side] as Array).is_empty():
			return side
	return ""


## Bring `code` into battle `battle_id` on `side` ("att" / "def"): refused
## (false) for an unknown battle or side, a regiment with no state, one
## already in a battle, a side of the other allegiance, and a side already
## holding battle_max_units regiments. A joiner halts.
static func join(repo: DataRepository, state: GameState, battle_id: int, code: String, side: String) -> bool:
	var b := BattleSystem.battle_by_id(state, battle_id)
	if b.is_empty() or not side in BattleSystem.SIDES or Units.record(state, code).is_empty():
		return false
	if not BattleSystem.battle_of(state, code).is_empty() or side_for(state, b, code) != side:
		return false
	var original := b
	b = b.duplicate(true)
	var list: Array = b[side]
	if list.size() >= int(repo.bal("battle_max_units")):
		return false
	list.append(code)
	if not BattleGroups.refresh(repo, state, b): return false
	list.erase(code)
	BattleRules.ensure_parties(b)   # an old save's default is taken before the newcomer is in the list
	if b.has("parley"):   # the frozen terms are inherited: the reinforcement becomes a party
		b.parley.parties[side].append(code)
	list.append(code)
	BattleReport.enroll(state, b, code, side)
	if not b.has("event_reinforcements"):
		b["event_reinforcements"] = []
	b.event_reinforcements.append(code)
	if not b.has("reinforcement_evidence"):
		b["reinforcement_evidence"] = []
	b.reinforcement_evidence.append({"unit": code, "side": side, "day": state.absolute_day(),
		"reason": Msg.make("battle.reason.joined")})
	halt(state, code)
	original.clear()
	original.merge(b)
	return true


## Find the day's contacts (§4.1) and start or join battles; fights no round.
static func detect_contacts(repo: DataRepository, state: GameState) -> void:
	detect(repo, state, [])


static func detect(repo: DataRepository, state: GameState, events: Array) -> void:
	ArmySystem.ensure(repo, state)
	# a column that fell back is fair game again once its march has ended; one
	# a quiet battle let go (`let_go`, BattleSystem) meets no one until then or
	# until it is apart from those it left
	for table: Dictionary in [state.regiments, state.foes]:
		for code: Variant in table:
			var e: Dictionary = table[code]
			var marching := String(e.get("order", "")) == ArmySystem.ORDER_MARCH
			if not marching:
				e.erase("disengaging")
			if e.has("let_go") and (not marching or BattleRetreat.separated(repo, state, String(code),
					(e["let_go"] as Array).filter(func(c: Variant) -> bool: return Units.can_fight(repo, state, String(c))))):
				e.erase("let_go")
	var mine: Array = state.regiments.keys().filter(func(c: Variant) -> bool:
		return Units.can_fight(repo, state, String(c)) and not (state.regiments[c] as Dictionary).has("let_go"))
	var theirs: Array = state.foes.keys().filter(func(c: Variant) -> bool:
		return Units.can_fight(repo, state, String(c)) and not (state.foes[c] as Dictionary).has("let_go"))
	mine.sort()
	theirs.sort()
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	var garrisons: Dictionary = {}   # the town each of mine garrisons ("" none), read once
	for pc: Variant in mine:
		garrisons[pc] = ArmyGround.garrison_town(repo, state, String(pc))
	# Read fresh: a column halted in a town's reach today is its garrison now.
	# Only a contact ACTED on (a start or a join halts columns) changes what a
	# pair reads, so the town reads are kept until one is and forgotten then:
	# the scan runs every tactical substep over every pair, and the town check
	# per pair was most of a quiet day.
	var now: Dictionary = garrisons.duplicate()   # p -> the town it garrisons NOW
	var touch: Dictionary = {}                    # "town|f" -> town_contact
	var foe_px: Dictionary = {}                   # f -> where it stands, pack px (town_contact_at)
	var scan := contact_scan(repo)                # town_contact_at's reads for the whole scan
	var at: Dictionary = {}                       # code -> where it stands, metres
	# the mirror: a crown besieger waits for its assault before the town's
	# defenders, and storms them in the town battle once its record's flag is
	# up; read only while the crown besieges somewhere
	var crown_sieges := state.sieges.values().any(func(r: Dictionary) -> bool:
		return not (r.get("units", []) as Array).is_empty())
	var invest: Dictionary = {}   # p -> the town it besieges while the flag is down
	var storm: Dictionary = {}    # p -> the town it storms today
	var guards: Dictionary = {}   # town -> its defenders (SiegeSystem.defenders_of)
	# A refused contact (no room for a line, a full side) is not drawn up again while nothing
	# it read has changed: the scan runs every tactical substep, and re-laying a crowd's
	# candidate battles ten times a day was most of a day of many battles.
	var refused: Dictionary = {}   # "p|f" -> what this scan's refusals read (_contact_sig)
	var fields: Variant = null     # what every attempt reads of the battles (_fields_sig); null: not read yet
	var read: Dictionary = {}      # code -> what an attempt reads of that unit (_unit_sig)
	if crown_sieges:
		for pc: Variant in mine:
			invest[pc] = SiegeSystem.investing(repo, state, String(pc))
			storm[pc] = SiegeSystem.storming(repo, state, String(pc))
	# Most pairs stand far apart: one glance passes them over. A crown siege reads its
	# record, not the distance, so then every pair is read in full.
	var near := {}   # _near_bounds, laid again after a contact acted on
	for fc: Variant in theirs:
		var f := String(fc)
		var held_off := siege_town_of(repo, state, f)
		var f_m := Units.at_m(repo, state, f)
		var f_px := ArmyRoute.position_of(repo, state, Units.row(repo, f, state))
		for i: int in mine.size():
			if not crown_sieges:
				if near.is_empty():
					near = _near_bounds(repo, state, mine, now, scan)
				var apart: Vector2i = f_m - (near["at_m"] as Array[Vector2i])[i]
				if apart.x * apart.x + apart.y * apart.y > reach * reach \
						and f_px.distance_to((near["town_px"] as PackedVector2Array)[i]) > (near["town_reach"] as PackedFloat64Array)[i]:
					continue
			var pc: Variant = mine[i]
			var p := String(pc)
			if held_off != "" and String(garrisons[pc]) == held_off:
				continue    # a besieged town's garrison waits for the assault
			var stormed := ""
			if crown_sieges:
				var sieged := String(invest[pc]) if String(invest[pc]) != "" else String(storm[pc])
				if sieged != "":
					if not guards.has(sieged):
						guards[sieged] = SiegeSystem.defenders_of(repo, state, sieged)
					if f in (guards[sieged] as Array):
						if String(invest[pc]) != "":
							continue    # the besieger waits for its assault
						stormed = sieged
			if not now.has(pc):
				now[pc] = ArmyGround.garrison_town(repo, state, p)
			# a storm's town is the record's: the assault is the town battle there
			var town := stormed if stormed != "" else String(now[pc])
			if stormed == "" and town != "":
				var key := town + "|" + f
				if not touch.has(key):
					if not foe_px.has(f):
						foe_px[f] = ArmyRoute.position_of(repo, state, Units.row(repo, f, state))
					touch[key] = town_contact_at(repo, state, town, f, foe_px[f], scan)
				town = String(touch[key])
			if town == "":
				if not at.has(fc):
					at[fc] = Units.at_m(repo, state, f)
				if not at.has(pc):
					at[pc] = Units.at_m(repo, state, p)
				if not Units.within(at[fc], at[pc], reach):
					continue
			var bf := BattleSystem.battle_of(state, f)
			var bp := BattleSystem.battle_of(state, p)
			if not bf.is_empty() and not bp.is_empty():
				continue    # both already fight: nothing moved, the reads stand
			if fields == null:
				fields = _fields_sig(repo, state)
			var key := p + "|" + f
			for code: String in [p, f]:
				if not read.has(code):
					read[code] = _unit_sig(repo, state, code)
			var sig := hash([fields, town, stormed, read[p], read[f]])
			if state.contact_refused.get(key) == sig:
				refused[key] = sig
				continue    # refused before, and nothing it read has changed since
			var at_town := _battle_at(state, town) if town != "" else {}
			var acted := false
			if not at_town.is_empty() and bf.is_empty() and bp.is_empty():
				# one battle a town: a town contact joins the assault already
				# fought there (each side's cap holding); one left out waits
				acted = _join_event(repo, state, at_town, f, events)
				acted = _join_event(repo, state, at_town, p, events) or acted
			elif bf.is_empty() and bp.is_empty():
				acted = start_battle(repo, state, p, f, town, events, stormed != "")
			elif bf.is_empty():
				acted = _join_event(repo, state, bp, f, events)
			else:
				acted = _join_event(repo, state, bf, p, events)
			if not acted:
				refused[key] = sig
				continue    # a refusal moves nothing: the reads stand
			fields = null
			read.clear()
			near.clear()
			f_m = Units.at_m(repo, state, f)
			f_px = ArmyRoute.position_of(repo, state, Units.row(repo, f, state))
			now.clear()
			touch.clear()
			foe_px.clear()
			at.clear()
			guards.clear()
	_reinforce(repo, state, mine + theirs, reach, events, refused)
	state.contact_refused = refused


## What passes a far pair over (detect), by place in `mine`: `at_m` where each unit stands,
## `town_px` the town it garrisons and `town_reach` how far from it a foe can touch it, pack px
## (-1 with no town). Fills `now` with the towns.
static func _near_bounds(repo: DataRepository, state: GameState, mine: Array, now: Dictionary, scan: Dictionary) -> Dictionary:
	var at_m: Array[Vector2i] = []
	var town_px := PackedVector2Array()
	var town_reach := PackedFloat64Array()
	var touch_px := float(scan["touch_bound_m"]) / float(scan["metres_per_px"])
	for pc: Variant in mine:
		var p := String(pc)
		if not now.has(pc):
			now[pc] = ArmyGround.garrison_town(repo, state, p)
		var town := String(now[pc])
		at_m.append(Units.at_m(repo, state, p))
		if town == "":
			town_px.append(Vector2.ZERO)
			town_reach.append(-1.0)
			continue
		var b: Dictionary = repo.burgs[town]
		town_px.append(Vector2(float(b["x"]), float(b["y"])))
		town_reach.append(maxf(ArmyTerrain.town_reach_px(repo, b), touch_px) + 1.0)
	return {"at_m": at_m, "town_px": town_px, "town_reach": town_reach}


## A free unit within `reach` of a row of a live field battle that already holds its
## allegiance joins that side. Its own clearance halts a column before the deployed
## rows, beyond anchor reach of every foe, so the foe-pair scan alone never admits it.
## A withdrawing unit, a homeward host, a seated garrison and a unit a siege holds at its post
## (`_siege_posts`) stay out. A join refused is kept in `refused` ("unit>battle id") and not
## drawn up again while nothing it read has changed.
static func _reinforce(repo: DataRepository, state: GameState, codes: Array, reach: int, events: Array,
		refused: Dictionary = {}) -> void:
	var boxes := {}   # battle index -> its fighting rows' bounds grown by reach (inclusive): the cheap first test
	for i: int in state.battles.size():
		var b: Dictionary = state.battles[i]
		if String(b.get("town", "")) != "" or (b.att as Array).is_empty() or (b.def as Array).is_empty(): continue
		var box: Variant = null
		for unit: String in b.get("groups", {}):
			if not _holds_the_line(state, unit): continue
			for row: Dictionary in b.groups[unit]:
				var point := Rect2i(int(row.x_m), int(row.y_m), 1, 1)
				box = point if box == null else (box as Rect2i).merge(point)
		if box != null: boxes[i] = (box as Rect2i).grow(reach)
	if boxes.is_empty(): return
	var sorted := codes.duplicate()
	sorted.sort()
	var fields: Variant = null   # _fields_sig, read again after a join
	var posts: Variant = null    # _siege_posts, read once a unit is near enough to ask
	for code: String in sorted:
		var at := Units.at_m(repo, state, code)
		var near_ids: Array = boxes.keys().filter(func(i: int) -> bool: return (boxes[i] as Rect2i).has_point(at))
		if near_ids.is_empty(): continue
		var e := Units.record(state, code)
		if not BattleSystem.battle_of(state, code).is_empty() or bool(e.get("battle_retreat", false)) \
				or e.has("disengaging") or BattleRetreat.homeward(state, code) or ArmyGround.seated_in(repo, state, code) != "":
			continue
		if posts == null:
			posts = _siege_posts(repo, state)
		if (posts as Dictionary).has(code):
			continue
		for i: int in near_ids:
			var b: Dictionary = state.battles[i]
			var side := side_for(state, b, code)
			if side == "" or (b[side] as Array).is_empty(): continue
			if (b.groups as Dictionary).keys().any(func(unit: String) -> bool:
					return _holds_the_line(state, unit) and (b.groups[unit] as Array).any(func(row: Dictionary) -> bool:
						return Units.within(at, Vector2i(int(row.x_m), int(row.y_m)), reach))):
				if fields == null:
					fields = _fields_sig(repo, state)
				var key := "%s>%d" % [code, int(b["id"])]
				var sig := hash([fields, _unit_sig(repo, state, code)])
				if state.contact_refused.get(key) == sig:
					refused[key] = sig
				elif _join_event(repo, state, b, code, events):
					fields = null
				else:
					refused[key] = sig
				break


## The units a siege under way holds at their posts, as a set, whichever side besieges: the
## besiegers stationed at the town and its defenders, seat and camp. A battle fought nearby
## draws none of them off; a defender leaves by an order to march, and then is no defender.
static func _siege_posts(repo: DataRepository, state: GameState) -> Dictionary:
	var out := {}
	for id: String in state.sieges:
		var besiegers := SiegeSystem.stationed(repo, state, id)
		if besiegers.is_empty():
			continue
		for code: String in besiegers + SiegeSystem.defenders_of(repo, state, String(state.sieges[id]["town"])):
			out[code] = true
	return out


## A unit in a battle whose rows are a front a reinforcement can join: not one leaving the field
## (`battle_retreat`, `disengaging`, homeward). A routed unit's rows are wherever it is fleeing to,
## not a line, so a free friend standing by them is not drawn into the battle.
static func _holds_the_line(state: GameState, unit: String) -> bool:
	var e := Units.record(state, unit)
	return not (bool(e.get("battle_retreat", false)) or e.has("disengaging") or BattleRetreat.homeward(state, unit))


## What a start or a join reads of the battles, as one number: every battle whole, every unit
## in one (`_unit_sig`), the day and whether it is being resolved, the balance and the ground.
## ponytail: a 32-bit hash; a collision would hold one refused contact back until its next change.
static func _fields_sig(repo: DataRepository, state: GameState) -> int:
	var units: Array = []
	for b: Dictionary in state.battles:
		for side: String in BattleSystem.SIDES:
			for code: Variant in b[side]:
				units.append(_unit_sig(repo, state, String(code)))
	return hash([state.battles, units, state.absolute_day(), state.day_resolution.is_empty(), repo.balance,
		MarchPath.of_pack(repo)])


## What a start or a join reads of one unit: its saved entry (less the standoffs it was
## told of, which a refusal itself writes), its roster row, fit people, tasks and seat.
static func _unit_sig(repo: DataRepository, state: GameState, code: String) -> int:
	var entry := Units.record(state, code).duplicate()
	entry.erase("contact_declined")
	return hash([code, entry, Units.row(repo, code, state), ArmySystem.fit_count(repo, state, code),
		state.unit_tasks.get(code, {}), ArmyGround.seated_in(repo, state, code)])


## Whether `code` joined `b`.
static func _join_event(repo: DataRepository, state: GameState, b: Dictionary, code: String, events: Array) -> bool:
	var side := side_for(state, b, code)
	if side == "" or not join(repo, state, int(b["id"]), code, side):
		return false
	events.append({"kind": "join", "battle_id": int(b["id"]), "code": code, "side": side})
	return true


static func _contact_doctrine(repo: DataRepository, state: GameState, b: Dictionary) -> void:
	for side: String in BattleSystem.SIDES:
		var actor := String(b[side][0])
		if ArmySystem.is_foe(state, actor):
			var host := String(Units.record(state, actor).get("host", ""))
			if host != "" and not BattleRetreat.homeward(state, actor):
				var opposition: Array = b["def" if side == "att" else "att"]
				var seen := EnemyTargets.seen_by(repo, state, host)
				var visible := opposition.filter(func(c: String) -> bool: return c in seen)
				var take_fight := not visible.is_empty() and EnemyAi.engages(repo, state, host, visible)
				b["actions"][side] = {"kind": "attack" if take_fight else "hold", "reason": Msg.make("battle.reason.doctrine")}


## Pure metadata for explicit candidate enrollment; never allocates or moves rows.
## With `crown_storms` the player's `p` storms the town (its siege record's
## assault): it attacks there and its plan is the attack.
static func contact_skeleton_candidate(repo: DataRepository, state: GameState, p: String, f: String, town: String = "",
		crown_storms := false) -> Dictionary:
	var pe := Units.record(state, p)
	# the side that marched into a standing enemy attacks: a column that halted
	# in front of one today (halt_day, ArmyMarch.halt_before) did exactly that
	var marched := String(pe.get("order", "")) == ArmySystem.ORDER_MARCH \
		or (pe.has("halt_day") and int(pe["halt_day"]) == state.absolute_day())
	var player_attacks := crown_storms or (town == "" and marched \
		and String(Units.record(state, f).get("order", "")) != ArmySystem.ORDER_MARCH)
	var att: Array = [p] if player_attacks else [f]
	var def: Array = [f] if player_attacks else [p]
	var place := Units.at_m(repo, state, String(def[0]))
	if town != "":
		var bu: Dictionary = repo.burgs[town]
		place = ArmyRoute.pack_to_metres(repo, Vector2(float(bu["x"]), float(bu["y"])))
	var b := {"id": state.foe_next_id + 1, "att": att, "def": def, "start_day": state.absolute_day(),
		"rounds": 0, "place_x_m": place.x, "place_y_m": place.y, "town": town,
		"deployed_day": state.absolute_day()}   # the day of contact deploys nothing; the next prepare_day does
	b["actions"] = {}
	for side: String in BattleSystem.SIDES:
		var actor := String(b[side][0])
		var entry := Units.record(state, actor)
		var kind := String(entry.get("battle_plan", "hold"))
		var advanced := String(entry.get("order", "")) == ArmySystem.ORDER_MARCH \
			or int(entry.get("halt_day", -1)) == state.absolute_day()
		if advanced or (crown_storms and actor == p):
			kind = "attack"
		if BattleRetreat.homeward(state, actor) or bool(entry.get("battle_retreat", false)):
			kind = "retreat"
		b["actions"][side] = {"kind": kind, "reason": Msg.make("battle.reason.advance_plan") if kind == "attack" else Msg.make("battle.reason.keep_distance")}
	BattleRules.freeze(repo, state, b)
	BattleFormation.ensure(b)
	return b


## A new battle between player regiment `p` and foe `f`: at a town the foe
## assaults — unless the crown storms it (`crown_storms`, its siege record's
## assault); in the open the side that marched into a standing enemy attacks,
## else the foe. Fought where the defender stands (the town's point at a town).
## Whether it began (false: declined).
static func start_battle(repo: DataRepository, state: GameState, p: String, f: String, town: String,
		events: Array, crown_storms := false) -> bool:
	var b := contact_skeleton_candidate(repo, state, p, f, town, crown_storms)
	var att: Array = b.att
	var def: Array = b.def
	var place := Vector2i(int(b.place_x_m), int(b.place_y_m))
	var why := {}
	if not BattleGroups.refresh(repo, state, b, why):
		_decline(state, p, f, b, why.reason, events)
		return false
	state.foe_next_id += 1
	state.battles.append(b)
	for entry_side: String in BattleSystem.SIDES:
		for member: String in b[entry_side]:
			BattleReport.enroll(state, b, member, entry_side)
	BattleGroups.refresh(repo, state, b)
	_contact_doctrine(repo, state, b)
	var turn := ArmyGround.clearance_on(repo)   # the clearance's facing; none with the rule off
	if not bool(Units.record(state, p).get("battle_retreat", false)):
		halt(state, p, Units.at_m(repo, state, f) if turn else Vector2i(-1, -1))
	if not bool(Units.record(state, f).get("battle_retreat", false)):
		halt(state, f, Units.at_m(repo, state, p) if turn else Vector2i(-1, -1))
	events.append({"kind": "start", "battle_id": int(b["id"]), "att": att.duplicate(), "def": def.duplicate(),
		"town": town, "place_x_m": place.x, "place_y_m": place.y})
	return true


## A contact no lawful deployment admits starts no battle and halts no one;
## the player hears it once per standoff (`contact_declined`: foe -> the last
## day it was declined, on the player's regiment; a day's gap is a new one) as
## {kind: "declined", battle_id: -1, att, def, fighters, town, place_x_m, place_y_m, reason};
## `fighters` (code -> BattleReport.identity) stands in for the battle that was not.
static func _decline(state: GameState, p: String, f: String, b: Dictionary, reason: Variant, events: Array) -> void:
	var today := state.absolute_day()
	var seen: Dictionary = Units.record(state, p).get_or_add("contact_declined", {})
	var last := int(seen.get(f, -2))
	seen[f] = today
	if last >= today - 1: return
	var fighters := {}
	for code: String in b.att + b.def:
		fighters[code] = BattleReport.identity(state, code)
	events.append({"kind": "declined", "battle_id": -1, "att": (b.att as Array).duplicate(), "def": (b.def as Array).duplicate(),
		"fighters": fighters,
		"town": String(b.town), "place_x_m": int(b.place_x_m), "place_y_m": int(b.place_y_m), "reason": reason})


## The day's battles (§4.1): contacts, then one round for every battle in id
## order, then who leaves and which battles end; then today's delivered
## stances take hold. Returns the day's events, for the battle report:
## {kind: "start", battle_id, att, def, town, place_x_m, place_y_m},
## {kind: "join", battle_id, code, side},
## {kind: "declined", ...} (`_decline`),
## {kind: "round", battle_id, round, att_power, def_power, odds, roll, eff, tier,
##  results (apply_round's), left [{code, side, why}], att, def (who fought it,
##  before anyone left), town, place_x_m, place_y_m} and
## {kind: "end", battle_id, why ("rout_attacker" / "rout_defender" / "emptied" /
##  "rounds" / "withdrawn": the foes' host went home), winner ("att" / "def" / ""), att, def (the survivors), rounds,
##  town, place_x_m, place_y_m}.
static func prepare_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	for battle: Dictionary in state.battles:
		BattleRules.freeze(repo, state, battle)
		BattleFormation.ensure(battle)
		BattleDeployment.deploy_day(repo, state, battle)
		BattleGroups.refresh(repo, state, battle)
	events.append_array(BattleMerge.day(repo, state))
	BattleRetreat.withdraw_homeward(repo, state, events)
	detect(repo, state, events)
	return events


## Contact discovery after another substep never repeats daily withdrawals.
static func discover_contacts(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	detect(repo, state, events)
	return events
