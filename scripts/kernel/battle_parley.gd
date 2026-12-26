class_name BattleParley
extends RefCounted
## The parley before a field battle (docs/design/BATTLE_PARLEY.md): its steps, the envoys
## (BattleEnvoys), then the champions, then the king's rite (BattleKingsRite); and of the champions,
## when their step is due, who may ride, the odds of a duel, what each side's commander does, and the duel. The rules above
## `offer` are pure reads; `offer` and `choose` write the battle's `rites` and what follows.

const KIND := "parley"


## The parley of a battle's day. Once it is over: the champions' `duel`, and the `events` the
## envoys leave the day.
class Offer:
	extends Progress

	var duel: BattleRite.Duel = null
	var events: Array = []


	static func over(p_duel: BattleRite.Duel) -> Offer:
		var offer := Offer.new()
		offer.duel = p_duel
		return offer


## The king's answer to a waiting parley, as taken: the champions' `duel`, or how the envoys'
## `talk` ended, or what the king did (`rite`), with the `events` it leaves the day.
class Reply:
	extends DecisionReply

	var duel: BattleRite.Duel = null
	var talk := {}
	var rite := {}
	var events: Array = []


	static func with_duel(p_status: String, p_duel: BattleRite.Duel) -> Reply:
		var reply := Reply.new(p_status)
		reply.duel = p_duel
		return reply


## "att" or "def": the side holding a unit of the crown (a key of `state.regiments`).
static func crown_side(state: GameState, battle: Battle) -> String:
	for code: String in battle.att.units:
		if state.regiments.has(code):
			return "att"
	return "def"


## The people who may ride for `side`, sorted by id: each unit's commander when he is a
## character, may command that unit, is not the king and the unit is not royal.
static func champions(repo: DataRepository, state: GameState, battle: Battle, side: String) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle.side(side).units:
		var person := UnitRoster.commander_of(state, code)
		if person == "" or person == "you" or out.has(person) or not state.characters.get(person) is Character:
			continue
		if Units.is_royal(repo, code, state):
			continue
		if MilitaryCommanders.eligible_for_unit(repo, state, code, person):
			out.append(person)
	out.sort()
	return out


## `a`'s chance per mille of unhorsing `b`, held between the data's floor and ceiling.
static func odds_permille(repo: DataRepository, a: Character, b: Character) -> int:
	var odds := int(repo.bal("duel_odds_base_permille")) \
		+ int(repo.bal("duel_odds_per_martial_permille")) * (__stat(a.skills, "sk_martial") - __stat(b.skills, "sk_martial")) \
		+ int(repo.bal("duel_odds_per_boldness_permille")) * (__stat(a.attributes, "boldness") - __stat(b.attributes, "boldness")) \
		+ int(repo.bal("duel_odds_per_health_permille")) * (__stat(a.attributes, "health") - __stat(b.attributes, "health"))
	return clampi(odds, int(repo.bal("duel_odds_min_permille")), int(repo.bal("duel_odds_max_permille")))


static func __stat(d: Dictionary, key: String) -> int:
	return int(d.get(key, 50))


## The champion of `side` with the best odds against `foe`, ties by id; "" for none.
static func best_against(repo: DataRepository, state: GameState, battle: Battle, side: String, foe: String) -> String:
	var against: Character = state.characters.get(foe) as Character
	var best := ""
	var best_odds := -1
	for id: String in champions(repo, state, battle, side):
		var odds := odds_permille(repo, state.characters[id], against)
		if odds > best_odds:
			best = id
			best_odds = odds
	return best


## A story character (`story_cast` in commanders.csv) is only ever wounded in a duel.
static func is_story_cast(repo: DataRepository, id: String) -> bool:
	return repo.commissions.has(id) and repo.commissions[id].story_cast


