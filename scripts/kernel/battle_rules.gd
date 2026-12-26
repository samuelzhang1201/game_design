class_name BattleRules
extends RefCounted

## Conditions are normalized by the caller; every field must agree. The `agreed` and
## `rejected` of the terms it answers.
static func negotiate(ours: Dictionary[String, ParleyTerms.Term], theirs: Dictionary[String, ParleyTerms.Term]) -> ParleyTerms:
	var out := ParleyTerms.new()
	# both are saved though one is empty
	out.keep("agreed")
	out.keep("rejected")
	var ids: Array = ours.keys()
	for id: String in theirs:
		if not id in ids:
			ids.append(id)
	ids.sort()
	for id: String in ids:
		if ours.has(id) and theirs.has(id) and ours[id].same_as(theirs[id]):
			out.agreed[id] = ours[id].clone() as ParleyTerms.Term
		else:
			var split := ParleyTerms.Split.new()
			split.ours = ours[id].clone() as ParleyTerms.Term if ours.has(id) else null
			split.theirs = theirs[id].clone() as ParleyTerms.Term if theirs.has(id) else null
			split.reason = Msg.make("battle.reason.parley_differs")
			out.rejected[id] = split
	return out

## Freeze once at contact. Later laws, commanders and reinforcements inherit it.
static func freeze(repo: DataRepository, state: GameState, battle: Battle) -> void:
	if battle.talk.parley != null:
		ensure_parties(battle)
		return
	var proposals := ParleyTerms.Proposals.new()
	var received := ParleyTerms.Received.new()
	var representatives := ParleyTerms.Representatives.new()
	for side: String in Battle.SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		var code := String(codes[0]) if not codes.is_empty() else ""
		representatives.set(side, code)
		for id: String in repo.parley_clauses:
			var clause := repo.parley_clauses[id]
			var law := CampLaws.received(repo, state, clause.law, code)
			received.of(side)[id] = law.clone() as LawVersion
			proposals.of(side)[id] = ParleyTerms.Term.from_dict({"policy": clause.policies.get(law.value, "unspecified"),
				"scope": clause.scope, "until_day": 0, "end_condition": "battle_end", "conditions": {}})
	var terms := negotiate(proposals.att, proposals.def)
	terms.battle_id = battle.id
	terms.received = received
	terms.representatives = representatives
	terms.proposals = proposals
	terms.reason = Msg.make("battle.reason.parley")
	battle.talk.parley = terms
	ensure_parties(battle)


## An agreement binds only the units that were its parties (the sides' members at contact, plus
## the reinforcements that joined that battle). A parley saved without them takes the battle's current members.
static func ensure_parties(battle: Battle) -> void:
	if battle.talk.parley != null and battle.talk.parley.parties == null:
		battle.talk.parley.parties = Battle.members_of(battle)


## A live own law may be stricter; it can never revoke a shared obligation.
static func legal_actions(repo: DataRepository, state: GameState, battle_id: int, side: String, unit := "", target := "") -> Array[String]:
	var battle := Battle.by_id(state, battle_id)
	if battle == null or not side in Battle.SIDES or (battle.side(side).units as Array).is_empty():
		return []
	if unit != "" and not unit in battle.side(side).units:
		return []
	var members: Array = battle.side(side).units if unit == "" else [unit]
	var actions: Array[String] = ["attack", "hold", "inspire", "retreat", "surrender", "pursue", "charge", "red_flag"]
	for code: String in members:
		if CampLaws.received(repo, state, "quarter", code).value == "give":
			actions.erase("red_flag")
		if CampLaws.received(repo, state, "own_surrender", code).value == "forbid":
			actions.erase("surrender")
		if CampLaws.received(repo, state, "battle_tactics", code).value == "restrained":
			actions.erase("charge")
			actions.erase("pursue")
	for code: String in members:
		if DevelopmentSystem.flag(repo, state, ArmySystem.realm_of(repo, code, state), "honour_bound"):
			actions.erase("red_flag")
	var today := state.absolute_day()
	if Battle.binds(battle, "surrender", "accept", today, members, target):
		actions.erase("red_flag")
	if Battle.binds(battle, "tactics", "restrained", today, members, target):
		actions.erase("charge")
		actions.erase("pursue")
	var ceasefire := Battle.binds(battle, "ceasefire", "protect", today, members, target)
	if ceasefire or Battle.binds(battle, "safe_withdrawal", "protect", today, members, target):
		actions.erase("pursue")
		if ceasefire:
			actions.erase("attack")
			actions.erase("charge")
	return actions


## A side's version of a clause: its decree, or the founding law.
static func _law_version(decree_id: int) -> Dictionary:
	return Msg.make("battle.agreements.decree", {"decree": decree_id}) if decree_id > 0 else Msg.make("battle.agreements.founding_law")


## The parley's terms as the commanders carry them, a message ("" for none).
static func summary(repo: DataRepository, battle: Battle) -> Variant:
	var parley := battle.talk.parley
	var agreed: Array = []
	var rejected: Array = []
	for id: String in repo.parley_clauses:
		var label: Variant = repo.parley_clauses[id].named()
		var told := parley.received if parley != null else null
		if told == null or not told.att.has(id) or not told.def.has(id):
			continue
		var a: LawVersion = told.att[id]
		var d: LawVersion = told.def[id]
		var versions: Variant = ""
		if a.decree_id > 0 or d.decree_id > 0:
			versions = Msg.make("battle.agreements.versions", {"attacker": _law_version(a.decree_id), "defender": _law_version(d.decree_id)})
		if parley.agreed.has(id):
			agreed.append(Msg.make("battle.agreements.agreed_line", {"clause": label, "policy": Msg.make("battle.policy." + parley.agreed[id].policy), "versions": versions}))
		else:
			var split: ParleyTerms.Split = parley.rejected.get(id)
			rejected.append(Msg.make("battle.agreements.rejected_line", {"clause": label, "versions": versions,
				"why": split.reason if split != null else Msg.make("battle.agreements.no_proposal")}))
	var lines: Array = []
	if not agreed.is_empty() or not rejected.is_empty():
		lines.append(Msg.make("battle.agreements.header"))
	if not agreed.is_empty():
		lines.append(Msg.make("battle.agreements.agreed", {"lines": agreed}))
	if not rejected.is_empty():
		lines.append(Msg.make("battle.agreements.not_agreed", {"lines": rejected}))
	return "" if lines.is_empty() else Msg.make("battle.agreements.text", {"lines": lines})
