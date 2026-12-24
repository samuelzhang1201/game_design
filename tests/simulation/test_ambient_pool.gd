extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const AmbientRun := preload("res://tools/balance/ambient_run.gd")
## Explicit opt-in: the ambient pool over the prologue's 36 months, played by
## the month (docs/design/PROLOGUE_ACTS.md §2). Every month the chapter leaves
## empty belongs to the pool here, more than the finished story will leave it,
## so a pool that lasts these runs lasts the story's.
## tools/balance/ambient_events.gd prints the wider sweep.

const SEEDS := [1, 2]


func test_the_pool_neither_repeats_nor_runs_dry() -> void:
	for seed_value: int in SEEDS:
		var run: Dictionary = AmbientRun.new(SuiteData.repo()).play(seed_value)
		assert_true(run["finished"], "seed %d plays to month 36" % seed_value)
		assert_eq(AmbientRun.repeats(run["fired"]), [], "seed %d: no event comes twice" % seed_value)
		assert_eq(run["dry"], [], "seed %d: a forced roll always finds an event" % seed_value)
		for act: int in [2, 3]:
			var came := (run["fired"] as Array).filter(func(f: Array) -> bool: return ceili(int(f[0]) / 12.0) == act)
			assert_gt(came.size(), 0, "seed %d: the pool speaks in Act %d" % [seed_value, act])
