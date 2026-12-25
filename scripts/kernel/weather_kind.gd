class_name WeatherKind
extends WordedRow
## A kind of weather: a row of data/world/weather.csv. It slows whoever is on the road; the
## shares from `overcast` on are how it looks and change nothing else.

var kind := ""
var speed_permille := 1000   ## a rider's and a regiment's pace in it
var icon := ""
var label := ""
var road_words := ""         ## what it does to the roads, "" for fair weather
var overcast := 0.0
var wet := 0.0
var mud := 0.0
var snow := 0.0
var rainfall := 0.0
var snowfall := 0.0
var gust := 0.0


static func of(line: CsvLine) -> WeatherKind:
	var out := WeatherKind.new()
	out.kind = line.text("kind")
	out.speed_permille = line.whole("speed_permille")
	out.icon = line.text("icon")
	out.label = line.text("label")
	out.road_words = line.text("road_words")
	out.overcast = line.number("overcast")
	out.wet = line.number("wet")
	out.mud = line.number("mud")
	out.snow = line.number("snow")
	out.rainfall = line.number("rainfall")
	out.snowfall = line.number("snowfall")
	out.gust = line.number("gust")
	return out


func named() -> Variant:
	return said("label", label)


func on_the_roads() -> Variant:
	return said("road_words", road_words)
