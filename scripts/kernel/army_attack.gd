class_name ArmyAttack
extends RefCounted
## A march after a foe: the regiment's record names him in `follow_foe` beside its destination, and
## each day before the march it is sent to where he stands. Nobody follows what he cannot see: a
## foe out of sight is marched for at the last place he was seen, and there the attack ends. It ends
## too when he is destroyed, is home, or fights the regiment, and with any other order.


## Why no order can name `foe` now; Msg.ok() when one can. The crown must see him.
static func refusal(repo: DataRepository, state: GameState, reg: Dictionary, foe: String) -> Dictionary:
	if String(reg.get("is_naval", "0")) == "1":
		return Msg.make("order.refused.attack_by_fleet", {"regiment": String(reg["regiment_code"])})
	if not state.foes.has(foe) or not foe in Sighting.seen_foes(repo, state):
		return Msg.make("order.refused.attack_unseen")
	return Msg.ok()


## The foe the regiment follows, "" when it follows none.
static func foe_of(state: GameState, code: String) -> String:
	return String((state.regiments.get(code, {}) as Dictionary).get("follow_foe", ""))


## The foe's name, kept in what is written about him: a town's militia leaves the roster when it is
## gone, and is then only "the enemy" (a message).
static func name_of(repo: DataRepository, state: GameState, foe: String) -> Variant:
	return Units.row(repo, foe, state).get("label", Msg.make("army.attack.foe_unnamed"))


## Whether the regiment knows where `foe` stands today: it sees him itself or scouts him on its
## march, or a unit of the crown's near enough to report to it the same day (player_sight_km) does.
static func sees(repo: DataRepository, state: GameState, code: String, foe: String) -> bool:
	var sight := Sighting.sight_m(repo)
	var here := Units.at_m(repo, state, code)
	var there := Units.at_m(repo, state, foe)
	for unit: Dictionary in Sighting.crown_units(repo, state):
		var at: Vector2i = unit["at"]
		if (at - here).length_squared() <= sight * sight and (at - there).length_squared() <= sight * sight:
			return true
	return Sighting.sectors(repo, state).any(func(fan: Dictionary) -> bool:
		return String(fan["code"]) == code and Sighting.in_sector(there, fan))


## Once a day, before the march: every regiment after a foe is aimed at him anew, or its attack
## ends. Returns the ends as messages, one a regiment.
static func follow_day(repo: DataRepository, state: GameState) -> Array:
	var said: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var foe := foe_of(state, code)
		if foe == "":
			continue
		var entry: Dictionary = state.regiments[code]
		var battle := BattleSystem.battle_of(state, code)
		if not battle.is_empty():
			if BattleRules.side_of(battle, foe) != "":
				entry.erase("follow_foe")   # it has reached him
			continue
		var end := __end_of(repo, state, code, foe)
		if end != "":
			entry.erase("follow_foe")
			if String(entry.get("order", "")) == ArmySystem.ORDER_MARCH and not bool(entry.get("battle_retreat", false)):
				ArmyRoute.set_garrison(repo, state, code)
			said.append(Msg.make(end, {"regiment": code, "foe": name_of(repo, state, foe),
				"place": Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo, Units.at_m(repo, state, code)))}))
			continue
		var there := Units.at_m(repo, state, foe)
		if sees(repo, state, code, foe) and not __in_contact(repo, Units.at_m(repo, state, code), there):
			BattleTaskSystem.aim(repo, state, code, entry, there)
			entry["follow_foe"] = foe
	return said


## The news that ends the attack today (a message's key), "" while it goes on.
static func __end_of(repo: DataRepository, state: GameState, code: String, foe: String) -> String:
	var entry: Dictionary = state.regiments[code]
	if not state.foes.has(foe) or Sighting.men_of(repo, state, foe) <= 0:
		return "news.army.attack_destroyed"
	if bool(entry.get("battle_retreat", false)) or bool(entry.get("captured", false)) or not Units.can_fight(repo, state, code):
		return "news.army.attack_broken_off"
	# his host camps round its home (ArmyMarch.spread_foe): he is home where he has stopped in that camp
	if String(state.foes[foe].get("order", "")) != ArmySystem.ORDER_MARCH and BattleRetreat.homeward(state, foe) and EnemyAi.within_m(Units.at_m(repo, state, foe),
			EnemyAi.home_m(repo, state, String(state.foes[foe]["host"])), int(repo.bal("army_spread_reach_m"))):
		return "news.army.attack_foe_home"
	if String(entry.get("order", "")) != ArmySystem.ORDER_MARCH and not sees(repo, state, code, foe):
		return "news.army.attack_lost"
	return ""


## Near enough for a battle to begin by itself (BattleContacts.detect).
static func __in_contact(repo: DataRepository, a: Vector2i, b: Vector2i) -> bool:
	var reach := roundi(repo.bal("battle_contact_km") * 1000.0)
	return (a - b).length_squared() <= reach * reach