## The champion `side`'s commander sends out unasked, "" for none. The foe's best man is
## the one of highest martial skill (ties by id).
static func calls(repo: DataRepository, state: GameState, battle: Battle, side: String) -> String:
	var other := "def" if side == "att" else "att"
	if side != crown_side(state, battle) and in_cooldown(state, battle, side):
		return ""
	var foe := best_fighter(state, champions(repo, state, battle, other))
	if foe == "":
		return ""
	var mine := best_against(repo, state, battle, side, foe)
	if mine == "" or odds_permille(repo, state.characters[mine], state.characters[foe]) < int(repo.bal("duel_call_odds_permille")):
		return ""
	var chief: Character = state.characters.get((battle.side(side).commander if battle.side(side).commander != "" else mine)) as Character
	if chief == null:
		chief = state.characters[mine]
	return mine if __stat(chief.attributes, "boldness") + __stat(chief.attributes, "temper") >= int(repo.bal("duel_call_spirit")) else ""


## The one of highest martial skill among `ids` (ties by id order given), "" for none.
static func best_fighter(state: GameState, ids: Array[String]) -> String:
	var best := ""
	for id: String in ids:
		if best == "" or __stat((state.characters[id] as Character).skills, "sk_martial") > __stat((state.characters[best] as Character).skills, "sk_martial"):
			best = id
	return best


## True while an enemy host of `side` has its parley cooldown running.
static func in_cooldown(state: GameState, battle: Battle, side: String) -> bool:
	for code: String in battle.side(side).units:
		var row: Regiment = state.foes.get(code)
		var host := row.host if row != null else ""
		var mind := HostMind.of(state, host)
		if mind != null and mind.parley_after_day > state.absolute_day():
			return true
	return false


## Whether `person` takes up a challenge at `odds`.
static func accepts(repo: DataRepository, state: GameState, person: String, odds: int) -> bool:
	var c: Character = state.characters.get(person) as Character
	return odds >= int(repo.bal("duel_accept_odds_permille")) \
		or (c != null and __stat(c.attributes, "boldness") >= int(repo.bal("council_bold_min")))


