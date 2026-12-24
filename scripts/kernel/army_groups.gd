class_name ArmyGroups
extends RefCounted
## Armies as SELECTION GROUPS:
## a named set of the crown's land regiments selected together.
## Not a merged force — every regiment keeps its own march, supply and battle;
## no rule reads a group. A regiment is in at most one group, and a group of
## fewer than `army_group_min_members` live members dissolves.


## One group, in `state.army_groups` under its id.
class Group:
	extends StateRecord

	const ALWAYS: Array[String] = ["name", "members", "formed_tick", "formed_day"]

	var name := ""
	## The regiments' codes, in the order they were given.
	var members: Array[String] = []
	var formed_tick := 0
	var formed_day := 0


	func _always() -> Array[String]:
		return ALWAYS


	static func edit_of(state: GameState, id: String) -> Group:
		return StateRecord.edit(state.army_groups, id)


	func lose(code: String) -> void:
		touch()
		members.erase(code)


## A group formed, and the id it stands under.
class Formed:
	extends Answer

	var id := ""


	static func none(why: Dictionary) -> Formed:
		var formed := Formed.new()
		formed.error = why
		return formed


## What a card shows of a group.
class Summary:
	extends RefCounted

	var id := ""
	var name := ""
	var codes: Array[String] = []
	## The regiments' names, in the order of `codes`.
	var labels: Array[String] = []
	var men := 0
	## What the slowest of them covers in a day.
	var slowest_km := 0.0


## Whether `code` may stand in a group: a live land regiment of the player's
## realm that takes the king's orders (HouseLevies.is_kings).
static func eligible(repo: DataRepository, state: GameState, code: String) -> bool:
	var r := Units.row(repo, code, state)
	return not r.is_empty() and state.regiments.has(code) \
		and String(r.get("is_naval", "0")) != "1" \
		and String(r.get("kingdom_code", "")) == repo.resolve_realm("player_realm") \
		and ArmySystem.living_count(repo, state, code) > 0 \
		and HouseLevies.is_kings(repo, state, code)


## The group `code` stands in, "" for none.
static func group_of(state: GameState, code: String) -> String:
	for id: String in state.army_groups:
		if code in state.army_groups[id].members:
			return id
	return ""


## A new group of `codes` (the eligible ones, in the order given). Each leaves
## its old group first.
static func form(repo: DataRepository, state: GameState, codes: Array, reason: Variant) -> Formed:
	var members: Array[String] = []
	for c: Variant in codes:
		if eligible(repo, state, String(c)) and not members.has(String(c)):
			members.append(String(c))
	if members.size() < int(repo.bal("army_group_min_members")):
		return Formed.none(Msg.make("order.refused.army_too_small", {"need": int(repo.bal("army_group_min_members"))}))
	var used: Array = []
	for id: String in state.army_groups:
		used.append(state.army_groups[id].name)
	var name := ""
	for n: String in repo.army_group_names:
		if not used.has(n):
			name = n
			break
	if name == "":
		return Formed.none(Msg.make("order.refused.army_names_used"))
	for c: String in members:
		leave(repo, state, c, Msg.make("army.group.reason.joined", {"army": name}))
	state.army_group_next_id += 1
	var formed := Formed.new()
	formed.id = str(state.army_group_next_id)
	var group := Group.new()
	group.name = name
	group.members = members
	group.formed_tick = state.tick
	group.formed_day = state.day
	state.army_groups[formed.id] = group
	_log(repo, state, formed.id, "formed", ",".join(members), reason)
	return formed


## Remove group `id` (its regiments stand alone again).
static func disband(repo: DataRepository, state: GameState, id: String, reason: Variant) -> bool:
	if not state.army_groups.has(id):
		return false
	state.army_groups.erase(id)
	_log(repo, state, id, "disbanded", "", reason)
	return true


## `code` leaves its group, which dissolves when too few remain.
static func leave(repo: DataRepository, state: GameState, code: String, reason: Variant) -> void:
	var id := group_of(state, code)
	if id == "":
		return
	Group.edit_of(state, id).lose(code)
	_log(repo, state, id, "left", code, reason)
	_dissolve_if_small(repo, state, id)


## Drop every member no longer eligible (destroyed, lost, gone to sea), in id
## and member order; dissolve the groups left too small.
static func reconcile(repo: DataRepository, state: GameState) -> void:
	var ids := state.army_groups.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))
	for id: String in ids:
		for c: String in state.army_groups[id].members.duplicate():
			if not eligible(repo, state, c):
				Group.edit_of(state, id).lose(c)
				_log(repo, state, id, "left", c, Msg.make("army.group.reason.not_under_arms"))
		_dissolve_if_small(repo, state, id)


## What a card shows of group `id`; null for none.
static func summary(repo: DataRepository, state: GameState, id: String) -> Summary:
	if not state.army_groups.has(id):
		return null
	var out := Summary.new()
	out.id = id
	out.name = state.army_groups[id].name
	out.codes.assign(state.army_groups[id].members)
	var slowest := -1.0
	for c in out.codes:
		out.labels.append(String(Units.row(repo, c, state).get("label", c)))
		out.men += ArmySystem.living_count(repo, state, c)
		var km := ArmyRoute.speed_km_per_day(repo, state, c)
		slowest = km if slowest < 0.0 else minf(slowest, km)
	out.slowest_km = maxf(slowest, 0.0)
	return out


static func _dissolve_if_small(repo: DataRepository, state: GameState, id: String) -> void:
	if state.army_groups[id].members.size() < int(repo.bal("army_group_min_members")):
		state.army_groups.erase(id)
		_log(repo, state, id, "dissolved", "", Msg.make("army.group.reason.too_few"))


static func _log(repo: DataRepository, state: GameState, id: String, change: String, codes: String, reason: Variant) -> void:
	state.army_group_log.append({"tick": state.tick, "day": state.day, "group": id, "change": change,
		"codes": codes, "reason": reason})
	var keep := int(repo.bal("army_group_log_keep"))
	if state.army_group_log.size() > keep:
		state.army_group_log = state.army_group_log.slice(state.army_group_log.size() - keep)
