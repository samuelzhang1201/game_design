class_name BattleContacts
extends RefCounted
## How battles begin: contact between hostile units or with a town, who joins
## which side, reinforcements, and the day's contact scan before the battles
## step.

## The town a foe's host besieges: its host (GameState.ai_hosts) deploying or in a
## siege; "" any other time. Such a foe meets that town's GARRISON only in the storm its
## host is owed (SiegeStorm), but any other regiment of the player's as ever: a relief
## force in the open is fought in the field.
static func siege_town_of(repo: DataRepository, state: GameState, code: String) -> String:
	var foe: Regiment = state.foes.get(code)
	var host := foe.host if foe != null else ""
	if host == "" or not state.ai_hosts.has(host):
		return ""
	var mind := HostMind.of(state, host)
	if mind.mode not in ["DEPLOYING", "SIEGE"]:
		return ""
	return mind.target_id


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
	var b := repo.burgs[town]
	var reach: Dictionary = scan["reach_px"]
	if not reach.has(town):
		reach[town] = ArmyTerrain.town_reach_px(repo, b)
	var away := at.distance_to(b.at)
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
		var r_seat := ArmyGround.max_radius(repo) if seat == null else ArmyGround.unit_radius(repo, seat)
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


## The battle fought at `town` (the earliest id), null when none.
static func battle_at(state: GameState, town: String) -> Battle:
	var out: Battle = null
	for b: Battle in state.battles:
		if b.town == town and (out == null or b.id < out.id):
			out = b
	return out


## Halt a regiment where it stands: a column in a battle does not march. With
## `toward` (whole metres) a unit that faces nowhere yet turns to it (a halt
## in front of the enemy already faces it, and a held front keeps its own).
static func halt(state: GameState, code: String, toward := Vector2i(-1, -1)) -> void:
	var e := Units.record(state, code)
	if e == null:
		return
	e = Regiment.edit_of(state, code)
	e.order = ArmySystem.ORDER_GARRISON
	e.dest_x_m = e.x_m
	e.dest_y_m = e.y_m
	ArmyRoute.drop_hold(e)   # caught on the road: no front
	if toward != Vector2i(-1, -1) and e.facing_deg < 0:
		e.facing_deg = WarFront.facing_deg(Vector2(toward - e.at()))


## The side of battle `b` that `code` would fight on: the side already
## holding its own allegiance, else the free one; "" when neither fits.
static func side_for(state: GameState, b: Battle, code: String) -> String:
	var foe := ArmySystem.is_foe(state, code)
	for side: String in BattleSystem.SIDES:
		for c: Variant in b.side(side).units:
			if ArmySystem.is_foe(state, String(c)) == foe:
				return side
	for side: String in BattleSystem.SIDES:
		if (b.side(side).units as Array).is_empty():
			return side
	return ""


## Bring `code` into battle `battle_id` on `side` ("att" / "def"): refused
## (false) for an unknown battle or side, a battle whose round is still being
## written, a regiment with no state, one already in a battle, a side of the
## other allegiance, one that broke in this battle or is too worn to stand in
## any (BattleBreak.worn), a side that is beaten, and one without room (`has_room`). A joiner halts, and takes an empty cell (BattleDeployment.lay_out).
static func join(repo: DataRepository, state: GameState, battle_id: int, code: String, side: String) -> bool:
	var b := BattleSystem.edit_by_id(state, battle_id)
	if b == null or not side in BattleSystem.SIDES or Units.record(state, code) == null \
			or b.pending_round != null:
		return false
	if BattleSystem.battle_of(state, code) != null or side_for(state, b, code) != side \
			or b.flight.routed_side == side or b.flight.broken.has(code) \
			or BattleBreak.worn(repo, state, code) or not has_room(repo, state, b, side):
		return false
	BattleRules.ensure_parties(b)   # an old save's default is taken before the newcomer is in the list
	if b.talk.parley != null:   # the frozen terms are inherited: the reinforcement becomes a party
		b.talk.parley.parties.of(side).append(code)
	(b.side(side).units as Array).append(code)
	BattleBreak.bring(b, side, code)
	BattleReport.enroll(state, b, code, side)
	if state.absolute_day() > b.start_day or b.rounds > 0:   # those who meet the foe together, before a blow, relieve nobody
		b.happenings.event_reinforcements.append(code)
	var arrival := Battle.Arrival.new()
	arrival.unit = code
	arrival.side = side
	arrival.day = state.absolute_day()
	arrival.reason = Msg.make("battle.reason.joined")
	b.happenings.reinforcement_evidence.append(arrival)
	halt(state, code)
	BattleDeployment.lay_out(repo, state, b)
	return true


