class_name CourierCard
extends RefCounted
## A courier's fact card for the left column
## (invariant 10), shaped like MapObjects' cards: title, subtitle, painting,
## fields. The painting is CardArt's, by courier kind.

## The ground a rider is on, by its code: the key of its words.
const GROUND := {"road": "courier.ground.road", "trail": "courier.ground.trail", "offroad": "courier.ground.offroad",
	"river": "courier.ground.river", "sea": "courier.ground.sea"}
## A courier's kind, by its code: the key of its word.
const KINDS := {"ordinary": "courier.kind.ordinary", "secret": "courier.kind.secret"}


static func courier(state: GameState, id: int) -> Dictionary:
	if state == null:
		return {}
	for c: Dictionary in state.couriers:
		if int(c["id"]) == id:
			return c
	return {}


## A courier's title, a message: where he rides and for what.
static func title(repo: DataRepository, state: GameState, id: int) -> Dictionary:
	var c := courier(state, id)
	if c.is_empty():
		return Msg.make("courier.title.unknown")
	if String(c["kind"]) == CourierSystem.SPY:
		return Msg.make("courier.title.spy", {"place": Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo,
			Vector2i(int(c["aim_x_m"]), int(c["aim_y_m"]))))})
	if String(CourierSystem.first_order(c).get("action_code", "")) == LawSystem.ACTION:
		return Msg.make("courier.title.decree", {"place": LawSystem.place_label(repo, state, String(c["target"]))})
	var to_town := String(CourierSystem.first_order(c).get("to_town", ""))
	if to_town != "":
		return Msg.make("courier.title.to_town", {"town": to_town})
	if CourierSystem.house_bound(c):
		return Msg.make("courier.title.to_house", {"house": String(CourierSystem.first_order(c).get("house", ""))})
	if not Msg.is_blank(CourierSystem.report_place(c)):
		return Msg.make("courier.title.report", {"place": CourierSystem.report_place(c)})
	return Msg.make("courier.title.to_regiment", {"regiment": CourierSystem.recipient(String(c["target"]))})


## What a courier carries, an order after another in the sequence they run
## ("Supply orders for … · Orders to carry 10 days · Orders to march"): a
## message whose `orders` the screen words and joins.
static func carrying_words(repo: DataRepository, state: GameState, c: Dictionary) -> Dictionary:
	var out: Array = []
	for o: Dictionary in CourierSystem.orders_of(c):
		out.append(__order_words(repo, state, c, o))
	return Msg.make("courier.carrying", {"orders": out})


## One of his orders in words: an order, a warrant with what it commands, or the letter he bears.
static func __order_words(repo: DataRepository, state: GameState, c: Dictionary, o: Dictionary) -> Dictionary:
	match String(o.get("action_code", "")):
		"ARMY_MARCH":
			if o.has("foe"):
				return Msg.make("courier.order.attack", {"foe": ArmyAttack.name_of(repo, state, String(o["foe"]))})
			return Msg.make("courier.order.march")
		"ARMY_STANCE":
			return Msg.make("courier.order.stance", {"stance_label": BattleSystem.stance_label(repo, String(o.get("stance", "")))})
		"ARMY_SEAT":
			return Msg.make("courier.order.seat")
		"ARMY_TASK":
			var task := ArmyTasks.task_of(state, String(o.get("army_task_id", "")))
			var snap: Dictionary = task.get("revisions", {}).get(str(int(o.get("revision", 0))), {})
			return Msg.make("courier.order.area_recall") if bool(snap.get("cancel", false)) \
				else Msg.make("courier.order.area_task", {"kind": ArmyTasks.kind_label(repo, task)})
		"BATTLE_ORDER":
			var warrant: Dictionary = state.battle_orders.get(String(o.get("battle_order_id", "")), {}).get("request", {})
			return Msg.make("courier.order.warrant", {"kind": BattleOrders.word(repo, String(warrant.get("kind", "")))})
		"BATTLE_TASK":
			var request: Dictionary = BattleTaskSystem.task_by_id(state, String(o.get("unit_task_id", ""))).get("request", {})
			return Msg.make("courier.order.unit_recall") if String(request.get("task", "")) == "cancel" \
				else Msg.make("courier.order.unit_task", {"task": BattleOrders.word(repo, String(request.get("task", "")))})
		"SUPPLY_CARRY_SET":
			return Msg.make("courier.order.carry", {"n": int(o.get("days", 0))})
		"SUPPLY_POINT_SET", "SUPPLY_POINT_CLEAR":
			return Msg.make("courier.order.supply", {"regiment": String(c["target"])})
		"KING_REPORT":
			return Msg.make("courier.order.battle_report")
		PrisonerCommunications.ACTION:
			return Msg.make("courier.order.hand_over" if String(o.get("phase", "")) == "fulfill" else "courier.order.prisoner_letter")
		HouseSummons.ACTION:
			return Msg.make("courier.order.summons")
		LawSystem.ACTION:
			return decree_words(o)
	return Msg.make("courier.order.stand")


