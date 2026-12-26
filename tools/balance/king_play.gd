extends RefCounted
## One whole reign under one kind of king, played day by day through the kernel's queue, and what was
## measured in it (issue #1343). Used by tools/balance/kings.gd, which plays many and writes them down,
## and tests/simulation/test_kings.gd.
##
## A king gives only orders a player can give, and pays for them. Events are answered on the day they
## come, by a policy of chapter0_policies.gd; what a battle asks is answered as the commanders would.
##
##   quiet     no order; the cheapest answers
##   steward   each month the council's first suggestion that answers a concern; the war below; the cheapest
##   builder   granaries, markets, harbours, mills and workshops on the crown's land, and what they need
##             first, as long as the lord's civil goods last; puts on the market what the factor sells on in a month, so that his
##             price stays up: his own goods first, to the people while they are under the chaplain's line
##             and else for gold, then the grain above the Steward's line; a royal relief when his goods
##             leave them under it; the cheapest
##   soldier   each month a new regiment while two months of wages stay in hand; goes for every host that is
##             over the border and that he can beat, and rides with his army; the most aggressive
##   gentle    tax at LOW_TAX, the stores opened while the people are under the chaplain's line, all unpaid
##             dues forgiven; the war below; the gentlest
##   hard      tax at HIGH_TAX, justice at its severest, unpaid dues pressed, one manor of a house seized a
##             month; the war below; the most aggressive
##   random    two random orders a day (tools/random_orders.gd), random answers
##   mended    random until MENDED_MONTH, the steward from then on
##
## One more is the builder who sells badly, and three are the quiet king with one habit, to see what that
## habit alone is worth:
##
##   dumper    the builder, but he puts all on the market that the factor takes, each month
##   warden    once the main host stands in its camp, his own regiments go to the crown's town nearest to it
##             and stay; he calls nobody
##   asker     asks the houses for an aid outside custom each month
##   almoner   grants a royal relief whenever it can be granted
##
## And one is a king who knows how a revolt is won:
##
##   captain   the soldier; while lords are in arms against him he lays siege to their seat with every regiment,
##             as soon as they are stronger together than the foes about it
##
## With `rising` the Duke's party takes up arms on the first day of that month (Revolts.open), with the lords of two
## landed houses in it, whatever the story has made of it; the reign then ends with the war.
##
## When the marshal writes that the men are unpaid, all but the quiet king and these two give the orders his letter
## offers: the men who stand in the field for nothing go home.
##
## The war of the steward, the gentle and the hard king: when a main host makes for a town of the crown's or
## holds one, he summons the houses and sends every regiment against it, if together they are stronger than the
## foes about it. If they are not within WAIT_DAYS, or no town is at stake, everybody goes home. The soldier
## summons the houses too while a host is over the border. Neither sends his men in one by one: they gather at
## the nearest town that is out of the foe's sight, and strike once those who stand together are the stronger.
##
## What a king knows: where every host stands and how strong it is, as a player does who reads each letter
## and sends his spies. That makes him a little better informed than most players.

const Policies := preload("res://tools/balance/chapter0_policies.gd")
const RandomOrders := preload("res://tools/random_orders.gd")

const KINGS: Array[String] = ["quiet", "steward", "builder", "soldier", "gentle", "hard", "random", "mended"]
const PROBES: Array[String] = ["dumper", "warden", "asker", "almoner", "captain"]
const ANSWERS := {"dumper": "cheapest", "warden": "cheapest", "asker": "cheapest", "almoner": "cheapest", "captain": "aggressive", "quiet": "cheapest", "steward": "cheapest", "builder": "cheapest", "soldier": "aggressive",
	"gentle": "gentle", "hard": "aggressive"}
const FIGURES: Array[String] = ["treasury", "grain", "legitimacy", "unrest", "peasant_contentment"]
const PURSES: Array[String] = ["lord_gold", "lord_civil", "strategic"]

const WORKS: Array[String] = ["granary", "market", "harbour", "mill", "war_workshop"]
const LOW_TAX := 2
const HIGH_TAX := 8
const RANDOM_ORDERS := 2       ## a day
const LOOK_EVERY := 5          ## days between two looks of the random king at what the crown holds
const MENDED_MONTH := 13
const WAR_EVERY := 5           ## days between two looks at the war
const WAIT_DAYS := 30          ## how long he keeps the houses waiting to be strong enough
const RECRUITS := 1000         ## the men of a regiment the soldier raises
const WAGES_KEPT := 2          ## months of wages he keeps in hand
const TOGETHER_M := 20000      ## within this of one of them, regiments stand together: an army camps that wide round a town
const REBELS: Array[String] = ["char_lady_corina", "char_lord_edgar"]
const FAR := 65                ## how far each who rises goes at least (commitment)
const MORALE := 40             ## under it a regiment is not sent into a fight