## Whether `side` has fewer than battle_max_units units that are not leaving.
static func has_room(repo: DataRepository, state: GameState, b: Battle, side: String) -> bool:
	return (b.side(side).units as Array).filter(func(c: String) -> bool: return not BattleEngagement.leaving(state, b, c)).size() \
		< int(repo.bal("battle_max_units"))


## Find the day's contacts and start or join battles; fights no round.
static func detect_contacts(repo: DataRepository, state: GameState) -> void:
	detect(repo, state, [])


static func detect(repo: DataRepository, state: GameState, events: Array) -> void:
	ArmySystem.ensure(repo, state)
	# a column that fell back is fair game again once its march has ended; one
	# a quiet battle let go (`let_go`, BattleSystem) meets no one until then or
	# until it is apart from those it left; one that fled, a draw let go or a parley's
	# terms spare, until its days are out (`let_go_until`, BattleBreak.let_go)
	for table: Dictionary in [state.regiments, state.foes]:
		for code: String in table:
			var e: Regiment = table[code]
			var marching := e.order == ArmySystem.ORDER_MARCH
			if not marching and e.tie.disengaging != 0:
				e = Regiment.edit_of(state, code)
				e.tie.unset("disengaging")
			if e.tie.let_go_until >= 0:
				if state.absolute_day() <= e.tie.let_go_until:
					continue
				e = Regiment.edit_of(state, code)
				e.tie.unset("let_go_until")
				e.tie.unset("let_go")
			if not e.tie.let_go.is_empty() and (not marching or BattleRetreat.separated(repo, state, code,
					e.tie.let_go.filter(func(c: Variant) -> bool: return Units.can_fight(repo, state, String(c))))):
				Regiment.edit_of(state, code).tie.unset("let_go")
	var mine: Array = state.regiments.keys().filter(func(c: Variant) -> bool:
		var tie: Regiment.BattleTie = state.regiments[c].tie
		return Units.can_fight(repo, state, String(c)) and tie.let_go.is_empty() and tie.let_go_until < 0)
	var theirs: Array = state.foes.keys().filter(func(c: Variant) -> bool:
		var tie: Regiment.BattleTie = state.foes[c].tie
		return Units.can_fight(repo, state, String(c)) and tie.let_go.is_empty() and tie.let_go_until < 0)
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
	var crown_sieges := state.sieges.values().any(func(r: Siege) -> bool: return not r.units.is_empty())
	var invest: Dictionary = {}   # p -> the town it besieges while the flag is down
	var storm: Dictionary = {}    # p -> the town it storms today
	var guards: Dictionary = {}   # town -> its defenders (SiegeSystem.defenders_of)
	# A refused contact (no way between the two, a full side) is not tried again while nothing
	# it read has changed: the scan runs every tactical substep.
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
				continue    # a besieged town's garrison is met in the storm (SiegeStorm)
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
			if bf != null and bp != null:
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
			var at_town: Battle = battle_at(state, town) if town != "" else null
			var acted := false
			if at_town != null and bf == null and bp == null:
				# one battle a town: a town contact joins the assault already
				# fought there (each side's cap holding); one left out waits
				acted = join_event(repo, state, at_town, f, events)
				acted = join_event(repo, state, at_town, p, events) or acted
			elif bf == null and bp == null:
				acted = start_battle(repo, state, p, f, town, events, stormed != "")
				if acted and town == "":
					# those beside the two come in before a pair of them opens a battle of its own
					_reinforce(repo, state, mine + theirs, reach, events, refused)
			elif bf == null:
				acted = join_event(repo, state, bp, f, events)
			else:
				acted = join_event(repo, state, bf, p, events)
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
	__ground_of_all(repo, state, events)
	state.contact_refused = refused


## The ground of each battle that began in `events` and draws up from tomorrow is chosen for everybody
## in it now, not for the two who met first; its `start` tells of that place.
static func __ground_of_all(repo: DataRepository, state: GameState, events: Array) -> void:
	for event: Dictionary in events:
		if event["kind"] != "start":
			continue
		var battle := BattleSystem.edit_by_id(state, event["battle_id"])
		if BattleDeployment.standoff_on(repo, battle):
			BattleDeployment.choose_ground(repo, state, battle)
			event["place_x_m"] = battle.at().x
			event["place_y_m"] = battle.at().y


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
		var b := repo.burgs[town]
		town_px.append(b.at)
		town_reach.append(maxf(ArmyTerrain.town_reach_px(repo, b), touch_px) + 1.0)
	return {"at_m": at_m, "town_px": town_px, "town_reach": town_reach}


