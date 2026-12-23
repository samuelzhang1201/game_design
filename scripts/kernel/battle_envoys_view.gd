class_name BattleEnvoysView
extends RefCounted
## What the screens, the map and the letters are told of the envoys (BattleEnvoys), as messages and
## plain values. Pure reads. It gives the king what he knows and what each answer costs; what the
## enemy will take is never told.


## The waiting step for the parley's window: {step, place, place_pack, crown, enemy (the two who
## speak, BattlePresentation.man_view), said (messages), options:
## [{choice, label, detail, price}], customs (the agreements the law settles, BattleRules.summary)}.
static func asked(repo: DataRepository, state: GameState, battle: Dictionary, pending: Dictionary) -> Dictionary:
	var crown := BattleParley.crown_side(state, battle)
	var foe := BattleParley.other_side(crown)
	var enemy := BattleEnvoys.speaker(repo, state, battle, foe)
	var opened := String(pending["called"])
	var said: Array = [opening_words("battle.envoys.opening.", opened, enemy), Msg.make("battle.envoys.strength",
		{"ours": __men(repo, state, battle, crown), "theirs": __men(repo, state, battle, foe)})]
	if not BattleEnvoys.affordable(state, opened):
		said.append(Msg.make("battle.envoys.cannot_pay", {"gold": BattleEnvoys.gold_of(opened)}))
	var hosts := BattleEnvoys.bound_hosts(repo, state, battle)
	var options: Array = []
	for choice: String in pending["choices"]:
		options.append(__option(repo, hosts, opened, choice))
	return {"step": BattleEnvoys.STEP, "place": BattleSystem.place_label(repo, state, battle),
		"place_pack": ArmyRoute.metres_to_pack(repo, Vector2i(int(battle["place_x_m"]), int(battle["place_y_m"]))),
		"crown": BattlePresentation.man_view(repo, state, BattleEnvoys.speaker(repo, state, battle, crown)),
		"enemy": BattlePresentation.man_view(repo, state, enemy), "said": said, "options": options,
		"customs": BattleRules.summary(repo, battle)}


## The talk's result for the window (BattleEnvoys.answer's `talk`): {over, crown, enemy, said, effects}.
static func result(repo: DataRepository, state: GameState, talk: Dictionary) -> Dictionary:
	var agreed := String(talk["agreed"])
	var over := agreed != ""
	var said := Msg.make("battle.envoys.agreed." + agreed, {"character": talk["enemy"], "gold": int(talk["gold"]),
		"days": int(repo.bal("parley_truce_days"))}) if over else __parted("battle.envoys.parted.", talk, {"character": talk["enemy"]})
	return {"over": over, "crown": BattlePresentation.man_view(repo, state, String(talk["crown"])),
		"enemy": BattlePresentation.man_view(repo, state, String(talk["enemy"])), "said": [said],
		"effects": (talk["effects"] as Array).duplicate(true)}


## The talk as one line of the day's letter: what was asked, then how it ended.
static func letter(line: Dictionary, place: Variant) -> Dictionary:
	var text := opening_words("letter.battle.envoys_opening_", String(line["opening"]), String(line["enemy"]), place)
	if String(line["choice"]) == "":
		return Msg.make("letter.battle.envoys_unanswered", {"text": text})
	if String(line["agreed"]) != "":
		return Msg.make("letter.battle.envoys_agreed_" + String(line["agreed"]), {"text": text, "gold": int(line["gold"])})
	return __parted("letter.battle.envoys_parted_", line, {"text": text})


## The two riders between the lines while the king has the envoys' choice, for the map: {key,
## crown_code, enemy_code: the units they ride from}; {} at any other time.
static func meeting(state: GameState, battle: Dictionary) -> Dictionary:
	var pending: Dictionary = (battle.get("rites", {}) as Dictionary).get("pending", {})
	if String(pending.get("step", "")) != BattleEnvoys.STEP:
		return {}
	var crown := BattleParley.crown_side(state, battle)
	return {"key": String(pending["token"]), "crown_code": __rides_from(state, battle, crown),
		"enemy_code": __rides_from(state, battle, BattleParley.other_side(crown))}


## The unit `side`'s envoy rides from: its commander's, else its first.
static func __rides_from(state: GameState, battle: Dictionary, side: String) -> String:
	var code := BattleParley.unit_of(state, battle, side, String((battle.get("commanders", {}) as Dictionary).get(side, "")))
	return code if code != "" else String((battle[side] as Array)[0])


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


## One answer: its button, what follows if it is agreed, and its price.
static func __option(repo: DataRepository, hosts: Array[String], opened: String, choice: String) -> Dictionary:
	if choice == BattleEnvoys.REFUSE:
		return {"choice": choice, "label": Msg.make("battle.envoys.answer.refuse"),
			"detail": Msg.make("battle.envoys.follows.nothing"), "price": []}
	var by_crown := choice.begins_with(BattleEnvoys.OFFER)
	var term := choice.trim_prefix(BattleEnvoys.OFFER) if by_crown else opened
	var gold := BattleEnvoys.gold_of(term)
	var outcome := BattleEnvoys.outcome_of(repo, hosts, term, by_crown)
	var label := ("offer_" + ("pay" if gold > 0 else term)) if by_crown else "accept"
	var follows := Msg.make("battle.envoys.follows." + outcome, {"days": int(repo.bal("parley_truce_days"))})
	return {"choice": choice, "label": Msg.make("battle.envoys.answer." + label, {"gold": gold}),
		"detail": Msg.make("battle.envoys.if_taken", {"text": follows}) if by_crown else follows,
		"price": __price(repo, outcome, gold)}


## What `outcome` costs the king, as messages: what BattleEnvoys charges him.
static func __price(repo: DataRepository, outcome: String, gold: int) -> Array:
	var out: Array = []
	if gold > 0:
		out.append(Msg.make("battle.envoys.price.gold", {"amount": gold}))
	var court := BattleEnvoys.court_price(repo, outcome)
	if court.is_empty():
		return out
	out.append(Msg.make("battle.duel.price.legitimacy", {"amount": -int(court["legitimacy"])}))
	out.append(Msg.make("battle.duel.price.bold_opinion", {"amount": -int(court["bold"])}))
	if int(court["cautious"]) > 0:
		out.append(Msg.make("battle.envoys.price.cautious_opinion", {"amount": int(court["cautious"])}))
	return out


## The men of `side` as the crown knows them (KnownStrength).
static func __men(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> int:
	var men := 0
	for code: String in battle[side]:
		men += KnownStrength.of(repo, state, battle, code).men
	return men
