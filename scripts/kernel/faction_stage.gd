class_name FactionStage
extends WordedRow
## A stage a faction can stand at: a row of data/council/faction_escalation.csv.

var stage_code := ""
var rank := 0                  ## 1 for the first
var label := ""
var least_power := 0           ## the power it takes to stand here, in points
var least_ticks := 0           ## the months it stands here before it can go further
var seen_by_all := false       ## the king is told of it without a Spymaster
var admin_capacity := 0.0      ## what it takes from the crown's, 0 or less
var obstruction: Obstruction = null   ## how its houses stand in the crown's way; null where they do not
var escalates_to := ""         ## a stage's code, or a word that is none at the last one
var deescalates_to := ""


## What a house keeps from the crown.
class Obstruction:
	var dues_withheld_permille := 0
	var summons := 0               ## what it adds to a house's readiness to answer one, 0 or less
	var lays_decrees_aside := false


	func asks_nothing() -> bool:
		return dues_withheld_permille == 0 and summons == 0 and not lays_decrees_aside


	## The harder of the two on each count: a house may stand in two factions.
	func harder(other: Obstruction) -> Obstruction:
		var out := Obstruction.new()
		out.dues_withheld_permille = maxi(dues_withheld_permille, other.dues_withheld_permille)
		out.summons = mini(summons, other.summons)
		out.lays_decrees_aside = lays_decrees_aside or other.lays_decrees_aside
		return out


	## The same while the crown enforces its due: only a summons is answered as before.
	func enforced() -> Obstruction:
		var out := Obstruction.new()
		out.summons = summons
		return out


static func of(line: CsvLine) -> FactionStage:
	var out := FactionStage.new()
	out.stage_code = line.text("stage_code")
	out.rank = line.whole("stage")
	out.label = line.text("label")
	out.least_power = line.whole("min_faction_power")
	out.least_ticks = line.whole("min_ticks_at_stage")
	out.seen_by_all = line.yes("visible_without_spymaster")
	out.admin_capacity = line.number("admin_capacity")
	var asks := Obstruction.new()
	asks.dues_withheld_permille = line.whole("dues_withheld_permille")
	asks.summons = line.whole("summons")
	asks.lays_decrees_aside = line.yes("lays_decrees_aside")
	out.obstruction = null if asks.asks_nothing() else asks
	out.escalates_to = line.text("escalates_to")
	out.deescalates_to = line.text("deescalates_to")
	return out


## Whether a faction of so many hundredths of a point is strong enough for it.
func borne_by(power: int) -> bool:
	return power >= least_power * 100


func named() -> Variant:
	return said("label", label)
