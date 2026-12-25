extends GutTest
## Who holds which cell of a battle (BattleLines).

const ALL: Array[int] = [0, -1, 1]
const FRONT := BattleCells.FRONT
const SECOND := BattleCells.SECOND


func _codes(raw: Array) -> Array[String]:
	var out: Array[String] = []
	out.assign(raw)
	return out


func _battle(att: Array, def: Array = []) -> Battle:
	return Battle.from_dict({"att": att, "def": def})


func _fill(battle: Battle, side: String, able: Array, shooters: Array = [], files := ALL) -> void:
	BattleLines.fill(battle, side, files, _codes(able), _codes(shooters))


func _line(battle: Battle, side: String, line: int) -> Array:
	return [-1, 0, 1].map(func(file: int) -> String: return BattleLines.holder(battle, side, line, file))


func test_foot_and_horse_take_the_front_first() -> void:
	var able := ["bow1", "f1", "f2", "bow2", "f3", "f4"]
	var battle := _battle(able)
	_fill(battle, "att", able, ["bow1", "bow2"])
	assert_eq(_line(battle, "att", FRONT), ["f2", "f1", "f3"], "the nearest in the middle, then its sides")
	assert_eq(_line(battle, "att", SECOND), ["bow2", "bow1", "f4"])


func test_archers_form_the_front_only_alone() -> void:
	var battle := _battle(["bow1", "bow2"])
	_fill(battle, "att", ["bow1", "bow2"], ["bow1", "bow2"])
	assert_eq(_line(battle, "att", FRONT), ["bow2", "bow1", ""])
	battle = _battle(["bow1", "f1"])
	_fill(battle, "att", ["bow1", "f1"], ["bow1"])
	assert_eq(_line(battle, "att", FRONT), ["", "f1", ""], "one foot unit keeps them behind it")
	assert_eq(_line(battle, "att", SECOND), ["", "bow1", ""])


func test_a_narrow_field_fills_one_file() -> void:
	var battle := _battle(["f1", "f2", "f3"])
	_fill(battle, "att", ["f1", "f2", "f3"], [], [0] as Array[int])
	assert_eq(_line(battle, "att", FRONT), ["", "f1", ""])
	assert_eq(_line(battle, "att", SECOND), ["f3", "f2", ""])


func test_a_held_cell_is_kept() -> void:
	var battle := _battle(["f1", "f2"])
	_fill(battle, "att", ["f1", "f2"])
	battle.att.units.append("f3")
	_fill(battle, "att", ["f3", "f2", "f1"])
	assert_eq(_line(battle, "att", FRONT), ["f2", "f1", "f3"])


func test_relief_takes_the_empty_cell() -> void:
	var able := ["f1", "f2", "f3", "bow", "f4", "f5", "f6"]
	var battle := _battle(able)
	_fill(battle, "att", able, ["bow"])
	assert_eq(_line(battle, "att", SECOND), ["f4", "bow", "f5"])
	BattleLines.release(battle, "f1")
	able.erase("f1")
	_fill(battle, "att", able, ["bow"])
	assert_eq(_line(battle, "att", FRONT), ["f2", "f4", "f3"], "the nearest foot, of two the lower file, before the archers")
	assert_eq(_line(battle, "att", SECOND), ["f6", "bow", "f5"], "the one off the field takes the cell it left")


func test_archers_relieve_when_no_foot_is_left() -> void:
	var battle := _battle(["f1", "bow"])
	_fill(battle, "att", ["f1", "bow"], ["bow"])
	_fill(battle, "att", ["bow"], ["bow"])
	assert_eq(_line(battle, "att", FRONT), ["", "bow", ""])
	assert_eq(_line(battle, "att", SECOND), ["", "", ""])


func test_the_seventh_waits() -> void:
	var able := ["f1", "f2", "f3", "f4", "f5", "f6", "f7"]
	var battle := _battle(able)
	_fill(battle, "att", able)
	assert_eq(battle.ground.cells.size(), 6)
	assert_eq(BattleLines.cell_of(battle, "f7"), {})
	able.erase("f4")
	_fill(battle, "att", able)
	assert_ne(BattleLines.cell_of(battle, "f7"), {}, "it comes in as a cell empties")


