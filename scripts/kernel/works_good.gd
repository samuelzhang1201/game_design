class_name WorksGood
extends RefCounted
## A strategic good that makes the town that makes it a war works: a row of data/army/war_works.csv.

var family := ""
var glyph := ""   ## one of WarMarks.GLYPHS


static func of(line: CsvLine) -> WorksGood:
	var out := WorksGood.new()
	out.family = line.text("family")
	out.glyph = line.text("glyph")
	return out
