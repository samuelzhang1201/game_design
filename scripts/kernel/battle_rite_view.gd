class_name BattleRiteView
extends RefCounted
## What the screens are told of the king's rite (BattleKingsRite), as messages and plain values: what
## each answer gives and what it costs, and what came of it. Pure reads.


## The waiting step for the parley's window: the king, the commander he faces, and each rite with its
## gains and its price. A strike his honour or his laws bar is there too, with the reason.
static func asked(repo: DataRepository, state: GameState, battle: Battle, pending: Dictionary) -> DecisionView.Rite:
	var crown := BattleParley.crown_side(state, battle)
	var out := DecisionView.Rite.new()
	out.step = BattleKingsRite.STEP
	out.place = MapManors.field_label(repo, state, battle.town, battle.at())
	out.place_pack = MapCoords.metres_to_pack(repo, battle.at())
	out.king = BattlePresentation.man_view(repo, state, "you")
	out.enemy = BattlePresentation.man_view(repo, state, BattleEnvoys.speaker(repo, state, battle, BattleParley.other_side(crown)))
	for choice: String in pending["choices"]:
		var option := DecisionView.RiteAnswer.new()
		option.choice = choice
		if choice.begins_with(BattleKingsRite.RAISE):
			__tell_raise(repo, state, battle, choice.trim_prefix(BattleKingsRite.RAISE), option)
		elif choice == BattleKingsRite.PRAY:
			__tell_prayer(repo, state, option)
		elif choice == BattleKingsRite.BANNER:
			__tell_banner(repo, option)
		elif choice == BattleKingsRite.STRIKE:
			__tell_strike(repo, option)
		out.options.append(option)
	var barred := BattleKingsRite.strike_refusal(repo, state, battle)
	if not Msg.is_ok(barred):
		var strike := DecisionView.RiteAnswer.new()
		strike.choice = BattleKingsRite.STRIKE
		strike.refused = barred
		__tell_strike(repo, strike)
		out.options.insert(out.options.size() - 1, strike)
	return out


## What the king did, for the window (BattleKingsRite.perform's line).
static func result(repo: DataRepository, state: GameState, line: Dictionary) -> BattleView.RiteDone:
	var out := BattleView.RiteDone.new()
	out.king = BattlePresentation.man_view(repo, state, "you")
	out.man = BattlePresentation.man_view(repo, state, String(line["man"]))
	out.said = letter(line, MapManors.field_label(repo, state, String(line["town"]), Vector2i(int(line["place_x_m"]), int(line["place_y_m"]))))
	for row: Dictionary in line["effects"]:
		out.effects.append(BattleView.Moved.of(row))
	return out


## The rite the king did over `battle` today, before any round, for the map; null for none.
static func show(repo: DataRepository, state: GameState, battle: Battle) -> BattleMapView.RiteShow:
	var rites := battle.talk.rites
	if battle.rounds != 0 or rites == null or rites.king == null or rites.day != state.absolute_day():
		return null
	var crown := BattleParley.crown_side(state, battle)
	var out := BattleMapView.RiteShow.new()
	out.key = "rite:%d" % battle.id
	out.kind = rites.king.kind
	var line: Array = battle.side(crown).units
	out.line_codes.assign(line.filter(func(code: String) -> bool: return state.regiments.has(code)))
	out.king_code = state.king_state.follow_code if state.king_state.follow_code in line else BattleEnvoysView.rides_from(state, battle, crown)
	out.man_code = BattleParley.unit_of(state, battle, crown, rites.king.man) if rites.king.man != "" else ""
	out.realm = repo.resolve_realm("player_realm")
	return out


## The rite as one line of the day's letter.
static func letter(line: Dictionary, place: Variant) -> Dictionary:
	return MissiveLog.letter_words("rite_" + String(line["rite"]), {"character": line["man"], "place": place})


static func __tell_raise(repo: DataRepository, state: GameState, battle: Battle, man: String, option: DecisionView.RiteAnswer) -> void:
	var house := (state.characters[man] as Character).family_name
	option.man = BattlePresentation.man_view(repo, state, man)
	option.gains = [Msg.make("battle.rite.gain.raise", {"character": man, "opinion": int(repo.bal("rite_raise_opinion")),
		"prestige": int(repo.bal("rite_raise_prestige")), "morale": int(repo.bal("rite_raise_morale"))})]
	if FamilyLosses.kin(repo, state, house).any(func(id: String) -> bool: return id != man and id != "you"):
		option.gains.append(Msg.make("battle.rite.gain.raise_house", {"house": house, "amount": int(repo.bal("rite_raise_house_opinion"))}))
	var envious := BattleKingsRite.slighted(repo, state, battle, man).size()
	if envious > 0:
		option.price = [Msg.make("battle.rite.price.raise", {"n": envious, "amount": int(repo.bal("rite_raise_slight_opinion"))})]


static func __tell_prayer(repo: DataRepository, state: GameState, option: DecisionView.RiteAnswer) -> void:
	option.gains = [Msg.make("battle.rite.gain.pray", {"morale": BattleKingsRite.prayer_morale(repo, state), "church": int(repo.bal("rite_pray_church"))})]
	option.price = [Msg.make("battle.rite.price.pray", {"percent": __percent(int(repo.bal("rite_pray_foe_permille")) - 1000)})]


static func __tell_banner(repo: DataRepository, option: DecisionView.RiteAnswer) -> void:
	option.gains = [Msg.make("battle.rite.gain.banner", {"morale": int(repo.bal("rite_banner_morale")),
		"percent": __percent(1000 - int(repo.bal("rite_banner_decay_permille")))})]
	option.price = [Msg.make("battle.rite.price.banner", {"legitimacy": int(repo.bal("rite_banner_lost_legitimacy")),
		"amount": int(repo.bal("rite_banner_lost_opinion"))})]


static func __tell_strike(repo: DataRepository, option: DecisionView.RiteAnswer) -> void:
	option.gains = [Msg.make("battle.rite.gain.strike", {"percent": __percent(1000 - int(repo.bal("rite_strike_foe_permille")))})]
	option.price = [Msg.make("battle.rite.price.strike", {"legitimacy": int(repo.bal("rite_strike_legitimacy")),
		"chivalry": int(repo.bal("rite_strike_chivalry")), "amount": int(repo.bal("rite_strike_upright_opinion"))})]


@warning_ignore("integer_division")  # whole per cent
static func __percent(permille: int) -> int:
	return permille / 10
