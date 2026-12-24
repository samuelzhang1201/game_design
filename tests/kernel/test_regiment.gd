extends GutTest
## Regiment: a row of GameState.regiments or GameState.foes, its groups lying flat in the row.


func _row() -> Dictionary:
	return {"morale": 60, "wounded": 0, "dead": 0, "supplies": 40, "carry_days": 20, "training": 30,
		"x_m": 1000, "y_m": 2000, "dest_x_m": 1500, "dest_y_m": 2000, "order": "march", "stance": "steady",
		"camp_town": "", "order_id": 0, "route_m": [[1000, 2000], [1500, 2000]], "halted_by": "x",
		"captured": true, "forage": "hay", "m_drawn": 3, "deserters": 2, "house": "ashvale",
		"service": {"from_day": 4}, "camp_state": {"phase": "none", "idle_days": 0, "build_progress": 0,
			"pack_start_day": -1, "move_not_before_day": -1, "last_updated_day": -1, "site": {"x_m": 1, "y_m": 2}},
		"gait": {"mode": "run", "reason": "pursuit", "until": "task_end"}, "deserted": 1}


func test_a_row_reads_back_as_it_was_saved() -> void:
	var r := Regiment.from_dict(_row())
	assert_eq(r.to_dict(), _row())
	assert_eq(r.march.halted_by, "x")
	assert_true(r.tie.captured)
	assert_eq(r.provisions.month.m_drawn, 3)
	assert_eq(r.house_service.house, "ashvale")
	assert_eq(r.camp_state.phase, "none")
	assert_eq(r.extra, {"deserted": 1}, "a key of an old save is kept as it was")
	assert_true(r.holds("order_id"), "an order id at 0 is still there")


func test_a_bare_row_has_its_groups_at_rest() -> void:
	var row := _row()
	for key: String in ["route_m", "halted_by", "captured", "forage", "m_drawn", "deserters", "house",
			"service", "camp_state", "gait", "deserted", "order_id"]:
		row.erase(key)
	var r := Regiment.from_dict(row)
	for group: StateRecord in [r.march, r.tie, r.provisions, r.desertion, r.house_service]:
		assert_eq(group.to_dict(), {}, "a group is there, at rest, and saves nothing")
	assert_eq(r.to_dict(), row)


func test_no_key_is_claimed_twice() -> void:
	assert_eq(Regiment.new().clashes(), [] as Array[String])
