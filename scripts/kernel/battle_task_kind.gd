class_name BattleTaskKind
extends WordedRow
## A task a unit can be given in a battle: a row of data/battle/behaviors.csv.

var task := ""
var label := ""
var legal_action := ""   ## what it does in a round, one of BattleRules.legal_actions


static func of(line: CsvLine) -> BattleTaskKind:
	var out := BattleTaskKind.new()
	out.task = line.text("task")
	out.label = line.text("label")
	out.legal_action = line.text("legal_action")
	return out


func named() -> Variant:
	return said("label", label)
