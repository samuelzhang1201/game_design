class_name BattleEnvoysView
extends RefCounted
## What the screens, the map and the letters are told of the envoys (BattleEnvoys), as messages and
## plain values. Pure reads. It gives the king what he knows and what each answer costs; what the
## enemy will take is never told.


## The waiting step for the parley's window. It gives the two who speak, what they say, the king's
## answers and the agreements the law settles.
static func asked(repo: DataRepository, state: GameState, battle: Battle, pending: Dictionary) -> DecisionView.Envoys:
	var crown := BattleParley.crown_side(state, battle)
	var foe := BattleParley.other_side(crown)
	var enemy := BattleEnvoys.speaker(repo, state, battle, foe)
	var opened := String(pending["called"])
	var out := DecisionView.Envoys.new()
	out.step = BattleEnvoys.STEP
	out.place = BattleSystem.place_label(repo, state, battle.town, battle.at())
	out.place_pack = ArmyRoute.metres_to_pack(repo, battle.at())
	out.crown = BattlePresentation.man_view(repo, state, BattleEnvoys.speaker(repo, state, battle, crown))
	out.enemy = BattlePresentation.man_view(repo, state, enemy)
	out.said = [opening_words("battle.envoys.opening.", opened, enemy), Msg.make("battle.envoys.strength",
		{"ours": __men(repo, state, battle, crown), "theirs": __men(repo, state, battle, foe)})]
	if not BattleEnvoys.affordable(state, opened):
		out.said.append(Msg.make("battle.envoys.cannot_pay", {"gold": BattleEnvoys.gold_of(opened)}))
	var hosts := BattleEnvoys.bound_hosts(repo, state, battle)
	for choice: String in pending["choices"]:
		out.options.append(__option(repo, state, hosts, opened, choice))
	out.customs = BattleRules.summary(repo, battle)
	return out


## The talk's result for the window (BattleEnvoys.answer's `talk`).
static func result(repo: DataRepository, state: GameState, talk: Dictionary) -> BattleView.Talk:
	var agreed := String(talk["agreed"])
	var out := BattleView.Talk.new()
	out.over = agreed != ""
	out.said = [Msg.make("battle.envoys.agreed." + agreed, {"character": talk["enemy"], "gold": int(talk["gold"]),
		"days": int(repo.bal("parley_truce_days"))}) if out.over else __parted("battle.envoys.parted.", talk, {"character": talk["enemy"]})]
	out.crown = BattlePresentation.man_view(repo, state, String(talk["crown"]))
	out.enemy = BattlePresentation.man_view(repo, state, String(talk["enemy"]))
	for row: Dictionary in talk["effects"]:
		out.effects.append(BattleView.Moved.of(row))
	return out


## The talk as one line of the day's letter: what was asked, then how it ended.
static func letter(line: Dictionary, place: Variant) -> Dictionary:
	var text := opening_words("letter.battle.envoys_opening_", String(line["opening"]), String(line["enemy"]), place)
	if String(line["choice"]) == "":
		return Msg.make("letter.battle.envoys_unanswered", {"text": text})
	if String(line["agreed"]) != "":
		return Msg.make("letter.battle.envoys_agreed_" + String(line["agreed"]), {"text": text, "gold": int(line["gold"])})
	return __parted("letter.battle.envoys_parted_", line, {"text": text})


## The two riders between the lines while the king has the envoys' choice, for the map: {key,
## crown_code, enemy_code: the units they ride from, crown_realm, enemy_realm: whose colours they
## wear}; {} at any other time.
static func meeting(repo: DataRepository, state: GameState, battle: Battle) -> BattleMapView.EnvoyShow:
	var pending: Dictionary = (battle.talk.rites as Dictionary).get("pending", {})
	if String(pending.get("step", "")) != BattleEnvoys.STEP:
		return null
	var crown := BattleParley.crown_side(state, battle)
	var show := BattleMapView.EnvoyShow.new()
	show.key = String(pending["token"])
	show.crown_code = __rides_from(state, battle, crown)
	show.enemy_code = __rides_from(state, battle, BattleParley.other_side(crown))
	show.crown_realm = ArmySystem.realm_of(repo, show.crown_code, state)
	show.enemy_realm = ArmySystem.realm_of(repo, show.enemy_code, state)
	return show


## The unit `side`'s envoy rides from: its commander's, else its first.
static func __rides_from(state: GameState, battle: Battle, side: String) -> String:
	var code := BattleParley.unit_of(state, battle, side, battle.side(side).commander)
	return code if code != "" else String((battle.side(side).units as Array)[0])


## What the enemy opened with, under `prefix` ("…pay", "…truce", "…leave", "…defiance").
static func opening_words(prefix: String, opened: String, enemy: String, place: Variant = "") -> Dictionary:
	var gold := BattleEnvoys.gold_of(opened)
	return Msg.make(prefix + ("pay" if gold > 0 else opened), {"character": enemy, "gold": gold, "place": place})


## The talk ended in nothing: the king gave no terms, or the enemy would not have his.
static func __parted(prefix: String, talk: Dictionary, params: Dictionary) -> Dictionary:
	var choice := String(talk["choice"])
	if not choice.begins_with(BattleEnvoys.OFFER):
		return Msg.make(prefix + "refused", params)
	var term := choice.trim_prefix(BattleEnvoys.OFFER)
	var gold := BattleEnvoys.gold_of(term)
	return Msg.make(prefix + ("pay" if gold > 0 else term), params.merged({"gold": gold}))


## One answer: its button, which names the gold, what follows if it is agreed, and what else to weigh:
## its price at court, and that the enemy may refuse an offer.
static func __option(repo: DataRepository, state: GameState, hosts: Array[String], opened: String, choice: String) -> DecisionView.EnvoyAnswer:
	var answer := DecisionView.EnvoyAnswer.new()
	answer.choice = choice
	if choice == BattleEnvoys.REFUSE:
		answer.label = Msg.make("battle.envoys.answer.refuse")
		answer.detail = Msg.make("battle.envoys.follows.nothing")
		return answer
	var by_crown := choice.begins_with(BattleEnvoys.OFFER)
	var term := choice.trim_prefix(BattleEnvoys.OFFER) if by_crown else opened
	var gold := BattleEnvoys.gold_of(term)
	var outcome := BattleEnvoys.outcome_of(repo, state, hosts, term, by_crown)
	var label := ("offer_" if by_crown else "accept_") + ("pay" if gold > 0 else term)
	var price := __price(repo, outcome)
	if by_crown:
		price.append(Msg.make("battle.envoys.may_refuse"))
	answer.label = Msg.make("battle.envoys.answer." + label, {"gold": gold})
	answer.detail = Msg.make("battle.envoys.follows." + outcome, {"days": int(repo.bal("parley_truce_days"))})
	answer.price = price
	return answer


## What `outcome` costs the king at court, as messages: what BattleEnvoys charges him.
static func __price(repo: DataRepository, outcome: String) -> Array:
	var court := BattleEnvoys.court_price(repo, outcome)
	if court.is_empty():
		return []
	return [Msg.make("battle.envoys.price." + ("left" if outcome == BattleEnvoys.CROWN_LEAVES else "paid"),
		{"legitimacy": -int(court["legitimacy"]), "bold": -int(court["bold"]), "cautious": int(court["cautious"])})]


## The men of `side` as the crown knows them (KnownStrength).
static func __men(repo: DataRepository, state: GameState, battle: Battle, side: String) -> int:
	var men := 0
	for code: String in battle.side(side).units:
		men += KnownStrength.of(repo, state, battle, code).men
	return men
