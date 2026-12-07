extends GutTest
## Game.__begin_reign (docs/architecture/ARCHITECTURE_CHANGES.md, step 12): a new
## campaign, a loaded one and a restart all start from the same clean kernel,
## whatever the reign before them left behind.

const PATH := "user://test_game_lifecycle.json"


func before_each() -> void:
	Game.run(&"restart")


func after_each() -> void:
	Game.run(&"restart")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


## A reign left running, held, mid-day, with a report and a news date.
func _dirty_the_kernel() -> void:
	assert_eq(Game.run(&"start_campaign", [7]), Kernel.Result.OK)
	Game.run(&"next_tick")
	Game.clock.set_speed(1)
	Game.clock.set_day_progress(0.6)
	Game.clock.hold("war_room")
	assert_not_null(Game.current_report)


func _assert_clean(what: String) -> void:
	assert_eq(Game.clock.speed, 0, "%s: the clock is stopped" % what)
	assert_false(Game.clock.held, "%s: nobody holds it" % what)
	assert_eq(Game.clock.day_progress, 0.0, "%s: the day starts at its dawn" % what)
	assert_null(Game.current_report, "%s: no report from the reign before" % what)


func test_a_new_campaign_starts_clean_after_another() -> void:
	_dirty_the_kernel()
	assert_eq(Game.run(&"start_campaign", [8]), Kernel.Result.OK)
	_assert_clean("start_campaign")


func test_a_loaded_campaign_starts_clean() -> void:
	_dirty_the_kernel()
	assert_true(Game.run(&"save_campaign", [PATH, Game.clock.resume_speed]))
	Game.clock.set_speed(0)
	Game.clock.set_speed(1)
	Game.clock.set_day_progress(0.4)
	assert_eq(Game.run(&"load_campaign", [PATH]), Kernel.Result.OK)
	_assert_clean("load_campaign")


func test_a_restart_leaves_no_reign_and_a_clean_kernel() -> void:
	_dirty_the_kernel()
	Game.run(&"restart")
	assert_null(Game.state)
	assert_null(Game.engine)
	_assert_clean("restart")


## The chosen speed rides the save as GameState.resume_speed (step 12: no
## longer a screen note inside the unfinished day), and an older save's note
## is read once and dropped.
func test_the_chosen_speed_rides_the_save() -> void:
	var path := "user://lifecycle_speed_test.json"
	assert_eq(Game.run(&"start_campaign", [7]), Kernel.Result.OK)
	Game.clock.set_resume_speed(4)
	assert_true(Game.run(&"save_campaign", [path, Game.clock.resume_speed]))
	Game.run(&"restart")
	Game.clock.set_resume_speed(1)
	assert_eq(Game.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_eq(Game.clock.resume_speed, 4)
	assert_eq(Game.clock.speed, 0, "a load opens stopped")
	var old := Game.state.to_dict()
	old.erase("resume_speed")
	old["day_resolution"] = {"ui_resume_speed": 2, "ui_day_start": {"day": 3}, "journal": {}}
	var migrated := GameState.from_dict(old)
	assert_eq(migrated.resume_speed, 2)
	assert_false(migrated.day_resolution.has("ui_resume_speed"))
	assert_false(migrated.day_resolution.has("ui_day_start"))
	assert_eq(int(migrated.day_resolution["journal"]["start"]["day"]), 3)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Game's read-only properties (clock_speed, resume_speed, day_progress,
## last_error_detail, clock_held) have no setter, so `Game.clock.speed = 1`
## writes a dead backing field and changes nothing. Every write goes through
## the kernel's commands or Game.clock's setters.
func test_no_script_assigns_a_read_only_game_property() -> void:
	var re := RegEx.create_from_string("\\bGame\\.(state|data|engine|current_report|last_error_detail)\\s*[-+*/]?=[^=]|\\bGame\\.clock\\.(speed|resume_speed|day_progress|held)\\s*[-+*/]?=[^=]")
	var offences: Array = []
	for root: String in ["res://scripts", "res://tests", "res://tools"]:
		var stack: Array[String] = [root]
		while not stack.is_empty():
			var dir: String = stack.pop_back()
			var d := DirAccess.open(dir)
			if d == null:
				continue
			for sub in d.get_directories():
				if not sub.begins_with("."):
					stack.append(dir + "/" + sub)
			for f in d.get_files():
				if not f.ends_with(".gd"):
					continue
				var n := 0
				for line in FileAccess.get_file_as_string(dir + "/" + f).split("\n"):
					n += 1
					var code := line.substr(0, line.find("#")) if line.find("#") >= 0 else line
					if re.search(code) != null:
						offences.append("%s/%s:%d" % [dir, f, n])
	assert_eq(offences, [], "use the kernel's commands, and Game.clock.set_speed / set_resume_speed / set_day_progress")
