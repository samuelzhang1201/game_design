extends SceneTree
## Plays reigns by random orders and looks for what a written test would not think of: a script error,
## a day that does not end, a save that does not open, a save that reads back unlike the state or in
## another order (KERNEL_INTERNALS.md §8), a loaded game that plays the next day unlike the one that
## was never saved, and a state that breaks a rule of tools/state_rules.gd, looked at after every order
## and every day. Not a CI check: run it after a change to the kernel or to what a save holds.
##
##   Godot --headless --path . -s tools/random_reign.gd [-- --days 60 --orders 6 --seeds 1,2,3 --invasion 1 --siege 5 --months 0]
##   Godot --headless --path . -s tools/random_reign.gd -- --events ev_
##
## The council's events are answered at random, some of them days late. `--months 12` first plays twelve
## months by their ends alone, every event answered and the realm's mood thrown anew each month, so that the
## chapter's forks open on all sides: that takes seconds and reaches its later beats.
## `--invasion 1` opens on the invasion: sieges, militias and battles from the first days on.
## `--siege 5` camps two regiments of the king's before an enemy town every five days, under his order to
## besiege it: random marches take them away before a siege of theirs opens.
## `--revolt 10` has the Duke's party take up arms on that day, with its lords in it (Revolts).
## `--events ev_` plays no reign: it opens each event whose id begins so (`ev_`, `c0_`, `war`, `ev_18`) in a
## state that meets its trigger, takes every answer from the same save, and plays three days and a month's end
## on. An EVENT line tells of an answer not offered, an effect that did not come, and a figure that stands
## otherwise a month later than the answer moved it; the last is for the reader to judge.
## A purse that moved without a line that says why (Purses) is a rule broken too.
## Prints a RULE line for each rule broken, once while it stays broken, two lines a reign, the second its
## events as event>answer(month), then the orders the kernel never accepted (they were not exercised), and
## exits 1 when a reign failed. The same seed gives the same reign. A script error does not end a
## reign: look for SCRIPT ERROR in the output. A reign of 60 days takes a minute or two.

