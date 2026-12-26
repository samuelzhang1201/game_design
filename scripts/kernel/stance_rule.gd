class_name StanceRule
extends WordedRow
## A standing order a regiment fights by: a row of data/battle/battle_stances.csv. A blank one
## changes nothing.

## The stance a post on the war room's front takes.
const HOLD := "hold"

var stance := ""
var label := ""
var defence_permille := 1000
var morale_decay_permille := 1000
var retreat_odds_permille := 0       ## it leaves of itself when the odds are below, 0 for never
var retreats_on_contact := false


static func of(line: CsvLine) -> StanceRule:
	var out := StanceRule.new()
	out.stance = line.text("stance")
	out.label = line.text("label")
	out.defence_permille = line.whole("defence_permille")
	out.morale_decay_permille = line.whole("morale_decay_permille")
	out.retreat_odds_permille = line.whole("retreat_odds_permille")
	out.retreats_on_contact = line.flag("retreats_on_contact")
	return out


func named() -> Variant:
	return said("label", label)
