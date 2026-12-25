class_name ResourceName
extends WordedRow
## What a resource, a stat or an arm is called and drawn by where it has an icon: a row of
## data/screens/ui/resource_icons.csv. Its picture is ResourceIconSet's.

var key := ""
var label := ""
var icon := ""      ## the glyph drawn while it has no picture
var tooltip := ""


static func of(line: CsvLine) -> ResourceName:
	var out := ResourceName.new()
	out.key = line.text("key")
	out.label = line.text("label")
	out.icon = line.text("icon")
	out.tooltip = line.text("tooltip")
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("tooltip", tooltip)
