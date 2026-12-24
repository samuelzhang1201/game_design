class_name BattleRules
extends RefCounted

## Conditions are normalized by the caller; every field must agree.
static func negotiate(ours: Dictionary, theirs: Dictionary) -> Dictionary:
	ours = ours.duplicate(true)
	theirs = theirs.duplicate(true)
	var agreed := {}
	var rejected := {}
	var ids := ours.keys()
	for id: String in theirs:
		if not id in ids:
			ids.append(id)
	ids.sort()
	for id: String in ids:
		if ours.has(id) and theirs.has(id) and ours[id] == theirs[id]:
			agreed[id] = ours[id].duplicate(true) if ours[id] is Dictionary else ours[id]
		else:
			rejected[id] = {"ours": ours.get(id), "theirs": theirs.get(id),
				"reason": Msg.make("battle.reason.parley_differs")}
	return {"agreed": agreed, "rejected": rejected}

## Freeze once at contact. Later laws, commanders and reinforcements inherit it.
static func freeze(repo: DataRepository, state: GameState, battle: Battle) -> void:
	if not battle.talk.parley.is_empty():
		ensure_parties(battle)
		return
	var proposals := {}
	var received := {}
	var representatives := {}
	for side: String in BattleSystem.SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		var code := String(codes[0]) if not codes.is_empty() else ""
		representatives[side] = code
		proposals[side] = {}
		received[side] = {}
		for id: String in repo.parley_clauses:
			var row: Dictionary = repo.parley_clauses[id]
			var law := LawSystem.received(repo, state, String(row["law"]), code)
			received[side][id] = law
			var policies := {}
			for pair: String in String(row["policy_map"]).split("|", false):
				var parts := pair.split(":")
				policies[parts[0]] = parts[1]
			proposals[side][id] = {"policy": String(policies.get(law["value"], "unspecified")),
				"scope": String(row["scope"]), "until_day": 0, "end_condition": "battle_end", "conditions": {}}
	var result := negotiate(proposals["att"], proposals["def"])
	result["battle_id"] = battle.id
	result["received"] = received
	result["representatives"] = representatives
	result["proposals"] = proposals
	result["reason"] = Msg.make("battle.reason.parley")
	battle.talk.parley = result
	ensure_parties(battle)


## An agreement binds only the units that were its parties (the sides' members at contact, plus
## the reinforcements that joined that battle). A parley saved without them takes the battle's current members.
static func ensure_parties(battle: Battle) -> void:
	var parley: Dictionary = battle.talk.parley
	if parley.is_empty() or parley.has("parties"):
		return
	var parties := {}
	for side: String in BattleSystem.SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		parties[side] = codes
	parley["parties"] = parties


## Every agreement the battle carries: its own, then each absorbed source's (in id order).
static func _agreements(battle: Battle) -> Array:
	var out: Array = []
	if battle == null:
		return out
	if not battle.talk.parley.is_empty():
		out.append(__with_parties(battle))
	var ids: Array = (battle.sources as Dictionary).keys()
	ids.sort()
	for id: Variant in ids:
		var parley: Dictionary = battle.sources[id].talk.parley
		if not parley.is_empty():
			out.append(parley)
	return out


## The battle's own agreement with its parties named. It is read, never written: a parley saved
## without them is filled by the next writer of the battle (ensure_parties).
static func __with_parties(battle: Battle) -> Dictionary:
	var parley: Dictionary = battle.talk.parley
	if parley.is_empty() or parley.has("parties"):
		return parley
	var named := Battle.new()
	named.att.units = battle.att.units.duplicate()
	named.def.units = battle.def.units.duplicate()
	named.talk.parley = parley.duplicate()
	ensure_parties(named)
	return named.talk.parley


## True when an agreement that sets `clause` to `policy` binds one of `members`. With a `target` the target
## must be a party on the agreement's other side; without one the object cannot be confirmed, so it applies.
static func binds(battle: Battle, clause: String, policy: String, today: int, members: Array, target: String) -> bool:
	for parley: Dictionary in _agreements(battle):
		if _policy(parley, clause, today) != policy:
			continue
		var parties: Dictionary = parley.get("parties", {})
		for code: String in members:
			for side: String in BattleSystem.SIDES:
				if not code in parties.get(side, []):
					continue
				var other := "def" if side == "att" else "att"
				if target == "" or target in parties.get(other, []):
					return true
	return false


static func _policy(parley: Dictionary, clause: String, today: int) -> String:
	var term: Dictionary = parley.get("agreed", {}).get(clause, {})
	if term.is_empty() or (int(term.get("until_day", 0)) > 0 and today > int(term["until_day"])):
		return ""
	return String(term.get("policy", ""))


