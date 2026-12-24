extends RefCounted
## Act I played on the real day loop through the kernel's queue, with no
## order given on the map and every beat answered by one policy
## (docs/design/PROLOGUE_ACTS.md §3.4). Used by tools/balance/chapter0_balance.gd,
## which prints the runs, and tests/simulation/test_hungry_year.gd, which holds
## §3.4's statements to them.
##
## Policies, each a way to pick one of a beat's offered choices:
##   first, last       the first or the last choice offered
##   costliest         the choice that spends the most (gold, and the grain of
##                     `world:metrics.grain` ops at the grain's price); ties go
##                     to the first
##   cheapest          the one that spends the least
##   aggressive        the highest centralism + militarism
##   gentle            the lowest
##   randomN           a fixed random pick per beat, seeded by the name

const Play := preload("res://tests/invasion_play.gd")
const ENDINGS := ["c0_13", "c0_13k", "c0_14", "c0_14p", "c0_14l", "c0_14lh", "c0_15", "c0_15p", "c0_16", "c0_16p"]
const LAST_DAY := 420
const DAYS := Calendar.DAYS_PER_TICK
## The province whose granaries C0-07 is about.
const VALLEY := "bineterston"

var repo: DataRepository
var kernel: Kernel


func _init(data: DataRepository) -> void:
	repo = data