var repo: DataRepository
var player: Policies
## Orders the king leaves out ("" for none): the same reign without them shows what they are worth.
var without: Array[String] = []
## The only orders he gives ([] for all of his).
var only: Array[String] = []
## The month a revolt begins in; 0 for none.
var rising := 0

var __realm := ""
var __fork_months := 0  ## how long each answer of an event is tried on a copy (answers); 0 for a plain reign
var __forks: Array = []
var __fork_from := 1    ## the months whose events are tried
var __fork_to := 0
var __random: RandomOrders
var __orders := {}     ## action code -> {given, refused, moved: {figure -> sum}}
var __battles := {}    ## battle id -> "won", "lost" or "drawn"
var __fights: Array = []  ## each battle that was fought out, as __count_battle tells it
var __men_lost := {"dead": 0, "captured": 0, "killed": 0}
var __war := {"too_weak": 0, "gathering": 0, "striking": 0}  ## how his looks at a war ended
var __afield := {}     ## the regiments he has sent out and not yet called home
var __held := {}       ## the crown's towns a foe holds today
var __turns: Array[String] = []   ## each town that changed hands, with the day
var __plundered := {}  ## "host cell" of every manor a host took gold from
var __gold := {}       ## why -> what it brought or took of the treasury this year
var __why := {}        ## figure -> why -> how far it moved it in the reign
var __hosts := {}      ## host -> its modes and targets as they changed, with the day
var __events: Array[String] = []
var __missed: Array[String] = []  ## the bond's lines that failed
var __ending := ""
var __revolt := {}     ## how the revolt went (__rise, __count_revolt); {} for none


func _init(data: DataRepository) -> void:
	repo = data
	player = Policies.new(data)
	__realm = data.resolve_realm("player_realm")


## One reign of `king` on `seed_value`, `months` long: {king, seed, months, start, month: a row for each month's
## end, year: {month: the fuller row at the end of each twelfth}, orders, battles, fights, men_lost, war, turns, why, minds, hosts, gold, events,
## ending, missed, revolt, state (a hash of the last state), error ("" or why it stopped)}.
func play(king: String, seed_value: int, months: int) -> Dictionary:
	__begin()
	player.start(seed_value)
	player.run(&"next_tick")   # the opening month, as GameRoot opens it
	__random = RandomOrders.new(repo, seed_value * 7919)
	var out := {"king": king, "seed": seed_value, "months": months, "without": without, "only": only, "start": __figures(),
		"month": [], "year": {}, "gold": {}}
	out["error"] = __reign(king, months, out)
	out.merge({"orders": __orders, "battles": __tally(), "fights": __fights, "men_lost": __men_lost, "war": __war, "turns": __turns, "events": __events,
		"why": __why, "minds": __minds(), "hosts": __hosts, "ending": __ending, "missed": __missed, "revolt": __revolt, "state": JSON.stringify(__state().to_dict()).sha256_text().left(16)})
	return out


## The events of a reign of `king`, each with all its answers tried from the same save: [{king, seed, event,
## month, taken, answers: {choice id: the figures `after` months later}}]. Behind the answer the king rules on as he does.
## Only the events of the months `from` to `to` are tried, so that a reign can be split into short runs.
func answers(king: String, seed_value: int, from: int, to: int, after: int) -> Array:
	__fork_months = after
	__fork_from = from
	__fork_to = to
	__forks = []
	play(king, seed_value, to)
	__fork_months = 0
	for row: Dictionary in __forks:
		row.merge({"king": king, "seed": seed_value, "after": after})
	return __forks


## Every answer of the event that waits, each on a copy of its own.
func __fork(king: String, taken: String) -> void:
	var event := __state().pending_event
	var save := __state().to_dict()
	var row := {"event": event.event_id, "month": __state().tick, "taken": taken, "answers": {}}
	for choice in event.choices:
		var twin: RefCounted = (get_script() as GDScript).new(repo)
		row["answers"][choice.choice_id] = twin.follow(king, save, choice.choice_id, __state().tick + __fork_months - 1)
	__forks.append(row)


## The figures at the end of month `last`, when the event that waits in `save` gets the answer `choice`.
func follow(king: String, save: Dictionary, choice: String, last: int) -> Dictionary:
	player.kernel = Kernel.new(repo)
	player.run(&"adopt_state", [GameState.from_dict(save)])
	__begin()
	player.run(&"apply_event_choice", [choice])
	var why := __reign(king, last, {"month": [], "year": {}, "gold": {}})
	return __figures().merged({"towns_lost": __state().town_losses.size(), "error": why})