## A free unit within `reach` of a unit that stands in a live field battle joins the side holding
## its allegiance. Its own clearance halts a column behind the line, beyond reach of every foe, so
## the foe-pair scan alone never admits it.
## A withdrawing unit, a homeward host, a seated garrison and a unit a siege holds at its post
## (`_siege_posts`) stay out. A join refused is kept in `refused` ("unit>battle id") and not
## tried again while nothing it read has changed.
static func _reinforce(repo: DataRepository, state: GameState, codes: Array, reach: int, events: Array,
		refused: Dictionary = {}) -> void:
	var lines := {}   # battle index -> where its units stand
	for i: int in state.battles.size():
		var b: Battle = state.battles[i]
		if b.town == "" and not (b.att.units as Array).is_empty() and not (b.def.units as Array).is_empty():
			lines[i] = (b.att.units + b.def.units).filter(func(unit: String) -> bool: return _holds_the_line(state, unit)).map(
				func(unit: String) -> Vector2i: return Units.at_m(repo, state, unit))
	if lines.is_empty(): return
	var sorted := codes.duplicate()
	sorted.sort()
	var fields: Variant = null   # _fields_sig, read again after a join
	var posts: Variant = null    # _siege_posts, read once a unit is near enough to ask
	for code: String in sorted:
		var at := Units.at_m(repo, state, code)
		var near_ids: Array = lines.keys().filter(func(i: int) -> bool: return (lines[i] as Array).any(
			func(point: Vector2i) -> bool: return Units.within(at, point, reach)))
		if near_ids.is_empty(): continue
		var e := Units.record(state, code)
		if BattleSystem.battle_of(state, code) != null or e.tie.battle_retreat \
				or e.tie.disengaging != 0 or e.tie.let_go_until >= 0 or BattleRetreat.homeward(state, code) or ArmyGround.seated_in(repo, state, code) != "":
			continue
		if posts == null:
			posts = _siege_posts(repo, state)
		if (posts as Dictionary).has(code):
			continue
		for i: int in near_ids:
			var b: Battle = state.battles[i]
			var side := side_for(state, b, code)
			if side == "" or (b.side(side).units as Array).is_empty(): continue
			if fields == null:
				fields = _fields_sig(repo, state)
			var key := "%s>%d" % [code, b.id]
			var sig := hash([fields, _unit_sig(repo, state, code)])
			if state.contact_refused.get(key) == sig:
				refused[key] = sig
			elif join_event(repo, state, b, code, events):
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
		for code: String in besiegers + SiegeSystem.defenders_of(repo, state, state.sieges[id].town):
			out[code] = true
	return out


## A unit in a battle that a reinforcement can come up to: not one leaving the field
## (`battle_retreat`, `disengaging`, homeward). A routed unit is wherever it is fleeing to, so a
## free friend standing by it is not drawn into the battle.
static func _holds_the_line(state: GameState, unit: String) -> bool:
	var e := Units.record(state, unit)
	var tie := e.tie if e != null else Regiment.BattleTie.new()
	return not (tie.battle_retreat or tie.disengaging != 0 or BattleRetreat.homeward(state, unit))


## What a start or a join reads of the battles, as one number: every battle whole, every unit
## in one (`_unit_sig`), the day and whether it is being resolved, the balance and the ground.
## ponytail: a 32-bit hash; a collision would hold one refused contact back until its next change.
static func _fields_sig(repo: DataRepository, state: GameState) -> int:
	var units: Array = []
	for b: Battle in state.battles:
		for side: String in BattleSystem.SIDES:
			for code: Variant in b.side(side).units:
				units.append(_unit_sig(repo, state, String(code)))
	var fields := state.battles.map(func(b: Battle) -> int: return b.fingerprint())
	return hash([fields, units, state.absolute_day(), state.day_resolution == null, repo.balance,
		MarchPath.of_pack(repo)])


