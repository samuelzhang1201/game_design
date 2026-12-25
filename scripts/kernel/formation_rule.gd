class_name FormationRule
extends WordedRow
## A formation an older save's battle may still name: a row of data/battle/formations.csv. None is
## ordered any more (BattleFormation).

var formation := ""
var label := ""
var narrow_terrains: Array[String] = []   ## where a side counts as standing on narrow ground


static func of(line: CsvLine) -> FormationRule:
	var out := FormationRule.new()
	out.formation = line.text("formation")
	out.label = line.text("label")
	out.narrow_terrains = line.parts("narrow_terrains")
	return out


func named() -> Variant:
	return said("label", label)
