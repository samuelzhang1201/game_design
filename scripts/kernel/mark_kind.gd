class_name MarkKind
extends WordedRow
## A kind of place of the pack's map that the WAR ROOM inks: a row of
## data/screens/war_room/war_marks.csv.

var type := ""    ## of the pack's marker
var glyph := ""   ## one of WarMarks.GLYPHS
var layer := ""   ## "sheet", with the ink, or "fine", with the fine print
var note := ""


static func of(line: CsvLine) -> MarkKind:
	var out := MarkKind.new()
	out.type = line.text("type")
	out.glyph = line.text("glyph")
	out.layer = line.text("layer")
	out.note = line.text("note")
	return out


func noted() -> Variant:
	return said("note", note)
