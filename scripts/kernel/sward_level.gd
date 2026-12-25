class_name SwardLevel
extends RefCounted
## The blades of the ground at one distance from the eye: a row of
## data/screens/map3d/map3d_sward.csv (Map3DLayerSward).

var level := 0   ## 0 the nearest
var gap_m := 0.0   ## from tuft to tuft
var from_m := 0.0
var to_m := 0.0
var blades := 0   ## a tuft
var segments := 0   ## a blade
var half_m := 0.0   ## half a blade's width
var min_grain := 0.0   ## the least ground_grain of a tier that draws it
var min_blade_h := 0.0   ## lower ones are left out


static func of(line: CsvLine) -> SwardLevel:
	var out := SwardLevel.new()
	out.level = line.whole("level")
	out.gap_m = line.number("gap_m")
	out.from_m = line.number("from_m")
	out.to_m = line.number("to_m")
	out.blades = line.whole("blades")
	out.segments = line.whole("segments")
	out.half_m = line.number("half_m")
	out.min_grain = line.number("min_grain")
	out.min_blade_h = line.number("min_blade_h")
	return out
