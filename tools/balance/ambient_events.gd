extends SceneTree
## The ambient event pool measured over the prologue: whole campaigns through
## the kernel's queue, every event answered by a seeded random choice, and what
## the pool did in each act (tools/balance/ambient_run.gd). The cooldowns of
## data/story/events.csv are set from these runs.
##   Godot --headless --path . -s tools/balance/ambient_events.gd -- --seeds 1-6
##     --months 36     the months played
##     --beats 13,14   months given to a story beat that is not built yet: an
##                     empty beat stands there, so the pool does not roll
##     --orders        once a year the king moves the tariff and commissions a
##                     road, which EV-07 and EV-09 wait for
##     --days          the real day loop (armies, raids and battles) instead of
##                     the month's settlement alone; a minute and a half a seed
## A seed takes about eight seconds; run ranges side by side for more.
## Prints one line a campaign, then one an event, then one an act.

const AmbientRun := preload("res://tools/balance/ambient_run.gd")


func _init() -> void:
	var repo := DataRepository.load_all("res://data")
	if repo == null:
		push_error("ambient_events: %s" % DataRepository.last_error)
		quit(1)
		return
	var player := AmbientRun.new(repo)
	var seeds := [1, 6]
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		var value := args[i + 1] if i + 1 < args.size() else ""
		match args[i]:
			"--seeds":
				seeds = [int(value.get_slice("-", 0)), int(value.get_slice("-", value.get_slice_count("-") - 1))]
			"--months":
				player.months = int(value)
			"--beats":
				for month: String in value.split(",", false):
					player.add_beat(int(month))
			"--orders":
				player.with_orders = true
			"--days":
				player.by_day = true
	var runs: Array = []
	print("seed,ambient,repeats,longest_quiet,events")
	for seed_value in range(seeds[0], seeds[1] + 1):
		var r := player.play(seed_value)
		runs.append(r)
		print("%d,%d,%d,%d,%s" % [seed_value, (r["fired"] as Array).size(), AmbientRun.repeats(r["fired"]).size(),
			int(r["longest_quiet"]), " ".join((r["fired"] as Array).map(
				func(f: Array) -> String: return "%d:%s" % f))])
	__print_events(repo, runs)
	__print_acts(runs, player.months)
	quit(0)


func __print_events(repo: DataRepository, runs: Array) -> void:
	print("\nevent,cooldown,once,fired,campaigns,repeats,shortest_repeat")
	for row: Dictionary in repo.events:
		var id := String(row["event_id"])
		var fired := 0
		var campaigns := 0
		var gaps: Array = []
		for r: Dictionary in runs:
			var n := (r["fired"] as Array).filter(func(f: Array) -> bool: return f[1] == id).size()
			fired += n
			campaigns += int(n > 0)
			for g: Array in AmbientRun.repeats(r["fired"]):
				if g[1] == id:
					gaps.append(g[0])
		print("%s,%s,%s,%d,%d,%d,%s" % [id, row["cooldown_ticks"], row["once"], fired, campaigns, gaps.size(),
			str(gaps.min()) if not gaps.is_empty() else "-"])


func __print_acts(runs: Array, months: int) -> void:
	print("\nact,open_months,ambient,quiet_months,dry_months,least_eligible,mean_eligible")
	for act in ceili(months / 12.0):
		var here := func(m: int) -> bool: return m > act * 12 and m <= act * 12 + 12
		var open := 0
		var ambient := 0
		var dry := 0
		var sizes: Array = []
		for r: Dictionary in runs:
			open += (r["open"] as Array).filter(here).size()
			dry += (r["dry"] as Array).filter(here).size()
			ambient += (r["fired"] as Array).filter(func(f: Array) -> bool: return here.call(f[0])).size()
			for m: int in r["eligible"]:
				if here.call(m):
					sizes.append(r["eligible"][m])
		var n := float(runs.size())
		var total := 0.0
		for size: int in sizes:
			total += size
		print("%d,%.1f,%.1f,%.1f,%.2f,%s,%.1f" % [act + 1, open / n, ambient / n, (open - ambient) / n, dry / n,
			str(sizes.min()) if not sizes.is_empty() else "-", total / maxi(sizes.size(), 1)])
