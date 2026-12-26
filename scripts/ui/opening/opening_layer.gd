class_name OpeningLayer
extends RefCounted
## One layer of a shot: a row of data/screens/opening/opening_layers.csv.

## The kinds of layer: a picture of the cut still, a light that flickers, motes of dust in a
## shaft of light, a bank of mist.
const PICTURE := "picture"
const GLOW := "glow"
const DUST := "dust"
const MIST := "mist"
const KINDS: Array[String] = [PICTURE, GLOW, DUST, MIST]

var code := ""
var kind := ""
var art := ""              ## PICTURE: its key in the shot's art table
var depth := 0.0           ## how much of the camera's move it takes: 1 the nearest
var at := Vector2.ZERO     ## every other kind: its middle, shares of the picture
var size := Vector2.ZERO   ## and its size
var amount := 0.0          ## a light: how far it dims; the dust: how many motes; the mist: its drift
var colour := Color.WHITE


static func of(line: CsvLine) -> OpeningLayer:
	var out := OpeningLayer.new()
	out.code = line.text("layer")
	out.kind = line.text("kind")
	if not out.kind in KINDS:
		line.wrong("kind", "\"%s\", not %s" % [out.kind, ", ".join(KINDS)])
	out.art = line.text("art")
	out.depth = line.number("depth")
	out.at = line.point("x", "y")
	out.size = line.point("w", "h")
	out.amount = line.number("amount")
	out.colour = colour_of(line, "colour")
	return out


## The colour a cell writes as rrggbb or rrggbbaa.
static func colour_of(line: CsvLine, column: String) -> Color:
	var cell := line.text(column)
	if not Color.html_is_valid(cell):
		line.wrong(column, "\"%s\": rrggbb?" % cell)
		return Color.WHITE
	return Color.html(cell)
