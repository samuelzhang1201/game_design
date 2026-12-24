class_name BattleParley
extends RefCounted
## The parley before a field battle (docs/design/BATTLE_PARLEY.md): its steps, the envoys
## (BattleEnvoys) and then the champions; and of the champions, when their step is due, who may
## ride, the odds of a duel, what each side's commander does, and the duel. The rules above
## `offer` are pure reads; `offer` and `choose` write the battle's `rites` and what follows.

const KIND := "parley"


## The parley of a battle's day. Once it is over: the champions' `duel`, and the `events` the
## envoys leave the day.
class Offer:
	extends Progress

	var duel := {}
	var events: Array = []


	static func over(p_duel: Dictionary) -> Offer:
		var offer := Offer.new()
		offer.duel = p_duel
		return offer


## The king's answer to a waiting parley, as taken: the champions' `duel`, or how the envoys'
## `talk` ended, with the `events` it leaves the day.
class Reply:
	extends DecisionReply

	var duel := {}
	var talk := {}
	var events: Array = []


	static func with_duel(p_status: String, p_duel: Dictionary) -> Reply:
		var reply := Reply.new(p_status)
		reply.duel = p_duel
		return reply


## "att" or "def": the side holding a unit of the crown (a key of `state.regiments`).
static func crown_side(state: GameState, battle: Dictionary) -> String:
	for code: String in battle.get("att", []):
		if state.regiments.has(code):
			return "att"
	return "def"


