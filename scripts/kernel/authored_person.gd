class_name AuthoredPerson
extends WordedRow
## Somebody the data brings into the story: a row of data/council/founding_council.csv or
## roles.csv, before their traits are counted in. What becomes of them in play is the state's
## (Character, made from this by CharacterFactory).

## The columns of a person, in the order a Character keeps them: what they are by nature, what
## they can do, and where they stand on the five axes.
const ATTRS := ["ambition", "loyalty", "integrity", "boldness", "piety", "compassion", "vanity", "temper"]
const SKILLS := ["sk_admin", "sk_martial", "sk_intrigue", "sk_diplomacy", "sk_steward"]
const AXES := ["centralism", "militarism", "orthodoxy", "tax_incidence", "expansionism"]
## Role-level 0-100 metrics (data/council/roles.csv columns). Live in `attributes` beside the personality axes so they
## serialize and clamp identically.
const ROLE_METRICS := ["health", "wealth", "prestige", "influence"]

var id := ""
var display_name := ""
var authored_name := ""                        ## display_name as written: it may name a kingdom by its part
var seat := ""
var category := ""
var family_name := ""
var authored_family := ""                      ## family_name as written, likewise
var kingdom := ""                              ## the loaded pack's kingdom, from kingdom_slot (settle_in)
var kingdom_slot := ""
var opinion := 0
var traits: Array[String] = []
var attributes: Dictionary[String, int] = {}   ## in the order a Character keeps them
var skills: Dictionary[String, int] = {}
var ideology: Dictionary[String, int] = {}


static func of(line: CsvLine) -> AuthoredPerson:
	var out := AuthoredPerson.new()
	out.id = line.text("id")
	out.authored_name = line.text("display_name")
	out.display_name = out.authored_name
	out.seat = line.text("seat")
	out.category = line.text("category")
	out.authored_family = line.text("family_name")
	out.family_name = out.authored_family
	out.kingdom_slot = line.text("kingdom")
	out.kingdom = out.kingdom_slot
	out.opinion = line.whole("opinion")
	out.traits = line.parts("traits")
	for name: String in ROLE_METRICS + ["age"] + ATTRS + ["pragmatism"]:
		out.attributes[name] = line.whole(name)
	for name: String in SKILLS:
		out.skills[name] = line.whole(name)
	for name: String in AXES + ["policy_sensitivity"]:
		out.ideology[name] = line.whole(name)
	return out


func named() -> Variant:
	return said("display_name", display_name)


## Gives them the kingdom that plays their part in the pack being loaded, and its name in theirs.
func settle_in(repo: DataRepository) -> void:
	kingdom = repo.resolve_realm(kingdom_slot)
	display_name = repo.fill_realms(authored_name)
	family_name = repo.fill_realms(authored_family)
