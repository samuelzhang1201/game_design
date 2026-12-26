class_name WorldFigures
extends RefCounted
## What the world ledger's fields stand at now (WorldField says how a path reads). Read only; WorldLedger
## moves them.



## The field's current value: an alias reads its truth (scaled), an override
## wins over the pack, the pack row's column is parsed by type. null when the
## path has no schema row or no value behind it.
static func value_of(data: DataRepository, state: GameState, path: String) -> Variant:
	var resolved := WorldField.resolve(data, path)
	var row := WorldField.schema_for(data, resolved)
	if row == null:
		return null
	var population_parts := resolved.split(WorldField.SEP)
	if population_parts.size() == 4 and population_parts[0] == "economy" \
			and population_parts[1] == "kingdoms" and population_parts[3] in ["rural_population", "urban_population"]:
		var total := 0
		for province: String in MapOwnership.provinces_of(data, state, population_parts[2]):
			total += int(value_of(data, state, "economy.provinces.%s.%s" % [province, population_parts[3]]))
		return total
	var alias := row.alias_to
	if alias != "":
		var truth: Variant = value_of(data, state, alias)
		if truth == null:
			return null
		var key := row.alias_scale_key
		return float(truth) / data.bal(key) if key != "" else truth
	var population := resolved.split(WorldField.SEP)
	if population.size() == 4 and population[0] == "economy" and population[1] == "kingdoms" and population[3] in WorldField.PEOPLE:
		if not data.kingdoms.has(population[2]):
			return null
		var total := 0
		var provinces := MapOwnership.provinces_of(data, state, population[2])
		provinces.sort()
		for province: String in provinces:
			total += int(value_of(data, state, WorldField.people_path(province, population[3])))
		return total
	if state != null and state.world.has(resolved):
		return state.world[resolved]
	return __base_value(data, state, resolved, row)


## The same as a whole number; 0 for a path with no value.
static func whole(repo: DataRepository, state: GameState, path: String) -> int:
	var v: Variant = value_of(repo, state, path)
	return int(roundf(float(v))) if v != null else 0


static func __base_value(data: DataRepository, state: GameState, resolved: String,
		row: WorldField) -> Variant:
	var p := resolved.split(WorldField.SEP)
	match p[0]:
		"metrics":
			if state == null or not state.metrics.has(p[1]):
				return null
			return state.metrics[p[1]]
		"opinion":
			if state == null or not state.characters.has(p[1]):
				return null
			return (state.characters[p[1]] as Character).opinion
		"attribute":
			if state == null or p.size() < 3 or not state.characters.has(p[1]):
				return null
			var attrs: Dictionary = (state.characters[p[1]] as Character).attributes
			return attrs.get(p[2]) if attrs.has(p[2]) else null
	if p.size() != 4:
		return null
	var given: Variant = __in_pack(data, p[0], p[1], p[2], p[3])
	if given == null:
		return null
	match row.type:
		"int":
			return int(float(given))
		"enum":
			return String(given)
	return float(given)


## What the loaded pack gives for one field of one place or row, null for nothing.
static func __in_pack(data: DataRepository, domain: String, area: String, code: String, field: String) -> Variant:
	var place: PackPlace
	match area:
		"kingdoms":
			place = data.kingdoms.get(code)
		"provinces":
			place = data.provinces.get(code)
		"burgs":
			place = data.burgs.get(code)
		"religions":
			return data.religions[code].figure(field) if data.religions.has(code) else null
		"diplomacy":
			return data.pack_stances.get(code)
	return place.figure(field) if place != null else null
