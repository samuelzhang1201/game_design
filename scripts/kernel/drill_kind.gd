class_name DrillKind
extends WordedRow
## A drill the folio's figure can show: a row of data/screens/war_room/war_drills.csv.

var key := ""
var clip := ""                  ## the end of the clip's name in the arm's model
var label := ""
var arms: Array[String] = []


static func of(line: CsvLine) -> DrillKind:
	var out := DrillKind.new()
	out.key = line.text("key")
	out.clip = line.text("clip")
	out.label = line.text("label")
	out.arms = line.parts("arms")
	return out


func named() -> Variant:
	return said("label", label)
