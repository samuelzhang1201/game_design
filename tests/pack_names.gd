extends RefCounted
## The names a screen shows as they are in any language (I18N.md §4): the map pack's, the houses'
## and the people's. A reader of player text takes them out before it looks for English.


## Every name that reads the same in every language, longest first, lower case.
static func of(repo: DataRepository, state: GameState) -> Array:
	var out := {}
	for rows: Dictionary in [repo.kingdoms, repo.provinces, repo.burgs, repo.manors, repo.rivers, repo.routes, repo.markers,
			repo.world_table("society", "cultures"), repo.world_table("society", "religions"), repo.world_table("society", "zones")]:
		for row: Dictionary in rows.values():
			out[String(row.get("label", "")).to_lower()] = true
	for unit: Unit in state.army_roster.values():
		out[unit.label.to_lower()] = true
	for family: String in repo.house_bindings.values():
		out[family.to_lower()] = true
	for c: Character in state.characters.values():
		out[c.display_name.to_lower()] = true
		out[c.family_name.to_lower()] = true
	out.erase("")
	var names := out.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	return names