const RandomOrders := preload("res://tools/random_orders.gd")
const StateRules := preload("res://tools/state_rules.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const EventRounds := preload("res://tools/event_rounds.gd")
const InvasionPlay := preload("res://tests/invasion_play.gd")

const SAVE_EVERY := 6  ## days between two saves
const LOOK_EVERY := 5  ## days between two looks at what the crown holds
const CAPTURE_EVERY := 8  ## days between two captures: random orders seldom take a prisoner
const ANSWER_SHARE := 0.7  ## of the days on which a waiting event is answered
const TREASURY := 60000.0  ## so that few orders are refused for want of money
const WORKSHOPS := 12

var __repo: DataRepository
var __path := "user://random_reign_%d.json" % OS.get_process_id()
var __accepted := {}  ## action code -> how often
var __tried := {}
var __people := {}  ## StateRules.people at the last look
var __seen := {}  ## the rules broken at the last look
var __purses := {}  ## what each purse held when its month began: its figure less its lines (Purses)
var __purse_month := -1  ## the month they are of
var __events: Array[String] = []  ## the reign's events, each with its answer and the month
var __broken := 0  ## how many RULE lines the reign has printed


func _initialize() -> void:
	__repo = DataRepository.load_all("res://data")
	if __arg("--invasion", "0") == "1":
		__repo = InvasionPlay.open_on_invasion(__repo)
	var failed := 0
	if __arg("--events", "") != "":
		__every_event(__arg("--events", ""))
		DirAccess.remove_absolute(__path)
		quit(1 if __broken > 0 else 0)
		return
	for reign: String in __arg("--seeds", "1,2,3").split(",", false):
		var said := __play(int(reign), int(__arg("--days", "60")), int(__arg("--orders", "6")))
		failed += 1 if said != "" else 0
	DirAccess.remove_absolute(__path)
	var never := __tried.keys().filter(func(code: String) -> bool: return not __accepted.has(code))
	never.sort()
	print("never accepted: ", ", ".join(never.map(func(code: String) -> String: return "%s (%d tries)" % [code, __tried[code]])))
	quit(1 if failed > 0 else 0)


func __arg(name: String, default: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else default


## Every event whose id begins with `prefix`, opened where its trigger holds, each answer from the same save.
func __every_event(prefix: String) -> void:
	var saves := {}  # month -> the state then
	var kernel := Kernel.new(__repo)
	var random := RandomOrders.new(__repo, 7)
	__ask(kernel, &"start_campaign", [7])
	__ask(kernel, &"next_tick")
	saves[kernel.state.tick] = kernel.state.to_dict()
	for id: String in __repo.events_by_id:
		if not id.begins_with(prefix):
			continue
		var trigger := EventRounds.opens_when(__repo, id)
		var month := EventRounds.month_for(__repo, trigger, EventRounds.EARLIEST.get(id, EventRounds.EARLIEST.get(id.left(3), 2)))
		if month < 0:
			print("%s: no month for %s" % [id, trigger])
			continue
		while kernel.state.tick < month:
			__weigh_purses(kernel)   # the last ones weighed were another state's
			__answer(kernel, random)
			var said := __month(kernel, random)
			if said != "":
				__fault("%s is not reached: %s" % [id, said])
				return
			saves[kernel.state.tick] = kernel.state.to_dict()
		for row in __repo.event_choices_all():
			if row.event_id == id:
				__one_answer(saves[month], id, trigger, row)


## One answer of one event, beside a twin of the state that never opened it.
func __one_answer(save: Dictionary, id: String, trigger: String, row: EventChoice) -> void:
	var what := "%s>%s" % [id, row.choice_id]
	var kernel := Kernel.new(__repo)
	__ask(kernel, &"adopt_state", [GameState.from_dict(save)])
	var opened := [false]
	__ask(kernel, &"fixture", [func(state: GameState) -> void:
		state.pending_event = null
		EventState.edit_of(state).scheduled.clear()
		EventRounds.stand(__repo, state, id)
		opened[0] = EventRounds.meet(__repo, state, trigger) and EventRounds.meet(__repo, state, row.requires)])
	if not opened[0]:
		print("  EVENT %s: %s & %s is not met by a fixture, opened all the same" % [what, trigger, row.requires])
	var twin := Kernel.new(__repo)
	__ask(twin, &"adopt_state", [GameState.from_dict(kernel.state.to_dict())])
	__ask(kernel, &"fixture", [func(state: GameState) -> void:
		EventState.edit_of(state).scheduled.clear()
		EventState.edit_of(state).schedule(id, state.tick)
		kernel.engine.events.roll(state)])
	if kernel.state.pending_event == null or not kernel.state.pending_event.offers(row.choice_id):
		__fault("%s is not offered" % what)
		return
	var brings := ConversationBeats.event_presenter(kernel.state, __repo)
	if brings == "":
		__fault("%s: nobody brings it" % what)
	__people = StateRules.people(kernel.state)
	__seen = {}
	__weigh_purses(kernel)
	var done: OrderOutcome.OfEvent = __ask(kernel, &"apply_event_choice", [row.choice_id])
	__look(kernel, what, false)
	for op: String in EventRounds.unsaid(row.effects, done.effects):
		__fault("%s: nothing came of %s" % [what, op])
	var next: Array = [PendingEvent.id_of(kernel.state.pending_event)] + kernel.state.event_state.scheduled.map(func(beat: EventState.Beat) -> String: return "%s in %d" % [beat.event_id, beat.due_tick - kernel.state.tick])
	var random := RandomOrders.new(__repo, 11)
	for day in 3:
		var said := __day(kernel, random, [])
		if said != "":
			__fault("%s: day %d: %s" % [what, day, said])
		__look(kernel, what)
		__day(twin, random, [])
	__month(kernel, random)
	__month(twin, random)
	__look(kernel, what)
	var promised := EventRounds.promised(row.effects)
	for metric: String in promised:
		var kept := float(kernel.state.metrics.get(metric, 0.0)) - float(twin.state.metrics.get(metric, 0.0))
		if absf(kept - promised[metric]) > maxf(0.5, absf(promised[metric]) * 0.3):
			print("  EVENT %s: %s %+.1f, a month later %+.1f" % [what, metric, promised[metric], kept])
	var chain := next.filter(func(e: String) -> bool: return e != "")
	print("%s: month %d, brought by %s%s" % [what, int(save["tick"]), brings, "" if chain.is_empty() else ", then " + ", ".join(chain)])


func __fault(what: String) -> void:
	__broken += 1
	print("  EVENT ", what)


## The Duke's party takes up arms, with the lords of the houses that have land in it.
func __rise(state: GameState) -> void:
	var faction: String = __repo.factions.keys()[0]
	FactionSystem.found(__repo, state, faction, "conspiracy", 70, [])
	for who: String in ["char_lady_corina", "char_lord_edgar", "char_princess"]:
		FactionSystem.join(state, faction, who, 70, "a grievance")
	if not Revolts.open(__repo, state, faction):
		__fault("no revolt")


## One reign; "" when nothing was wrong, else what was, and on which day.
func __play(reign: int, days: int, orders: int) -> String:
	var kernel := Kernel.new(__repo)
	var random := RandomOrders.new(__repo, reign * 7919)
	__ask(kernel, &"start_campaign", [reign])
	__ask(kernel, &"next_tick")
	__ask(kernel, &"fixture", [__endow.bind(reign % 3 != 0)])
	var battles := {}
	__events.clear()
	__people = StateRules.people(kernel.state)
	__seen = {}
	__weigh_purses(kernel)
	__broken = 0
	__look(kernel, "the opening")
	var said := ""
	for month in int(__arg("--months", "0")):
		__ask(kernel, &"fixture", [__mood.bind(random)])
		__weigh_purses(kernel)
		__answer(kernel, random)
		said = __month(kernel, random)
		if said != "":
			break
		__look(kernel, "the month")
	var last: Array[String] = []
	for day in days if said == "" else 0:
		if day % LOOK_EVERY == 0:
			random.look_round(kernel.state)
		if day % CAPTURE_EVERY == 3:
			__ask(kernel, &"fixture", [__capture.bind(random, day)])
		var besiege := int(__arg("--siege", "0"))
		if besiege > 0 and day % besiege == 0:
			__ask(kernel, &"fixture", [__besiege.bind(random)])
		if random.chance(ANSWER_SHARE):
			__answer(kernel, random)
		for i in orders:
			last.append(__order(kernel, random))
			__look(kernel, last[-1], false)
		if day == int(__arg("--revolt", "-1")):
			__ask(kernel, &"fixture", [__rise])
			__look(kernel, "the revolt", false)
		var copy: Kernel = null
		if day % SAVE_EVERY == SAVE_EVERY - 1:
			copy = Kernel.new(__repo)
			said = __save_into(kernel, copy)
		var choices: Array[String] = []
		if said == "":
			said = __day(kernel, random, choices)
		if said == "" and copy != null:
			said = __day(copy, random, choices, true)
			if said == "":
				said = __unlike(copy.state, kernel.state)
			said = "the loaded game played on otherwise: " + said if said != "" else ""
		__look(kernel, "the day")
		if said != "":
			break
		for battle: Battle in kernel.state.battles:
			battles[battle.id] = true
	if said == "" and __broken > 0:
		said = "%d times a rule was broken, told above" % __broken
	print("reign %d: %s, %d battles" % [reign, "%d days ok" % days if said == "" else "FAILED by day %d: %s" % [kernel.state.absolute_day(), said], battles.size()])
	print("  its events: ", " ".join(__events))
	if said != "":
		print("  its last orders:\n    ", "\n    ".join(last.slice(-orders * 2)))
	return said


func __ask(kernel: Kernel, kind: StringName, args: Array = []) -> Variant:
	kernel.post(kind, args)
	kernel.step()
	return kernel.drain_outbox().filter(func(m: Dictionary) -> bool: return m.has("reply")).back()["reply"]


## Answers what waits in the council, and what each answer opens behind it.
func __answer(kernel: Kernel, random: RandomOrders) -> void:
	while kernel.state.pending_event != null:
		var event := kernel.state.pending_event
		var choice: String = (random.of(event.choices) as PendingEvent.Choice).choice_id
		__events.append("%s>%s(%d)" % [event.event_id, choice, kernel.state.tick])
		__ask(kernel, &"apply_event_choice", [choice])
		__look(kernel, "the answer " + choice, false)


func __order(kernel: Kernel, random: RandomOrders) -> String:
	var request := random.order(kernel.state, kernel.engine.actions)
	__tried[request.action_code] = int(__tried.get(request.action_code, 0)) + 1
	if (__ask(kernel, &"try_execute", [request]) as OrderOutcome).ok:
		__accepted[request.action_code] = int(__accepted.get(request.action_code, 0)) + 1
	return "day %d %s %s %s" % [kernel.state.absolute_day(), request.action_code, request.target, request.params]


## A month closed at once; "" or what stopped it. A battle that asks for a decision holds the month's one day.
func __month(kernel: Kernel, random: RandomOrders) -> String:
	var before := kernel.state.tick
	if __ask(kernel, &"next_tick") == null:
		var said := __day(kernel, random, [])
		if said != "":
			return said
	return "" if kernel.state.tick == before + 1 else "month %d did not close" % before


## A day to its end, its decisions taken at random into `choices`, or from them when `again`.
func __day(kernel: Kernel, random: RandomOrders, choices: Array[String], again := false) -> String:
	var asked := 0
	while asked < 100:
		var out: DayReply = __ask(kernel, &"advance_day")
		if out.status == Progress.COMPLETE:
			return ""
		if out.status != Progress.BLOCKED:
			return "the day ended as %s: %s" % [out.status, out.error]
		var decision := out.decision
		if not again:
			choices.append(random.of(decision["choices"]))
		elif asked >= choices.size():
			return "it asked for a decision more: %s" % decision
		__ask(kernel, &"resolve_battle_decision", [String(decision["token"]), choices[asked]])
		asked += 1
	return "the day did not end after %d decisions" % asked


func __save_into(kernel: Kernel, copy: Kernel) -> String:
	if not bool(__ask(kernel, &"save_campaign", [__path])):
		return "it could not be saved"
	var got: Variant = __ask(copy, &"load_campaign", [__path])
	if got != Kernel.Result.OK:
		return "its save does not open: %s" % copy.last_error_detail
	var said := __unlike(copy.state, kernel.state)
	return "its save reads back otherwise: " + said if said != "" else ""


## Where two states first differ, in a value or in the order of a table; "" when nowhere.
func __unlike(a: GameState, b: GameState) -> String:
	var was := b.to_dict()
	var now := a.to_dict()
	for table: String in was:
		if __text(now.get(table)) != __text(was[table]):
			return __first(table, now.get(table), was[table])
	return ""


static func __text(value: Variant) -> String:
	return JSON.stringify(value, "", false, true)


static func __first(at: String, a: Variant, b: Variant) -> String:
	if a is Dictionary and b is Dictionary:
		if a.has_all(b.keys()) and a.size() == b.size() and __text(a.keys()) != __text(b.keys()):
			return "%s has its keys in another order, first %s, not %s" % [at, str(a.keys()).left(150), str(b.keys()).left(150)]
		if __text(a.keys()) != __text(b.keys()):
			return "%s has the keys %s, not %s" % [at, str(a.keys()).left(300), str(b.keys()).left(300)]
		for key: Variant in b:
			if __text(a[key]) != __text(b[key]):
				return __first("%s.%s" % [at, key], a[key], b[key])
	if a is Array and b is Array and a.size() == b.size():
		for i: int in b.size():
			if __text(a[i]) != __text(b[i]):
				return __first("%s[%d]" % [at, i], a[i], b[i])
	return "%s is %s, not %s" % [at, __text(a).left(300), __text(b).left(300)]


## Money, war workshops and, for `summoned`, the houses' regiments in the field.
func __endow(state: GameState, summoned: bool) -> void:
	state.metrics["treasury"] = TREASURY
	state.metrics["lord_gold"] = TREASURY
	var manors := __repo.cells.keys().filter(func(c: int) -> bool: return MapManors.is_manor(__repo, c) and MapManors.is_crowns(__repo, state, c))
	for cell: int in manors.slice(0, WORKSHOPS):
		state.manor_buildings[str(cell)] = [ManorBuildings.WORKSHOP]
	if summoned:
		SuiteData.summoned(__repo, state)


## The figures that the chapter's forks and the events' triggers read, anywhere they can be.
func __mood(state: GameState, random: RandomOrders) -> void:
	for metric: String in ["unrest", "peasant_contentment", "legitimacy"]:
		state.metrics[metric] = float(random.rng.randi_range(5, 95) if random.chance(0.5) else random.rng.randi_range(20, 60))
	state.metrics["treasury"] = float(random.of([100, 5000, 20000, TREASURY]))
	state.metrics["grain"] = float(random.of([50, 20000, 60000]))


## Two of the king's regiments that fight nowhere camp before an enemy town, his order to besiege it in
## their hands.
func __besiege(state: GameState, random: RandomOrders) -> void:
	var town: String = random.of(__repo.burgs.keys().filter(func(t: String) -> bool:
		return ArmySieges.can_besiege(__repo, state, random.realm, t)))
	var free := state.regiments.keys().filter(func(c: String) -> bool:
		return HouseMen.is_kings(__repo, state, c) and Battle.of(state, c) == null and ArmySystem.fit_count(__repo, state, c) > 0 \
			and not Units.is_naval(__repo, c, state) and Regiment.militia_town_of(state, c) == "")
	if town == "" or free.size() < 2:
		return
	var units: Array[String] = [random.of(free)]
	units.append(random.of(free.filter(func(c: String) -> bool: return c != units[0])))
	units.sort()
	var at := InvasionPlay.town_m(__repo, town)
	var facts: Array[Missive.Fact] = [Missive.Span.new("town_people", Msg.make("letter.label.siege"), 5000, 9000)]
	MissiveLog.add(__repo, state, Missive.new("spy", "credible", state.absolute_day(),
		MapTargets.on_map(__repo, MapTarget.manor(int(MapEconomy.burg_cells(__repo)[town]))), Msg.make("letter.title.king_report"), facts))
	var given := ArmyTasks.issue(__repo, state, {"kind": "siege", "unit_codes": units, "center_x_m": at.x, "center_y_m": at.y,
		"radius_m": 1000, "known_target_id": town, "encounter_policy": ""})
	if not given.is_ok():
		__fault("no siege of %s: %s" % [town, given.error])
		return
	for i in units.size():
		InvasionPlay.place(__repo, state, units[i], at + Vector2i(12000, 0) * (1 if i == 0 else -1), ArmySystem.ORDER_STANDBY)
		var rider := Courier.new(state.regiments[units[i]].order_id, "", units[i])
		CourierArrivals.deliver_one(__repo, state, rider, CourierOrder.AreaWarrant.new(given.id, given.revision))


## The crown takes some of a foe's men and a foe some of the crown's.
func __capture(state: GameState, random: RandomOrders, day: int) -> void:
	for ours: bool in [true, false]:
		var takers := (state.regiments.keys() + state.foes.keys()).filter(func(c: String) -> bool:
			return PrisonerSystem.live_holder(__repo, state, c) and (ArmySystem.realm_of(__repo, c, state) == random.realm) == ours)
		var identity: String = random.of(["noble", "commoner", "commander"])
		var from: Array = state.military_cohorts.values().filter(func(c: MilitaryCohort) -> bool:
			return c.stage == "active" and __can_be_taken(state, c, identity) and (ArmySystem.realm_of(__repo, c.unit_code, state) == random.realm) != ours)
		if takers.is_empty() or from.is_empty():
			continue
		var id := "random-%d-%s" % [day, ours]
		var taken: MilitaryCohort = random.of(from)
		var holder: String = random.of(takers)
		var named: Dictionary[String, String] = {}
		if taken.has_person():
			named[taken.person_id] = holder
		PrisonerSystem.capture(__repo, state, PrisonerSystem.Capture.new(id, 900000 + day, {holder: 1},
			[MenMove.OfCohort.new(taken.id, "fit", "captured_current", 1 if taken.has_person() else random.rng.randi_range(5, 40))], id, named))


## A band of `identity` large enough to lose some, or one person: a commander, but not the king.
static func __can_be_taken(state: GameState, c: MilitaryCohort, identity: String) -> bool:
	if identity != "commander":
		return c.fit >= 40 and c.identity == identity
	return c.has_person() and c.fit == 1 and state.characters[c.person_id].category != "player"


## Prints what the state breaks now and did not at the last look.
func __look(kernel: Kernel, after: String, settled := true) -> void:
	var now := {}
	for line: String in StateRules.broken(__repo, kernel.state, settled) + StateRules.moved(__people, kernel.state):
		now[line] = true
		if not __seen.has(line):
			__broken += 1
			print("  RULE day %d after %s: %s" % [kernel.state.absolute_day(), after.left(220), line.left(420)])
	__seen = now
	__people = StateRules.people(kernel.state)
	__audit_purses(kernel, after)


func __weigh_purses(kernel: Kernel) -> void:
	__purse_month = kernel.state.tick
	for purse in Purses.ALL:
		var month: PurseMonth = kernel.state.purse_month.get(purse)
		__purses[purse] = float(kernel.state.metrics[purse]) - (month.moved() if month != null else 0.0)


## Every purse when its month began, plus its lines, is the purse now.
func __audit_purses(kernel: Kernel, after: String) -> void:
	var was := __purses.duplicate()
	if kernel.state.tick == __purse_month + 1 and kernel.current_report != null:
		for purse: String in kernel.current_report.purses:
			was[purse] = float(was[purse]) + kernel.current_report.purses[purse].moved()
	__weigh_purses(kernel)
	for purse: String in was:
		if absf(float(was[purse]) - float(__purses[purse])) > 0.01:
			__broken += 1
			print("  RULE day %d after %s: %s moved by %.2f without a line" % [kernel.state.absolute_day(), after.left(220),
				purse, float(__purses[purse]) - float(was[purse])])
