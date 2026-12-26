extends GutTest
const RunDir := preload("res://tests/run_dir.gd")
## A table whose rows are read into classes (DataCsv.read_lines, CsvLine): whoever writes a wrong
## cell is told where it stands, and the game does not open on half a table.

var _path := ""


func before_each() -> void:
	_path = RunDir.dir("lines").path_join("towns.csv")


func after_all() -> void:
	DataRepository.last_error = ""


func _read(text: String) -> Array:
	var f := FileAccess.open(_path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	var out := []
	if not DataCsv.read_lines(_path, func(line: CsvLine) -> void: out.append([line.text("name"), line.whole("souls")])):
		return [DataRepository.last_error]
	return out


func test_a_wrong_cell_is_named_by_file_row_and_column() -> void:
	assert_eq(_read("name,souls\nAsh,12\nElm,many\nOak,x\n"),
		["lines/towns.csv row 3, column souls: \"many\" is no whole number"], "the first one wrong")


func test_a_line_cut_short_is_named() -> void:
	assert_eq(_read("name,souls\nAsh,12\nElm\n"), ["lines/towns.csv row 3: expected 2 columns, got 1"])


func test_a_quoted_cell_keeps_its_comma() -> void:
	assert_eq(_read("name,souls\n\"Ash, by the sea\",12\n\nElm,3\n"), [["Ash, by the sea", 12], ["Elm", 3]])


func test_a_table_saved_on_windows_reads_the_same() -> void:
	assert_eq(_read("name,souls\r\nAsh,12\r\nElm,3\r\n"), [["Ash", 12], ["Elm", 3]])


func test_an_arm_with_no_crew_or_a_price_below_0_does_not_open_the_game() -> void:
	var f := FileAccess.open(_path, FileAccess.WRITE)
	f.store_string("unit_code,label,type,rural_rate,urban_rate,crew,separate\nhorse,Horse,mounted,0.1,0,0,0\n")
	f.close()
	assert_false(DataCsv.read_lines(_path, func(line: CsvLine) -> void: Arm.of(line)))
	assert_eq(DataRepository.last_error, "lines/towns.csv row 2, column crew: an arm needs a crew")
	f = FileAccess.open(_path, FileAccess.WRITE)
	f.store_string("arm,commoner_gold,noble_gold,commander_gold,equipment_gold_per_element,build_days,requires_port\nhorse,2,-1,0,0,3,0\n")
	f.close()
	assert_false(DataCsv.read_lines(_path, func(line: CsvLine) -> void: ArmRule.Hire.of(line)))
	assert_eq(DataRepository.last_error, "lines/towns.csv row 2, column noble_gold: -1 is below 0")


func test_a_line_keeps_the_first_thing_wrong_with_it() -> void:
	DataRepository.last_error = ""
	var line := CsvLine.new("towns.csv", ["name", "souls"])
	line.take(2, ["Ash", "many"])
	assert_eq(line.text("name"), "Ash")
	assert_eq(line.error, "", "nothing is wrong yet")
	line.whole("souls")
	line.text("river")
	assert_eq(line.error, "towns.csv row 2, column souls: \"many\" is no whole number")
	assert_eq(DataRepository.last_error, "", "whoever reads the table hands it on")
