class_name Province
extends PackPlace
## A province of the map pack: political/provinces.csv and economy/provinces.csv.

var id := -1                 ## its number in the pack's province texture
var kingdom_code := ""       ## as the pack begins; who holds it now is MapOwnership's
var capital_burg := ""       ## "" for one without a seat
var form := ""               ## what it is: "County", in this world's words (data/world/province_forms.csv)
var full_name: String:       ## its name with what it is: "Stotreso County"
	get:
		return ("%s %s" % [label, form]).strip_edges()
var area := 0
var biome_id := -1
## People in its towns and on its land, -1 where the pack does not say.
var urban_population := -1
var rural_population := -1


static func of(line: CsvLine) -> Province:
	var out := Province.new()
	out.code = line.text("province_code")
	out.label = line.text("label")
	out.population = line.whole("population")
	out.at = line.point("center_x", "center_y")
	out.id = line.whole("province_id")
	out.kingdom_code = line.text("kingdom_code")
	out.capital_burg = line.text("capital_burg")
	out.form = line.text("form_name")
	out.area = line.whole("area")
	out.biome_id = line.whole("biome_id")
	return out


func read_economy(line: CsvLine) -> void:
	urban_population = line.whole("urban_population")
	rural_population = line.whole("rural_population")


func figure(field: String) -> Variant:
	match field:
		"kingdom_code":
			return kingdom_code
		"urban_population":
			return urban_population if urban_population >= 0 else null
		"rural_population":
			return rural_population if rural_population >= 0 else null
	return null
