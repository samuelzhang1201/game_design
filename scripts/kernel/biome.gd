class_name Biome
extends WordedRow
## A kind of ground: a row of a map pack's geography/biomes.csv.

var biome_id := 0
var label := ""
var color := ""          ## "#rrggbb", where terrain_palette.csv gives none
var habitability := 0    ## 0 to 100: how good its land is (MapEconomy.land_value)


static func of(line: CsvLine) -> Biome:
	var out := Biome.new()
	out.biome_id = line.whole("biome_id")
	out.label = line.text("label")
	out.color = line.text("color")
	out.habitability = line.whole("habitability")
	return out


func named() -> Variant:
	return said("label", label)
