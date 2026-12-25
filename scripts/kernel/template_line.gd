class_name TemplateLine
extends WordedRow
## A line a minister may say with no model call: a row of data/council/templates.csv
## (TemplateVoicer).

var key := ""                   ## the occasion, "concern_grain"
var trait_code := ""            ## who says it so; "" for anybody
var authored_text := ""         ## text as written: it may name a kingdom by its part
var text := ""                  ## with {value} and the like still to be filled


static func of(line: CsvLine) -> TemplateLine:
	var out := TemplateLine.new()
	out.key = line.text("key")
	out.trait_code = line.text("trait")
	out.authored_text = line.text("text")
	out.text = out.authored_text
	return out


func spoken() -> Variant:
	return said("text", text)


## Names the loaded pack's kingdoms in the line.
func settle_in(repo: DataRepository) -> void:
	text = repo.fill_realms(authored_text)


## data/words/words.csv keys these rows by the column `trait`, a name GDScript keeps for itself.
func _get(property: StringName) -> Variant:
	return trait_code if property == &"trait" else null
