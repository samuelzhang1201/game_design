class_name SettlementDot
extends RefCounted
## How a settlement of one group is marked on the 3D map: a row of
## data/screens/map3d/map3d_settlements.csv. Its px are design px.

var group := ""
var dot_px := 0.0   ## the dot, across
var inner_px := 0.0   ## the black dot in it, 0 for none
var ring_px := 0.0   ## 0 for no ring
var line_px := 0.0   ## the ring's stroke
var color := Color.WHITE
var max_view_m := 0.0   ## not drawn from farther
var ground_m := 0.0   ## how far its houses reach from its point
var apron := ""   ## the HouseApron under its houses, "" for none


static func of(line: CsvLine) -> SettlementDot:
	var out := SettlementDot.new()
	out.group = line.text("group")
	out.dot_px = line.number("dot_px")
	out.inner_px = line.number("inner_px")
	out.ring_px = line.number("ring_px")
	out.line_px = line.number("line_px")
	out.color = Color(line.text("color"))
	out.max_view_m = line.number("max_view_m")
	out.ground_m = line.number("ground_m")
	out.apron = line.text("apron")
	return out
