extends SceneTree
## What the council says over whole reigns (docs/design/COUNCIL_SYSTEM.md, "What the
## council raises"): each named policy (tools/balance/chapter0_policies.gd) answers every
## event and gives no other order, the council proposes orders for the whole reign, and each month's end prints one CSV line: the state,
## the concerns and the orders proposed. After each reign a line says how many
## different sets of orders it saw, the longest run of months one set stood, and the
## months contentment stood under 20 with no word of the people.
##   Godot --headless --path . -s tools/balance/council_advice.gd [-- --policies first,last --months 37 --seed 44]

const Policies := preload("res://tools/balance/chapter0_policies.gd")
## Contentment under which a month without a word of the people is counted.
const MISERY := 20.0


func _init() -> void:
	var names := "first,last,costliest,cheapest,aggressive,gentle"
	var months := 37
	var seed_value := 44
	var args := OS.get_cmdline_user_args()
	for i in range(args.size() - 1):
		match args[i]:
			"--policies":
				names = args[i + 1]
			"--months":
				months = int(args[i + 1])
			"--seed":
				seed_value = int(args[i + 1])
	var repo := DataRepository.load_all("res://data")
	if repo == null:
		push_error("council_advice: %s" % DataRepository.last_error)
		quit(1)
		return
	print("policy,month,treasury,grain,unrest,content,church,army,legitimacy,concerns,orders")
	for policy: String in names.split(",", false):
		__reign(Policies.new(repo), policy, months, seed_value)
	quit(0)


func __reign(player: Policies, policy: String, months: int, seed_value: int) -> void:
	player.start(seed_value)
	player.run(&"keep_council_phase", [CouncilPhase.GUIDED])
	var seen := {}
	var last := ""
	var run := 0
	var longest := 0
	var silent := 0
	var month := 0
	while month < months:
		var day := player.play_day()
		if day.status != Progress.COMPLETE:
			print("%s,stopped on day %d: %s" % [policy, player.state().absolute_day(), day.error])
			return
		if day.ticked:
			month += 1
			var report := player.kernel.current_report
			var concerns: Array = report.concerns.map(func(c: Dictionary) -> String:
				return "%s:%s" % [c["seat"], c["metric"]])
			var orders: Array = report.suggestions.map(func(s: Dictionary) -> String:
				return "%s:%s" % [s["seat"], s["pitch_key"]])
			var m := player.state().metrics
			print("%s,%d,%d,%d,%.1f,%.1f,%.1f,%.1f,%.1f,%s,%s" % [policy, player.state().tick, int(m["treasury"]),
				int(m["grain"]), m["unrest"], m["peasant_contentment"], m["church_opinion"], m["army_quality"],
				m["legitimacy"], " ".join(concerns), " ".join(orders)])
			orders.sort()
			var now := " ".join(orders)
			run = run + 1 if now == last else 1
			last = now
			longest = maxi(longest, run)
			seen[now] = true
			if m["peasant_contentment"] < MISERY and not report.concerns.any(func(c: Dictionary) -> bool:
					return c["metric"] == "peasant_contentment"):
				silent += 1
		player.answer_council(policy)
	print("%s,sets of orders %d,longest run %d,silent months of misery %d" % [policy, seen.size(), longest, silent])