## Days on end until month `months` has closed, written into `out`; "" or why a day stopped.
func __reign(king: String, months: int, out: Dictionary) -> String:
	while __state().tick <= months:
		var month := __state().tick
		var rules := __rules_as(king, month)
		if month == rising and __state().revolt == null:
			player.run(&"fixture", [__rise])
		__answer(rules)
		__rule(rules)
		var before := __figures()
		var day := player.play_day()
		if day.status != Progress.COMPLETE:
			return "stopped on day %d: %s" % [__state().absolute_day(), day.error]
		__look()
		__count_revolt()
		if not day.ticked:
			__moved(before, "the days between")
		if day.ticked:
			__count_gold()
			for line in player.kernel.current_report.metric_deltas:
				if line.metric in FIGURES:
					__because(line.metric, Msg.key_of(line.reason), line.delta)
			(out["month"] as Array).append(__figures())
			if month % 12 == 0 or month == months:
				out["year"][str(month)] = __full_row()
				out["gold"][str(month)] = __gold
				__gold = {}
		if __revolt.get("verdict", "") != "":
			out["year"][str(month)] = __full_row()
			return ""
	return ""


func __begin() -> void:
	__orders = {}
	__battles = {}
	__fights = []
	__men_lost = {"dead": 0, "captured": 0, "killed": 0}
	__war = {"too_weak": 0, "gathering": 0, "striking": 0}
	__afield = {}
	__held = {}
	__turns = []
	__plundered = {}
	__gold = {}
	__why = {}
	__hosts = {}
	__events = []
	__missed = []
	__ending = ""
	__revolt = {}


func __state() -> GameState:
	return player.state()


## How `king` rules in `month`: the mended king changes his ways.
func __rules_as(king: String, month: int) -> String:
	if king == "mended":
		return "steward" if month >= MENDED_MONTH else "random"
	return king


# ---- his days ----------------------------------------------------------

func __rule(king: String) -> void:
	var s := __state()
	if king == "random":
		if s.absolute_day() % LOOK_EVERY == 0 or __random.towns.is_empty():
			__random.look_round(s)
		for i in RANDOM_ORDERS:
			__order(__random.order(s, player.kernel.engine.actions))
		return
	if s.day == 2:
		if not king in ["quiet", "warden", "asker", "almoner"]:
			__heed_the_pay()
		match king:
			"steward": __take_advice()
			"builder": __build(GoodsFactor.a_month(repo, __state()))
			"dumper": __build(GoodsFactor.barns(repo, __state()))
			"soldier", "captain": __raise()
			"gentle": __be_gentle()
			"hard": __be_hard()
			"asker": __order(ActionRequest.make("AID_ASK", {"occasion": "other"}))
			"almoner": __order(ActionRequest.make("ROYAL_RELIEF"))
	if s.absolute_day() % WAR_EVERY == 0:
		if king in ["steward", "gentle", "hard"]:
			__defend()
		elif king == "soldier":
			__attack()
		elif king == "captain":
			if not __besiege_the_seat():
				__attack()
		elif king == "warden":
			__watch()


## Every matter before the council, answered on the day it comes.
func __answer(king: String) -> void:
	while __state().pending_event != null:
		var event := __state().pending_event
		var choice := ""
		if king == "random":
			choice = (__random.of(event.choices) as PendingEvent.Choice).choice_id
		else:
			choice = player.pick_of(ANSWERS[king], player.rows_of(event.event_id, event.choices), 0).choice_id
		if __fork_months > 0 and event.choices.size() > 1 and __state().tick >= __fork_from and __state().tick <= __fork_to:
			__fork(king, choice)
		if event.event_id in ["c0_12", "c0_12p"]:
			__read_bond()
		if event.event_id in Policies.ENDINGS:
			__ending = event.event_id
		__events.append("%s>%s(%d)" % [event.event_id, choice, __state().tick])
		var before := __figures()
		player.run(&"apply_event_choice", [choice])
		__moved(before, "answer " + event.event_id)


## Which lines of the bond that stands the reckoning's figures miss.
func __read_bond() -> void:
	var page := Bond.standing(__state())
	if page == null:
		return
	var branch: String = page.bond.branches[0]
	var figures := Bond.figures_for(__state(), branch)
	for line in Bond.lines(repo, __state(), branch):
		if not line.holds(__state(), figures):
			__missed.append(line.metric)


## Gives an order and writes down what it moved; false when it was refused or is left out.
func __order(request: ActionRequest) -> bool:
	if request.action_code in without or not only.is_empty() and not request.action_code in only:
		return false
	var before := __figures()
	var done: OrderOutcome = player.run(&"try_execute", [request])
	var row: Dictionary = __orders.get_or_add(request.action_code, {"given": 0, "refused": 0, "moved": {}})
	row["given" if done.ok else "refused"] += 1
	if done.ok:
		__moved(before, "order " + request.action_code)
		var after := __figures()
		for figure: String in FIGURES + PURSES:
			var by: float = after[figure] - before[figure]
			if not is_zero_approx(by):
				row["moved"][figure] = snappedf(float(row["moved"].get(figure, 0.0)) + by, 0.01)
	return done.ok