## The people who may ride for `side`, sorted by id: each unit's commander when he is a
## character, may command that unit, is not the king and the unit is not royal.
static func champions(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle.get(side, []):
		var person := UnitRoster.commander_of(state, code)
		if person == "" or person == "you" or out.has(person) or not state.characters.get(person) is Character:
			continue
		if String(Units.row(repo, code, state).get("is_royal", "0")) == "1":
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
static func best_against(repo: DataRepository, state: GameState, battle: Dictionary, side: String, foe: String) -> String:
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
	return String((repo.commanders.get(id, {}) as Dictionary).get("story_cast", "0")) == "1"


## The champion `side`'s commander sends out unasked, "" for none. The foe's best man is
## the one of highest martial skill (ties by id).
static func calls(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> String:
	var other := "def" if side == "att" else "att"
	if side != crown_side(state, battle) and in_cooldown(state, battle, side):
		return ""
	var foe := best_fighter(state, champions(repo, state, battle, other))
	if foe == "":
		return ""
	var mine := best_against(repo, state, battle, side, foe)
	if mine == "" or odds_permille(repo, state.characters[mine], state.characters[foe]) < int(repo.bal("duel_call_odds_permille")):
		return ""
	var chief: Character = state.characters.get(String(battle.get("commanders", {}).get(side, mine))) as Character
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
static func in_cooldown(state: GameState, battle: Dictionary, side: String) -> bool:
	for code: String in battle.get(side, []):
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
static func due(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	return stands_ready(repo, state, battle) \
		and (not champions(repo, state, battle, "att").is_empty() or not champions(repo, state, battle, "def").is_empty())


## A parley may be held: a formed, unfought field battle of two large lines in good order
## that has had none.
static func stands_ready(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	if not BattleDeployment.standoff_on(repo, battle) or String(battle.get("town", "")) != "" \
			or int(battle.get("rounds", 0)) != 0 or battle.has("rites") or String(battle.get("routed_side", "")) != "":
		return false
	var formed: Dictionary = battle.get("formed_day", {})
	for side: String in BattleSystem.SIDES:
		var fit := 0
		var any_formed := false
		for code: String in battle.get(side, []):
			if Units.record(state, code).tie.battle_retreat or TownMilitia.town_of(state, code) != "":
				return false
			fit += ArmySystem.fit_count(repo, state, code)
			any_formed = any_formed or formed.has(code)
		if fit < int(repo.bal("parley_min_fit_men")) or not any_formed:
			return false
	return true


## Today's parley for `battle_id`: NONE; BLOCKED while the king, present, has the choice
## (saved as `battle.rites.pending` until answered); or COMPLETE when the crown's commander
## answered for an absent king.
static func offer(repo: DataRepository, state: GameState, battle_id: int) -> Offer:
	var battle := BattleSystem.edit_by_id(state, battle_id)
	if battle.is_empty():
		return Offer.new(Progress.NONE)
	var rites: Dictionary = battle.get("rites", {})
	if rites.has("pending"):
		return Offer.new(Progress.BLOCKED, (rites["pending"] as Dictionary).duplicate(true))
	if rites.has("duel"):
		if int(rites.get("day", -1)) == state.absolute_day():
			return Offer.over((rites["duel"] as Dictionary).duplicate(true))
		return Offer.new(Progress.NONE)
	if not BattleEnvoys.due(repo, state, battle):
		return __offer_duel(repo, state, battle, false) if due(repo, state, battle) else Offer.new(Progress.NONE)
	if KingSystem.attends(repo, state, battle):
		battle["rites"] = {"pending": BattleEnvoys.decision(repo, state, battle)}
		return Offer.new(Progress.BLOCKED, (battle["rites"]["pending"] as Dictionary).duplicate(true))
	var told := BattleEnvoys.unanswered(repo, state, battle)
	var parted := __offer_duel(repo, state, battle, true)
	parted.events = told
	return parted


## The champions' step. `after_talk`: the envoys have parted with no terms, so a step with
## nobody to send still settles, as one passed in silence: the parley is over for this battle.
static func __offer_duel(repo: DataRepository, state: GameState, battle: Dictionary, after_talk: bool) -> Offer:
	var crown := crown_side(state, battle)
	var foe := other_side(crown)
	var called := calls(repo, state, battle, foe)
	var mine := champions(repo, state, battle, crown)
	# a side with no man is never asked, and the crown never calls a side that has none
	var nobody := mine.is_empty() or (called == "" and champions(repo, state, battle, foe).is_empty())
	if nobody and not after_talk:
		return Offer.new(Progress.NONE)
	var choices: Array = []
	for man: String in mine:
		choices.append("champion:" + man)
	choices.append("refuse" if called != "" else "pass")
	var id := int(battle["id"])
	var decision := {"token": "parley:%d:%d" % [id, state.absolute_day()], "kind": KIND, "battle_id": id,
		"step": "duel", "called": called, "choices": choices, "selected": ""}
	if nobody:
		decision["called"] = ""
		return Offer.over(__settle(repo, state, battle, decision, "pass", false).duplicate(true))
	if KingSystem.attends(repo, state, battle):
		battle["rites"] = {"pending": decision}
		return Offer.new(Progress.BLOCKED, decision.duplicate(true))
	var duel := __settle(repo, state, battle, decision, commander_choice(repo, state, battle, decision), false)
	return Offer.over(duel.duplicate(true))


## What the crown's commander answers: the envoys, no terms (he may grant none); a call is met by
## his best man when that man accepts the odds, else refused; unasked, he calls when `calls` says
## he would.
static func commander_choice(repo: DataRepository, state: GameState, battle: Dictionary, decision: Dictionary) -> String:
	if String(decision.get("step", "")) == BattleEnvoys.STEP:
		return BattleEnvoys.REFUSE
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
## commands in the battle. Envoys who part with no terms bring the champions' step at once.
static func choose(repo: DataRepository, state: GameState, token: String, choice: String) -> Reply:
	for held: Dictionary in state.battles:
		var rites: Dictionary = held.get("rites", {})
		if String(rites.get("token", "")) == token:
			return Reply.with_duel(DecisionReply.DUPLICATE, (rites["duel"] as Dictionary).duplicate(true))
		var decision: Dictionary = rites.get("pending", {})
		if String(decision.get("token", "")) != token:
			continue
		var battle := BattleSystem.edit_by_id(state, int(held["id"]))
		decision = battle["rites"]["pending"]
		if not choice in decision.get("choices", []):
			return Reply.new(DecisionReply.INVALID, Msg.make("battle.choice.not_this_event"))
		if String(decision.get("step", "")) == BattleEnvoys.STEP:
			battle.erase("rites")
			var said := BattleEnvoys.answer(repo, state, battle, decision, choice)
			if not bool(said["over"]):
				__offer_duel(repo, state, battle, true)
			var reply := Reply.new()
			reply.talk = said["talk"]
			reply.events = said["events"]
			return reply
		if choice.begins_with("champion:") \
				and not champions(repo, state, battle, crown_side(state, battle)).has(choice.trim_prefix("champion:")):
			return Reply.new(DecisionReply.INVALID, Msg.make("battle.duel.champion_gone"))
		return Reply.with_duel(DecisionReply.ACCEPTED, __settle(repo, state, battle, decision, choice, true).duplicate(true))
	return Reply.new(DecisionReply.STALE)


## Whether `duel` is news for the battle's report and the day: a challenge was made and
## it did not lapse (a parley passed in silence, or a call with no one left, is none).
static func is_news(duel: Dictionary) -> bool:
	return String(duel.get("called_by", "")) != "" and not bool(duel.get("lapsed", false))


static func other_side(side: String) -> String:
	return "def" if side == "att" else "att"


## The answer's consequences: a refusal and its price, or the fight and its fate. Writes
## `battle.rites`, the report's line and the enemy hosts' cooldown; returns the duel.
static func __settle(repo: DataRepository, state: GameState, battle: Dictionary, decision: Dictionary, choice: String, by_king: bool) -> Dictionary:
	var crown := crown_side(state, battle)
	var foe := other_side(crown)
	var token := String(decision["token"])
	var called := String(decision.get("called", ""))
	var effects: Array = []
	var duel := {"called_by": "", "crown": "", "enemy": "", "crown_code": "", "enemy_code": "",
		"refused_by": "", "winner": "", "fate": "", "passes": 0, "lapsed": false, "effects": effects}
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
		__morale(state, battle, crown, -int(repo.bal("duel_refuse_morale")), reason, effects)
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
			__morale(state, battle, foe, -int(repo.bal("duel_refuse_morale")), Msg.make("battle.reason.duel_declined", {"character": theirs}), effects)
		duel.enemy = theirs
		duel.enemy_code = unit_of(state, battle, foe, theirs)
		# nobody is left to answer the crown's call: it lapses
		duel.lapsed = theirs == ""
		if theirs != "" and duel.refused_by == "":
			__fight(repo, state, battle, token, duel, by_king)
	battle["rites"] = {"day": state.absolute_day(), "token": token, "duel": duel}
	if is_news(duel):
		var line := duel.duplicate(true)
		line["kind"] = "duel"
		line["battle_id"] = int(battle["id"])
		line["crown_side"] = crown
		BattleReport.note(battle, [line])
	for code: String in battle.get(foe, []):
		var row: Regiment = state.foes.get(code)
		var host := row.host if row != null else ""
		if state.ai_hosts.has(host):
			HostMind.edit_of(state, host).hold_talks_until(state.absolute_day() + int(repo.bal("parley_cooldown_days")))
	return duel


## The king's price for refusing a call: legitimacy by the Chivalry tier, and the bold
## councillors' opinion.
static func __king_refused(repo: DataRepository, state: GameState, token: String, reason: Dictionary, effects: Array) -> void:
	charge_court(repo, state, token, reason, {"legitimacy": -refusal_legitimacy(repo, state),
		"bold": -int(repo.bal("duel_refuse_bold_opinion")), "cautious": 0}, effects)


## What an answer at a parley costs the king at court, each entry of `price` signed: legitimacy, and
## the opinion of each `bold` councillor (council_bold_min) and each `cautious` one
## (council_cautious_max). Written to `effects`.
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
		if boldness >= int(repo.bal("council_bold_min")):
			__opinion(state, id, int(price["bold"]), reason, effects)
		elif int(price["cautious"]) != 0 and boldness <= int(repo.bal("council_cautious_max")):
			__opinion(state, id, int(price["cautious"]), reason, effects)


## The legitimacy the king loses by refusing a call: the base and the Chivalry tier's share.
static func refusal_legitimacy(repo: DataRepository, state: GameState) -> int:
	return int(repo.bal("duel_refuse_legitimacy")) \
		+ int(repo.bal("duel_refuse_legitimacy_per_tier")) * DevelopmentSystem.tier(state, repo.resolve_realm("player_realm"), "chivalry")


## What refusing `called`'s call costs the crown, as messages: its men's morale, the king's
## legitimacy, the bold councillors' regard and each wrathful man's passed over (what `choose`
## charges the king).
static func refusal_price(repo: DataRepository, state: GameState, battle: Dictionary, called: String) -> Array:
	var out: Array = [Msg.make("battle.duel.price.morale", {"amount": int(repo.bal("duel_refuse_morale"))}),
		Msg.make("battle.duel.price.legitimacy", {"amount": refusal_legitimacy(repo, state)}),
		Msg.make("battle.duel.price.bold_opinion", {"amount": int(repo.bal("duel_refuse_bold_opinion"))})]
	for e: Dictionary in passed_over(repo, state, battle, called, ""):
		out.append(e["price"])
	return out


## What the king's sending `mine` costs, as messages (what `choose` charges him): each wrathful man
## passed over; when the two ride, what being chosen means to the man (`chosen_regard`); and, when
## he may die of it, what his house will feel if he falls (`fall_price`).
static func champion_price(repo: DataRepository, state: GameState, battle: Dictionary, called: String, mine: String) -> Array:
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
static func opponent(repo: DataRepository, state: GameState, battle: Dictionary, called: String, mine: String) -> Dictionary:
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
static func passed_over(repo: DataRepository, state: GameState, battle: Dictionary, called: String, mine: String) -> Array:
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
static func chosen_regard(repo: DataRepository, state: GameState, battle: Dictionary, mine: String, enemy: String) -> Array:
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
static func fall_price(repo: DataRepository, state: GameState, battle: Dictionary, mine: String) -> Array:
	var code := unit_of(state, battle, crown_side(state, battle), mine)
	if is_story_cast(repo, mine) or code == "":
		return []
	var rows := FamilyLosses.rows_for(repo, state, __fall_changes(state, code, "dead"), {})
	if rows.is_empty():
		return []
	var amount := -int((rows[0] as Dictionary)["delta"]) + int(repo.bal("duel_killed_chosen_opinion"))
	return [Msg.make("battle.duel.price.house", {"house": String(rows[0]["family"]), "amount": amount})]


## The roster change of a fate `to` on the named cohort of the unit `code`.
static func __fall_changes(state: GameState, code: String, to: String) -> Array[MenMove.OfCohort]:
	return [MenMove.OfCohort.new((state.military_rosters[code] as UnitRoster).commander_cohort_id, "fit", to, 1)]


static func __charge(state: GameState, charges: Array, effects: Array) -> void:
	for e: Dictionary in charges:
		__opinion(state, String(e["who"]), int(e["delta"]), e["reason"], effects)


## Two draws: the winner (and the passes shown), then the loser's fate.
static func __fight(repo: DataRepository, state: GameState, battle: Dictionary, token: String, duel: Dictionary, by_king: bool) -> void:
	var crown := crown_side(state, battle)
	var foe := other_side(crown)
	var mine: Character = state.characters[duel.crown]
	var theirs: Character = state.characters[duel.enemy]
	var odds := odds_permille(repo, mine, theirs)
	var w := state.rng.randi_range(0, 999)
	duel.passes = 1 + w % 3
	duel.winner = crown if w < odds else foe
	var total := 0
	for row: Dictionary in repo.duel_fates:
		total += int(row["weight"])
	var f := state.rng.randi_range(0, total - 1)
	var fate := ""
	for row: Dictionary in repo.duel_fates:
		f -= int(row["weight"])
		if f < 0:
			fate = String(row["fate"])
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
static func __fate(repo: DataRepository, state: GameState, battle: Dictionary, token: String, loser: String,
		loser_code: String, winner_code: String, fate: String, kings_man: bool, effects: Array) -> String:
	if fate == "captured" and String(LawSystem.received(repo, state, "quarter", winner_code)["value"]) == "refuse":
		fate = "killed"
	if fate in ["captured", "killed"] and is_story_cast(repo, loser):
		fate = "wounded"
	if fate == "unhorsed":
		return fate
	var reason := Msg.make("battle.reason.duel_fate", {"character": loser, "fate": fate})
	var to := {"wounded": "wounded", "killed": "dead", "captured": "captured_current"}[fate] as String
	var changes := __fall_changes(state, loser_code, to)
	var houses := (battle.get("family_changes", []) as Array).size()
	if fate == "captured":
		# the capture charges the house itself (PrisonerSystem.capture → FamilyLosses.consume)
		var taken := PrisonerSystem.capture(repo, state, {"capture_id": token + ":capture", "battle_id": int(battle["id"]), "round": 0,
			"participants": {winner_code: 1}, "changes": changes, "named_holders": {loser: winner_code}, "reason": reason})
		if taken.has("error"):
			return "unhorsed"  # the custody refused him: he rode off unhurt
	elif not MilitaryRoster.transition(repo, state, token + ":fate", changes, reason).is_ok():
		return "unhorsed"  # the roster refused the change: he rode off unhurt
	effects.append({"kind": fate, "who": loser, "delta": -1, "reason": reason})
	if fate == "killed":
		var loss_id := token + ":family"
		var charged := FamilyLosses.consume(repo, state, loss_id, changes,
			{"place": BattleSystem.place_label(repo, state, battle), "order": Msg.make("battle.duel.order")})
		if charged.is_ok() and not (battle.get("family_loss_ids", []) as Array).has(loss_id):
			battle["family_loss_ids"] = battle.get("family_loss_ids", []) + [loss_id]
			battle["family_changes"] = battle.get("family_changes", []) + charged.rows
	var mourners: Array = (battle.get("family_changes", []) as Array).slice(houses)
	for row: Dictionary in mourners:
		effects.append({"kind": "opinion", "who": String(row["person"]), "delta": int(row["delta"]), "reason": row["reason"]})
	if fate == "killed" and kings_man:
		# the house takes it a little worse, because the king chose him
		var worse := Msg.make("battle.reason.duel_killed_chosen", {"character": loser})
		var charged: Array = []
		for row: Dictionary in mourners:
			if not String(row["person"]) in charged:
				charged.append(String(row["person"]))
				__opinion(state, String(row["person"]), -int(repo.bal("duel_killed_chosen_opinion")), worse, effects)
	return fate


## Morale and prestige to the winner and from the loser; what the king's choice of man
## means to the man.
static func __after(repo: DataRepository, state: GameState, battle: Dictionary, duel: Dictionary, winner: String,
		loser: String, by_king: bool) -> void:
	var effects: Array = duel.effects
	var won := Msg.make("battle.reason.duel_won", {"character": winner})
	var lost := Msg.make("battle.reason.duel_lost", {"character": loser})
	var morale := int(repo.bal("duel_win_morale"))
	__morale(state, battle, String(duel.winner), morale, won, effects)
	__morale(state, battle, other_side(String(duel.winner)), -morale, lost, effects)
	var prestige := int(repo.bal("duel_win_prestige"))
	(state.characters[winner] as Character).change_attribute("prestige", prestige, won, state.tick)
	effects.append({"kind": "prestige", "who": winner, "delta": prestige, "reason": won})
	(state.characters[loser] as Character).change_attribute("prestige", -prestige, lost, state.tick)
	effects.append({"kind": "prestige", "who": loser, "delta": -prestige, "reason": lost})
	if by_king:
		__charge(state, chosen_regard(repo, state, battle, String(duel.crown), String(duel.enemy)), effects)


## Every unit of `side` in the battle moves morale by `delta`, held 0–100.
static func __morale(state: GameState, battle: Dictionary, side: String, delta: int, reason: Dictionary, effects: Array) -> void:
	var codes: Array = battle.get(side, []).duplicate()
	codes.sort()
	for code: String in codes:
		var entry := Regiment.edit_of(state, code)
		if entry == null:
			continue
		var before := entry.morale
		entry.morale = clampi(before + delta, 0, 100)
		effects.append({"kind": "morale", "who": code, "delta": entry.morale - before, "reason": reason})


static func __opinion(state: GameState, id: String, delta: int, reason: Dictionary, effects: Array) -> void:
	(state.characters[id] as Character).change_opinion(delta, reason, state.tick)
	effects.append({"kind": "opinion", "who": id, "delta": delta, "reason": reason})


## The unit `person` commands on `side`, first by code; "" for none.
static func unit_of(state: GameState, battle: Dictionary, side: String, person: String) -> String:
	var codes: Array = battle.get(side, []).duplicate()
	codes.sort()
	for code: String in codes:
		if person != "" and UnitRoster.commander_of(state, code) == person:
			return code
	return ""
