class_name BattleKingsRite
extends RefCounted
## The king's rite before a field battle (docs/design/BATTLE_PARLEY.md §5.3): the one thing a king who
## is there does for his men once the champions have had their step. BattleParley offers it and hands
## the king's answer on. It draws nothing. The rules above `perform` are pure reads.

const STEP := "rite"

## The king's answers: "raise:<person>" to banneret, to pray with the men, to unfurl the
## royal banner, to strike at once, or none.
const RAISE := "raise:"
const PRAY := "pray"
const BANNER := "banner"
const STRIKE := "strike"
const PASS := "pass"

## What the strength a strike took from the enemy is marked by (Battle.Modifier.token).
const __STRUCK := ":struck"
## The line of a battle lost under the banner, a rite's line by its `rite`.
const __BANNER_LOST := "banner_lost"


## Whether the king has a rite to do: he is there. The enemy has none, nor has a king's commander.
static func due(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	return int(repo.bal("rite_open")) > 0 and KingSystem.attends(repo, state, battle)


## The rite's step of a parley, with the answers the king may give.
static func decision(repo: DataRepository, state: GameState, battle: Battle) -> BattleRite.Choice:
	var out := BattleRite.Choice.new()
	out.token = "parley:%d:%d:%s" % [battle.id, state.absolute_day(), STEP]
	out.kind = BattleParley.KIND
	out.battle_id = battle.id
	out.step = STEP
	for man: String in may_be_raised(repo, state, battle):
		out.choices.append(RAISE + man)
	out.choices.append_array([PRAY, BANNER])
	if Msg.is_ok(strike_refusal(repo, state, battle)):
		out.choices.append(STRIKE)
	out.choices.append(PASS)
	return out


## The crown's men in the battle who may be raised to banneret, sorted by id: a man may once in his life.
static func may_be_raised(repo: DataRepository, state: GameState, battle: Battle) -> Array[String]:
	return BattleParley.champions(repo, state, battle, BattleParley.crown_side(state, battle)).filter(
		func(id: String) -> bool: return not (state.characters[id] as Character).is_banneret())


## Msg.ok() when the king may strike at once, else why not: his realm is honour bound, or its laws or
## an agreement bar the attack.
static func strike_refusal(repo: DataRepository, state: GameState, battle: Battle) -> Dictionary:
	if DevelopmentSystem.flag(repo, state, repo.resolve_realm("player_realm"), "honour_bound"):
		return Msg.make("battle.rite.refused.honour_bound")
	if not "attack" in BattleRules.legal_actions(repo, state, battle.id, BattleParley.crown_side(state, battle)):
		return Msg.make("battle.reason.attack_barred")
	return Msg.ok()


## The other noble commanders on the field who mind that the king raises `man`: those of as much
## prestige as he has, or more, and not of his house.
static func slighted(repo: DataRepository, state: GameState, battle: Battle, man: String) -> Array[String]:
	var raised: Character = state.characters[man]
	return BattleParley.champions(repo, state, battle, BattleParley.crown_side(state, battle)).filter(func(id: String) -> bool:
		var other: Character = state.characters[id]
		return id != man and other.family_name != raised.family_name \
			and int(other.attributes.get("prestige", 50)) >= int(raised.attributes.get("prestige", 50)))


## The morale a prayer gives each of the crown's units: more where the church thinks well of the crown.
static func prayer_morale(repo: DataRepository, state: GameState) -> int:
	var pious := float(state.metrics.get("church_opinion", 0.0)) >= repo.bal("rite_pray_pious_min")
	return int(repo.bal("rite_pray_morale")) + (int(repo.bal("rite_pray_pious_morale")) if pious else 0)


## Whether the king struck at once and the enemy has not yet fought the round he is unready for: he
## has no morning left in which to draw off (EnemyAnswer).
static func struck(state: GameState, battle: Battle) -> bool:
	return battle.happenings.event_modifiers.any(func(m: Battle.Modifier) -> bool:
		return m.token.ends_with(__STRUCK) and m.until_day >= state.absolute_day())


## The king's `choice` in `asked`, carried out: the day's line of it, with what it moved, as the
## battle's report and the letter have it; {} when he does nothing.
static func perform(repo: DataRepository, state: GameState, battle: Battle, asked: BattleRite.Choice, choice: String) -> Dictionary:
	if choice == PASS:
		return {}
	var effects: Array = []
	var man := choice.trim_prefix(RAISE) if choice.begins_with(RAISE) else ""
	if man != "":
		__raise(repo, state, battle, man, effects)
	elif choice == PRAY:
		__pray(repo, state, battle, asked.token, effects)
	elif choice == BANNER:
		__unfurl(repo, state, battle, effects)
	elif choice == STRIKE:
		__strike(repo, state, battle, asked.token, effects)
	var done := BattleRite.KingsRite.new()
	done.kind = "raise" if man != "" else choice
	done.man = man
	done.effects = effects.duplicate(true)
	battle.talk.rites.king = done
	var line := __line(state, battle, asked.token, done.kind, man, effects)
	BattleReport.note(battle, [line])
	return line


static func __line(state: GameState, battle: Battle, token: String, rite: String, man: String, effects: Array) -> Dictionary:
	return {"kind": STEP, "battle_id": battle.id, "token": token,
		"crown_side": BattleParley.crown_side(state, battle), "rite": rite, "man": man,
		"effects": effects, "att": battle.att.codes(), "def": battle.def.codes(), "town": battle.town,
		"place_x_m": battle.at().x, "place_y_m": battle.at().y}


## Whether the royal banner flies over the crown's men in `battle`.
static func banner_flies(battle: Battle) -> bool:
	return battle.talk.rites != null and battle.talk.rites.king != null and battle.talk.rites.king.kind == BANNER


## What is left of a fall of `code`'s morale in `battle`, per mille: the crown's men lose heart more slowly
## while the royal banner flies.
static func morale_decay_permille(repo: DataRepository, state: GameState, battle: Battle, code: String) -> int:
	return int(repo.bal("rite_banner_decay_permille")) if banner_flies(battle) and state.regiments.has(code) else 1000


## The end of `battle`, won by `winner` ("" for nobody): what the king pays for a field lost under his
## banner, as the day's line of it; [] when it did not fly or the field was not lost. The winner's units
## tell whose the field is: a beaten side may have none left.
static func settle_banner(repo: DataRepository, state: GameState, battle: Battle, winner: String) -> Array:
	if not banner_flies(battle) or winner == "" \
			or battle.side(winner).counted().any(func(code: String) -> bool: return state.regiments.has(code)):
		return []
	var effects: Array = []
	var token := "banner:%d" % battle.id
	BattleParley.charge_court(repo, state, token, Msg.make("battle.reason.rite_banner_lost"),
		{"legitimacy": -int(repo.bal("rite_banner_lost_legitimacy")), "every": -int(repo.bal("rite_banner_lost_opinion"))}, effects)
	var line := __line(state, battle, token, __BANNER_LOST, "", effects)
	line["crown_side"] = BattleParley.other_side(winner)
	return [line]


## `gone` is folded into `survivor`: what the king did there stands for both, and a banner that flew
## over either flies over the whole line.
static func fold(survivor: Battle, gone: Battle) -> void:
	if gone.talk.rites == null or gone.talk.rites.king == null:
		return
	if survivor.talk.rites.king == null or banner_flies(gone):
		survivor.talk.rites.king = gone.talk.rites.king.clone() as BattleRite.KingsRite


## The king cuts the tails from the man's pennon: his regard and his house's, his prestige, his unit's
## heart, and the envy of those who stand as high.
static func __raise(repo: DataRepository, state: GameState, battle: Battle, man: String, effects: Array) -> void:
	var c: Character = state.characters[man]
	var crown := BattleParley.crown_side(state, battle)
	var envious := slighted(repo, state, battle, man)
	var raised := Msg.make("battle.reason.rite_raised", {"character": man})
	c.raise_to_banneret()
	BattleParley.move_opinion(state, man, int(repo.bal("rite_raise_opinion")), raised, effects)
	for id: String in FamilyLosses.kin(repo, state, c.family_name):
		if id != man and id != "you":
			BattleParley.move_opinion(state, id, int(repo.bal("rite_raise_house_opinion")), raised, effects)
	var prestige := int(repo.bal("rite_raise_prestige"))
	c.change_attribute("prestige", prestige, raised, state.tick)
	effects.append({"kind": "prestige", "who": man, "delta": prestige, "reason": raised})
	BattleParley.move_morale(state, [BattleParley.unit_of(state, battle, crown, man)], int(repo.bal("rite_raise_morale")), raised, effects)
	var passed := Msg.make("battle.reason.rite_slighted", {"character": man})
	for id: String in envious:
		BattleParley.move_opinion(state, id, -int(repo.bal("rite_raise_slight_opinion")), passed, effects)


## The king kneels with his men: they and the church take heart from it, and the enemy has the first blow.
static func __pray(repo: DataRepository, state: GameState, battle: Battle, token: String, effects: Array) -> void:
	var crown := BattleParley.crown_side(state, battle)
	var prayed := Msg.make("battle.reason.rite_prayed")
	BattleParley.move_morale(state, battle.side(crown).codes(), prayer_morale(repo, state), prayed, effects)
	var church := WorldLedger.apply(repo, state, "metrics.church_opinion", repo.bal("rite_pray_church"), prayed, token)
	if church.moved():
		effects.append({"kind": "church", "who": repo.resolve_realm("player_realm"), "delta": roundi(church.delta), "reason": prayed})
	__first_round(repo, state, battle, token, int(repo.bal("rite_pray_foe_permille")), Msg.make("battle.reason.rite_first_blow"))


## The royal banner goes up beside the king: every man takes heart, and loses it more slowly to the end
## of the battle (morale_decay_permille). The price is due if the field is lost (settle_banner).
static func __unfurl(repo: DataRepository, state: GameState, battle: Battle, effects: Array) -> void:
	BattleParley.move_morale(state, battle.side(BattleParley.crown_side(state, battle)).codes(),
		int(repo.bal("rite_banner_morale")), Msg.make("battle.reason.rite_banner"), effects)


## The king gives the word before the heralds are back: the enemy is unready, his hosts never talk
## with the crown again, and the honour of it is the crown's to lose.
static func __strike(repo: DataRepository, state: GameState, battle: Battle, token: String, effects: Array) -> void:
	var crown := BattleParley.crown_side(state, battle)
	var reason := Msg.make("battle.reason.rite_struck")
	battle.side(crown).order = Battle.Order.new("attack", reason)
	__first_round(repo, state, battle, token + __STRUCK, int(repo.bal("rite_strike_foe_permille")), reason)
	BattleParley.charge_court(repo, state, token, reason, {"legitimacy": -int(repo.bal("rite_strike_legitimacy")),
		"upright": -int(repo.bal("rite_strike_upright_opinion"))}, effects)
	var realm := repo.resolve_realm("player_realm")
	var chivalry := DevelopmentSystem.move(repo, state, realm, "chivalry", -int(repo.bal("rite_strike_chivalry")), reason)
	if chivalry != null:
		effects.append({"kind": "chivalry", "who": realm, "delta": int(chivalry.delta), "reason": reason})
	for code: String in battle.side(BattleParley.other_side(crown)).units:
		var row: Regiment = state.foes.get(code)
		if row != null and state.ai_hosts.has(row.host):
			HostMind.edit_of(state, row.host).hold_talks_until(HostMind.FOR_GOOD)


## Each enemy unit on the field fights at `permille` of its strength until the day the lines close,
## which is the day of the first round.
static func __first_round(repo: DataRepository, state: GameState, battle: Battle, token: String, permille: int, reason: Dictionary) -> void:
	for code: String in battle.side(BattleParley.other_side(BattleParley.crown_side(state, battle))).codes():
		var modifier := Battle.Modifier.new()
		modifier.token = token
		modifier.unit = code
		modifier.until_day = state.absolute_day() + int(repo.bal("battle_standoff_days"))
		modifier.permille = permille
		modifier.reason = reason
		battle.happenings.event_modifiers.append(modifier)
