extends SceneTree
## How often two ministers fall out (docs/design/COUNCIL_SYSTEM.md, "Council debates"): reigns
## played by their months' ends alone, with `--orders` random orders a month, every event answered
## at random, and half of the debates ruled on, the rest left to settle themselves. Prints each
## debate, then a line a reign: the debates, and how many to a season of three months.
## `--set` tries other lines: rows of data/council/balance.csv, or `rest`, the order's cooldown.
##   Godot --headless --path . -s tools/balance/council_debates.gd [-- --seeds 1,2 --months 24 --orders 8 --set debate_weight=10,rest=2]

const RandomOrders := preload("res://tools/random_orders.gd")
const SEASON := 3.0

var __repo: DataRepository


func _init() -> void:
	__repo = DataRepository.load_all("res://data")
	for pair: String in __arg("--set", "").split(",", false):
		var row := pair.split("=")
		if row[0] == "rest":
			__repo.actions[CouncilDebates.RULE].cooldown_ticks = int(row[1])
		else:
			__repo.balance[row[0]] = float(row[1])
	for reign: String in __arg("--seeds", "1,2").split(",", false):
		__play(int(reign), int(__arg("--months", "24")), int(__arg("--orders", "8")))
	quit(0)


func __arg(name: String, default: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else default


func __play(reign: int, months: int, orders: int) -> void:
	var kernel := Kernel.new(__repo)
	var random := RandomOrders.new(__repo, reign * 7919)
	__ask(kernel, &"start_campaign", [reign])
	__ask(kernel, &"next_tick")
	random.look_round(kernel.state)
	var seen: Array[CouncilDebate] = []
	for month in months:
		if kernel.state.debate != null and random.chance(0.5):
			__ask(kernel, &"try_execute", [ActionRequest.make(CouncilDebates.RULE, random.params_of(CouncilDebates.RULE, kernel.state))])
		while kernel.state.pending_event != null:
			var choice: PendingEvent.Choice = random.of(kernel.state.pending_event.choices)
			__ask(kernel, &"apply_event_choice", [choice.choice_id])
			__note(kernel.state, seen)
		for i in orders:
			__ask(kernel, &"try_execute", [random.order(kernel.state, kernel.engine.actions)])
			__note(kernel.state, seen)
		if not __close_month(kernel, random):
			print("reign %d stopped in month %d" % [reign, kernel.state.tick])
			return
	print("reign %d: %d debates in %d months, %.2f a season" % [reign, seen.size(), months, seen.size() * SEASON / months])


func __note(state: GameState, seen: Array[CouncilDebate]) -> void:
	if state.debate == null or (not seen.is_empty() and seen[-1] == state.debate):
		return
	seen.append(state.debate)
	print("  month %d: %s for, %s against, %s over %s" % [state.tick, state.debate.favours, state.debate.opposes, state.debate.axis,
		Msg.key_of(state.debate.label) if Msg.key_of(state.debate.label) != "law.phrase" else state.debate.label["params"]["law_phrase"]])


## The month to its end, at once, or day by day where a battle asks for a decision.
func __close_month(kernel: Kernel, random: RandomOrders) -> bool:
	var before := kernel.state.tick
	__ask(kernel, &"next_tick")
	for i in 200:
		if kernel.state.tick > before:
			return true
		var decision: Dictionary = kernel.query(&"pending_decision")
		if not decision.is_empty():
			__ask(kernel, &"resolve_battle_decision", [String(decision["token"]), random.of(decision["choices"])])
		__ask(kernel, &"advance_day")
	return false


func __ask(kernel: Kernel, kind: StringName, args: Array = []) -> Variant:
	kernel.post(kind, args)
	kernel.step()
	return kernel.drain_outbox().filter(func(m: Dictionary) -> bool: return m.has("reply")).back()["reply"]
