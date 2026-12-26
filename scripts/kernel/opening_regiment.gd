class_name OpeningRegiment
extends RefCounted
## A regiment the pack opens with, whole, before ArmySplit makes units of it: a row of the pack's
## military/regiments.csv.

var regiment_code := ""
var kingdom_code := ""
var province_code := ""
var label := ""
var x := 0.0                         ## where the pack places it, pack px
var y := 0.0
var men: Dictionary[String, int] = {}   ## by arm, every arm of the pack's
var is_naval := false


## `arms`: the pack's (military/unit_types.csv), each a column.
static func of(line: CsvLine, arms: Array) -> OpeningRegiment:
	var out := OpeningRegiment.new()
	out.regiment_code = line.text("regiment_code")
	out.kingdom_code = line.text("kingdom_code")
	out.province_code = line.text("province_code")
	out.label = line.text("label")
	out.x = line.number("x")
	out.y = line.number("y")
	for arm: String in arms:
		out.men[arm] = line.whole(arm)
	out.is_naval = line.flag("is_naval")
	return out