func test_a_unit_no_longer_able_loses_its_cell_the_foe_keeps_his() -> void:
	var battle := _battle(["f1"], ["g1"])
	_fill(battle, "att", ["f1"])
	_fill(battle, "def", ["g1"])
	_fill(battle, "att", [])
	assert_eq(battle.ground.cells.keys(), ["g1"])
	battle.def.units.erase("g1")   # it left the battle altogether
	_fill(battle, "def", [])
	assert_eq(battle.ground.cells, {})


func test_opposite_and_open_side() -> void:
	var battle := _battle(["a1", "a2", "a3", "a4"], ["d1", "d2", "d3"])
	_fill(battle, "att", ["a1", "a2", "a3", "a4"])
	_fill(battle, "def", ["d1", "d2", "d3"])
	assert_eq(BattleLines.opposite(battle, "a1"), "d1")
	assert_eq(BattleLines.opposite(battle, "d3"), "a3")
	assert_eq(BattleLines.opposite(battle, "a4"), "", "the second line faces nobody")
	assert_false(BattleLines.open_side(battle, "d1"), "the middle is covered on both sides")
	assert_true(BattleLines.open_side(battle, "d2"), "an end of the line")
	assert_false(BattleLines.open_side(battle, "a4"), "only a front unit has a flank to strike")
	BattleLines.release(battle, "d2")
	assert_true(BattleLines.open_side(battle, "d1"), "beside a hole")


func test_fill_ignores_the_order_of_the_side_list() -> void:
	var one := _battle(["f1", "f2", "f3", "f4"])
	var other := _battle(["f4", "f2", "f1", "f3"])
	_fill(one, "att", ["f3", "f1", "f2", "f4"])
	_fill(other, "att", ["f3", "f1", "f2", "f4"])
	assert_eq(one.ground.cells, other.ground.cells)


# --- in the order they come ---

## Where each unit stands across the front, whole metres to its right, and which of them hold their ground.
func _in_order(battle: Battle, side: String, across: Dictionary, formed: Array = []) -> void:
	for code: String in formed:
		battle.ground.formed_day[code] = 1
	BattleLines.in_order(battle, side, across)


func test_the_units_of_a_line_take_its_files_as_they_come() -> void:
	var able := ["f1", "f2", "f3", "bow1", "bow2"]
	var battle := _battle(able)
	_fill(battle, "att", able, ["bow1", "bow2"])
	assert_eq(_line(battle, "att", FRONT), ["f2", "f1", "f3"])
	_in_order(battle, "att", {"f1": 4000, "f2": 9000, "f3": -2000, "bow1": -500, "bow2": 700})
	assert_eq(_line(battle, "att", FRONT), ["f3", "f1", "f2"], "from the left to the right, as they stand")
	assert_eq(_line(battle, "att", SECOND), ["bow1", "bow2", ""], "each line by itself, in the files it has")


func test_a_unit_in_its_cell_keeps_it_while_the_others_change() -> void:
	var able := ["f1", "f2", "f3"]
	var battle := _battle(able)
	_fill(battle, "att", able)
	_in_order(battle, "att", {"f1": 9000, "f2": 5000, "f3": -5000}, ["f1"])
	assert_eq(_line(battle, "att", FRONT), ["f3", "f1", "f2"])


func test_units_at_the_same_place_keep_the_files_they_were_given() -> void:
	var able := ["f1", "f2", "f3"]
	var battle := _battle(able)
	_fill(battle, "att", able)
	_in_order(battle, "att", {"f1": 0, "f2": 0, "f3": 0})
	assert_eq(_line(battle, "att", FRONT), ["f2", "f1", "f3"])


func test_the_foe_keeps_his_files() -> void:
	var battle := _battle(["a1", "a2"], ["d1", "d2"])
	_fill(battle, "att", ["a1", "a2"])
	_fill(battle, "def", ["d1", "d2"])
	_in_order(battle, "att", {"a1": -100, "a2": 100, "d1": -100, "d2": 100})
	assert_eq(_line(battle, "att", FRONT), ["a1", "a2", ""])
	assert_eq(_line(battle, "def", FRONT), ["d2", "d1", ""])