func __may(request: ActionRequest) -> bool:
	return Msg.is_ok(player.kernel.engine.actions.validate(request, __state()))


## Gives the orders the marshal's letter on missed pay offers: the men who stand in the field for nothing go home.
func __heed_the_pay() -> void:
	var s := __state()
	var letters := s.missives.filter(func(m: Missive) -> bool: return m.kind == "pay_missed" and s.absolute_day() - m.day < Calendar.DAYS_PER_TICK)
	if letters.is_empty():
		return
	for offer in MissiveBoard.orders_of(repo, s, letters[-1]):
		if Msg.is_ok(offer.error):
			__order(offer.request)


func __take_advice() -> void:
	var report := player.kernel.current_report
	if report == null:
		return
	for said: Dictionary in report.suggestions:
		if said["source"] == "concern" and __order(said["request"]):
			return


## His works, and then at most `most` of his goods and the grain he can spare to the market.
func __build(most: int) -> void:
	for work in WORKS:
		while true:
			var site := __site_for(work)
			if site == null or not __order(site):
				break
	var left := mini(most, GoodsFactor.room(repo, __state(), "civil"))
	var own := mini(int(__state().metrics["lord_civil"]), left)
	if own > 0:
		var gift := ActionRequest.make("GOODS_GIVE", {"gold": own, "to": LordGoods.PEOPLE})
		var sale := ActionRequest.make("GOODS_SELL", {"pool": "civil", "gold": own, "from": ActionSystem.LORD})
		if __are_hungry() and __order(gift) or __order(sale):
			left -= own
	if __are_hungry():
		__order(ActionRequest.make("ROYAL_RELIEF"))
	var spare := int(__state().metrics["grain"] - ConcernScanner.line_of(__state(), repo, "grain"))
	if mini(spare, left) > 0:
		__order(ActionRequest.make("GOODS_SELL", {"pool": "civil", "gold": mini(spare, left)}))


## Whether the people are under the line the chaplain worries at.
func __are_hungry() -> bool:
	return float(__state().metrics["peasant_contentment"]) < ConcernScanner.line_of(__state(), repo, "peasant_contentment")


## The first of the crown's manors where `work` can be begun today, or one it needs first; null for none.
func __site_for(work: String) -> ActionRequest:
	var crowns := MapManors.manors_of_house(repo, __state(), MapManors.crown(__state()), __realm)
	for cell: int in crowns:
		var request := ActionRequest.make("MANOR_BUILD", {"cell": cell, "building": work})
		if __may(request):
			return request
	for needed in ManorBuildings.building_prereqs(repo, work):
		for cell: int in crowns:
			# only where it leads to the work itself
			if not ManorBuildings.building_land_ok(repo, __state(), cell, work) or ManorBuildings.has_building(__state(), cell, needed):
				continue
			var first := ActionRequest.make("MANOR_BUILD", {"cell": cell, "building": needed})
			if __may(first):
				return first
	return null


func __be_gentle() -> void:
	__decree("tax_rate", str(LOW_TAX))
	# the stores are opened once a decree: he shuts them again so that he can open them anew
	__decree("grain_ration", "release" if __are_hungry() else "market")
	for family: String in HouseContract.houses(repo, __state()):
		if HouseBook.of(__state(), family).unpaid > 0:
			__order(ActionRequest.make("DUES_FORGIVE", {"house": family}))


func __be_hard() -> void:
	__decree("tax_rate", str(HIGH_TAX))
	__decree("justice_severity", str(repo.laws["justice_severity"].highest))
	for family: String in HouseContract.houses(repo, __state()):
		var book := HouseBook.of(__state(), family)
		if book.unpaid > 0 and book.purse > 0:
			__order(ActionRequest.make("DUES_PRESS", {"house": family}))
	for family: String in HouseContract.houses(repo, __state()):
		var manors := MapManors.manors_of_house(repo, __state(), family, __realm)
		if not manors.is_empty():
			__order(ActionRequest.make("MANOR_SEIZE", {"cell": manors[0]}))
			return


## Decrees `value` unless it stands or the law still rests.
func __decree(law: String, value: String) -> void:
	if LawSystem.decreed(repo, __state(), law) == value or __state().tick < int(__state().law_cooldown.get(law, 0)):
		return
	__order(ActionRequest.make(CourierOrder.Decree.ACTION, {"law": law, "value": value}))


# ---- his wars ----------------------------------------------------------

