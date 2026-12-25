extends RefCounted
## The names a screen shows as they are in any language (I18N.md §4): the map pack's, the houses'
## and the people's (without their titles). A reader of player text takes them out before it looks for English.


## Every name that reads the same in every language, longest first, lower case.
static func of(repo: DataRepository, state: GameState) -> Array:
	var out := {}
	for places: Dictionary in [repo.kingdoms, repo.provinces, repo.burgs]:
		for place: PackPlace in places.values():
			out[place.label.to_lower()] = true
	for rows: Dictionary in [repo.manors, repo.rivers, repo.routes, repo.markers,
			repo.world_table("society", "cultures"), repo.world_table("society", "religions"), repo.world_table("society", "zones")]:
		for row: Dictionary in rows.values():
			out[String(row.get("label", "")).to_lower()] = true
	for unit: Unit in state.army_roster.values():
		out[unit.label.to_lower()] = true
	for family: String in repo.house_bindings.values():
		out[family.to_lower()] = true
	# a person's name stays in Latin letters, a title in it does not: the parts the
	# Chinese table leaves as they are
	var zh: Translation = load("res://locale/zh.po")
	var latin := RegEx.create_from_string("[A-Za-z][A-Za-z' \\-]*[A-Za-z]")
	for id: String in state.characters:
		var c: Character = state.characters[id]
		var person := repo.authored_person(id)
		var key := person.words_key if person != null else ""
		var said := String(zh.get_message(StringName(key + ".display_name")))
		for run: RegExMatch in latin.search_all(RegEx.create_from_string("\\{\\w+\\}").sub(said, "", true)):
			out[run.get_string().to_lower()] = true
		out[c.family_name.to_lower()] = true
	out.erase("")
	var names := out.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	return names
