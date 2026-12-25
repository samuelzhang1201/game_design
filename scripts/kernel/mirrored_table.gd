class_name MirroredTable
extends RefCounted
## A table whose player text the translation table mirrors: a row of data/words/words.csv
## (DataRepository.key_words; I18N.md §4, "Data").

var table := ""                  ## the table's name; a map pack's is "<domain>/<area>"
var field := ""                  ## the repository's member that holds its rows
var key: Array[String] = []      ## the columns its rows' keys are made of; "#" counts the rows alike
var columns: Array[String] = []  ## the columns mirrored whole
var prefix := ""                 ## what every key of it begins with
var ops := ""                    ## the column of effect ops whose reasons are mirrored; "" for none


static func of(line: CsvLine) -> MirroredTable:
	var out := MirroredTable.new()
	out.table = line.text("table")
	out.field = line.text("field")
	out.key = line.parts("key")
	out.columns = line.parts("columns")
	out.prefix = line.text("prefix")
	out.ops = line.text("ops")
	return out


## Whether a map pack holds it, not the game's own tables under data/.
func of_a_pack() -> bool:
	return table.contains("/")