## A new regiment of foot in the first town that can raise it, while the wages stay in hand.
func __raise() -> void:
	var s := __state()
	var free := RecruitmentSystem.available_commanders(repo, s, "infantry")
	if free.is_empty():
		return
	for town: String in TownStores.realm_towns(repo, s):
		var form := {"request_id": "raise %d %s" % [s.absolute_day(), town], "mode": RecruitmentProject.Request.NEW,
			"arm": "infantry", "unit_code": "", "commander_id": free[0], "noble_permille": 0,
			"source_population_field": WorldField.PEOPLE[0], "total": RECRUITS,
			"source_province": repo.burgs[town].province_code, "assembly_town": town}
		var offer := RecruitmentSystem.quote(repo, s, RecruitmentProject.Request.of(form))
		if Msg.is_ok(offer.error):
			if s.metrics["treasury"] - offer.gold >= WAGES_KEPT * ArmyPay.month_bill(repo, s):
				__order(ActionRequest.make("ARMY_RECRUIT", form))
			return


## The king's regiments against the main host that makes for a town or holds it, or home.
func __defend() -> void:
	var town := __town_at_stake()
	if town == "":
		__go_home(true)
		return
	__summon()
	var at := MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)
	__close_in(__ready_men(), __foes_near(at), at)


## Whether he lies before the rebels' seat, or sends every regiment there today. He does while they are in arms
## and his regiments are stronger together than the foes about the town.
func __besiege_the_seat() -> bool:
	var s := __state()
	if s.revolt == null or not s.revolt.is_open() or not ArmySieges.can_besiege(repo, s, __realm, s.revolt.seat):
		return false
	if s.regiments.keys().any(func(c: String) -> bool: return ArmyTasks.besieging(s, c) == s.revolt.seat):
		return true
	__summon()
	var ours := __ready_men()
	var at := MapManors.target_point_m(repo, HostMind.KIND_TOWN, s.revolt.seat)
	if ours.is_empty() or __power(ours, "attack") <= __power(__foes_near(at), "defend"):
		return false
	__ride_with(ours)
	return __order(ActionRequest.make("ARMY_TASK", {"request_id": "siege %d" % s.absolute_day(), "kind": "siege",
		"unit_codes": ours, "center_x_m": at.x, "center_y_m": at.y, "radius_m": 1000, "known_target_id": s.revolt.seat,
		"encounter_policy": ""}))


## The king's own regiments to the town nearest to the main host's camp, for as long as he reigns.
func __watch() -> void:
	var hosts := HostMind.hosts_in(repo, __state(), RaidHost.ROLE_MAIN)
	if hosts.is_empty():
		return
	var camp := Vector2(HostMind.home_m(repo, __state(), hosts[0]))
	var post := Vector2i.ZERO
	var best := INF
	for town: String in TownStores.realm_towns(repo, __state()):
		var there := MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)
		if Vector2(there).distance_to(camp) < best:
			best = Vector2(there).distance_to(camp)
			post = there
	for code: String in __ready_men():
		__send(code, post)


## The soldier goes for the nearest host he can beat, wherever it stands over the border.
func __attack() -> void:
	var hosts := __hosts_afield()
	if hosts.is_empty():
		__go_home(true)
		return
	__summon()
	var ours := __ready_men()
	if ours.is_empty():
		return
	var ours_power := __power(ours, "attack")
	var here := Vector2(Units.at_m(repo, __state(), ours[0]))
	var best: Array = []
	var best_d := INF
	for host in hosts:
		var columns := ArmySystem.live_regiments(repo, __state(), host)
		var far := here.distance_to(Vector2(Units.at_m(repo, __state(), columns[0])))
		if far < best_d and ours_power > __power(columns, "defend"):
			best = columns
			best_d = far
	if best.is_empty():
		__war["too_weak"] += 1
		__go_home(false)
		return
	__ride_with(ours)
	__close_in(ours, best, Units.at_m(repo, __state(), best[0]))


## `ours` against `foes` about `at`: those who stand together strike when they are the stronger, the others
## come up to them; until then all gather. If all of them are too weak they go home.
func __close_in(ours: Array, foes: Array, at: Vector2i) -> void:
	var against := __power(foes, "defend")
	if __power(ours, "attack") <= against:
		__war["too_weak"] += 1
		__go_home(false)
		return
	var body := __together(ours)
	var strike := __power(body, "attack") > against
	__war["striking" if strike else "gathering"] += 1
	var seen := Sight.seen_foes(repo, __state())
	var known := foes.filter(func(c: String) -> bool: return c in seen)
	var muster := Units.at_m(repo, __state(), body[0]) if strike else __muster_place(at)
	for code: String in ours:
		__afield[code] = true
		if not strike or not code in body:
			__send(code, muster)
		elif known.is_empty():
			__send(code, at)
		elif not ArmyAttack.foe_of(__state(), code) in known:
			var march := ActionRequest.make("ARMY_MARCH", {"regiment": code, "foe": __nearest(code, known)})
			if __may(march):
				__order(march)


