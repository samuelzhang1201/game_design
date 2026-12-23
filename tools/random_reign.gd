extends SceneTree
## Plays reigns by random orders and looks for what a written test would not think of: a script error,
## a day that does not end, a save that does not open, a save that reads back unlike the state or in
## another order (KERNEL_INTERNALS.md §8), a loaded game that plays the next day unlike the one that
## was never saved, and a state that breaks a rule of tools/state_rules.gd, looked at after every order
## and every day. Not a CI check: run it after a change to the kernel or to what a save holds.
##
##   Godot --headless --path . -s tools/random_reign.gd [-- --days 60 --orders 6 --seeds 1,2,3 --invasion 1]
##
## `--invasion 1` opens on the invasion: sieges, militias and battles from the first days on.
## Prints a RULE line for each rule broken, once while it stays broken, a line a reign, then the orders the kernel never accepted (they were not exercised), and
## exits 1 when a reign failed. The same seed gives the same reign. A script error does not end a
## reign: look for SCRIPT ERROR in the output. A reign of 60 days takes a minute or two.

const RandomOrders := preload("res://tools/random_orders.gd")
const StateRules := preload("res://tools/state_rules.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const InvasionPlay := preload("res://tests/invasion_play.gd")

const SAVE_EVERY := 6  ## days between two saves
const LOOK_EVERY := 5  ## days between two looks at what the crown holds
const CAPTURE_EVERY := 8  ## days between two captures: random orders seldom take a prisoner
const TREASURY := 60000.0  ## so that few orders are refused for want of money
const WORKSHOPS := 12

var __repo: DataRepository
var __path := "user://random_reign_%d.json" % OS.get_process_id()
var __accepted := {}  ## action code -> how often
var __tried := {}
var __people := {}  ## StateRules.people at the last look
var __seen := {}  ## the rules broken at the last look
var __broken := 0  ## how many RULE lines the reign has printed


func _initialize() -> void:
	__repo = DataRepository.load_all("res://data")
	if __arg("--invasion", "0") == "1":
		__repo = InvasionPlay.open_on_invasion(__repo)
	var failed := 0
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


## One reign; "" when nothing was wrong, else what was, and on which day.
func __play(reign: int, days: int, orders: int) -> String:
	var kernel := Kernel.new(__repo)
	var random := RandomOrders.new(__repo, reign * 7919)
	__ask(kernel, &"start_campaign", [reign])
	__ask(kernel, &"next_tick")
	__ask(kernel, &"fixture", [__endow.bind(reign % 3 != 0)])
	var battles := {}
	__people = StateRules.people(kernel.state)
	__seen = {}
	__broken = 0
	__look(kernel, "the opening")
	var last: Array[String] = []
	var said := ""
	for day in days:
		if day % LOOK_EVERY == 0:
			random.look_round(kernel.state)
		if day % CAPTURE_EVERY == 3:
			__ask(kernel, &"fixture", [__capture.bind(random, day)])
		for i in orders:
			last.append(__order(kernel, random))
			__look(kernel, last[-1], false)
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
		for battle: Dictionary in kernel.state.battles:
			battles[battle["id"]] = true
	if said == "" and __broken > 0:
		said = "%d times a rule was broken, told above" % __broken
	print("reign %d: %s, %d battles" % [reign, "%d days ok" % days if said == "" else "FAILED by day %d: %s" % [kernel.state.absolute_day(), said], battles.size()])
	if said != "":
		print("  its last orders:\n    ", "\n    ".join(last.slice(-orders * 2)))
	return said


func __ask(kernel: Kernel, kind: StringName, args: Array = []) -> Variant:
	kernel.post(kind, args)
	kernel.step()
	return kernel.drain_outbox().filter(func(m: Dictionary) -> bool: return m.has("reply")).back()["reply"]


func __order(kernel: Kernel, random: RandomOrders) -> String:
	var request := random.order(kernel.state, kernel.engine.actions)
	__tried[request.action_code] = int(__tried.get(request.action_code, 0)) + 1
	if bool(__ask(kernel, &"try_execute", [request])["ok"]):
		__accepted[request.action_code] = int(__accepted.get(request.action_code, 0)) + 1
	return "day %d %s %s %s" % [kernel.state.absolute_day(), request.action_code, request.target, request.params]


## A day to its end, its decisions taken at random into `choices`, or from them when `again`.
func __day(kernel: Kernel, random: RandomOrders, choices: Array[String], again := false) -> String:
	var asked := 0
	while asked < 100:
		var out: Dictionary = __ask(kernel, &"advance_day")
		if out["status"] == "complete":
			return ""
		if out["status"] != "blocked":
			return "the day ended as %s" % out
		var decision: Dictionary = out["decision"]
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
		state.manor_buildings[str(cell)] = [WorkshopSystem.BUILDING]
	if summoned:
		SuiteData.summoned(__repo, state)


## The crown takes some of a foe's men and a foe some of the crown's.
func __capture(state: GameState, random: RandomOrders, day: int) -> void:
	for ours: bool in [true, false]:
		var takers := (state.regiments.keys() + state.foes.keys()).filter(func(c: String) -> bool:
			return PrisonerSystem.live_holder(__repo, state, c) and (ArmySystem.realm_of(__repo, c, state) == random.realm) == ours)
		var identity: String = random.of(["noble", "commoner"])
		var from: Array = state.military_cohorts.values().filter(func(c: MilitaryCohort) -> bool:
			return c.stage == "active" and c.fit >= 40 and c.identity == identity and (ArmySystem.realm_of(__repo, c.unit_code, state) == random.realm) != ours)
		if takers.is_empty() or from.is_empty():
			continue
		var id := "random-%d-%s" % [day, ours]
		PrisonerSystem.capture(__repo, state, {"capture_id": id, "battle_id": 900000 + day, "participants": {random.of(takers): 1}, "reason": id,
			"changes": [{"cohort_id": (random.of(from) as MilitaryCohort).id, "from": "fit", "to": "captured_current", "count": random.rng.randi_range(5, 40)}]})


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