## What a start or a join reads of one unit: its saved entry (less the standoffs it was
## told of, which a refusal itself writes), its roster row, fit people, tasks and seat.
static func _unit_sig(repo: DataRepository, state: GameState, code: String) -> int:
	var entry := Units.record(state, code).clone() as Regiment
	entry.tie.unset("contact_declined")
	var tasks: UnitTasks = state.unit_tasks.get(code)
	return hash([code, entry.fingerprint(), Units.row(repo, code, state), ArmySystem.fit_count(repo, state, code),
		tasks.fingerprint() if tasks != null else 0, ArmyGround.seated_in(repo, state, code)])


## Whether `code` joined `b`.
static func join_event(repo: DataRepository, state: GameState, b: Battle, code: String, events: Array) -> bool:
	var side := side_for(state, b, code)
	if side == "" or not join(repo, state, b.id, code, side):
		return false
	events.append({"kind": "join", "battle_id": b.id, "code": code, "side": side})
	return true


static func _contact_doctrine(repo: DataRepository, state: GameState, b: Battle) -> void:
	for side: String in BattleSystem.SIDES:
		var actor := String(b.side(side).units[0])
		if ArmySystem.is_foe(state, actor):
			var host := Units.record(state, actor).host
			if host != "" and not BattleRetreat.homeward(state, actor):
				var opposition := b.side("def" if side == "att" else "att").units
				var seen := EnemyTargets.seen_by(repo, state, host)
				var visible := opposition.filter(func(c: String) -> bool: return c in seen)
				var take_fight := not visible.is_empty() and EnemyAi.engages(repo, state, host, visible)
				b.side(side).order = Battle.Order.new("attack" if take_fight else "hold", Msg.make("battle.reason.doctrine"))


## A new battle's record as the contact makes it; allocates nothing and moves nobody.
## With `crown_storms` the player's `p` storms the town (its siege record's
## assault): it attacks there and its plan is the attack.
static func contact_skeleton_candidate(repo: DataRepository, state: GameState, p: String, f: String, town: String = "",
		crown_storms := false) -> Battle:
	var pe := Units.record(state, p)
	# the side that marched into a standing enemy attacks: a column that halted
	# in front of one today (halt_day, ArmyMarch.halt_before) did exactly that
	var marched := pe.order == ArmySystem.ORDER_MARCH \
		or pe.march.halt_day == state.absolute_day()
	var player_attacks := crown_storms or (town == "" and marched \
		and Units.record(state, f).order != ArmySystem.ORDER_MARCH)
	var att: Array = [p] if player_attacks else [f]
	var def: Array = [f] if player_attacks else [p]
	var place := Units.at_m(repo, state, String(def[0]))
	if town != "":
		place = ArmyGround.town_point_m(repo, town)
	var b := Battle.from_dict({"id": state.foe_next_id + 1, "att": att, "def": def, "start_day": state.absolute_day(),
		"rounds": 0, "place_x_m": place.x, "place_y_m": place.y, "town": town})
	b.att.order = null
	b.def.order = null
	for side: String in BattleSystem.SIDES:
		var actor := String(b.side(side).units[0])
		var entry := Units.record(state, actor)
		var kind := String(entry.extra.get("battle_plan", "hold"))
		var advanced := entry.order == ArmySystem.ORDER_MARCH \
			or entry.march.halt_day == state.absolute_day()
		if advanced or (crown_storms and actor == p):
			kind = "attack"
		if BattleRetreat.homeward(state, actor) or entry.tie.battle_retreat:
			kind = "retreat"
		b.side(side).order = Battle.Order.new(kind, Msg.make("battle.reason.advance_plan") if kind == "attack" else Msg.make("battle.reason.keep_distance"))
	BattleRules.freeze(repo, state, b)
	BattleFormation.ensure(b)
	return b


