class_name OrderLetters
extends RefCounted
## What a regiment writes back when an order has reached it, and when its march after a foe has ended.


static func receipt(repo: DataRepository, state: GameState, code: String, said: Array) -> Missive:
	var reg := Units.row(repo, code, state)
	var label := reg.label if reg != null else code
	var at := Units.position_of(repo, state, reg) if reg != null else Vector2.ZERO
	var st := Units.record_or_start(repo, state, code)
	# a line an order: the first keyed `orders`, the next `orders_2`, …
	var facts: Array[Missive.Fact] = []
	for t: Variant in said:   # a sentence, or a message the letter's screen words
		if not Msg.is_ok(t):
			facts.append(Missive.Said.new("orders" if facts.is_empty() else "orders_%d" % (facts.size() + 1),
				Msg.make("letter.label.orders"), t))
	if st != null:
		facts.append(Missive.Exact.new("morale", Msg.make("letter.label.morale"), st.morale))
		facts.append(Missive.Exact.new("supplies", Msg.make("letter.label.supplies"), st.supplies))
		facts.append(Missive.Exact.new("wounded", Msg.make("letter.label.wounded"), ArmySystem.wounded_count(repo, state, code)))
		facts.append(Missive.Said.new("ground", Msg.make("letter.label.ground"), ArmyTerrain.word(ArmyTerrain.terrain_of(repo, reg, state))))
		facts.append(Missive.Said.new("weather", Msg.make("letter.label.weather"),
			Weather.label_of(repo, Weather.at(repo, state, at, state.absolute_day()))))
	# the crown's own orders received: ground truth
	return Missive.new("receipt", "truth", state.absolute_day(),
		MapTarget.regiment(code).placed(at), Msg.make("letter.title.receipt", {"regiment": code}), facts)


## A regiment's letter that its march after a foe has ended, and why (`said`, ArmyAttack.follow_day).
static func attack_ended(repo: DataRepository, state: GameState, said: Dictionary) -> Missive:
	var code := String(said["params"]["regiment"])
	var letter := receipt(repo, state, code, [said])
	letter.title = Msg.make("letter.title.attack_ended", {"regiment": code})
	letter.facts[0].label = Msg.make("letter.label.report")
	return letter


## A receipt's line for one order carried out: what the column now does.
static func order_said(repo: DataRepository, state: GameState, order: CourierOrder) -> Dictionary:
	match order.action_code:
		"ARMY_MARCH":
			var march := order as CourierOrder.March
			if march.foe != "":
				return Msg.make("letter.order.attack", {"foe": ArmyAttack.name_of(repo, state, march.foe)})
			return Msg.make("letter.order.march")
		"ARMY_SEAT":
			return Msg.make("letter.order.seat")
		"ARMY_STANCE":
			var stance := order as CourierOrder.Stance
			var label: Variant = BattleSystem.stance_label(repo, stance.stance)
			if stance.facing >= 0:
				return Msg.make("letter.order.stance_facing_arrival" if stance.on_arrival else "letter.order.stance_facing",
					{"stance_label": label, "compass": MapCoords.compass_words(stance.facing)})
			return Msg.make("letter.order.stance", {"stance_label": label})
		"SUPPLY_POINT_SET":
			var supply := order as CourierOrder.Supply
			return Msg.make("letter.order.supply_from", {"town": supply.town, "times": "%.1f" % (float(supply.rate) / 1000.0)})
		"SUPPLY_POINT_CLEAR":
			return Msg.make("letter.order.supply_withdrawn")
		"SUPPLY_CARRY_SET":
			return Msg.make("letter.order.carry", {"days": (order as CourierOrder.Carry).days})
		"SIEGE_PLAN":
			return Msg.make("letter.order.siege_plan", {"town": (order as CourierOrder.SiegePlan).town})
		"SIEGE_ASSAULT":
			return Msg.make("letter.order.siege_assault", {"town": (order as CourierOrder.Assault).town})
	return Msg.make("letter.order.stand")