## One campaign of `seed_value` under `policy`: {policy, ending, day, beats,
## picked (event id -> choice id), at_07 {grain}, told_07 (the day the answer's
## decree had reached the valley, LawSystem.untold; -1 before), harvest (the day of the harvest beat; -1 before), at_12 {treasury, grain,
## unrest, content} (the figures the bond is decided on, Bond.Reckoning, taken when the
## last reckoning opens), peak_unrest (before the harvest), hunger_unrest (the hazards' own
## unrest before the harvest, from the months' reports), error ("" or why the
## run stopped)}. The first beat whose id begins with `held` waits `months` months before it is
## answered, to see what a king gains who lets the council wait.
func play(policy: String, seed_value: int, held := "", months := 0) -> Dictionary:
	start(seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(policy)
	var out := {"policy": policy, "ending": "", "beats": [], "picked": {}, "at_07": {}, "told_07": -1,
		"harvest": -1, "at_12": {},
		"peak_unrest": 0.0, "hunger_unrest": 0.0, "error": ""}
	var hunger := Msg.make("world.month.hazard", {"hazard": Msg.make("hazard.label.dearth")})
	var wait_until := -1
	while state().absolute_day() < LAST_DAY + months * DAYS and String(out["ending"]) == "":
		var day := play_day()
		if String(day["status"]) != "complete":
			out["error"] = "stopped on day %d: %s" % [state().absolute_day(), day]
			break
		var m: Dictionary = state().metrics
		if int(out["told_07"]) < 0 and not (out["at_07"] as Dictionary).is_empty() \
				and not LawSystem.untold(repo, state(), "grain_ration").any(func(place: Dictionary) -> bool:
					return String(place["scope_key"]) == LawSystem.PROVINCE_PREFIX + VALLEY):
			out["told_07"] = state().absolute_day()
		if int(out["harvest"]) < 0:
			out["peak_unrest"] = maxf(float(out["peak_unrest"]), float(m["unrest"]))
			if kernel.current_report != null and bool(day.get("ticked", false)):
				for change in kernel.current_report.metric_deltas:
					if change.metric == "unrest" and change.reason == hunger:
						out["hunger_unrest"] = float(out["hunger_unrest"]) + change.delta
		while state().pending_event != null:
			var ev := state().pending_event
			var id := ev.event_id
			if held != "" and id.begins_with(held) and wait_until < 0:
				wait_until = state().absolute_day() + months * DAYS
			if state().absolute_day() < wait_until:
				break
			(out["beats"] as Array).append(id)
			if id == "c0_07":
				out["at_07"] = {"grain": float(m["grain"])}
			if id in ["c0_11h", "c0_11t"]:
				out["harvest"] = state().absolute_day()
			if id in ["c0_12", "c0_12p"]:
				var read := Bond.Reckoning.of(state()).figures
				out["at_12"] = {"treasury": read["treasury"], "grain": read["grain"],
					"unrest": read["unrest"], "content": read["peasant_contentment"]}
			if id in ENDINGS:
				out["ending"] = id
			var roll := rng.randi_range(0, 99)
			var pick := String(pick_of(policy, rows_of(id, ev.choices), roll)["choice_id"])
			out["picked"][id] = pick
			run(&"apply_event_choice", [pick])
	out["day"] = state().absolute_day()
	return out


## Every matter that waits for the council, answered by `policy`: [[event id, choice id]].
## A random policy's pick depends on its name and the beat alone.
func answer_council(policy: String) -> Array:
	var out: Array = []
	while state().pending_event != null:
		var ev := state().pending_event
		var id := ev.event_id
		var pick := String(pick_of(policy, rows_of(id, ev.choices), posmod(hash(policy + id), 100))["choice_id"])
		out.append([id, pick])
		run(&"apply_event_choice", [pick])
	return out


## A new campaign of `seed_value` on a kernel of its own.
func start(seed_value: int) -> void:
	kernel = Kernel.new(repo)
	run(&"start_campaign", [seed_value])


## One day through the queue, each decision of a battle answered as a run with
## nobody giving orders answers it. The day's reply; its status is "complete"
## unless the kernel stopped.
func play_day() -> Dictionary:
	var day: Dictionary = run(&"advance_day")
	while String(day["status"]) == "blocked":
		__answer(day["decision"])
		day = run(&"advance_day")
	return day


## A whole month at once: its settlement without the days before it, decisions
## answered the same way. Its report, or null when the kernel stopped.
func play_month() -> TickReport:
	var report: TickReport = run(&"next_tick")
	while report == null:
		var decision: Dictionary = kernel.query(&"pending_decision")
		if decision.is_empty():
			return null
		__answer(decision)
		report = run(&"next_tick")
	return report


func __answer(decision: Dictionary) -> void:
	var token := String(decision["token"])
	var choice := Play.unattended_choice(repo, state(), decision)
	if choice == "":
		choice = BattleEvents.commander_choice(repo, state(), state().battle_events[token])
	run(&"resolve_battle_decision", [token, choice])


func run(kind: StringName, cmd_args: Array = []) -> Variant:
	var id := kernel.post(kind, cmd_args)
	kernel.step()
	for o: Dictionary in kernel.drain_outbox():
		if int(o["id"]) == id:
			return o["reply"]
	return null


func state() -> GameState:
	return kernel.state


## The offered choices' data rows, in the order offered.
func rows_of(event_id: String, offered: Array[PendingEvent.Choice]) -> Array:
	var out: Array = []
	for o in offered:
		for c: Dictionary in repo.event_choices_all():
			if String(c["event_id"]) == event_id and String(c["choice_id"]) == o.choice_id:
				out.append(c)
	return out


func pick_of(policy: String, choices: Array, roll: int) -> Dictionary:
	if policy.begins_with("random"):
		return choices[roll % choices.size()]
	if policy == "last":
		return choices[choices.size() - 1]
	if policy == "first":
		return choices[0]
	var best: Dictionary = choices[0]
	var best_score := -INF
	for c: Dictionary in choices:
		var s := 0.0
		match policy:
			"costliest":
				s = spent(c)
			"cheapest":
				s = -spent(c)
			"aggressive":
				s = float(c.get("centralism", 0)) + float(c.get("militarism", 0))
			"gentle":
				s = -float(c.get("centralism", 0)) - float(c.get("militarism", 0))
		if s > best_score:
			best_score = s
			best = c
	return best


## What a choice spends: gold, and grain taken off the crown's stores, valued
## at the grain's price.
func spent(c: Dictionary) -> float:
	var total := 0.0
	for raw in String(c.get("effects", "")).split(";", false):
		var p := raw.strip_edges().split(":")
		if p[0] == "gold" and p.size() > 1:
			total -= float(p[1])
		elif p[0] == "world" and p.size() > 2 and p[1] == "metrics.grain":
			total -= float(p[2]) * float(repo.goods_economy_of("grain")["price_gold"])
	return total
