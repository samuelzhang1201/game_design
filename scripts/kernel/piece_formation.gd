class_name PieceFormation
extends RefCounted
## How many tin figures a regiment's piece shows by its strength, and where they stand: a row of
## data/army/army_formations.csv.

var figures := 0
var min_fit_permille := 0       ## the least share of its men that are fit
var slots: Array[Vector2] = []  ## x to the right, y toward the rear


static func of(line: CsvLine) -> PieceFormation:
	var out := PieceFormation.new()
	out.figures = line.whole("figures")
	out.min_fit_permille = line.whole("min_fit_permille")
	for part in line.parts("slots"):
		var xy := part.split(":")
		if xy.size() != 2 or not xy[0].is_valid_float() or not xy[1].is_valid_float():
			line.wrong("slots", "\"%s\" is no place x:y" % part)
			break
		out.slots.append(Vector2(xy[0].to_float(), xy[1].to_float()))
	return out


## The one with `count` figures, null when no row has so many.
static func with(repo: DataRepository, count: int) -> PieceFormation:
	for one in repo.army_formations:
		if one.figures == count:
			return one
	return null
