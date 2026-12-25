class_name KitPiece
extends WordedRow
## A piece of an arm's kit, named when the folio takes the figure apart: a row of
## data/screens/war_room/war_equipment.csv.

var arm := ""
var part := ""    ## the object's name in assets/3D/units/<arm>/<arm>_parts.glb
var label := ""
var note := ""    ## a plain description, shown to the player


static func of(line: CsvLine) -> KitPiece:
	var out := KitPiece.new()
	out.arm = line.text("arm")
	out.part = line.text("part")
	out.label = line.text("label")
	out.note = line.text("note")
	return out


func named() -> Variant:
	return said("label", label)


func noted() -> Variant:
	return said("note", note)
