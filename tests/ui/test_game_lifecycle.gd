extends GutTest
## Game.__begin_reign (docs/architecture/ARCHITECTURE_CHANGES.md, step 12): a new
## campaign, a loaded one and a restart all start from the same clean kernel,
## whatever the reign before them left behind.

const PATH := "user://test_game_lifecycle.json"


func before_each() -> void:
	Game.restart()


func after_each() -> void:
	Game.restart()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


## A reign left running, held, mid-day, with a report and a news date.
func _dirty_the_kernel() -> void:
	assert_eq(Game.start_campaign(7), Game.Result.OK)
	Game.next_tick()
	Game.set_clock_speed(1)
	Game.set_day_progress(0.6)
	Game.hold_clock("war_room")
	assert_not_null(Game.current_report)


func _assert_clean(what: String) -> void:
	assert_eq(Game.clock_speed, 0, "%s: the clock is stopped" % what)
	assert_false(Game.clock_held, "%s: nobody holds it" % what)
	assert_eq(Game.day_progress, 0.0, "%s: the day starts at its dawn" % what)
	assert_null(Game.current_report, "%s: no report from the reign before" % what)


func test_a_new_campaign_starts_clean_after_another() -> void:
	_dirty_the_kernel()
	assert_eq(Game.start_campaign(8), Game.Result.OK)
	_assert_clean("start_campaign")


func test_a_loaded_campaign_starts_clean() -> void:
	_dirty_the_kernel()
	assert_true(Game.save_campaign(PATH))
	Game.set_clock_speed(0)
	Game.set_clock_speed(1)
	Game.set_day_progress(0.4)
	assert_eq(Game.load_campaign(PATH), Game.Result.OK)
	_assert_clean("load_campaign")


func test_a_restart_leaves_no_reign_and_a_clean_kernel() -> void:
	_dirty_the_kernel()
	Game.restart()
	assert_null(Game.state)
	assert_null(Game.engine)
	_assert_clean("restart")


## The chosen speed rides the save as GameState.resume_speed (step 12: no
## longer a screen note inside the unfinished day), and an older save's note
## is read once and dropped.
func test_the_chosen_speed_rides_the_save() -> void:
	var path := "user://lifecycle_speed_test.json"
	assert_eq(Game.start_campaign(7), Game.Result.OK)
	Game.set_resume_speed(4)
	assert_true(Game.save_campaign(path))
	Game.restart()
	Game.set_resume_speed(1)
	assert_eq(Game.load_campaign(path), Game.Result.OK)
	assert_eq(Game.resume_speed, 4)
	assert_eq(Game.clock_speed, 0, "a load opens stopped")
	var old := Game.state.to_dict()
	old.erase("resume_speed")
	old["day_resolution"] = {"ui_resume_speed": 2, "ui_day_start": {"day": 3}, "journal": {}}
	var migrated := GameState.from_dict(old)
	assert_eq(migrated.resume_speed, 2)
	assert_false(migrated.day_resolution.has("ui_resume_speed"))
	assert_false(migrated.day_resolution.has("ui_day_start"))
	assert_eq(int(migrated.day_resolution["journal"]["start"]["day"]), 3)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
