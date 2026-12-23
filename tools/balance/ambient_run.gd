extends RefCounted
## Whole campaigns played for the ambient event pool: every event answered by a
## seeded random choice, and what the pool did each month. Used by
## tools/balance/ambient_events.gd, which prints the runs, and
## tests/simulation/test_ambient_pool.gd, which holds the pool to them.

const Policies := preload("res://tools/balance/chapter0_policies.gd")
## The months in which a king who gives orders moves the tariff and commissions
## a road, which EV-07 and EV-09 wait for.
const ORDER_MONTHS := [10, 22, 34]

var repo: DataRepository
var months := 36
## The real day loop (armies, raids and battles) instead of the month's
## settlement alone.
var by_day := false
var with_orders := false


func _init(data: DataRepository) -> void:
	repo = data


## An empty story beat in `month`: one choice, no effect.
func add_beat(month: int) -> void:
	var id := "beat_%d" % month
	var row := {"event_id": id, "category": "chapter", "trigger": "never", "weight": "0", "cooldown_ticks": "0",
		"once": "1", "voice": "template", "title_key": "event_c0_01", "start_tick": str(month)}
	repo.chapter_events.append(row)
	repo.events_by_id[id] = row
	repo.chapter_event_choices.append({"event_id": id, "choice_id": "on", "label": "", "effects": "", "requires": "",
		"centralism": "0", "militarism": "0", "orthodoxy": "0", "tax_incidence": "0", "expansionism": "0"})


## One campaign: {fired: [[month, event_id]] of the pool, open: the months the
## story left to the pool, dry: the months whose forced roll found nothing
## eligible, eligible: quiet month -> how many events still could fire,
## longest_quiet: the most months in a row with no event, finished: whether the
## campaign was played to its last month}.
func play(seed_value: int) -> Dictionary:
	var player := Policies.new(repo)
	var events := EventSystem.new(repo)
	player.start(seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := {"fired": [], "open": [], "dry": [], "eligible": {}, "longest_quiet": 0, "finished": false}
	var quiet := 0
	while player.state().tick < months:
		var before := player.state().tick
		if by_day:
			while player.state().tick == before:
				var day := player.play_day()
				if String(day["status"]) != "complete":
					push_error("ambient_run: seed %d stopped: %s" % [seed_value, day])
					return out
		elif player.play_month() == null:
			push_error("ambient_run: seed %d stopped in month %d" % [seed_value, before])
			return out
		var month := player.state().tick
		var beat := false
		if player.state().pending_event.is_empty():
			out["eligible"][month] = events.eligible(player.state()).size()
			if int(player.state().event_state["pity"]) > int(repo.bal("event_pity_ticks")):
				(out["dry"] as Array).append(month)
		var spoke := false
		while not player.state().pending_event.is_empty():
			var ev: Dictionary = player.state().pending_event
			var id := String(ev["event_id"])
			spoke = true
			if id.begins_with("ev_"):
				(out["fired"] as Array).append([month, id])
			else:
				beat = true
			var offered: Array = ev["choices"]
			player.run(&"apply_event_choice", [String(offered[rng.randi_range(0, offered.size() - 1)]["choice_id"])])
		if not beat:
			(out["open"] as Array).append(month)
		quiet = 0 if spoke else quiet + 1
		out["longest_quiet"] = maxi(int(out["longest_quiet"]), quiet)
		if with_orders and month in ORDER_MONTHS:
			player.run(&"try_execute", [ActionRequest.make(LawSystem.ACTION, {"law": "tariff_rate",
				"value": str(4 + ORDER_MONTHS.find(month))})])
			player.run(&"try_execute", [ActionRequest.make("BUILD_ECONOMIC", {"project": "road"})])
	out["finished"] = true
	return out


## The events of `fired` that had already come once, as [months since, id].
static func repeats(fired: Array) -> Array:
	var last := {}
	var out: Array = []
	for f: Array in fired:
		if last.has(f[1]):
			out.append([int(f[0]) - int(last[f[1]]), f[1]])
		last[f[1]] = f[0]
	return out
