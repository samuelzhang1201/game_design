class_name FolioSection
extends WordedRow
## A section of the folio's right page: a row of data/screens/war_room/war_folio_sections.csv.

var key := ""     ## one of WarFolio.BUILDERS
var label := ""


static func of(line: CsvLine) -> FolioSection:
	var out := FolioSection.new()
	out.key = line.text("key")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
