class_name MapMarker
extends RefCounted
## A thing of note on the map: a row of a map pack's geography/markers.csv. What is inked of it, and
## what it takes from a supply line, goes by its type (MarkKind, MarkHazard).

var marker_code := ""
var label := ""
var type := ""
var at := Vector2.ZERO   ## in the pack's pixels
var legend := ""


static func of(line: CsvLine) -> MapMarker:
	var out := MapMarker.new()
	out.marker_code = line.text("marker_code")
	out.label = line.text("label")
	out.type = line.text("type")
	out.at = line.point("x", "y")
	out.legend = line.text("legend")
	return out
