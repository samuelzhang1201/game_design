class_name FontRole
extends RefCounted
## How the letters of a role are set (UiPalette.role_font has its face): a row of
## data/screens/ui/ui_fonts.csv.

var role := ""
var size_scale := 1.0
var title_case := false


static func of(line: CsvLine) -> FontRole:
	var out := FontRole.new()
	out.role = line.text("role")
	out.size_scale = line.number("size_scale")
	out.title_case = line.flag("title_case")
	return out
