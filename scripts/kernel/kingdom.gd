class_name Kingdom
extends PackPlace
## A kingdom of the map pack: political/, economy/ and military/kingdoms.csv, or a line of
## political/landless_realms.csv. Its people in towns and on the land are its provinces' sums (WorldLedger).

var id := 0                  ## its place in the pack's own order
var capital_burg := ""
var full_name := ""          ## its name with what it is: "Kingdom of Corwyn"
var neighbor_codes: Array[String] = []
var color := ""              ## the pack's colour for it, "#rrggbb"
var purse: Purse             ## null where the pack gives it none
var men: Dictionary[String, int] = {}   ## arm -> as many as the pack musters
var alert := 0.0


## A kingdom's treasury and the rates of its taxes as the pack begins.
class Purse:
	extends RefCounted

	var treasury := 0.0
	var sales_tax := 0.0
	var poll_tax := 0.0


static func of(line: CsvLine) -> Kingdom:
	var out := Kingdom.new()
	out.code = line.text("kingdom_code")
	out.label = line.text("label")
	out.population = line.whole("population")
	out.at = line.point("center_x", "center_y")
	out.id = line.whole("state_id")
	out.capital_burg = line.text("capital_burg")
	out.full_name = line.text("full_name")
	out.neighbor_codes = line.parts("neighbor_codes")
	out.color = line.text("color")
	return out


## A realm that opens with no land, no gold and no men, and so with no capital and no neighbours.
static func landless(line: CsvLine, id_: int, arms: Array) -> Kingdom:
	var out := Kingdom.new()
	out.code = line.text("code")
	out.label = line.text("label")
	out.full_name = out.label
	out.id = id_
	out.purse = Purse.new()
	for arm: String in arms:
		out.men[arm] = 0
	return out


## Its name for a line or a card: a message for a realm of landless_realms.csv, whose label the
## translation table mirrors (data/words/words.csv), the label itself for any other.
func named() -> Variant:
	return said("label", label)


func read_economy(line: CsvLine) -> void:
	purse = Purse.new()
	purse.treasury = line.number("treasury")
	purse.sales_tax = line.number("sales_tax")
	purse.poll_tax = line.number("poll_tax")


## `arms`: the unit types' codes, each of which the table has a column for.
func read_military(line: CsvLine, arms: Array) -> void:
	for arm: String in arms:
		men[arm] = line.whole(arm)
	alert = line.number("alert")


func figure(field: String) -> Variant:
	if men.has(field):
		return men[field]
	match field:
		"alert":
			return alert
		"treasury":
			return purse.treasury if purse != null else null
		"sales_tax":
			return purse.sales_tax if purse != null else null
		"poll_tax":
			return purse.poll_tax if purse != null else null
	return null
