class_name BattleMerge
extends RefCounted
## Compatible live battles join on actual close group contact or lawful
## ranged fire across their fronts. The
## lower id survives (the other stays an alias in `GameState.battle_aliases`),
## unless only the other holds a town: an assault stays linked to its town.
## Units are unioned by allegiance; every per-unit and accumulated record is
## carried over without re-running anything. The absorbed battle's side-level
## state is kept verbatim in `survivor.sources[<id>]` until the unified
## commander and source-scoped terms land (P4.4e2/e3).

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
		var seen := {}   # this pass's reads (`mergeable`); a merge starts another pass
		var ids: Array = state.battles.map(func(b: Dictionary) -> int: return int(b["id"]))
		ids.sort()
		for i: int in ids.size():
			for j: int in range(i + 1, ids.size()):
				var a := BattleSystem.battle_by_id(state, int(ids[i]))
				var b := BattleSystem.battle_by_id(state, int(ids[j]))
				if mergeable(repo, state, a, b, seen):
					events.append(fold_battles(repo, state, a, b))
					again = true
					break
			if again:
				break
	return events


## True when `a` and `b` (a.id < b.id) may merge: neither mid-round, not two
## towns, every side occupied, and an actual contact between compatible allegiances.
## `seen` keeps what a pass over many pairs reads of one battle (while no state changes):
## whether its rows stand (battle id) and each unit's rows' bounds ("id:unit").
static func mergeable(repo: DataRepository, state: GameState, a: Dictionary, b: Dictionary, seen: Dictionary = {}) -> bool:
	if a.is_empty() or b.is_empty() or int(a["id"]) == int(b["id"]):
		return false
	if String(a.get("town", "")) != "" and String(b.get("town", "")) != "":
		return false
	for battle: Dictionary in [a, b]:
		if not (battle.get("pending_round", {}) as Dictionary).is_empty():
			return false
		var id := int(battle["id"])
		if not seen.has(id):
			seen[id] = BattleGroups.placement(repo, state, battle).ok
		if not seen[id]:
			return false
		for side: String in BattleSystem.SIDES:
			if (battle[side] as Array).is_empty():
				return false
	if not _compatible(repo, state, a, b):
		return false
	var reach := int(repo.bal("battle_group_contact_m"))
	for ua: String in _units(a):
		for ub: String in _units(b):
			if ArmySystem.is_foe(state, ua) == ArmySystem.is_foe(state, ub):
				continue
			if _apart(_bounds(repo, state, a, ua, seen), _bounds(repo, state, b, ub, seen), reach):
				continue    # no group of one within reach of any of the other
			for ga: Dictionary in a.get("groups", {}).get(ua, []):
				for gb: Dictionary in b.get("groups", {}).get(ub, []):
					if BattleGroups.in_reach(repo, state, ua, ga, ub, gb, reach):
						return true
	return _ranged_contact(repo, state, a, b) or _ranged_contact(repo, state, b, a)


## `code`'s rows in `battle`, as BattleGroupGeometry.envelope: their centres' world-axis
## bounds grown by its piece radius; not ok for a bad piece or row (never told apart then).
static func _bounds(repo: DataRepository, state: GameState, battle: Dictionary, code: String, seen: Dictionary) -> Dictionary:
	var key := "%d:%s" % [int(battle["id"]), code]
	if not seen.has(key):
		var piece := BattleGroups.piece(repo, state, code)
		seen[key] = BattleGroupGeometry.envelope(battle.get("groups", {}).get(code, []), int(piece.radius_m)) if piece.ok \
			else {"ok": false}
	return seen[key]


## True when two units' bounds stand more than `reach` apart on an axis: every pair of their
## groups is then farther than both radii and the reach (BattleGroups.in_reach refuses each).
static func _apart(p: Dictionary, q: Dictionary, reach: int) -> bool:
	return p.ok and q.ok and (int(p.min_x_m) - int(q.max_x_m) > reach or int(q.min_x_m) - int(p.max_x_m) > reach
		or int(p.min_y_m) - int(q.max_y_m) > reach or int(q.min_y_m) - int(p.max_y_m) > reach)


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


static func _ranged_contact(repo: DataRepository, state: GameState, source: Dictionary, other: Dictionary) -> bool:
	for code: String in _units(source):
		if BattleRanged.share(repo, state, code) > 0 and BattleRounds.unit_action(repo, state, source, code)["kind"] == "attack" \
				and int(BattleRanged.counts(repo, state, source, code, "", other)["firing"]) > 0:
			return true
	return false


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
	BattleRules.ensure_parties(survivor)   # P4.4e3: each agreement keeps its own parties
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
	var facings: Dictionary = survivor.get("group_facing", {}).duplicate()
	BattleGroups.refresh(repo, state, survivor)
	survivor["group_facing"].merge(facings, true)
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
	_fold_dicts(survivor, gone, ["personnel_entries", "unit_entries", "unit_formations", "reserves",
		"abandoned_supplies", "event_checks", "groups", "group_facing", "group_anchor_m"])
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
	fold_standoff(survivor, gone, moved)
	if not survivor.has("rites") and gone.has("rites"):   # one parley a battle: a survivor without one takes the absorbed's
		survivor["rites"] = _copy(gone["rites"])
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


## The stand-off (spec 2026-12-03-battle-standoff-and-lanes-design.md): formed days fold
## as a union; a unit of a battle already fought before the stand-off (rounds > 0, no
## flag) counts as formed on day 0, so the merge never stops it fighting.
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


## P4.4e4: a pending side warrant of the absorbed battle (or of one it had absorbed) now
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
