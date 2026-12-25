class_name BattleMerge
extends RefCounted
## Compatible live battles join when blocks of two foes touch across them, or
## one shoots at the other. The lower id survives (the other stays an alias
## in `GameState.battle_aliases`), unless only the other holds a town: an
## assault stays linked to its town. Units are unioned by allegiance; every
## per-unit and accumulated record is carried over without re-running
## anything. The absorbed battle's side-level state is kept verbatim in
## `survivor.sources[<id>]`.

## The day's merges, in id order, repeated until none is left (a survivor is
## checked again against later battles). Returns one `merge` event per merge.
static func day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	var again := true
	while again:
		again = false
		var ids: Array = state.battles.map(func(b: Battle) -> int: return b.id)
		ids.sort()
		for i: int in ids.size():
			for j: int in range(i + 1, ids.size()):
				var a := BattleSystem.edit_by_id(state, int(ids[i]))
				var b := BattleSystem.edit_by_id(state, int(ids[j]))
				if mergeable(repo, state, a, b):
					events.append(fold_battles(repo, state, a, b))
					again = true
					break
			if again:
				break
	return events


## True when `a` and `b` (a.id < b.id) may merge: neither mid-round nor already decided (a side of
## it beaten), not two towns, every side occupied, compatible allegiances, and two foes across them
## whose blocks touch or one of whom shoots at the other.
static func mergeable(repo: DataRepository, state: GameState, a: Battle, b: Battle) -> bool:
	if a == null or b == null or a.id == b.id:
		return false
	if a.town != "" and b.town != "":
		return false
	for battle: Battle in [a, b]:
		if battle.pending_round != null or battle.flight.routed_side != "" \
				or (battle.att.units as Array).is_empty() or (battle.def.units as Array).is_empty():
			return false
	return __in_contact(repo, state, a, b) and _compatible(repo, state, a, b)


static func __in_contact(repo: DataRepository, state: GameState, a: Battle, b: Battle) -> bool:
	for ua: String in _units(a):
		for ub: String in _units(b):
			if ArmySystem.is_foe(state, ua) != ArmySystem.is_foe(state, ub) \
					and (BattleCells.touch(repo, Units.at_m(repo, state, ua), Units.at_m(repo, state, ub))
						or __shoots_at(repo, state, a, ua, b, ub) or __shoots_at(repo, state, b, ub, a, ua)):
				return true
	return false


## Whether `code`, a shooter on the attack in `battle` and not held in reserve, has `foe` of the
## battle `other` within its bows' range, free to be struck by the terms of both and by its own
## orders, which may name another foe.
static func __shoots_at(repo: DataRepository, state: GameState, battle: Battle, code: String, other: Battle, foe: String) -> bool:
	return BattleLines.is_shooter(repo, state, code) and BattleEngagement.reaches(repo, state, code, foe) \
		and BattleEngagement.stands(repo, state, battle, code) and Units.can_fight(repo, state, foe) \
		and not battle.ground.reserves.has(code) and not Units.record(state, foe).tie.captured \
		and BattleRounds.unit_action(repo, state, battle, code).kind == "attack" \
		and __may_name(BattleTaskSystem.current(state, code), foe) \
		and BattleEngagement.lawful(repo, state, battle, code, foe) \
		and not __spared(state, other, code, foe)


static func __may_name(task: UnitTask, foe: String) -> bool:
	return task == null or task.request.target_unit in ["", foe]


## Whether the terms agreed in `battle`, where `foe` is, keep `code` of another field from striking him.
static func __spared(state: GameState, battle: Battle, code: String, foe: String) -> bool:
	var clauses := {"ceasefire": "protect"}
	if BattleEngagement.leaving(state, battle, foe):
		clauses.merge({"safe_withdrawal": "protect", "tactics": "restrained"})
	return clauses.keys().any(func(clause: String) -> bool:
		return BattleRules.binds(battle, clause, clauses[clause], state.absolute_day(), [code], foe))


