extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## Explicit opt-in: the first wave of the invasion on the pack's own dates, over
## several seeds with no order given (docs/design/PROLOGUE_ACTS.md §9). The foray
## never besieges or holds a town, is off the crown's land before C0-07's
## council, was told of by a rumour, and its beat opens in the first council
## after it has gone.

## The houses beat the foray on 11 and 3. On 7 and 4 it draws off before a blow is struck, and goes home with little.
const SEEDS := [7, 11, 3, 4]
const C0_07_TICK := 6


func test_the_foray_spares_the_towns_and_is_gone_before_the_hungry_gap() -> void:
	var repo := SuiteData.repo()
	var foray := Play.host(repo, EnemyAi.ROLE_RAIDER)
	var seen := {}
	for seed_value: int in SEEDS:
		var engine := TickEngine.new(repo)
		var s := Play.opened(repo, engine, seed_value)
		var beat := ""
		var beat_tick := 0
		while s.tick < C0_07_TICK:
			_day(repo, engine, s)
			var mode := String(s.ai_hosts[foray]["mode"])
			assert_false(mode in [EnemyAi.MODE_DEPLOYING, EnemyAi.MODE_SIEGE, EnemyAi.MODE_HOLD],
				"seed %d day %d: %s" % [seed_value, s.absolute_day(), mode])
			while not s.pending_event.is_empty():
				var id := String(s.pending_event["event_id"])
				if id.begins_with(DefeatSystem.BEAT_PREFIX):
					beat = id
					beat_tick = s.tick
				engine.events.apply_choice(String(s.pending_event["choices"][0]["choice_id"]), s)
		assert_true(s.town_losses.is_empty(), "seed %d: no town is lost" % seed_value)
		assert_eq(Play.letters(s, "rumour").size(), 1, "seed %d: one rumour so far" % seed_value)
		assert_true(WarBeats.gone(repo, s, foray), "seed %d: gone before C0-07" % seed_value)
		var left := int(s.ai_hosts[foray].get("beat_day", 0))
		assert_gt(left, 0, "seed %d: its end was noted" % seed_value)
		@warning_ignore("integer_division")
		assert_eq(beat_tick, 2 + (left - 1) / Calendar.DAYS_PER_TICK, "seed %d: %s in the next council" % [seed_value, beat])
		seen[beat] = true
	assert_gt(seen.size(), 1, "the beat reads what happened: %s" % [seen.keys()])


func _day(repo: DataRepository, engine: TickEngine, s: GameState) -> void:
	var out := Play.day(engine, s, true)
	while out["status"] == "blocked":
		var token := String(out["decision"]["token"])
		engine.resolve_decision(s, token, BattleEvents.commander_choice(repo, s, s.battle_events[token]))
		out = Play.day(engine, s, true)
	assert_eq(String(out["status"]), "complete")
