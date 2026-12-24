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


## A courier's title, a message: where he rides and for what.
static func title(repo: DataRepository, state: GameState, id: int) -> Dictionary:
	var c := Courier.find(state, id) if state != null else null
	if c == null:
		return Msg.make("courier.title.unknown")
	if c.is_spy():
		return Msg.make("courier.title.spy", {"place": Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo, c.aim()))})
	if c.first() is CourierOrder.Decree:
		return Msg.make("courier.title.decree", {"place": LawSystem.place_label(repo, state, c.target)})
	if c.to_town() != "":
		return Msg.make("courier.title.to_town", {"town": c.to_town()})
	if c.house_bound():
		return Msg.make("courier.title.to_house", {"house": (c.first() as CourierOrder.Summons).house})
	if not Msg.is_blank(c.report_place()):
		return Msg.make("courier.title.report", {"place": c.report_place()})
	return Msg.make("courier.title.to_regiment", {"regiment": CourierSystem.recipient(c.target)})


## What a courier carries, an order after another in the sequence they run
## ("Supply orders for … · Orders to carry 10 days · Orders to march"): a
## message whose `orders` the screen words and joins.
static func carrying_words(repo: DataRepository, state: GameState, c: Courier) -> Dictionary:
	var out: Array = []
	for order in c.orders:
		out.append(__order_words(repo, state, c, order))
	return Msg.make("courier.carrying", {"orders": out})


## One of his orders in words: an order, a warrant with what it commands, or the letter he bears.
static func __order_words(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder) -> Dictionary:
	if order is CourierOrder.March:
		return Msg.make("courier.order.march") if order.foe == "" \
			else Msg.make("courier.order.attack", {"foe": ArmyAttack.name_of(repo, state, order.foe)})
	if order is CourierOrder.Stance:
		return Msg.make("courier.order.stance", {"stance_label": BattleSystem.stance_label(repo, order.stance)})
	if order is CourierOrder.AreaWarrant:
		var task := ArmyTasks.task_of(state, order.army_task_id)
		var snap: Dictionary = task.get("revisions", {}).get(str(order.task_revision), {})
		return Msg.make("courier.order.area_recall") if bool(snap.get("cancel", false)) \
			else Msg.make("courier.order.area_task", {"kind": ArmyTasks.kind_label(repo, task)})
	if order is CourierOrder.BattleWarrant:
		var warrant: Dictionary = state.battle_orders.get(order.battle_order_id, {}).get("request", {})
		return Msg.make("courier.order.warrant", {"kind": BattleOrders.word(repo, String(warrant.get("kind", "")))})
	if order is CourierOrder.UnitWarrant:
		var request: Dictionary = BattleTaskSystem.task_by_id(state, order.unit_task_id).get("request", {})
		return Msg.make("courier.order.unit_recall") if String(request.get("task", "")) == "cancel" \
			else Msg.make("courier.order.unit_task", {"task": BattleOrders.word(repo, String(request.get("task", "")))})
	if order is CourierOrder.Carry:
		return Msg.make("courier.order.carry", {"n": order.days})
	if order is CourierOrder.Supply:
		return Msg.make("courier.order.supply", {"regiment": c.target})
	if order is CourierOrder.Report:
		return Msg.make("courier.order.battle_report")
	if order is CourierOrder.Letter:
		return Msg.make("courier.order.hand_over" if order.phase == "fulfill" else "courier.order.prisoner_letter")
	if order is CourierOrder.Summons:
		return Msg.make("courier.order.summons")
	if order is CourierOrder.Decree:   # "Decree: <law> → <value>"
		return Msg.make("courier.decree", {"law_label": order.law, "value_word": order.value})
	return Msg.make("courier.order.seat" if order.action_code == "ARMY_SEAT" else "courier.order.stand")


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
	var c := Courier.find(state, id) if state != null else null
	if c == null:
		return {}
	var realm := repo.resolve_realm("player_realm")
	var here := c.at()
	var wx := Weather.at(repo, state, ArmyRoute.metres_to_pack(repo, here), state.absolute_day())
	var ground := String(c.path[0][2]) if not c.path.is_empty() else "offroad"
	var days := CourierSystem.days_left(repo, state, c)
	var carrying := carrying_words(repo, state, c)
	return {
		"kind": "courier", "id": c.id, "title": title(repo, state, id),
		"subtitle": Msg.make("courier.card.spy_of", {"kingdom_label": String((repo.kingdoms.get(realm, {}) as Dictionary).get("label", ""))}) if c.is_spy() \
			else Msg.make("courier.card.courier_of", {"kind": Msg.make(String(KINDS.get(c.kind, "courier.kind.ordinary"))),
			"kingdom_label": String((repo.kingdoms.get(realm, {}) as Dictionary).get("label", ""))}),
		"kingdom_code": realm, "initial": "C",
		"courier_kind": c.kind, "foul_weather": foul_weather(repo, wx),
		"stats": [], "rates": [], "features": [], "production": [], "actions": [],
		"fields": [
			# short: the fixed left column wraps a long value line by line, and
			# the title already names the regiment
			["carrying", Msg.make("courier.card.spy_errand") if c.is_spy() else carrying],
			["ordered", Calendar.date_of_day(c.issued)],
			["arrives", Msg.make("courier.card.arrives", {"n": days})],
			["ground", Msg.make(String(GROUND[ground])) if GROUND.has(ground) else ground],
			["weather", weather_short(repo, wx)],
		],
		"known": "courier",
		"center": ArmyRoute.metres_to_pack(repo, here),
		"ask": "",
	}