## The allegiance union must preserve every pair's existing realm hostility.
static func _compatible(repo: DataRepository, state: GameState, a: Battle, b: Battle) -> bool:
	var feuds := RealmFeuds.new(repo)
	for ua: String in _units(a):
		for ub: String in _units(b):
			var ra := ArmySystem.realm_of(repo, ua, state)
			var rb := ArmySystem.realm_of(repo, ub, state)
			if ra == "" or rb == "" or feuds.at_war(ra, rb) != (ArmySystem.is_foe(state, ua) != ArmySystem.is_foe(state, ub)):
				return false
	return true


static func _units(battle: Battle) -> Array:
	var out: Array = []
	for side: String in BattleSystem.SIDES:
		out.append_array(battle.side(side).units)
	out.sort()
	return out


## Folds the later battle into the survivor (see the header) and returns the event.
static func fold_battles(repo: DataRepository, state: GameState, a: Battle, b: Battle) -> Dictionary:
	var survivor := survivor_of(a, b)
	var gone: Battle = a if survivor == b else b
	BattleRules.ensure_parties(survivor)   # Each agreement keeps its own parties
	BattleRules.ensure_parties(gone)
	var side_map := side_map_of(state, survivor, gone)
	# union by allegiance: survivor members first, then the absorbed in their old order
	var moved := {}   # absorbed unit -> the side it stood on there
	for side: String in BattleSystem.SIDES:
		for code: String in gone.side(side).units:
			var into := BattleContacts.side_for(state, survivor, code)
			if into != "" and not code in survivor.side(into).units:
				survivor.side(into).units.append(code)
				moved[code] = side
	var event := absorb(repo, state, survivor, gone, side_map, moved)
	BattleDeployment.lay_out(repo, state, survivor)
	BattleReport.note(survivor, [event])
	return event


## The lower id survives unless only the other holds a town.
static func survivor_of(a: Battle, b: Battle) -> Battle:
	return b if b.town != "" and a.town == "" else a


## Absorbed side -> the survivor side its units fall on, by allegiance.
static func side_map_of(state: GameState, survivor: Battle, gone: Battle) -> Dictionary:
	var side_map := {}
	for side: String in BattleSystem.SIDES:
		for code: String in gone.side(side).units:
			var into := BattleContacts.side_for(state, survivor, code)
			if into != "":
				side_map[side] = into
				break
	return side_map


