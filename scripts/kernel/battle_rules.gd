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
	for side: String in BattleSystem.SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		var code := String(codes[0]) if not codes.is_empty() else ""
		representatives.set(side, code)
		for id: String in repo.parley_clauses:
			var row: Dictionary = repo.parley_clauses[id]
			var law := LawSystem.received(repo, state, String(row["law"]), code)
			received.of(side)[id] = law.clone() as LawVersion
			var policies := {}
			for pair: String in String(row["policy_map"]).split("|", false):
				var parts := pair.split(":")
				policies[parts[0]] = parts[1]
			proposals.of(side)[id] = ParleyTerms.Term.from_dict({"policy": String(policies.get(law.value, "unspecified")),
				"scope": String(row["scope"]), "until_day": 0, "end_condition": "battle_end", "conditions": {}})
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
		battle.talk.parley.parties = __members(battle)


static func __members(battle: Battle) -> ParleyTerms.Parties:
	var parties := ParleyTerms.Parties.new()
	for side: String in BattleSystem.SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		parties.of(side).assign(codes)
	return parties


## Every agreement the battle carries: its own, then each absorbed source's (in id order).
static func agreements(battle: Battle) -> Array[ParleyTerms]:
	var out: Array[ParleyTerms] = []
	if battle == null:
		return out
	if battle.talk.parley != null:
		out.append(__with_parties(battle))
	var ids: Array = (battle.sources as Dictionary).keys()
	ids.sort()
	for id: Variant in ids:
		var parley := battle.sources[id].talk.parley
		if parley != null:
			out.append(parley)
	return out


## The battle's own agreement with its parties named. It is read, never written: a parley saved
## without them is filled by the next writer of the battle (ensure_parties).
static func __with_parties(battle: Battle) -> ParleyTerms:
	var parley := battle.talk.parley
	if parley.parties != null:
		return parley
	var named := parley.clone() as ParleyTerms
	named.parties = __members(battle)
	return named


## True when an agreement that sets `clause` to `policy` binds one of `members`. With a `target` the target
## must be a party on the agreement's other side; without one the object cannot be confirmed, so it applies.
static func binds(battle: Battle, clause: String, policy: String, today: int, members: Array, target: String) -> bool:
	return binds_in(agreements(battle), clause, policy, today, members, target)


## `binds` over the agreements themselves, as a battle's record keeps them.
static func binds_in(parleys: Array[ParleyTerms], clause: String, policy: String, today: int, members: Array, target: String) -> bool:
	for parley in parleys:
		if _policy(parley, clause, today) != policy or parley.parties == null:
			continue
		for code: String in members:
			for side: String in BattleSystem.SIDES:
				if not code in parley.parties.of(side):
					continue
				var other := "def" if side == "att" else "att"
				if target == "" or target in parley.parties.of(other):
					return true
	return false


static func _policy(parley: ParleyTerms, clause: String, today: int) -> String:
	var term: ParleyTerms.Term = parley.agreed.get(clause)
	if term == null or (term.until_day > 0 and today > term.until_day):
		return ""
	return term.policy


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
		if LawSystem.received(repo, state, "quarter", code).value == "give":
			actions.erase("red_flag")
		if LawSystem.received(repo, state, "own_surrender", code).value == "forbid":
			actions.erase("surrender")
		if LawSystem.received(repo, state, "battle_tactics", code).value == "restrained":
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
	var parley := battle.talk.parley
	var agreed: Array = []
	var rejected: Array = []
	for id: String in repo.parley_clauses:
		var row: Dictionary = repo.parley_clauses[id]
		var label: Variant = DataRepository.authored(row, "label")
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
