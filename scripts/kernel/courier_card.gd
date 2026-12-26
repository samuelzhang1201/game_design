class_name CourierCard
extends RefCounted
## A courier's fact card for the left column
## (invariant 10): a FactCard.Rider. The painting is CardArt's, by courier kind.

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
		return Msg.make("courier.title.spy", {"place": MapManors.place_label(repo, state, MapCoords.metres_to_pack(repo, c.aim()))})
	if c.first() is CourierOrder.Decree:
		return Msg.make("courier.title.decree", {"place": LawDecrees.place_label(repo, state, c.target)})
	if c.to_town() != "":
		return Msg.make("courier.title.to_town", {"town": c.to_town()})
	if c.house_bound():
		return Msg.make("courier.title.to_house", {"house": (c.first() as CourierOrder.Summons).house})
	if not Msg.is_blank(c.report_place()):
		return Msg.make("courier.title.report", {"place": c.report_place()})
	return Msg.make("courier.title.to_regiment", {"regiment": CourierNews.recipient(c.target)})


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
		var given := task.numbered(order.task_revision) if task != null else null
		return Msg.make("courier.order.area_recall") if given != null and given.cancel \
			else Msg.make("courier.order.area_task", {"kind": task.label(repo) if task != null else ""})
	if order is CourierOrder.SiegePlan:
		return Msg.make("courier.order.siege_plan", {"town": order.town})
	if order is CourierOrder.Assault:
		return Msg.make("courier.order.siege_assault", {"town": order.town})
	if order is CourierOrder.BattleWarrant:
		var warrant: BattleOrder = state.battle_orders.get(order.battle_order_id)
		return Msg.make("courier.order.warrant", {"kind": BattleOrderRule.word(repo, warrant.request.kind if warrant != null else "")})
	if order is CourierOrder.UnitWarrant:
		var task := BattleTaskSystem.task_by_id(state, order.unit_task_id)
		var what := task.request.task if task != null else ""
		return Msg.make("courier.order.unit_recall") if what == "cancel" \
			else Msg.make("courier.order.unit_task", {"task": BattleOrderRule.word(repo, what)})
	if order is CourierOrder.Carry:
		return Msg.make("courier.order.carry", {"n": order.days})
	if order is CourierOrder.Supply:
		return Msg.make("courier.order.supply", {"regiment": c.target})
	if order is CourierOrder.Report and order.letter != null:
		return Msg.make("courier.order.siege_letter", {"town": order.letter.subject.code})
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
	return repo.weather_kinds.has(weather) \
		and Weather.speed_permille(repo, weather) <= int(repo.bal("courier_paint_foul_permille"))


## The card; null for a courier who rides no more.
static func card(repo: DataRepository, state: GameState, id: int) -> FactCard.Rider:
	var c := Courier.find(state, id) if state != null else null
	if c == null:
		return null
	var realm := repo.resolve_realm("player_realm")
	var realm_label := repo.realm_label(realm)
	var wx := Weather.at(repo, state, MapCoords.metres_to_pack(repo, c.at()), state.absolute_day())
	var ground := String(c.path[0][2]) if not c.path.is_empty() else "offroad"
	var out := FactCard.Rider.new("courier", "", title(repo, state, id), realm, "C")
	out.subtitle = Msg.make("courier.card.spy_of", {"kingdom_label": realm_label}) if c.is_spy() \
		else Msg.make("courier.card.courier_of", {"kind": Msg.make(String(KINDS.get(c.kind, "courier.kind.ordinary"))),
			"kingdom_label": realm_label})
	out.courier_kind = c.kind
	out.foul_weather = foul_weather(repo, wx)
	# short: the fixed left column wraps a long value line by line, and
	# the title already names the regiment
	out.say("carrying", Msg.make("courier.card.spy_errand") if c.is_spy() else carrying_words(repo, state, c))
	out.say("ordered", Calendar.date_of_day(c.issued))
	out.say("arrives", Msg.make("courier.card.arrives", {"n": CourierSystem.days_left(repo, state, c)}))
	out.say("ground", Msg.make(String(GROUND[ground])) if GROUND.has(ground) else ground)
	out.say("weather", weather_short(repo, wx))
	return out
