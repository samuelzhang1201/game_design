class_name BattleMerge
extends RefCounted
## Compatible live battles join when blocks of two foes touch across them, or
## one shoots at the other. The lower id survives (the other stays an alias
## in `GameState.battle_aliases`), unless only the other holds a town: an
## assault stays linked to its town. Units are unioned by allegiance; every
## per-unit and accumulated record is carried over without re-running
## anything. The absorbed battle's side-level state is kept verbatim in
## `survivor.sources[<id>]`.

## Side-level keys of the absorbed battle that are NOT folded into the survivor:
## they stay under `sources` (the survivor's own stay as they are).
const SOURCE_KEYS: Array[String] = ["parley", "commanders", "commander_nominees", "commander_nominee_seq", "actions", "formations",
	"routed_side", "inspire_cooldown", "inspire_until", "start_day", "place_x_m", "place_y_m"]


## The day's merges, in id order, repeated until none is left (a survivor is
## checked again against later battles). Returns one `merge` event per merge.
static func day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	var again := true
	while again:
		again = false
		var ids: Array = state.battles.map(func(b: Dictionary) -> int: return int(b["id"]))
		ids.sort()
		for i: int in ids.size():
			for j: int in range(i + 1, ids.size()):
				var a := BattleSystem.battle_by_id(state, int(ids[i]))
				var b := BattleSystem.battle_by_id(state, int(ids[j]))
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
static func mergeable(repo: DataRepository, state: GameState, a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or int(a["id"]) == int(b["id"]):
		return false
	if String(a.get("town", "")) != "" and String(b.get("town", "")) != "":
		return false
	for battle: Dictionary in [a, b]:
		if not (battle.get("pending_round", {}) as Dictionary).is_empty() or battle.has("routed_side") \
				or (battle["att"] as Array).is_empty() or (battle["def"] as Array).is_empty():
			return false
	return __in_contact(repo, state, a, b) and _compatible(repo, state, a, b)


static func __in_contact(repo: DataRepository, state: GameState, a: Dictionary, b: Dictionary) -> bool:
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
static func __shoots_at(repo: DataRepository, state: GameState, battle: Dictionary, code: String, other: Dictionary, foe: String) -> bool:
	return BattleLines.is_shooter(repo, state, code) and BattleEngagement.reaches(repo, state, code, foe) \
		and BattleEngagement.stands(repo, state, battle, code) and Units.can_fight(repo, state, foe) \
		and not battle.get("reserves", {}).has(code) and not bool(Units.record(state, foe).get("captured", false)) \
		and BattleRounds.unit_action(repo, state, battle, code)["kind"] == "attack" \
		and String(BattleTaskSystem.current(state, code).get("request", {}).get("target_unit", "")) in ["", foe] \
		and BattleEngagement.lawful(repo, state, battle, code, foe) \
		and not __spared(state, other, code, foe)


## Whether the terms agreed in `battle`, where `foe` is, keep `code` of another field from striking him.
static func __spared(state: GameState, battle: Dictionary, code: String, foe: String) -> bool:
	var clauses := {"ceasefire": "protect"}
	if BattleEngagement.leaving(state, battle, foe):
		clauses.merge({"safe_withdrawal": "protect", "tactics": "restrained"})
	return clauses.keys().any(func(clause: String) -> bool:
		return BattleRules.binds(battle, clause, clauses[clause], state.absolute_day(), [code], foe))


## The allegiance union must preserve every pair's existing realm hostility.
static func _compatible(repo: DataRepository, state: GameState, a: Dictionary, b: Dictionary) -> bool:
	var relations := {"player": repo.resolve_realm("player_realm"), "raider": repo.resolve_realm("raider_realm"),
		"diplomacy": repo.world_table("political", "diplomacy"), "hostile": {}}
	for ua: String in _units(a):
		for ub: String in _units(b):
			var ra := ArmySystem.realm_of(repo, ua, state)
			var rb := ArmySystem.realm_of(repo, ub, state)
			if ra == "" or rb == "" or MarchClearance.hostile(relations, ra, rb) != (ArmySystem.is_foe(state, ua) != ArmySystem.is_foe(state, ub)):
				return false
	return true


static func _units(battle: Dictionary) -> Array:
	var out: Array = []
	for side: String in BattleSystem.SIDES:
		out.append_array(battle[side])
	out.sort()
	return out


## Folds the later battle into the survivor (see the header) and returns the event.
static func fold_battles(repo: DataRepository, state: GameState, a: Dictionary, b: Dictionary) -> Dictionary:
	var survivor := survivor_of(a, b)
	var gone := a if survivor == b else b
	BattleRules.ensure_parties(survivor)   # Each agreement keeps its own parties
	BattleRules.ensure_parties(gone)
	var side_map := side_map_of(state, survivor, gone)
	# union by allegiance: survivor members first, then the absorbed in their old order
	var moved := {}   # absorbed unit -> the side it stood on there
	for side: String in BattleSystem.SIDES:
		for code: String in gone[side]:
			var into := BattleContacts.side_for(state, survivor, code)
			if into != "" and not code in survivor[into]:
				survivor[into].append(code)
				moved[code] = side
	var event := absorb(repo, state, survivor, gone, side_map, moved)
	BattleDeployment.lay_out(repo, state, survivor)
	BattleReport.note(survivor, [event])
	return event


## The lower id survives unless only the other holds a town.
static func survivor_of(a: Dictionary, b: Dictionary) -> Dictionary:
	return b if String(b.get("town", "")) != "" and String(a.get("town", "")) == "" else a


## Absorbed side -> the survivor side its units fall on, by allegiance.
static func side_map_of(state: GameState, survivor: Dictionary, gone: Dictionary) -> Dictionary:
	var side_map := {}
	for side: String in BattleSystem.SIDES:
		for code: String in gone[side]:
			var into := BattleContacts.side_for(state, survivor, code)
			if into != "":
				side_map[side] = into
				break
	return side_map


## Everything but membership and bodies: `moved` (absorbed unit -> its old side) already
## stands in the survivor. Folds records, remaps warrants, aliases and offers, deletes the
## absorbed battle and unifies command. Returns the merge event (not yet noted).
static func absorb(repo: DataRepository, state: GameState, survivor: Dictionary, gone: Dictionary,
		side_map: Dictionary, moved: Dictionary) -> Dictionary:
	var sid := int(survivor["id"])
	var gid := int(gone["id"])
	# the absorbed side-level state, verbatim, plus whatever it had already absorbed
	if not survivor.has("sources"):
		survivor["sources"] = {}
	var source := {}
	for key: String in SOURCE_KEYS:
		if gone.has(key):
			source[key] = _copy(gone[key])
	survivor.sources[str(gid)] = source
	for key: String in gone.get("sources", {}):
		if not survivor.sources.has(key):
			survivor.sources[key] = _copy(gone.sources[key])
	for code: String in moved:   # an absorbed unit keeps the formation it stood in
		var side_old: String = moved[code]
		if not (gone.get("unit_formations", {}) as Dictionary).has(code) and gone.get("formations", {}).has(side_old):
			if not survivor.has("unit_formations"):
				survivor["unit_formations"] = {}
			survivor.unit_formations[code] = _copy(gone.formations[side_old])
	for side: String in BattleSystem.SIDES:
		survivor[side] = _dedupe(survivor[side])
	# a unit that broke in one of the two and has since come to stand in the other fights on
	var stood: Array = (survivor["att"] + survivor["def"]).filter(func(code: String) -> bool:
		return not (gone if moved.has(code) else survivor).get("broken", {}).has(code))
	_fold_dicts(survivor, gone, ["personnel_entries", "unit_entries", "unit_formations", "reserves",
		"abandoned_supplies", "event_checks", "broken", "tactics"])
	for code: String in stood:
		survivor.get("broken", {}).erase(code)
	_fold_lists(survivor, gone, ["reinforcement_evidence", "withdrawal_costs", "event_modifiers", "event_reinforcements",
		"event_reinforcements_consumed", "report_events", "family_changes"])
	for key: String in ["personnel_entries", "unit_entries"]:   # the side an entry names is the merged battle's
		for id: String in survivor.get(key, {}):
			var entry: Dictionary = survivor[key][id]
			var side := BattleRules.side_of(survivor, String(entry.get("unit_code", entry.get("code", ""))))
			if side != "":
				entry["side"] = side
	for key: String in ["reinforcement_evidence"]:
		for entry: Dictionary in survivor.get(key, []):
			var side := BattleRules.side_of(survivor, String(entry.get("unit", "")))
			if side != "":
				entry["side"] = side
	for id: String in survivor.get("abandoned_supplies", {}):
		var cache: Dictionary = survivor.abandoned_supplies[id]
		var side := BattleRules.side_of(survivor, String(cache.get("unit", "")))
		if side != "":
			cache["side"] = side
	for side: String in side_map:
		for code: String in gone.get("brought", {}).get(side, gone[side]):
			BattleBreak.bring(survivor, side_map[side], code)
	fold_standoff(survivor, gone, moved)
	if gone.has("joined_day") and not survivor.has("joined_day"):   # one line already fights: both do
		survivor["joined_day"] = int(gone["joined_day"])
	if not survivor.has("rites") and gone.has("rites"):   # one parley a battle: a survivor without one takes the absorbed's
		survivor["rites"] = _copy(gone["rites"])
	if not survivor.has("hint") and gone.has("hint"):
		survivor["hint"] = _copy(gone["hint"])
	survivor["start_day"] = mini(int(survivor.get("start_day", 0)), int(gone.get("start_day", 0)))
	survivor["rounds"] = maxi(int(survivor.get("rounds", 0)), int(gone.get("rounds", 0)))
	if survivor.has("last_resolved_day") or gone.has("last_resolved_day"):
		survivor["last_resolved_day"] = maxi(int(survivor.get("last_resolved_day", -1)), int(gone.get("last_resolved_day", -1)))
	if survivor.has("deployed_day") or gone.has("deployed_day"):
		survivor["deployed_day"] = maxi(int(survivor.get("deployed_day", -1)), int(gone.get("deployed_day", -1)))
	_remap_warrants(state, gid, side_map)
	# aliases: the absorbed id, and everything that already pointed at it, resolve to the survivor
	for key: String in state.battle_aliases.keys():
		if int(state.battle_aliases[key]) == gid:
			state.battle_aliases[key] = sid
	state.battle_aliases[str(gid)] = sid
	state.battles = state.battles.filter(func(x: Dictionary) -> bool: return int(x["id"]) != gid)
	for token: String in state.battle_events:   # offers made for the absorbed battle belong to the survivor now
		var saved: Dictionary = state.battle_events[token]
		if int(saved.get("battle_id", -1)) == gid:
			saved["battle_id"] = sid
	BattleCommand.unify(repo, state, survivor, source, side_map)
	var event := {"kind": "merge", "battle_id": sid, "absorbed": gid,
		"reason": Msg.make("battle.reason.fronts_touched", {"battle_from": gid, "battle_to": sid})}
	return event


## The stand-off: formed days fold as a union; a unit of a battle already fought before
## the stand-off (rounds > 0, no flag) counts as formed on day 0, so the merge never
## stops it fighting.
static func fold_standoff(survivor: Dictionary, gone: Dictionary, moved: Dictionary) -> void:
	if not survivor.has("standoff") and not gone.has("standoff"): return
	var formed: Dictionary = survivor.get("formed_day", {})
	for code: String in gone.get("formed_day", {}):
		if not formed.has(code): formed[code] = int(gone.formed_day[code])
	for pair: Array in [[survivor, true], [gone, false]]:
		var battle: Dictionary = pair[0]
		if battle.has("standoff") or int(battle.get("rounds", 0)) == 0: continue
		for code: String in _units(battle):
			if bool(pair[1]) and moved.has(code): continue   # it came from the other battle
			if not formed.has(code): formed[code] = 0
	survivor["formed_day"] = formed
	survivor["standoff"] = true


## A pending side warrant of the absorbed battle (or of one it had absorbed) now
## names the survivor side its units stand on; id, cost and courier are untouched. The
## first remap's `from_side` is kept, so a retry with the original request still matches.
static func _remap_warrants(state: GameState, gid: int, side_map: Dictionary) -> void:
	var ids: Array = state.battle_orders.keys()
	ids.sort()
	for id: String in ids:
		var record: Dictionary = state.battle_orders[id]
		var request: Dictionary = record.get("request", {})
		if record.get("status", "") != "pending" or BattleSystem.canonical(state, int(request.get("battle_id", -1))) != gid:
			continue
		var from := String(request.get("side", ""))
		var into := String(side_map.get(from, from))
		if into == from:
			continue
		request["side"] = into
		var note: Dictionary = record.get("merge_remap", {"from_battle": int(request["battle_id"]), "from_side": from})
		note["to_side"] = into
		note["reason"] = Msg.make("army.warrant.side_moved", {"battle_id": gid, "side_from": from, "side_to": into})
		record["merge_remap"] = note


static func _copy(value: Variant) -> Variant:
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


## Dictionary keys of `gone` the survivor lacks are copied; the survivor's own stand.
static func _fold_dicts(survivor: Dictionary, gone: Dictionary, keys: Array) -> void:
	for key: String in keys:
		if not gone.has(key):
			continue
		if not survivor.has(key):
			survivor[key] = {}
		var ids: Array = (gone[key] as Dictionary).keys()
		ids.sort()
		for id: Variant in ids:
			if not (survivor[key] as Dictionary).has(id):
				survivor[key][id] = _copy(gone[key][id])


## List entries of `gone` the survivor lacks are appended in order.
static func _fold_lists(survivor: Dictionary, gone: Dictionary, keys: Array) -> void:
	for key: String in keys:
		if not gone.has(key):
			continue
		if not survivor.has(key):
			survivor[key] = []
		for v: Variant in gone[key]:
			if not v in survivor[key]:
				survivor[key].append(_copy(v))
