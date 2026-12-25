class_name HazardKind
extends WordedRow
## A kind of hazard that can lie on the land: a row of data/army/hazard_kinds.csv. A blank one
## does nothing.

var kind := ""
var label := ""
var months := 0                  ## how long it lasts, 0 when it does not end of itself
var public := false              ## known abroad as well
var wounds_permille := 0         ## of a regiment's fit men a month
var morale := 0                  ## a month, to a regiment that stands in it
var supply_loss_permille := 0    ## from a supply line that crosses it
var pace_permille := 1000
var ink := "none"                ## the war room's hatching
var yield_permille := 1000       ## of a manor whose chief good is one of `goods`
var goods: Array[String] = []
var unrest := 0.0                ## a month, to the realm
var contentment := 0.0           ## a month, to the peasants
var opens_reign := false         ## a reign begins under it
var opening_rank := 0            ## its place in a new reign's news, 1 the worst, 0 never told


static func of(line: CsvLine) -> HazardKind:
	var out := HazardKind.new()
	out.kind = line.text("kind")
	out.label = line.text("label")
	out.months = line.whole("months")
	out.public = line.flag("public")
	out.wounds_permille = line.whole("wounds_permille")
	out.morale = line.whole("morale")
	out.supply_loss_permille = line.whole("supply_loss_permille")
	out.pace_permille = line.whole("pace_permille")
	out.ink = line.text("ink")
	out.yield_permille = line.whole("yield_permille")
	out.goods = line.parts("goods")
	out.unrest = line.number("unrest")
	out.contentment = line.number("contentment")
	out.opens_reign = line.flag("opens_reign")
	out.opening_rank = line.whole("opening_rank")
	return out


func named() -> Variant:
	return said("label", label)


## The month one that begins in month `tick` ends, -1 when it does not end of itself.
func end_from(tick: int) -> int:
	return tick + months if months > 0 else -1