## Everything but membership and bodies: `moved` (absorbed unit -> its old side) already
## stands in the survivor. Folds records, remaps warrants, aliases and offers, deletes the
## absorbed battle and unifies command. Returns the merge event (not yet noted).
static func absorb(repo: DataRepository, state: GameState, survivor: Battle, gone: Battle,
		side_map: Dictionary, moved: Dictionary) -> Dictionary:
	var sid := survivor.id
	var gid := gone.id
	# what the absorbed battle's sides had, plus whatever it had already absorbed
	var source := __kept(gone)
	survivor.sources[str(gid)] = source
	for key: String in gone.sources:
		if not survivor.sources.has(key):
			survivor.sources[key] = gone.sources[key].clone() as Battle.Absorbed
	for code: String in moved:   # an absorbed unit keeps the formation it stood in
		var side_old: String = moved[code]
		if not gone.conduct.unit_formations.has(code) and gone.side(side_old).formation != null:
			survivor.conduct.unit_formations[code] = gone.side(side_old).formation.clone() as Battle.Formation
	for side: String in BattleSystem.SIDES:
		survivor.side(side).units.assign(_dedupe(survivor.side(side).units))
	# a unit that broke in one of the two and has since come to stand in the other fights on
	var stood: Array = (survivor.att.units + survivor.def.units).filter(func(code: String) -> bool:
		return not (gone if moved.has(code) else survivor).flight.broken.has(code))
	_fold_dict(survivor.book.personnel_entries, gone.book.personnel_entries)
	_fold_dict(survivor.book.unit_entries, gone.book.unit_entries)
	_fold_dict(survivor.conduct.unit_formations, gone.conduct.unit_formations)
	_fold_dict(survivor.ground.reserves, gone.ground.reserves)
	_fold_dict(survivor.flight.abandoned_supplies, gone.flight.abandoned_supplies)
	_fold_dict(survivor.happenings.event_checks, gone.happenings.event_checks)
	_fold_dict(survivor.flight.broken, gone.flight.broken)
	if gone.conduct.tactics != null:
		if survivor.conduct.tactics == null:
			survivor.conduct.tactics = {}
		_fold_dict(survivor.conduct.tactics, gone.conduct.tactics)
	for code: String in stood:
		survivor.flight.broken.erase(code)
	_fold_list(survivor.happenings.reinforcement_evidence, gone.happenings.reinforcement_evidence)
	_fold_list(survivor.flight.withdrawal_costs, gone.flight.withdrawal_costs)
	_fold_list(survivor.happenings.event_modifiers, gone.happenings.event_modifiers)
	_fold_list(survivor.happenings.event_reinforcements, gone.happenings.event_reinforcements)
	_fold_list(survivor.happenings.event_reinforcements_consumed, gone.happenings.event_reinforcements_consumed)
	_fold_list(survivor.book.report_events, gone.book.report_events)
	_fold_list(survivor.book.family_changes, gone.book.family_changes)
	for entry: BattleRecord.PersonnelEntry in survivor.book.personnel_entries.values():   # the side an entry names is the merged battle's
		var side := BattleRules.side_of(survivor, entry.unit_code)
		if side != "":
			entry.side = side
	for entry: BattleRecord.UnitEntry in survivor.book.unit_entries.values():
		var side := BattleRules.side_of(survivor, entry.code)
		if side != "":
			entry.side = side
	for arrival in survivor.happenings.reinforcement_evidence:
		var side := BattleRules.side_of(survivor, arrival.unit)
		if side != "":
			arrival.side = side
	for id: String in survivor.flight.abandoned_supplies:
		var cache: Dictionary = survivor.flight.abandoned_supplies[id]
		var side := BattleRules.side_of(survivor, String(cache.get("unit", "")))
		if side != "":
			cache["side"] = side
	for side: String in side_map:
		for code: String in gone.side(side).counted():
			BattleBreak.bring(survivor, side_map[side], code)
	fold_standoff(survivor, gone, moved)
	if gone.ground.joined_day >= 0 and not survivor.ground.joined_day >= 0:   # one line already fights: both do
		survivor.ground.joined_day = int(gone.ground.joined_day)
	if survivor.talk.rites == null and gone.talk.rites != null:   # one parley a battle: a survivor without one takes the absorbed's
		survivor.talk.rites = gone.talk.rites.clone() as BattleRite
	if survivor.conduct.hint == null and gone.conduct.hint != null:
		survivor.conduct.hint = gone.conduct.hint.clone() as Battle.Hint
	survivor.start_day = mini(survivor.start_day, gone.start_day)
	survivor.rounds = maxi(survivor.rounds, gone.rounds)
	if survivor.last_resolved_day >= 0 or gone.last_resolved_day >= 0:
		survivor.last_resolved_day = maxi(int(survivor.last_resolved_day), int(gone.last_resolved_day))
	if survivor.ground.deployed_day >= 0 or gone.ground.deployed_day >= 0:
		survivor.ground.deployed_day = maxi(int(survivor.ground.deployed_day), int(gone.ground.deployed_day))
	_remap_warrants(state, gid, side_map)
	# aliases: the absorbed id, and everything that already pointed at it, resolve to the survivor
	for key: String in state.battle_aliases.keys():
		if int(state.battle_aliases[key]) == gid:
			state.battle_aliases[key] = sid
	state.battle_aliases[str(gid)] = sid
	state.battles = state.battles.filter(func(x: Battle) -> bool: return x.id != gid)
	for token: String in state.battle_events:   # offers made for the absorbed battle belong to the survivor now
		if state.battle_events[token].battle_id == gid:
			BattleEvent.edit_of(state, token).battle_id = sid
	BattleCommand.unify(repo, state, survivor, source, side_map)
	var event := {"kind": "merge", "battle_id": sid, "absorbed": gid,
		"reason": Msg.make("battle.reason.fronts_touched", {"battle_from": gid, "battle_to": sid})}
	return event


