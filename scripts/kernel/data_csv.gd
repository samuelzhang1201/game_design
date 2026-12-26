class_name DataCsv
extends RefCounted
## The data folder as files: a CSV read into rows, the tables.csv index (a
## table's folder and path, the check that every listed file exists, the
## folders) and the balance files merged. Static; a failure sets
## DataRepository.last_error.

## The rows of the file at `path`; with `only`, those whose first cell is that and no others, which
## spares cutting up the rest of a long table.
static func parse_csv(path: String, required_cols: Array, only := "") -> Array[Dictionary]:
	DataRepository.last_error = ""
	var out: Array[Dictionary] = []
	var lines := __cells_of(path, only)
	if lines.is_empty():
		return []
	var header := lines[0]
	for n in range(1, lines.size()):
		var line := lines[n]
		if line.size() == 1 and line[0].strip_edges() == "" or only != "" and line[0] != only:
			continue
		if line.size() < required_cols.size():
			DataRepository.last_error = "%s row %d: expected at least %d columns, got %d" % [
				path.get_file(), n + 1, required_cols.size(), line.size()]
			return []
		var row := {}
		for i in header.size():
			row[header[i]] = line[i] if i < line.size() else ""
		out.append(row)
	return out

## Reads the table at `path`, handing `build` each line in turn (one CsvLine for the whole file,
## read and let go). A file the pack does not have is no error: it has no lines. False when the
## file does not open or a line is not what its class asks for, with DataRepository.last_error.
static func read_lines(path: String, build: Callable) -> bool:
	DataRepository.last_error = ""
	if not FileAccess.file_exists(path):
		return true
	var lines := __cells_of(path)
	if lines.is_empty():
		return false
	var line := CsvLine.new(path.get_base_dir().get_file().path_join(path.get_file()), lines[0])
	for n in range(1, lines.size()):
		var cells := lines[n]
		if cells.size() == 1 and cells[0].strip_edges() == "":
			continue
		line.take(n + 1, cells)
		if line.error == "":
			build.call(line)
		if line.error != "":
			DataRepository.last_error = line.error
			return false
	return true


## Every line of the file cut into its cells, the header first; none, with
## DataRepository.last_error, for a file that does not open. A file with a quote or a carriage return
## in it goes through the engine's CSV reader; any other is cut at its commas, which takes a
## seventh of the time, and there only the lines `only` opens are cut.
static func __cells_of(path: String, only := "") -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		DataRepository.last_error = "cannot open %s" % path
		return out
	var whole := f.get_as_text()
	if whole.contains("\"") or whole.contains("\r"):
		f.seek(0)
		while not f.eof_reached():
			out.append(f.get_csv_line())
		return out
	for line in whole.split("\n"):
		if out.is_empty() or only == "" or line.begins_with(only + ","):
			out.append(line.split(","))
	return out


## data dir -> {table: folder}, parsed once from <dir>/tables.csv.
static var _index_cache: Dictionary = {}

static func _index(dir: String) -> Dictionary:
	if not _index_cache.has(dir):
		var index := {}
		for r in parse_csv(dir + "/tables.csv", ["folder", "table"]):
			index[String(r["table"])] = String(r["folder"])
		if index.is_empty():
			return index  # unreadable or empty: not cached, the caller reports it
		_index_cache[dir] = index
	return _index_cache[dir]

## A table's file: the folder <dir>/tables.csv names for it (the data is
## sorted into scene folders).
static func table_path(dir: String, table: String) -> String:
	var index := _index(dir)
	if not index.has(table):
		DataRepository.last_error = "tables.csv has no row for " + table
		return dir + "/" + table + ".csv"
	return dir + "/" + String(index[table]) + "/" + table + ".csv"

## Every tables.csv row's file is on disk — a table moved by hand without its
## row fails the load by name instead of loading empty (an optional table's
## loader skips a missing file). False with DataRepository.last_error otherwise.
static func check_index(dir: String) -> bool:
	var index := _index(dir)
	if index.is_empty():
		DataRepository.last_error = "%s/tables.csv names no table (missing or empty)" % dir
		return false
	for table: String in index:
		var path := table_path(dir, table)
		if not FileAccess.file_exists(path):
			DataRepository.last_error = "tables.csv lists %s but %s is missing" % [table, path.trim_prefix(dir + "/")]
			return false
	DataRepository.last_error = ""
	return true

## The index's folders, distinct and sorted — the balance files' load order.
static func table_folders(dir: String) -> Array[String]:
	var out: Array[String] = []
	for folder: String in _index(dir).values():
		if not out.has(folder):
			out.append(folder)
	out.sort()
	return out

## Every indexed folder's balance.csv merged into one key -> value dict. A
## key in two files is an error naming both; {} on any failure.
static func load_balance(dir: String) -> Dictionary:
	var out := {}
	var where := {}
	var folders := table_folders(dir)
	if folders.is_empty():
		DataRepository.last_error = "%s/tables.csv names no folder (missing or empty)" % dir
		return {}
	for folder in folders:
		var path := dir + "/" + folder + "/balance.csv"
		if not FileAccess.file_exists(path):
			continue
		var rows := parse_csv(path, ["key", "value"])
		if DataRepository.last_error != "":
			return {}
		for r in rows:
			var key := String(r["key"])
			if where.has(key):
				DataRepository.last_error = "balance key %s is in both %s/balance.csv and %s/balance.csv" % [
					key, where[key], folder]
				return {}
			where[key] = folder
			out[key] = float(r["value"])
	DataRepository.last_error = ""
	return out