## The champions' step may be offered now: the lines stand, with a champion on at least one side.
static func due(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	return stands_ready(repo, state, battle) \
		and (not champions(repo, state, battle, "att").is_empty() or not champions(repo, state, battle, "def").is_empty())


## A parley may be held: an unfought field battle of two large lines drawn up in good order
## that has had none.
static func stands_ready(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	if not BattleDeployment.standoff_on(repo, battle) or battle.town != "" \
			or battle.rounds != 0 or battle.talk.rites != null or battle.flight.routed_side != "":
		return false
	for side: String in Battle.SIDES:
		var fit := 0
		for code: String in battle.side(side).units:
			if Units.record(state, code).tie.battle_retreat or Regiment.militia_town_of(state, code) != "":
				return false
			fit += ArmySystem.fit_count(repo, state, code)
		if fit < int(repo.bal("parley_min_fit_men")):
			return false
	return BattleDeployment.drawn_up(repo, state, battle)


## Today's parley for `battle_id`: NONE; BLOCKED while the king, present, has the choice
## (saved as `battle.talk.rites.pending` until answered); or COMPLETE when the crown's commander
## answered for an absent king.
static func offer(repo: DataRepository, state: GameState, battle_id: int) -> Offer:
	var battle := Battle.edit_of(state, battle_id)
	if battle == null:
		return Offer.new(Progress.NONE)
	var rites := battle.talk.rites
	if rites != null and rites.pending != null:
		return Offer.new(Progress.BLOCKED, rites.pending.to_dict())
	if rites != null and rites.duel != null:
		if rites.day == state.absolute_day():
			return Offer.over(rites.duel.clone() as BattleRite.Duel)
		return Offer.new(Progress.NONE)
	if not BattleEnvoys.due(repo, state, battle):
		var champions_step := __offer_duel(repo, state, battle, false) if due(repo, state, battle) else Offer.new(Progress.NONE)
		return __offer_rite(repo, state, battle) if champions_step.status == Progress.NONE else champions_step
	if KingSystem.attends(repo, state, battle):
		battle.talk.rites = BattleRite.waiting(BattleEnvoys.decision(repo, state, battle))
		return Offer.new(Progress.BLOCKED, battle.talk.rites.pending.to_dict())
	var told := BattleEnvoys.unanswered(repo, state, battle)
	var parted := __offer_duel(repo, state, battle, true)
	parted.events = told
	return parted


## The king's rite where no step came before it: neither side has a man to send.
static func __offer_rite(repo: DataRepository, state: GameState, battle: Battle) -> Offer:
	if not stands_ready(repo, state, battle) or not BattleKingsRite.due(repo, state, battle):
		return Offer.new(Progress.NONE)
	battle.talk.rites = BattleRite.waiting(BattleKingsRite.decision(repo, state, battle))
	return Offer.new(Progress.BLOCKED, battle.talk.rites.pending.to_dict())


## The champions' step. `after_talk`: the envoys have parted with no terms, so a step with
## nobody to send still settles, as one passed in silence: the parley is over for this battle.
static func __offer_duel(repo: DataRepository, state: GameState, battle: Battle, after_talk: bool) -> Offer:
	var crown := crown_side(state, battle)
	var foe := other_side(crown)
	var called := calls(repo, state, battle, foe)
	var mine := champions(repo, state, battle, crown)
	# a side with no man is never asked, and the crown never calls a side that has none
	var nobody := mine.is_empty() or (called == "" and champions(repo, state, battle, foe).is_empty())
	if nobody and not after_talk:
		return Offer.new(Progress.NONE)
	var id := battle.id
	var decision := BattleRite.Choice.new()
	decision.token = "parley:%d:%d" % [id, state.absolute_day()]
	decision.kind = KIND
	decision.battle_id = id
	decision.step = "duel"
	decision.called = called
	for man: String in mine:
		decision.choices.append("champion:" + man)
	decision.choices.append("refuse" if called != "" else "pass")
	if nobody:
		decision.called = ""
		return Offer.over(__settle(repo, state, battle, decision, "pass", false))
	if KingSystem.attends(repo, state, battle):
		battle.talk.rites = BattleRite.waiting(decision)
		return Offer.new(Progress.BLOCKED, decision.to_dict())
	return Offer.over(__settle(repo, state, battle, decision, commander_choice(repo, state, battle, decision.to_dict()), false))


## What the crown's commander answers: the envoys, no terms (he may grant none); no rite, which is the
## king's; a call is met by
## his best man when that man accepts the odds, else refused; unasked, he calls when `calls` says
## he would.
static func commander_choice(repo: DataRepository, state: GameState, battle: Battle, decision: Dictionary) -> String:
	if String(decision.get("step", "")) == BattleEnvoys.STEP:
		return BattleEnvoys.REFUSE
	if String(decision.get("step", "")) == BattleKingsRite.STEP:
		return BattleKingsRite.PASS
	var crown := crown_side(state, battle)
	var called := String(decision.get("called", ""))
	if called != "":
		var mine := best_against(repo, state, battle, crown, called)
		if mine != "" and accepts(repo, state, mine, odds_permille(repo, state.characters[mine], state.characters[called])):
			return "champion:" + mine
		return "refuse"
	var caller := calls(repo, state, battle, crown)
	return "champion:" + caller if caller != "" else "pass"


## The king's answer to a waiting parley: DUPLICATE once the duel is answered, STALE when no battle
## waits on `token`, INVALID (with its reason) for a choice not offered or a champion who no longer
## commands in the battle. Envoys who part with no terms bring the champions' step at once, and the
## champions' step the king's rite.
static func choose(repo: DataRepository, state: GameState, token: String, choice: String) -> Reply:
	for held: Battle in state.battles:
		var rites := held.talk.rites
		if rites == null:
			continue
		if rites.token == token:
			return Reply.with_duel(DecisionReply.DUPLICATE, rites.duel.clone() as BattleRite.Duel)
		if rites.pending == null or rites.pending.token != token:
			continue
		var battle := Battle.edit_of(state, held.id)
		var decision := battle.talk.rites.pending
		if not choice in decision.choices:
			return Reply.new(DecisionReply.INVALID, Msg.make("battle.choice.not_this_event"))
		if decision.step == BattleEnvoys.STEP:
			battle.talk.rites = null
			var said := BattleEnvoys.answer(repo, state, battle, decision, choice)
			if not bool(said["over"]):
				__offer_duel(repo, state, battle, true)
			var reply := Reply.new()
			reply.talk = said["talk"]
			reply.events = said["events"]
			return reply
		if decision.step == BattleKingsRite.STEP:
			return __answer_rite(repo, state, battle, decision, choice)
		if choice.begins_with("champion:") \
				and not champions(repo, state, battle, crown_side(state, battle)).has(choice.trim_prefix("champion:")):
			return Reply.new(DecisionReply.INVALID, Msg.make("battle.duel.champion_gone"))
		return Reply.with_duel(DecisionReply.ACCEPTED, __settle(repo, state, battle, decision, choice, true))
	return Reply.new(DecisionReply.STALE)


## The king's rite, done or passed over: the parley is over.
static func __answer_rite(repo: DataRepository, state: GameState, battle: Battle, decision: BattleRite.Choice, choice: String) -> Reply:
	if choice.begins_with(BattleKingsRite.RAISE) \
			and not BattleKingsRite.may_be_raised(repo, state, battle).has(choice.trim_prefix(BattleKingsRite.RAISE)):
		return Reply.new(DecisionReply.INVALID, Msg.make("battle.duel.champion_gone"))
	battle.talk.rites.pending = null
	battle.talk.rites.day = state.absolute_day()
	var reply := Reply.new()
	reply.rite = BattleKingsRite.perform(repo, state, battle, decision, choice)
	if not reply.rite.is_empty():
		reply.events = [reply.rite.duplicate(true)]
	return reply


## Whether `duel` is news for the battle's report and the day: a challenge was made and
## it did not lapse (a parley passed in silence, or a call with no one left, is none).
static func is_news(duel: BattleRite.Duel) -> bool:
	return duel.called_by != "" and not duel.lapsed


static func other_side(side: String) -> String:
	return "def" if side == "att" else "att"


## The answer's consequences: a refusal and its price, or the fight and its fate. Writes
## `battle.talk.rites`, with the king's rite waiting in it when he is there to do one, the report's
## line and the enemy hosts' cooldown; returns the duel.
static func __settle(repo: DataRepository, state: GameState, battle: Battle, decision: BattleRite.Choice, choice: String, by_king: bool) -> BattleRite.Duel:
	var crown := crown_side(state, battle)
	var foe := other_side(crown)
	var token := decision.token
	var called := decision.called
	var duel := BattleRite.Duel.new()
	var effects := duel.effects
	var mine := choice.trim_prefix("champion:") if choice.begins_with("champion:") else ""
	# a caller who has left the field leaves the crown's man to challenge in his own right
	var theirs := called if champions(repo, state, battle, foe).has(called) else ""
	if by_king:
		__charge(state, passed_over(repo, state, battle, called, mine), effects)
	if choice == "refuse" and theirs == "":
		# the caller has left the field: his call lapses, and refusing it costs nothing
		duel.called_by = foe
		duel.enemy = called
		duel.lapsed = true
	elif choice == "refuse":
		duel.called_by = foe
		duel.enemy = called
		duel.refused_by = crown
		var reason := Msg.make("battle.reason.duel_refused", {"character": called})
		move_morale(state, battle.side(crown).codes(), -int(repo.bal("duel_refuse_morale")), reason, effects)
		if by_king:
			__king_refused(repo, state, token, reason, effects)
	elif mine != "":
		duel.crown = mine
		duel.crown_code = unit_of(state, battle, crown, mine)
		duel.called_by = foe if theirs != "" else crown
		var met := opponent(repo, state, battle, called, mine)
		theirs = String(met["enemy"])
		if String(met["declined"]) != "":
			duel.refused_by = foe
		if String(met["declined"]) == "odds":
			move_morale(state, battle.side(foe).codes(), -int(repo.bal("duel_refuse_morale")), Msg.make("battle.reason.duel_declined", {"character": theirs}), effects)
		duel.enemy = theirs
		duel.enemy_code = unit_of(state, battle, foe, theirs)
		# nobody is left to answer the crown's call: it lapses
		duel.lapsed = theirs == ""
		if theirs != "" and duel.refused_by == "":
			__fight(repo, state, battle, token, duel, by_king)
	battle.talk.rites = BattleRite.settled(state.absolute_day(), token, duel)
	if is_news(duel):
		var line := duel.to_dict()
		line["kind"] = "duel"
		line["battle_id"] = battle.id
		line["crown_side"] = crown
		BattleReport.note(battle, [line])
	for code: String in battle.side(foe).units:
		var row: Regiment = state.foes.get(code)
		var host := row.host if row != null else ""
		if state.ai_hosts.has(host):
			HostMind.edit_of(state, host).hold_talks_until(state.absolute_day() + int(repo.bal("parley_cooldown_days")))
	if BattleKingsRite.due(repo, state, battle):
		battle.talk.rites.pending = BattleKingsRite.decision(repo, state, battle)
	return duel.clone() as BattleRite.Duel


## The king's price for refusing a call: legitimacy by the Chivalry tier, and the bold
## councillors' opinion.
static func __king_refused(repo: DataRepository, state: GameState, token: String, reason: Dictionary, effects: Array) -> void:
	charge_court(repo, state, token, reason, {"legitimacy": -refusal_legitimacy(repo, state),
		"bold": -int(repo.bal("duel_refuse_bold_opinion"))}, effects)


## What an answer at a parley costs the king at court, each entry of `price` signed and left out for
## none: legitimacy, and the opinion of `every` councillor, of each `bold` councillor (council_bold_min), each `cautious` one
## (council_cautious_max) and each `upright` one (council_upright_min: his piety or his integrity).
## Written to `effects`.
static func charge_court(repo: DataRepository, state: GameState, token: String, reason: Dictionary, price: Dictionary, effects: Array) -> void:
	var realm := repo.resolve_realm("player_realm")
	var line := WorldLedger.apply(repo, state, "metrics.legitimacy", float(price["legitimacy"]), reason, token)
	if line.moved():
		effects.append({"kind": "legitimacy", "who": realm, "delta": roundi(line.delta), "reason": reason})
	var seats: Array = state.council.keys()
	seats.sort()
	for seat: String in seats:
		var id := String(state.council[seat])
		var c: Character = state.characters.get(id) as Character
		if c == null:
			continue
		var boldness := __stat(c.attributes, "boldness")
		var delta := int(price.get("every", 0))
		if boldness >= int(repo.bal("council_bold_min")):
			delta += int(price.get("bold", 0))
		elif boldness <= int(repo.bal("council_cautious_max")):
			delta += int(price.get("cautious", 0))
		if maxi(__stat(c.attributes, "piety"), __stat(c.attributes, "integrity")) >= int(repo.bal("council_upright_min")):
			delta += int(price.get("upright", 0))
		if delta != 0:
			move_opinion(state, id, delta, reason, effects)


## The legitimacy the king loses by refusing a call: the base and the Chivalry tier's share.
static func refusal_legitimacy(repo: DataRepository, state: GameState) -> int:
	return int(repo.bal("duel_refuse_legitimacy")) \
		+ int(repo.bal("duel_refuse_legitimacy_per_tier")) * DevelopmentSystem.tier(state, repo.resolve_realm("player_realm"), "chivalry")


## What refusing `called`'s call costs the crown, as messages: its men's morale, the king's
## legitimacy, the bold councillors' regard and each wrathful man's passed over (what `choose`
## charges the king).
static func refusal_price(repo: DataRepository, state: GameState, battle: Battle, called: String) -> Array:
	var out: Array = [Msg.make("battle.duel.price.morale", {"amount": int(repo.bal("duel_refuse_morale"))}),
		Msg.make("battle.duel.price.legitimacy", {"amount": refusal_legitimacy(repo, state)}),
		Msg.make("battle.duel.price.bold_opinion", {"amount": int(repo.bal("duel_refuse_bold_opinion"))})]
	for e: Dictionary in passed_over(repo, state, battle, called, ""):
		out.append(e["price"])
	return out


## What the king's sending `mine` costs, as messages (what `choose` charges him): each wrathful man
## passed over; when the two ride, what being chosen means to the man (`chosen_regard`); and, when
## he may die of it, what his house will feel if he falls (`fall_price`).
static func champion_price(repo: DataRepository, state: GameState, battle: Battle, called: String, mine: String) -> Array:
	var out: Array = []
	var met := opponent(repo, state, battle, called, mine)
	var charges := passed_over(repo, state, battle, called, mine)
	if String(met["enemy"]) != "" and String(met["declined"]) == "":
		charges += chosen_regard(repo, state, battle, mine, String(met["enemy"]))
	for e: Dictionary in charges:
		out.append(e["price"])
	return out + fall_price(repo, state, battle, mine)


## Whom the crown's `mine` meets: `called` while he is on the field, else the foe's best man
## against him, who `declined` the call ("cooldown": his host's runs, free; "odds": he will not
## take them up, and his side pays morale; "" he rides). {enemy, declined}; enemy "" for nobody.
static func opponent(repo: DataRepository, state: GameState, battle: Battle, called: String, mine: String) -> Dictionary:
	var foe := other_side(crown_side(state, battle))
	if called != "" and champions(repo, state, battle, foe).has(called):
		return {"enemy": called, "declined": ""}
	var theirs := best_against(repo, state, battle, foe, mine)
	var declined := ""
	if theirs != "" and in_cooldown(state, battle, foe):
		declined = "cooldown"
	elif theirs != "" and not accepts(repo, state, theirs, odds_permille(repo, state.characters[theirs], state.characters[mine])):
		declined = "odds"
	return {"enemy": theirs, "declined": declined}


## The crown's wrathful champions the king passes over when he answers `called` with `mine`
## ("" for a refusal): each holds it against him. None when no caller stands on the field.
## Charges [{who, delta, reason, price}].
static func passed_over(repo: DataRepository, state: GameState, battle: Battle, called: String, mine: String) -> Array:
	var crown := crown_side(state, battle)
	var out: Array = []
	if called == "" or not champions(repo, state, battle, other_side(crown)).has(called):
		return out
	var amount := int(repo.bal("duel_passed_over_opinion"))
	for id: String in champions(repo, state, battle, crown):
		if id != mine and "wrathful" in (state.characters[id] as Character).traits:
			out.append({"who": id, "delta": -amount, "reason": Msg.make("battle.reason.duel_passed_over", {"character": id}),
				"price": Msg.make("battle.duel.price.passed_over", {"character": id, "amount": amount})})
	return out


## What the king's choice of `mine` to ride against `enemy` means to the man, charged once they
## have ridden: sent at odds under `duel_sent_to_lose_permille` while another of the crown's men
## had them, he holds it against the king; vain or bold and chosen over another, he is proud of it.
## Charges [{who, delta, reason, price}].
static func chosen_regard(repo: DataRepository, state: GameState, battle: Battle, mine: String, enemy: String) -> Array:
	var out: Array = []
	var man: Character = state.characters[mine]
	var floor_odds := int(repo.bal("duel_sent_to_lose_permille"))
	var others := champions(repo, state, battle, crown_side(state, battle)).filter(func(id: String) -> bool: return id != mine)
	if odds_permille(repo, man, state.characters[enemy]) < floor_odds:
		for id: String in others:
			if odds_permille(repo, state.characters[id], state.characters[enemy]) >= floor_odds:
				var lost := int(repo.bal("duel_sent_to_lose_opinion"))
				out.append({"who": mine, "delta": -lost, "reason": Msg.make("battle.reason.duel_sent_to_lose", {"character": mine}),
					"price": Msg.make("battle.duel.price.sent_to_lose", {"character": mine, "amount": lost})})
				break
	if not others.is_empty() and ("vain" in man.traits or __stat(man.attributes, "boldness") >= int(repo.bal("council_bold_min"))):
		var proud := int(repo.bal("duel_chosen_proud_opinion"))
		out.append({"who": mine, "delta": proud, "reason": Msg.make("battle.reason.duel_chosen", {"character": mine}),
			"price": Msg.make("battle.duel.price.chosen", {"character": mine, "amount": proud})})
	return out


## What `mine`'s house will feel toward the king, each kinsman in the realm, if he dies in the
## duel the king sent him to: the house's grief (FamilyLosses.rows_for, as the fate charges it) and
## `duel_killed_chosen_opinion` besides. None for a story character (only ever wounded), a man
## with no kin in the realm, or one who no longer commands in the battle (he cannot be sent).
static func fall_price(repo: DataRepository, state: GameState, battle: Battle, mine: String) -> Array:
	var code := unit_of(state, battle, crown_side(state, battle), mine)
	if is_story_cast(repo, mine) or code == "":
		return []
	var rows := FamilyLosses.rows_for(repo, state, __fall_changes(state, code, "dead"), {})
	if rows.is_empty():
		return []
	var amount := -rows[0].delta + int(repo.bal("duel_killed_chosen_opinion"))
	return [Msg.make("battle.duel.price.house", {"house": rows[0].family, "amount": amount})]


## The roster change of a fate `to` on the named cohort of the unit `code`.
static func __fall_changes(state: GameState, code: String, to: String) -> Array[MenMove.OfCohort]:
	return [MenMove.OfCohort.new((state.military_rosters[code] as UnitRoster).commander_cohort_id, "fit", to, 1)]


static func __charge(state: GameState, charges: Array, effects: Array) -> void:
	for e: Dictionary in charges:
		move_opinion(state, String(e["who"]), int(e["delta"]), e["reason"], effects)


## Two draws: the winner (and the passes shown), then the loser's fate.
static func __fight(repo: DataRepository, state: GameState, battle: Battle, token: String, duel: BattleRite.Duel, by_king: bool) -> void:
	var crown := crown_side(state, battle)
	var foe := other_side(crown)
	var mine: Character = state.characters[duel.crown]
	var theirs: Character = state.characters[duel.enemy]
	var odds := odds_permille(repo, mine, theirs)
	var w := state.rng.randi_range(0, 999)
	duel.passes = 1 + w % 3
	duel.winner = crown if w < odds else foe
	var total := 0
	for some in repo.duel_fates:
		total += some.weight
	var f := state.rng.randi_range(0, total - 1)
	var fate := ""
	for some in repo.duel_fates:
		f -= some.weight
		if f < 0:
			fate = some.fate
			break
	var won: bool = duel.winner == crown
	var winner := String(duel.crown if won else duel.enemy)
	var loser := String(duel.enemy if won else duel.crown)
	var winner_code := String(duel.crown_code if won else duel.enemy_code)
	var loser_code := String(duel.enemy_code if won else duel.crown_code)
	duel.fate = __fate(repo, state, battle, token, loser, loser_code, winner_code, fate, by_king and not won, duel.effects)
	__after(repo, state, battle, duel, winner, loser, by_king)


## The fate acts on the loser's own named cohort; returns the fate that befell him: no
## quarter under the victor's law turns capture into death, and a story character is
## only ever wounded. `kings_man`: the loser is the champion the king himself chose.
static func __fate(repo: DataRepository, state: GameState, battle: Battle, token: String, loser: String,
		loser_code: String, winner_code: String, fate: String, kings_man: bool, effects: Array) -> String:
	if fate == "captured" and CampLaws.received(repo, state, "quarter", winner_code).value == "refuse":
		fate = "killed"
	if fate in ["captured", "killed"] and is_story_cast(repo, loser):
		fate = "wounded"
	if fate == "unhorsed":
		return fate
	var reason := Msg.make("battle.reason.duel_fate", {"character": loser, "fate": fate})
	var to := {"wounded": "wounded", "killed": "dead", "captured": "captured_current"}[fate] as String
	var changes := __fall_changes(state, loser_code, to)
	var houses := battle.book.family_changes.size()
	if fate == "captured":
		# the capture charges the house itself (PrisonerSystem.capture → FamilyLosses.consume)
		var taken := PrisonerSystem.capture(repo, state, PrisonerSystem.Capture.new(token + ":capture", battle.id,
			{winner_code: 1}, changes, reason, {loser: winner_code}))
		if not taken.is_ok():
			return "unhorsed"  # the custody refused him: he rode off unhurt
	elif not MilitaryRoster.transition(repo, state, token + ":fate", changes, reason).is_ok():
		return "unhorsed"  # the roster refused the change: he rode off unhurt
	effects.append({"kind": fate, "who": loser, "delta": -1, "reason": reason})
	if fate == "killed":
		var loss_id := token + ":family"
		var charged := FamilyLosses.consume(repo, state, loss_id, changes,
			{"place": MapManors.field_label(repo, state, battle.town, battle.at()), "order": Msg.make("battle.duel.order")})
		if charged.is_ok() and not battle.book.family_loss_ids.has(loss_id):
			battle.book.family_loss_ids.append(loss_id)
			battle.book.family_changes.append_array(charged.rows)
	var mourners := battle.book.family_changes.slice(houses)
	for row in mourners:
		effects.append({"kind": "opinion", "who": row.person, "delta": row.delta, "reason": row.reason})
	if fate == "killed" and kings_man:
		# the house takes it a little worse, because the king chose him
		var worse := Msg.make("battle.reason.duel_killed_chosen", {"character": loser})
		var charged: Array = []
		for row in mourners:
			if not row.person in charged:
				charged.append(row.person)
				move_opinion(state, row.person, -int(repo.bal("duel_killed_chosen_opinion")), worse, effects)
	return fate


## Morale and prestige to the winner and from the loser; what the king's choice of man
## means to the man.
static func __after(repo: DataRepository, state: GameState, battle: Battle, duel: BattleRite.Duel, winner: String,
		loser: String, by_king: bool) -> void:
	var effects: Array = duel.effects
	var won := Msg.make("battle.reason.duel_won", {"character": winner})
	var lost := Msg.make("battle.reason.duel_lost", {"character": loser})
	var morale := int(repo.bal("duel_win_morale"))
	move_morale(state, battle.side(String(duel.winner)).codes(), morale, won, effects)
	move_morale(state, battle.side(other_side(String(duel.winner))).codes(), -morale, lost, effects)
	var prestige := int(repo.bal("duel_win_prestige"))
	(state.characters[winner] as Character).change_attribute("prestige", prestige, won, state.tick)
	effects.append({"kind": "prestige", "who": winner, "delta": prestige, "reason": won})
	(state.characters[loser] as Character).change_attribute("prestige", -prestige, lost, state.tick)
	effects.append({"kind": "prestige", "who": loser, "delta": -prestige, "reason": lost})
	if by_king:
		__charge(state, chosen_regard(repo, state, battle, String(duel.crown), String(duel.enemy)), effects)


## Each unit of `codes` moves morale by `delta`, held 0–100. Written to `effects`.
static func move_morale(state: GameState, codes: Array, delta: int, reason: Dictionary, effects: Array) -> void:
	codes.sort()
	for code: String in codes:
		var entry := Regiment.edit_of(state, code)
		if entry == null:
			continue
		var before := entry.morale
		entry.morale = clampi(before + delta, 0, 100)
		effects.append({"kind": "morale", "who": code, "delta": entry.morale - before, "reason": reason})


static func move_opinion(state: GameState, id: String, delta: int, reason: Dictionary, effects: Array) -> void:
	(state.characters[id] as Character).change_opinion(delta, reason, state.tick)
	effects.append({"kind": "opinion", "who": id, "delta": delta, "reason": reason})


## The unit `person` commands on `side`, first by code; "" for none.
static func unit_of(state: GameState, battle: Battle, side: String, person: String) -> String:
	var codes: Array = battle.side(side).codes()
	codes.sort()
	for code: String in codes:
		if person != "" and UnitRoster.commander_of(state, code) == person:
			return code
	return ""
