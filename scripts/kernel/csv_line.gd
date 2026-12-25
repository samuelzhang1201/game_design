class_name CsvLine
extends RefCounted
## One line of a table while the object of its row is built from it (DataCsv.read_lines): each
## getter takes a column's name and gives the cell as what it is. A column the file does not
## have, and a cell that is not what the getter asks for, end the loading:
## DataRepository.last_error then names the file, the row and the column. A column nobody asks
## for is a note to whoever writes the table.

var __file := ""
var __row := 1
var __columns: Dictionary[String, int] = {}
var __cells := PackedStringArray()


func _init(file: String, header: PackedStringArray) -> void:
	__file = file
	for i in header.size():
		__columns[header[i]] = i


## The next line of the file; `row` counts the header as 1.
func take(row: int, cells: PackedStringArray) -> void:
	__row = row
	__cells = cells
	if cells.size() != __columns.size():
		DataRepository.last_error = "%s row %d: expected %d columns, got %d" % [__file, row, __columns.size(), cells.size()]


func has(column: String) -> bool:
	return __columns.has(column)


func text(column: String) -> String:
	var i: int = __columns.get(column, -1)
	if i < 0:
		wrong(column, "there is no such column")
		return ""
	return __cells[i] if i < __cells.size() else ""


func whole(column: String) -> int:
	var cell := text(column)
	if not cell.is_valid_int():
		wrong(column, "\"%s\" is no whole number" % cell)
		return 0
	return int(cell)


func number(column: String) -> float:
	var cell := text(column)
	if not cell.is_valid_float():
		wrong(column, "\"%s\" is no number" % cell)
		return 0.0
	return float(cell)


## 1 or 0.
func flag(column: String) -> bool:
	var cell := text(column)
	if cell != "0" and cell != "1":
		wrong(column, "\"%s\" is neither 0 nor 1" % cell)
	return cell == "1"


## The parts of a cell written `a|b|c`; none for an empty one.
func parts(column: String) -> Array[String]:
	return Array(Array(text(column).split("|", false)), TYPE_STRING, "", null)


func point(x_column: String, y_column: String) -> Vector2:
	return Vector2(number(x_column), number(y_column))


## Ends the loading at this line. The first thing wrong is the one told.
func wrong(column: String, why: String) -> void:
	if DataRepository.last_error == "":
		DataRepository.last_error = "%s row %d, column %s: %s" % [__file, __row, column, why]