## What a decree's courier carries: "Decree: <law> → <value>", as a message.
static func decree_words(order: Dictionary) -> Dictionary:
	return Msg.make("courier.decree", {"law_label": String(order.get("law", "")),
		"value_word": String(order.get("value", ""))})


## "Rain ×0.85", or just "Clear": the province and manor cards say what the
## factor is for; a courier's card is about his ride. The weather's label, or
## a message with its factor.
static func weather_short(repo: DataRepository, kind: String) -> Variant:
	var permille := Weather.speed_permille(repo, kind)
	if permille >= 1000:
		return Weather.label_of(repo, kind)
	return Msg.make("courier.card.weather", {"weather": Weather.label_of(repo, kind), "times": "%.2f" % (float(permille) / 1000.0)})


## Whether the weather here is foul enough for the card's foul-weather
## painting: it slows a rider to courier_paint_foul_permille or less. The
## card carries the flag; which painting that is, and whether it is
## installed, is CardArt's (scripts/ui/).
static func foul_weather(repo: DataRepository, weather: String) -> bool:
	var row: Dictionary = repo.weather_kinds.get(weather, {})
	return not row.is_empty() \
		and int(row.get("speed_permille", 1000)) <= int(repo.bal("courier_paint_foul_permille"))


static func card(repo: DataRepository, state: GameState, id: int) -> Dictionary:
	var c := courier(state, id)
	if c.is_empty():
		return {}
	var realm := repo.resolve_realm("player_realm")
	var kind := String(c["kind"])
	var here := Vector2i(int(c["x_m"]), int(c["y_m"]))
	var wx := Weather.at(repo, state, ArmyRoute.metres_to_pack(repo, here), state.absolute_day())
	var path: Array = c["path"]
	var ground := String(path[0][2]) if not path.is_empty() else "offroad"
	var days := CourierSystem.days_left(repo, state, c)
	var is_spy := kind == CourierSystem.SPY
	var carrying := carrying_words(repo, state, c)
	return {
		"kind": "courier", "id": int(c["id"]), "title": title(repo, state, id),
		"subtitle": Msg.make("courier.card.spy_of", {"kingdom_label": String((repo.kingdoms.get(realm, {}) as Dictionary).get("label", ""))}) if is_spy \
			else Msg.make("courier.card.courier_of", {"kind": Msg.make(String(KINDS.get(kind, "courier.kind.ordinary"))),
			"kingdom_label": String((repo.kingdoms.get(realm, {}) as Dictionary).get("label", ""))}),
		"kingdom_code": realm, "initial": "C",
		"courier_kind": kind, "foul_weather": foul_weather(repo, wx),
		"stats": [], "rates": [], "features": [], "production": [], "actions": [],
		"fields": [
			# short: the fixed left column wraps a long value line by line, and
			# the title already names the regiment
			["carrying", Msg.make("courier.card.spy_errand") if is_spy else carrying],
			["ordered", Calendar.date_of_day(int(c["issued"]))],
			["arrives", Msg.make("courier.card.arrives", {"n": days})],
			["ground", Msg.make(String(GROUND[ground])) if GROUND.has(ground) else ground],
			["weather", weather_short(repo, wx)],
		],
		"known": "courier",
		"center": ArmyRoute.metres_to_pack(repo, here),
		"ask": "",
	}