## The most of `ours` that stand within TOGETHER_M of one of them.
func __together(ours: Array) -> Array:
	var best: Array = []
	for first: String in ours:
		var near := ours.filter(func(c: String) -> bool:
			return MapCoords.within_m(Units.at_m(repo, __state(), c), Units.at_m(repo, __state(), first), TOGETHER_M))
		if near.size() > best.size():
			best = near
			best.erase(first)
			best.push_front(first)
	return best


## The town the crown holds nearest to `at` that no foe can see; `at` itself when there is none.
func __muster_place(at: Vector2i) -> Vector2i:
	var best := at
	var best_d := INF
	for town: String in TownStores.realm_towns(repo, __state()):
		var there := MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)
		var far := Vector2(there).distance_to(Vector2(at))
		if far < best_d and ArmySeats.holds(repo, __state(), __realm, town) and __foes_near(there).is_empty():
			best = there
			best_d = far
	return best


## The king joins the first of his regiments that is out of its town, and stays with it.
func __ride_with(ours: Array) -> void:
	if __state().king_state.follow_code in ours:
		return
	for code: String in ours:
		var ride := ActionRequest.make("KING_FOLLOW", {"regiment": code})
		if __may(ride):
			__order(ride)
			return


func __nearest(code: String, foes: Array) -> String:
	var here := Vector2(Units.at_m(repo, __state(), code))
	var best: String = foes[0]
	for foe: String in foes:
		if here.distance_to(Vector2(Units.at_m(repo, __state(), foe))) < here.distance_to(Vector2(Units.at_m(repo, __state(), best))):
			best = foe
	return best


## The hosts over the border that are not on their way home.
func __hosts_afield() -> Array[String]:
	return HostMind.host_codes(__state()).filter(func(host: String) -> bool:
		var mind := __state().ai_hosts[host]
		return not mind.mode in HostMind.HOMEWARD and mind.mode != HostMind.MODE_ASSEMBLE and mind.kept_home == "" \
			and not ArmySystem.live_regiments(repo, __state(), host).is_empty())


## The crown's town a main host holds, besieges or marches on; "" for none.
func __town_at_stake() -> String:
	var s := __state()
	for town: String in s.occupations:
		if s.occupations[town].from == __realm:
			return town
	var mind := HostMind.of(s, HostMind.main_host(repo, s))
	if mind == null or not mind.mode in HostMind.TARGETING or mind.target_kind != HostMind.KIND_TOWN:
		return ""
	return mind.target_id


## Calls the houses to arms; one he has asked not again before the summons's own rest is over, though a foe in
## the realm would let him: who has just sent his men home does not call them back the next morning.
func __summon() -> void:
	for family: String in HouseContract.houses(repo, __state()):
		var last := HouseBook.of(__state(), family).summons
		if last != null and __state().absolute_day() - last.sent_day <= int(repo.bal("summons_cooldown_days")):
			continue
		var call_up := ActionRequest.make(CourierOrder.Summons.ACTION, {"house": family})
		if __may(call_up):
			__order(call_up)


## Everybody home whom he called out: the houses' men at once when the danger is over, else when they have
## waited long enough.
func __go_home(over: bool) -> void:
	var s := __state()
	for family: String in HouseContract.houses(repo, s):
		var summons := HouseBook.of(s, family).summons
		var waited := summons == null or s.absolute_day() - summons.sent_day > WAIT_DAYS
		var dismissed := ActionRequest.make("HOUSE_SEND_HOME", {"house": family})
		if (over or waited) and not HouseLevies.serving(repo, s, family).is_empty() and __may(dismissed):
			__order(dismissed)
	for code: String in __ready_men():
		var home := HouseLevies.home_town(repo, s, code)
		if home != "" and __afield.has(code):
			__afield.erase(code)
			__send(code, MapManors.target_point_m(repo, HostMind.KIND_TOWN, home))


## The land regiments that take the king's orders today and can march, in code order.
func __ready_men() -> Array:
	var s := __state()
	var out: Array = s.regiments.keys().filter(func(c: String) -> bool:
		return HouseMen.is_kings(repo, s, c) and Regiment.militia_town_of(s, c) == "" and Units.can_fight(repo, s, c) \
			and not HouseLevies.engaged(repo, s, c) and s.regiments[c].tie.disengaging == 0 \
			and not s.regiments[c].tie.captured and s.regiments[c].morale >= MORALE)
	out.sort()
	return out


func __power(codes: Array, stance: String) -> int:
	return codes.reduce(func(sum: int, c: String) -> int:
		return sum + (ArmyPower.power(repo, __state(), c, stance) if Units.can_fight(repo, __state(), c) else 0), 0)


