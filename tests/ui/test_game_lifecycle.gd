extends SessionTest
## session.__begin_reign: a new
## campaign, a loaded one and a restart all start from the same clean kernel,
## whatever the reign before them left behind.

const SourceCode := preload("res://tests/source_code.gd")

const PATH := "user://test_game_lifecycle.json"


func before_each() -> void:
	session.run(&"restart")


func after_each() -> void:
	session.run(&"restart")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


## A reign left running, held, mid-day, with a report and a news date.
func _dirty_the_kernel() -> void:
	assert_eq(session.run(&"start_campaign", [7]), Kernel.Result.OK)
	session.run(&"next_tick")
	session.clock.set_speed(1)
	session.clock.set_day_progress(0.6)
	session.clock.hold("war_room")
	assert_not_null(session.kernel.current_report)


func _assert_clean(what: String) -> void:
	assert_eq(session.clock.speed, 0, "%s: the clock is stopped" % what)
	assert_false(session.clock.held, "%s: nobody holds it" % what)
	assert_eq(session.clock.day_progress, 0.0, "%s: the day starts at its dawn" % what)


func test_a_new_campaign_starts_clean_after_another() -> void:
	_dirty_the_kernel()
	assert_eq(session.run(&"start_campaign", [8]), Kernel.Result.OK)
	_assert_clean("start_campaign")
	assert_null(session.kernel.current_report, "no report from the reign before")


func test_a_loaded_campaign_starts_clean() -> void:
	_dirty_the_kernel()
	assert_true(session.run(&"save_campaign", [PATH, session.clock.resume_speed]))
	session.clock.set_speed(0)
	session.clock.set_speed(1)
	session.clock.set_day_progress(0.4)
	var before := session.kernel.current_report
	assert_eq(session.run(&"load_campaign", [PATH]), Kernel.Result.OK)
	_assert_clean("load_campaign")
	assert_ne(session.kernel.current_report, before, "not the report of the reign before")
	assert_eq(session.kernel.current_report, session.kernel.state.month_report, "the loaded reign's own")


func test_a_restart_leaves_no_reign_and_a_clean_kernel() -> void:
	_dirty_the_kernel()
	session.run(&"restart")
	assert_null(session.kernel.state)
	assert_null(session.kernel.engine)
	assert_null(session.kernel.current_report, "no report without a reign")
	_assert_clean("restart")


## The chosen speed rides the save as GameState.resume_speed; an older save's
## screen note of it inside the unfinished day is read once and dropped.
func test_the_chosen_speed_rides_the_save() -> void:
	var path := "user://lifecycle_speed_test.json"
	assert_eq(session.run(&"start_campaign", [7]), Kernel.Result.OK)
	session.clock.set_resume_speed(4)
	assert_true(session.run(&"save_campaign", [path, session.clock.resume_speed]))
	session.run(&"restart")
	session.clock.set_resume_speed(1)
	assert_eq(session.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_eq(session.clock.resume_speed, 4)
	assert_eq(session.clock.speed, 0, "a load opens stopped")
	var old := session.kernel.state.to_dict()
	old.erase("resume_speed")
	old["day_resolution"] = {"phase": "prepare", "ui_resume_speed": 2,
		"ui_day_start": {"day": 3}, "journal": {}}
	var migrated := GameState.from_dict(old)
	assert_eq(migrated.resume_speed, 2)
	assert_does_not_have(migrated.day_resolution.to_dict(), "ui_resume_speed")
	assert_does_not_have(migrated.day_resolution.to_dict(), "ui_day_start")
	assert_eq(migrated.day_resolution.journal.start.day, 3)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## PlayClock's read-only properties (speed, resume_speed, day_progress, held,
## settling) have no setter, so `session.clock.speed = 1` writes a dead backing
## field and changes nothing. Every write goes through session.clock's setters.
## (Writes into the kernel are test_kernel_access.gd's.)
func test_no_script_assigns_a_read_only_clock_property() -> void:
	var re := RegEx.create_from_string("clock\\.(speed|resume_speed|day_progress|held|settling)\\s*[-+*/]?=[^=]")
	# the pattern catches a write and leaves a comparison (split, so the scan
	# below does not find these two lines)
	var write := "session.clock" + ".speed += 1"
	var compare := "session.clock" + ".speed == 1"
	assert_not_null(re.search(write), "a write is caught")
	assert_null(re.search(compare), "a comparison is not")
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
				for line in SourceCode.of(dir + "/" + f).split("\n"):
					n += 1
					if re.search(line) != null:
						offences.append("%s/%s:%d" % [dir, f, n])
	assert_eq(offences, [], "use session.clock.set_speed / set_resume_speed / set_day_progress")
