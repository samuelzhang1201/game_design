extends RefCounted
## The names a screen shows as they are in any language (I18N.md §4): the map pack's, the houses'
## and the people's (without their titles). A reader of player text takes them out before it looks for English.


## Every name that reads the same in every language, longest first, lower case.
static func of(repo: DataRepository, state: GameState) -> Array:
	var out := {}
	for places: Dictionary in [repo.kingdoms, repo.provinces, repo.burgs]:
		for place: PackPlace in places.values():
			out[place.label.to_lower()] = true
	for manor: ManorPlace in repo.manors.values():
		out[manor.label.to_lower()] = true
	for rows: Dictionary in [repo.rivers, repo.routes]:
		for row: Dictionary in rows.values():
			out[String(row.get("label", "")).to_lower()] = true
	for marker: MapMarker in repo.markers.values():
		out[marker.label.to_lower()] = true
	for culture: Culture in repo.cultures.values():
		out[culture.label.to_lower()] = true
	for religion: Religion in repo.religions.values():
		out[religion.label.to_lower()] = true
	for unit: Unit in state.army_roster.values():
		out[unit.label.to_lower()] = true
	for family: String in repo.house_bindings.values():
		out[family.to_lower()] = true
	# a person's name stays in Latin letters, a title in it does not: the parts the
	# Chinese table leaves as they are
	var zh: Translation = load("res://locale/zh.po")
	var latin := RegEx.create_from_string("[A-Za-z][A-Za-z' \\-]*[A-Za-z]")
	var lines: Array = []   # the Chinese lines whose Latin parts are names
	for id: String in state.characters:
		var person := repo.authored_person(id)
		if person != null:
			lines.append(person.words_key + ".display_name")
		out[(state.characters[id] as Character).family_name.to_lower()] = true
	# a hazard zone's label is a name and what it is: only the name stays
	for zone: HazardZone in repo.zones.values():
		lines.append(zone.words_key + ".label")
	for line: String in lines:
		var said := String(zh.get_message(StringName(line)))
		for run: RegExMatch in latin.search_all(RegEx.create_from_string("\\{\\w+\\}").sub(said, "", true)):
			out[run.get_string().to_lower()] = true
	out.erase("")
	var names := out.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	return names
