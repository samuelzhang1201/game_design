class_name CharacterFactory
extends RefCounted

const ATTRS := ["ambition","loyalty","integrity","boldness","piety","compassion","vanity","temper"]
const SKILLS := ["sk_admin","sk_martial","sk_intrigue","sk_diplomacy","sk_steward"]
const AXES := ["centralism","militarism","orthodoxy","tax_incidence","expansionism"]
## Role-level 0-100 metrics (data/council/roles.csv columns). Live in `attributes` beside the personality axes so they
## serialize and clamp identically.
const ROLE_METRICS := ["health","wealth","prestige","influence"]

static func build_founding(data: DataRepository) -> Dictionary:
	var out := {}
	for person in data.founding:
		out[person.id] = build(person, data)
	return out

## Founding council plus every extended role (data/council/roles.csv): player family,
## relatives, officers, nobles, enemies, foreign courts, celebrities.
static func build_roster(data: DataRepository) -> Dictionary:
	var out := build_founding(data)
	for person in data.roles:
		out[person.id] = build(person, data)
	return out

static func build(person: AuthoredPerson, data: DataRepository) -> Character:
	var c := Character.new()
	c.id = person.id
	c.display_name = person.display_name
	c.seat = person.seat
	c.category = person.category
	c.family_name = person.family_name
	c.kingdom = person.kingdom
	c.opinion = person.opinion
	c.attributes.merge(person.attributes, true)
	c.skills.merge(person.skills, true)
	c.ideology.merge(person.ideology, true)
	c.traits.assign(person.traits)
	for code in person.traits:
		assert(data.traits.has(code), "unknown trait: " + code)
		var had := data.traits[code]
		for a in had.attributes:
			c.attributes[a] = clampi(c.attributes[a] + had.attributes[a], 0, 100)
		for sk in had.skills:
			c.skills[sk] = clampi(c.skills[sk] + had.skills[sk], 0, 20)
	return c
