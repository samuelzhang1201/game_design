class_name Arm
extends WordedRow
## An arm of the map pack: a row of military/unit_types.csv. How the game treats it, in any
## pack, is its ArmRule.

var unit_code := ""
var label := ""
var type := ""               ## melee, ranged, mounted, machinery or naval
var rural_rate := 0.0        ## the weights by which its opening men come from the land and from the towns
var urban_rate := 0.0
var crew := 0                ## the men one of it needs: a gun's, a ship's
var separate := false        ## a force of its own: the fleet


static func of(line: CsvLine) -> Arm:
	var out := Arm.new()
	out.unit_code = line.text("unit_code")
	out.label = line.text("label")
	out.type = line.text("type")
	out.rural_rate = line.number("rural_rate")
	out.urban_rate = line.number("urban_rate")
	out.crew = line.whole("crew")
	out.separate = line.flag("separate")
	if out.crew <= 0:
		line.wrong("crew", "an arm needs a crew")
	if out.rural_rate < 0.0 or out.urban_rate < 0.0:
		line.wrong("rural_rate", "a rate is not below 0")
	return out


func named() -> Variant:
	return said("label", label)


## Whether it fights from afar.
func is_ranged() -> bool:
	return type in ["ranged", "machinery"]


## The weight of one part of the people (WorldField.PEOPLE) among its opening men.
func rate_of(field: String) -> float:
	return rural_rate if field == "rural_population" else urban_rate
