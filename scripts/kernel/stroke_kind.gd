class_name StrokeKind
extends RefCounted
## A kind of stroke the staff draws on the WAR ROOM's sheet: a row of data/army/war_plan_kinds.csv.

var kind := ""
var tool_key := ""       ## the key that takes it in hand, "" for none
var gesture := "path"    ## how it is drawn: path, ring, loop or point
var head := false        ## an arrow's
var teeth := false       ## on the side it faces
var pen := false         ## a thin pen line, no crayon
var name_default := ""   ## the pattern of its first name, "" for one that takes none
var cut := 0             ## 1 when the roll and the menu offer it


static func of(line: CsvLine) -> StrokeKind:
	var out := StrokeKind.new()
	out.kind = line.text("kind")
	out.tool_key = line.text("tool_key")
	out.gesture = line.text("gesture")
	out.head = line.flag("head")
	out.teeth = line.flag("teeth")
	out.pen = line.flag("pen")
	out.name_default = line.text("name_default")
	out.cut = line.whole("cut")
	return out


func is_ring() -> bool:
	return gesture == "ring"