## What `gone`'s sides had that is not folded into the survivor, which keeps its own: their
## orders, commanders and formations, its terms, and where and when it began. Its units and
## those it brought are folded.
static func __kept(gone: Battle) -> Battle.Absorbed:
	var kept := Battle.Absorbed.new()
	kept.start_day = gone.start_day
	kept.spot = gone.spot.clone() as Battle.Spot if gone.spot != null else null
	kept.talk.parley = gone.talk.parley.clone() as ParleyTerms if gone.talk.parley != null else null
	kept.flight.routed_side = gone.flight.routed_side
	for side: String in BattleSystem.SIDES:
		var had := gone.side(side).clone() as Battle.Side
		had.units.clear()
		had.brought = null
		if side == "att":
			kept.att = had
		else:
			kept.def = had
	return kept


## The stand-off: formed days fold as a union; a unit of a battle already fought before
## the stand-off (rounds > 0, no flag) counts as formed on day 0, so the merge never
## stops it fighting.
static func fold_standoff(survivor: Battle, gone: Battle, moved: Dictionary) -> void:
	if not survivor.ground.standoff and not gone.ground.standoff: return
	var formed: Dictionary = survivor.ground.formed_day
	for code: String in gone.ground.formed_day:
		if not formed.has(code): formed[code] = int(gone.ground.formed_day[code])
	for pair: Array in [[survivor, true], [gone, false]]:
		var battle: Battle = pair[0]
		if battle.ground.standoff or battle.rounds == 0: continue
		for code: String in _units(battle):
			if bool(pair[1]) and moved.has(code): continue   # it came from the other battle
			if not formed.has(code): formed[code] = 0
	survivor.ground.formed_day = formed
	survivor.ground.standoff = true


## A pending side warrant of the absorbed battle (or of one it had absorbed) now
## names the survivor side its units stand on; id, cost and courier are untouched. The
## first remap's `from_side` is kept, so a retry with the original request still matches.
static func _remap_warrants(state: GameState, gid: int, side_map: Dictionary) -> void:
	var ids: Array = state.battle_orders.keys()
	ids.sort()
	for id: String in ids:
		var order: BattleOrder = state.battle_orders[id]
		if order.status != BattleOrder.PENDING or BattleSystem.canonical(state, order.request.battle_id) != gid:
			continue
		var from := order.request.side
		var into := String(side_map.get(from, from))
		if into == from:
			continue
		order = BattleOrder.edit_of(state, id)
		order.request.side = into
		if order.merge_remap == null:
			order.merge_remap = BattleOrder.Remap.new(order.request.battle_id, from)
		order.merge_remap.to_side = into
		order.merge_remap.reason = Msg.make("army.warrant.side_moved", {"battle_id": gid, "side_from": from, "side_to": into})


static func _copy(value: Variant) -> Variant:
	if value is StateRecord:
		return (value as StateRecord).clone()
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value


## `list` without repeats, first occurrence kept.
static func _dedupe(list: Array) -> Array:
	var out: Array = []
	for v: Variant in list:
		if not v in out:
			out.append(v)
	return out


## The entries of `from` that `into` lacks are copied; its own stand.
static func _fold_dict(into: Dictionary, from: Dictionary) -> void:
	var ids: Array = from.keys()
	ids.sort()
	for id: Variant in ids:
		if not into.has(id):
			into[id] = _copy(from[id])


## The entries of `from` that `into` lacks are appended in order.
static func _fold_list(into: Array, from: Array) -> void:
	var had := into.map(__plain)
	for v: Variant in from:
		if not __plain(v) in had:
			into.append(_copy(v))
			had.append(__plain(v))


## A record as its row: two are repeats when their rows are equal.
static func __plain(value: Variant) -> Variant:
	return (value as StateRecord).to_dict() if value is StateRecord else value
