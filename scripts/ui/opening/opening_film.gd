class_name OpeningFilm
extends RefCounted
## The opening as a list of shots in the order they play, read from data/screens/opening:
## `opening_shots.csv` is the list, `opening_layers.csv` the layers of each shot and
## `opening_push.csv` the keys of its camera. A new shot is rows of those tables. Only the
## opening reads them, so it reads them itself, as the game's tables are read (DataCsv).

var shots: Array[OpeningShot] = []


## The film of the tables in `dir`; one of no shots, with the reason logged, when a line of
## them is wrong.
static func of(dir := "res://data") -> OpeningFilm:
	var film := OpeningFilm.new()
	if not film.__read(dir):
		push_error("the opening: " + DataRepository.last_error)
		film.shots.clear()
	return film


func shot_named(code: String) -> OpeningShot:
	for shot in shots:
		if shot.code == code:
			return shot
	return null


func __read(dir: String) -> bool:
	return DataCsv.read_lines(DataCsv.table_path(dir, "opening_shots"), func(line: CsvLine) -> void:
			shots.append(OpeningShot.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "opening_layers"), func(line: CsvLine) -> void:
			var layer := OpeningLayer.of(line)
			var shot := __shot_of(line)
			if shot != null:
				shot.layers.append(layer)) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "opening_push"), func(line: CsvLine) -> void:
			var push := OpeningPush.of(line)
			var shot := __shot_of(line)
			if shot != null:
				shot.pushes.append(push))


## The shot a line of the layers or of the camera belongs to.
func __shot_of(line: CsvLine) -> OpeningShot:
	var code := line.text("shot")
	var shot := shot_named(code)
	if shot == null:
		line.wrong("shot", "\"%s\", not %s" % [code, ", ".join(shots.map(func(s: OpeningShot) -> String: return s.code))])
	return shot
