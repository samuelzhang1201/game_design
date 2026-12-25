class_name StandingBand
extends RefCounted
## A stance a foreign realm can hold to the crown: a row of data/realm/standing_bands.csv
## (ForeignCourts).

var band := ""
var min_standing := 0
var opening_standing := 0       ## what a realm the pack gives this stance starts with
var toll_permille := 0


static func of(line: CsvLine) -> StandingBand:
	var out := StandingBand.new()
	out.band = line.text("band")
	out.min_standing = line.whole("min_standing")
	out.opening_standing = line.whole("seed")
	out.toll_permille = line.whole("toll_permille")
	return out
