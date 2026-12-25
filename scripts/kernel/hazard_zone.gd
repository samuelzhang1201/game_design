class_name HazardZone
extends WordedRow
## A stretch of land the world opens with something amiss on: a row of a map pack's
## society/zones.csv. Hazards.seed_pack makes a hazard of one whose type is a HazardKind.

var zone_code := ""
var label := ""
var type := ""
var cells: Array[int] = []


static func of(line: CsvLine) -> HazardZone:
	var out := HazardZone.new()
	out.zone_code = line.text("zone_code")
	out.label = line.text("label")
	out.type = line.text("type")
	for cell in line.parts("cells"):
		if not cell.is_valid_int():
			line.wrong("cells", "\"%s\" is no cell" % cell)
		out.cells.append(cell.to_int())
	return out


func named() -> Variant:
	return said("label", label)
