class_name GroundKind
extends RefCounted
## A ground of the 3D map up close: a row of data/screens/map3d/map3d_ground_kinds.csv. What it
## wears (Map3DGroundGrain, Map3DLayerSward) and what it gives a march (Map3DDustGround).

var id := 0   ## the terrain texture's
var texture := ""
var calm := 0.0   ## its picture is levelled over so many metres
var blade_h := 0.0   ## the height of its blades, a share
var cover := 0.0   ## how much of it they cover
var corn := 0.0
var dry := 0.0
var ridges := 0.0   ## the relief: what a plough leaves
var clods := 0.0
var stones := 0.0
var loose := 0.0
var dust := 0.0   ## how much rises under a march, 0 to 1
var tread := ""   ## what a foot sounds on (Map3DDustGround.TREADS)


static func of(line: CsvLine) -> GroundKind:
	var out := GroundKind.new()
	out.id = line.whole("id")
	out.texture = line.text("texture")
	out.calm = line.number("calm")
	out.blade_h = line.number("blade_h")
	out.cover = line.number("cover")
	out.corn = line.number("corn")
	out.dry = line.number("dry")
	out.ridges = line.number("ridges")
	out.clods = line.number("clods")
	out.stones = line.number("stones")
	out.loose = line.number("loose")
	out.dust = line.number("dust")
	out.tread = line.text("tread")
	return out