## A live own law may be stricter; it can never revoke a shared obligation.
static func legal_actions(repo: DataRepository, state: GameState, battle_id: int, side: String, unit := "", target := "") -> Array[String]:
	var battle := BattleSystem.battle_by_id(state, battle_id)
	if battle == null or not side in BattleSystem.SIDES or (battle.side(side).units as Array).is_empty():
		return []
	if unit != "" and not unit in battle.side(side).units:
		return []
	var members: Array = battle.side(side).units if unit == "" else [unit]
	var actions: Array[String] = ["attack", "hold", "inspire", "retreat", "surrender", "pursue", "charge", "red_flag"]
	for code: String in members:
		if LawSystem.received(repo, state, "quarter", code)["value"] == "give":
			actions.erase("red_flag")
		if LawSystem.received(repo, state, "own_surrender", code)["value"] == "forbid":
			actions.erase("surrender")
		if LawSystem.received(repo, state, "battle_tactics", code)["value"] == "restrained":
			actions.erase("charge")
			actions.erase("pursue")
	for code: String in members:
		if DevelopmentSystem.flag(repo, state, ArmySystem.realm_of(repo, code, state), "honour_bound"):
			actions.erase("red_flag")
	var today := state.absolute_day()
	if binds(battle, "surrender", "accept", today, members, target):
		actions.erase("red_flag")
	if binds(battle, "tactics", "restrained", today, members, target):
		actions.erase("charge")
		actions.erase("pursue")
	var ceasefire := binds(battle, "ceasefire", "protect", today, members, target)
	if ceasefire or binds(battle, "safe_withdrawal", "protect", today, members, target):
		actions.erase("pursue")
		if ceasefire:
			actions.erase("attack")
			actions.erase("charge")
	return actions

static func side_of(battle: Battle, code: String) -> String:
	if battle == null:
		return ""
	for side: String in BattleSystem.SIDES:
		if code in battle.side(side).units:
			return side
	return ""


## A side's version of a clause: its decree, or the founding law.
static func _law_version(decree_id: int) -> Dictionary:
	return Msg.make("battle.agreements.decree", {"decree": decree_id}) if decree_id > 0 else Msg.make("battle.agreements.founding_law")


## The parley's terms as the commanders carry them, a message ("" for none).
static func summary(repo: DataRepository, battle: Battle) -> Variant:
	var parley: Dictionary = battle.talk.parley
	var agreed: Array = []
	var rejected: Array = []
	for id: String in repo.parley_clauses:
		var row: Dictionary = repo.parley_clauses[id]
		var label: Variant = DataRepository.authored(row, "label")
		var a: Dictionary = parley.get("received", {}).get("att", {}).get(id, {})
		var d: Dictionary = parley.get("received", {}).get("def", {}).get(id, {})
		if a.is_empty() or d.is_empty():
			continue
		var versions: Variant = ""
		if int(a["decree_id"]) > 0 or int(d["decree_id"]) > 0:
			versions = Msg.make("battle.agreements.versions", {"attacker": _law_version(int(a["decree_id"])), "defender": _law_version(int(d["decree_id"]))})
		if parley.get("agreed", {}).has(id):
			var term: Dictionary = parley["agreed"][id]
			agreed.append(Msg.make("battle.agreements.agreed_line", {"clause": label, "policy": Msg.make("battle.policy." + String(term["policy"])), "versions": versions}))
		else:
			rejected.append(Msg.make("battle.agreements.rejected_line", {"clause": label, "versions": versions,
				"why": parley.get("rejected", {}).get(id, {}).get("reason", Msg.make("battle.agreements.no_proposal"))}))
	var lines: Array = []
	if not agreed.is_empty() or not rejected.is_empty():
		lines.append(Msg.make("battle.agreements.header"))
	if not agreed.is_empty():
		lines.append(Msg.make("battle.agreements.agreed", {"lines": agreed}))
	if not rejected.is_empty():
		lines.append(Msg.make("battle.agreements.not_agreed", {"lines": rejected}))
	return "" if lines.is_empty() else Msg.make("battle.agreements.text", {"lines": lines})


## Bilateral terms are public; enemy strength and private policies stay out.
static func encounter_view(repo: DataRepository, state: GameState, battle: Battle) -> Dictionary:
	var view := {"agreements": summary(repo, battle), "regiment": "", "battle_id": battle.id}
	for side: String in BattleSystem.SIDES:
		for code: String in battle.side(side).units:
			if ArmySystem.is_foe(state, code):
				continue
			view["regiment"] = code
			return view
	return view