## The foes a march on `at` would meet: those within a host's sight of it.
func __foes_near(at: Vector2i) -> Array:
	var reach := int(repo.bal("ai_sight_km") * 1000.0)
	return __state().foes.keys().filter(func(c: String) -> bool: return MapCoords.within_m(Units.at_m(repo, __state(), c), at, reach))


## Marches `code` to `at` unless it is there or on its way.
func __send(code: String, at: Vector2i) -> void:
	var unit: Regiment = __state().regiments[code]
	var reach := int(repo.bal("battle_contact_km") * 1000.0)
	if MapCoords.within_m(unit.at(), at, reach) or unit.order == ArmySystem.ORDER_MARCH and MapCoords.within_m(Vector2i(unit.dest_x_m, unit.dest_y_m), at, reach):
		return
	if unit.camp_town != "" and MapCoords.within_m(MapManors.target_point_m(repo, HostMind.KIND_TOWN, unit.camp_town), at, reach):
		return   # camped round the town, however far out its place is
	var pack := MapCoords.metres_to_pack(repo, at)
	var march := ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": pack.x, "y": pack.y})
	if __may(march):
		__order(march)


# ---- what is measured --------------------------------------------------

func __because(figure: String, why: String, by: float) -> void:
	if not is_zero_approx(by):
		var sums: Dictionary = __why.get_or_add(figure, {})
		sums[why] = snappedf(float(sums.get(why, 0.0)) + by, 0.01)


## What moved since `before`, all of it for one reason.
func __moved(before: Dictionary, why: String) -> void:
	for figure: String in FIGURES:
		__because(figure, why, float(__state().metrics.get(figure, 0.0)) - float(before[figure]))


## What moved the opinion of each who sits in the council at the end: {character: {seat, why: {reason: sum}}}.
## A decision's own drift is told by the order it was given for.
func __minds() -> Dictionary:
	var out := {}
	for seat: String in __state().council:
		var who: Character = __state().characters.get(__state().council[seat])
		if who == null:
			continue
		var sums := {}
		for line in who.opinion_log:
			var why := Msg.key_of(line.reason)
			if why == OpinionDrift.REASON:
				why = "%s %s" % [line.reason["params"]["stance"], Msg.key_of(line.reason["params"]["label"])]
			sums[why] = int(sums.get(why, 0)) + int(line.delta)
		out[who.id] = {"seat": seat, "why": sums}
	return out


func __figures() -> Dictionary:
	var out := {}
	for figure: String in FIGURES + PURSES:
		out[figure] = snappedf(float(__state().metrics.get(figure, 0.0)), 0.01)
	return out


## The figures at a year's end, with the army, the land and the court.
func __full_row() -> Dictionary:
	var s := __state()
	var men := {"crown": 0, "houses": 0}
	var owed := 0
	for code: String in s.regiments:
		var unit: Regiment = s.regiments[code]
		if Units.is_naval(repo, code, s) or Regiment.militia_town_of(s, code) != "" or unit.tie.captured:
			continue
		men["crown" if HouseMen.house_of(repo, s, code) == MapManors.crown(s) else "houses"] += MilitaryRoster.living(s, code)
		owed += unit.house_service.owed
	var court := {}
	for seat: String in s.council:
		court[seat] = s.characters[s.council[seat]].opinion if s.characters.has(s.council[seat]) else null
	var houses := {}
	for family: String in HouseContract.houses(repo, s):
		houses[family] = HouseContract.regard(repo, s, family)
	var stages := {}
	for faction: String in s.factions:
		stages[faction] = s.factions[faction].stage if s.factions[faction].stands() else "over"
	var laws := {}
	for law in LawSystem.codes_on(repo, "economy") + LawSystem.codes_on(repo, "politics"):
		laws[law] = LawSystem.decreed(repo, s, law)
	var out := __figures()
	out.merge({"laws": laws, "men": men, "owed": owed, "wages": ArmyPay.month_bill(repo, s), "court": court, "houses": houses,
		"factions": stages, "battles": __tally(), "towns_lost": s.town_losses.size(), "towns_held_by_foes": __held.size(),
		"towns_back": __turns.filter(func(t: String) -> bool: return "given back" in t).size(),
		"plundered": __plundered.size(), "men_lost": __men_lost.duplicate()})
	return out


func __tally() -> Dictionary:
	var out := {"won": 0, "lost": 0, "drawn": 0}
	for id: String in __battles:
		out[__battles[id]] += 1
	return out