## A new battle between player regiment `p` and foe `f`: at a town the foe
## assaults — unless the crown storms it (`crown_storms`, its siege record's
## assault); in the open the side that marched into a standing enemy attacks,
## else the foe. Fought on the ground between the two (BattleDeployment.choose_ground;
## the town's point at a town). A crowded or narrow place never stops it; two with
## no way over land between them start none. Whether it began (false: declined).
static func start_battle(repo: DataRepository, state: GameState, p: String, f: String, town: String,
		events: Array, crown_storms := false) -> bool:
	var b := contact_skeleton_candidate(repo, state, p, f, town, crown_storms)
	if not __way_between(repo, Units.at_m(repo, state, p), Units.at_m(repo, state, f)):
		_decline(state, p, f, b, Msg.diag("battle_contacts.no_way_between"), events)
		return false
	state.foe_next_id += 1
	state.battles.append(b)
	for side: String in BattleSystem.SIDES:
		for member: String in b.side(side).units:
			if not BattleBreak.worn(repo, state, member):   # his flight is no loss to the friends beside him
				BattleBreak.bring(b, side, member)
			BattleReport.enroll(state, b, member, side)
	BattleDeployment.choose_ground(repo, state, b)
	_contact_doctrine(repo, state, b)
	var turn := ArmyGround.clearance_on(repo)   # the clearance's facing; none with the rule off
	if not Units.record(state, p).tie.battle_retreat:
		halt(state, p, Units.at_m(repo, state, f) if turn else Vector2i(-1, -1))
	if not Units.record(state, f).tie.battle_retreat:
		halt(state, f, Units.at_m(repo, state, p) if turn else Vector2i(-1, -1))
	if BattleDeployment.standoff_on(repo, b):
		b.ground.deployed_day = state.absolute_day()   # the day of contact draws nobody up; the next prepare_day does
	else:
		BattleDeployment.deploy_day(repo, state, b)
	events.append({"kind": "start", "battle_id": b.id, "att": b.att.codes(), "def": b.def.codes(),
		"town": town, "place_x_m": b.at().x, "place_y_m": b.at().y})
	return true


## Whether two units stand on the same piece of open ground.
static func __way_between(repo: DataRepository, a: Vector2i, b: Vector2i) -> bool:
	var grid := MarchPath.of_pack(repo)
	if grid == null:
		return true
	var goal := grid.nearest_open(grid.cell_of(b))
	return goal.x >= 0 and grid.joins(a, grid.centre_m(goal))


## A contact with no way between the two starts no battle and halts no one;
## the player hears it once per standoff (`contact_declined`: foe -> the last
## day it was declined, on the player's regiment; a day's gap is a new one) as
## {kind: "declined", battle_id: -1, att, def, fighters, town, place_x_m, place_y_m, reason};
## `fighters` (code -> BattleReport.identity) stands in for the battle that was not.
static func _decline(state: GameState, p: String, f: String, b: Battle, reason: Variant, events: Array) -> void:
	var today := state.absolute_day()
	var seen: Dictionary = Regiment.edit_of(state, p).tie.contact_declined
	var last := int(seen.get(f, -2))
	seen[f] = today
	if last >= today - 1: return
	var fighters := {}
	for code: String in b.att.units + b.def.units:
		fighters[code] = BattleReport.identity(state, code)
	events.append({"kind": "declined", "battle_id": -1, "att": b.att.codes(), "def": b.def.codes(),
		"fighters": fighters,
		"town": b.town, "place_x_m": b.at().x, "place_y_m": b.at().y, "reason": reason})


## The day's battles: contacts, then one round for every battle in id
## order, then who leaves and which battles end; then today's delivered
## stances take hold. Returns the day's events, for the battle report:
## {kind: "start", battle_id, att, def, town, place_x_m, place_y_m},
## {kind: "join", battle_id, code, side},
## {kind: "declined", ...} (`_decline`),
## {kind: "round", battle_id, round, att_power, def_power, odds, roll, eff, tier
##  (the day's one outcome, BattlePairs.verdict), pairs (each fight resolved, BattlePairs.resolve),
##  results (apply_round's), left [{code, side, why}], att, def (who fought it,
##  before anyone left), town, place_x_m, place_y_m} and
## {kind: "end", battle_id, why ("rout_attacker" / "rout_defender" / "emptied" /
##  "rounds": a draw / "withdrawn": the foes' host went home / "truce", "terms_foe",
##  "terms_crown": the envoys agreed, BattleEnvoys.ENDS), winner ("att" / "def" / ""), att, def (the survivors), rounds,
##  town, place_x_m, place_y_m}.
static func prepare_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	for battle: Battle in BattleSystem.edit_all(state):
		BattleRules.freeze(repo, state, battle)
		BattleFormation.ensure(battle)
		BattleDeployment.deploy_day(repo, state, battle)
	events.append_array(BattleMerge.day(repo, state))
	BattleRetreat.withdraw_homeward(repo, state, events)
	SiegeStorm.day(repo, state, events)
	detect(repo, state, events)
	for battle: Battle in BattleSystem.edit_all(state):
		SiegeStorm.close_in(repo, state, battle)
	return events


## Contact discovery after another substep never repeats daily withdrawals.
static func discover_contacts(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	detect(repo, state, events)
	return events
