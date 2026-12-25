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