## The day's news: battles that ended, towns that changed hands, manors that were plundered.
func __look() -> void:
	var s := __state()
	for id: String in s.battle_records:
		if not __battles.has(id):
			__count_battle(id, s.battle_records[id])
	var held := {}
	for town: String in s.occupations:
		if s.occupations[town].from == __realm:
			held[town] = true
	for town: String in held.keys() + __held.keys():
		if held.has(town) != __held.has(town):
			__turns.append("%s %s day %d" % [town, "taken" if held.has(town) else "given back", s.absolute_day()])
	__held = held
	var said := {}   # host -> why its mode changed today
	for news: Dictionary in player.kernel.engine.day_ai:
		if news.get("type", "") == "host_mode":
			said[news["host"]] = news["why"]
	for host: String in s.ai_hosts:
		var now := ("%s %s %s" % [s.ai_hosts[host].mode, s.ai_hosts[host].target_id, s.ai_hosts[host].kept_home]).strip_edges()
		var before: Array = __hosts.get_or_add(host, [])
		if before.is_empty() or before[-1]["now"] != now:
			before.append({"day": s.absolute_day(), "now": now, "why": str(said.get(host, ""))})
		for cell: String in s.ai_hosts[host].raided:
			if s.ai_hosts[host].raided[cell].taken > 0:
				__plundered["%s %s" % [host, cell]] = true


## The Duke's party takes up arms, the lords of REBELS in it.
func __rise(state: GameState) -> void:
	var faction: String = repo.factions.keys()[0]
	if not FactionSystem.stands(state, faction):
		FactionSystem.found(repo, state, faction, "conspiracy", FAR, [])
	for who: String in REBELS:
		FactionSystem.join(state, faction, who, FAR, "a rising")
	var before := state.regiments.size()
	if not Revolts.open(repo, state, faction):
		__revolt = {"verdict": "nobody rose", "why": "", "day": state.absolute_day()}
		return
	__revolt = {"from": state.absolute_day(), "seat": state.revolt.seat, "houses": state.revolt.houses.size(),
		"men": __fit(ArmySystem.live_regiments(repo, state, state.revolt.host)), "gone": before - state.regiments.size(),
		"crown": __fit(state.regiments.keys()), "invaders": __invaders(state), "verdict": "", "why": "", "taken": []}


## Every host of the invasion that stands in the field or in its camp, as "code mode men".
func __invaders(state: GameState) -> Array:
	return HostMind.host_codes(state).filter(func(host: String) -> bool: return host != state.revolt.host).map(func(host: String) -> String:
		return "%s %s %d" % [host, state.ai_hosts[host].mode, __fit(ArmySystem.live_regiments(repo, state, host))])


func __fit(codes: Array) -> int:
	return codes.reduce(func(sum: int, c: String) -> int: return sum + ArmySystem.fit_count(repo, __state(), c), 0)


## The revolt's day: towns its host or the invaders hold, and its end.
func __count_revolt() -> void:
	var war := __state().revolt
	if war == null or __revolt.is_empty() or __revolt["verdict"] != "":
		return
	for town: String in __state().occupations:
		var by := __state().occupations[town]
		var line := "%s by %s" % [town, by.occupier]
		if by.occupier != __realm and not line in __revolt["taken"]:
			__revolt["taken"].append(line)
	__revolt["left"] = RevoltClock.days_left(repo, __state())
	if not war.is_open():
		__revolt.merge({"verdict": war.verdict, "why": Msg.key_of(war.reason), "day": __state().absolute_day()}, true)


func __count_battle(id: String, record: BattleRecord) -> void:
	var side := ""
	for unit in record.participants:
		if unit.realm == __realm:
			side = unit.side
	if side == "" or record.rounds == 0:
		return
	var winner := record.outcome.winner if record.outcome != null else ""
	__battles[id] = "drawn" if winner == "" else "won" if winner == side else "lost"
	var others := "def" if side == "att" else "att"
	__fights.append({"day": record.end_day, "town": record.town, "who": __who_fought(record, side), "side": side,
		"came": __battles[id], "rounds": record.rounds, "men": record.personnel.side(side).participants,
		"foes": record.personnel.side(others).participants, "dead": record.personnel.side(side).dead,
		"foes_dead": record.personnel.side(others).dead})
	__men_lost["dead"] += record.personnel.side(side).dead
	__men_lost["captured"] += record.personnel.side(side).captured
	__men_lost["killed"] += record.personnel.side(others).dead


## Whose battle it was on the crown's side: the "king" when a regiment under his orders fought in it, a
## "house" when only houses' own did, a town's "militia" when nobody else stood there.
func __who_fought(record: BattleRecord, side: String) -> String:
	var who := "militia"
	for unit in record.participants:
		if unit.side != side or unit.code.begins_with("militia:"):
			continue
		if HouseMen.is_kings(repo, __state(), unit.code):
			return "king"
		who = "house"
	return who


## The treasury's lines of the month that closed, by their reason.
func __count_gold() -> void:
	var month: PurseMonth = player.kernel.current_report.purses.get("treasury")
	if month == null:
		return
	for line in month.lines + month.ordered:
		var why := Msg.key_of(line.reason)
		__gold[why] = snappedf(float(__gold.get(why, 0.0)) + line.delta, 0.01)
