class_name Location
extends WordedRow
## A place where the court can be: a row of data/story/locations.csv (LocationSystem).

## Where the court is until the king moves it.
const DEFAULT := "council_chamber"

var location_code := ""
var region_code := ""
var label := ""
var kind := ""                       ## tints the place while it has no painting
var occupants: Array[String] = []    ## who is found there, by character id
var notes := ""                      ## what its tooltip says
var backdrop := ""                   ## its painting's path, "" for none


static func of(line: CsvLine) -> Location:
	var out := Location.new()
	out.location_code = line.text("location_code")
	out.region_code = line.text("region_code")
	out.label = line.text("label")
	out.kind = line.text("kind")
	out.occupants = line.parts("occupants")
	out.notes = line.text("notes")
	out.backdrop = line.text("backdrop")
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("notes", notes)
