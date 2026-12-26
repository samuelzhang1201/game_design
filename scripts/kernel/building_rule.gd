class_name BuildingRule
extends WordedRow
## A building a manor can raise: a row of data/economy/manor_buildings.csv with what it eats
## (building_inputs.csv). What stands where is the state's (ManorBuildings).

var building_code := ""
var label := ""
var tier := 1
var land := ""                    ## the ground it takes, ManorBuildings.land_allows' words
var prereqs: Array[String] = []   ## the buildings that must stand first
var civil_cost := 0               ## its one price, in civil goods
var build_days := 0
var yields := Yield.new()         ## what it adds while it works
var produce_good := ""            ## what it makes, or ""
var produce_units := 0.0
var inputs: Array[Need] = []     ## what it eats a month, in the file's order; without it, it idles


## What working buildings add: shares of a manor's tax and output, points of its defence, and
## what each month brings the crown, and how much wider they make its market.
class Yield:
	var tax := 0.0
	var output := 0.0
	var defence := 0.0
	var church := 0.0
	var gold := 0.0
	var grain := 0.0
	var contentment := 0.0
	var unrest := 0.0
	var market := 0           ## the gold's worth of a pool's goods the factor sells on more (GoodsFactor)


	func add(other: Yield) -> void:
		tax += other.tax
		output += other.output
		defence += other.defence
		church += other.church
		gold += other.gold
		grain += other.grain
		contentment += other.contentment
		unrest += other.unrest
		market += other.market


## So many units of a good a month.
class Need:
	var good := ""
	var units := 0


static func of(line: CsvLine) -> BuildingRule:
	var out := BuildingRule.new()
	out.building_code = line.text("building_code")
	out.label = line.text("label")
	out.tier = line.whole("tier")
	out.land = line.text("land")
	out.prereqs = line.parts("prereq")
	out.civil_cost = line.whole("civil_cost")
	out.build_days = line.whole("build_days")
	out.yields.tax = line.number("tax_bonus")
	out.yields.output = line.number("output_bonus")
	out.yields.defence = line.number("defence_bonus")
	out.yields.church = line.number("church_bonus")
	out.yields.gold = line.number("gold_per_tick")
	out.yields.grain = line.number("grain_per_tick")
	out.yields.contentment = line.number("contentment_per_tick")
	out.yields.unrest = line.number("unrest_per_tick")
	out.yields.market = line.whole("market_per_tick")
	out.produce_good = line.text("produce_good")
	out.produce_units = line.number("produce_units")
	return out


## A row of building_inputs.csv: one more good this building eats.
func eat(line: CsvLine) -> void:
	var need := Need.new()
	need.good = line.text("good_code")
	need.units = line.whole("units")
	inputs.append(need)


func named() -> Variant:
	return said("label", label)
