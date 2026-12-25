class_name CharacterTrait
extends WordedRow
## A trait of a person: a row of data/council/character_traits.csv.

var trait_code := ""
var label := ""
var notes := ""
var special_flag := ""                         ## what the rules ask for by name ("skims_treasury"), or ""
var attributes: Dictionary[String, int] = {}   ## what it adds to whoever has it
var skills: Dictionary[String, int] = {}
var leanings: Dictionary[String, int] = {}     ## development axis -> how far a ruler who has it leans to it


static func of(line: CsvLine) -> CharacterTrait:
	var out := CharacterTrait.new()
	out.trait_code = line.text("trait_code")
	out.label = line.text("label")
	out.notes = line.text("notes")
	out.special_flag = line.text("special_flag")
	for name: String in CharacterFactory.ATTRS:
		out.attributes[name] = line.whole(name)
	for name: String in CharacterFactory.SKILLS:
		out.skills[name] = line.whole(name)
	for axis: String in DevelopmentSystem.AXES:
		out.leanings[axis] = line.whole(LawEffects.DEV_PREFIX + axis)
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("notes", notes)
