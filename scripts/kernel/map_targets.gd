class_name MapTargets
extends RefCounted
## What the map knows of a target (MapTarget) now: where it stands, its name, the province it lies in
## and the kingdom that holds it. Read only.

## `target` where the map has it now: a manor at its cell's centre (its code
## with it), a province at its centre, a burg at its point, a regiment at the
## place it has reached. One the pack does not know stays MapTarget.NOWHERE.
static func on_map(repo: DataRepository, target: MapTarget, state: GameState = null) -> MapTarget:
	match target.kind:
		MapTarget.Kind.MANOR:
			target.code = MapManors.code_of(repo, target.cell)
			if repo.cells.has(target.cell):
				target.placed(MapTerrain.cell_center(repo, repo.cells[target.cell]))
		MapTarget.Kind.PROVINCE:
			if repo.provinces.has(target.code):
				target.placed(repo.provinces[target.code].at)
		MapTarget.Kind.BURG:
			if repo.burgs.has(target.code):
				target.placed(repo.burgs[target.code].at)
		MapTarget.Kind.REGIMENT:
			target.placed(ArmyRoute.position_of(repo, state, Units.row(repo, target.code, state)))
	return target


## Its name: a data label, or a message (a sighted host's name) the reader
## words; "" for a kind the map gives no name.
static func label(repo: DataRepository, target: MapTarget, state: GameState = null) -> Variant:
	match target.kind:
		MapTarget.Kind.BURG:
			return repo.burgs[target.code].label if repo.burgs.has(target.code) else ""
		MapTarget.Kind.REGIMENT:
			if target.code.begins_with(Sighting.GHOST_CODE) and state != null:
				var g: Sighting = state.sightings.get(target.code.trim_prefix(Sighting.GHOST_CODE))
				return "" if g == null else Sight.label_of(repo, state, g)
			return Units.label_of(repo, target.code, state)
		MapTarget.Kind.MANOR:
			return MapManors.label_of(repo, target.cell)
		MapTarget.Kind.LANDMARK:
			# its name; the hover adds its lines (MapObjects.landmark_lines)
			return String(Elevation.landmark_at(repo, target.cell).get("name", ""))
	return ""


## The province it lies in NOW, "" for none (the sea, the wildlands, a flow).
static func province_in(repo: DataRepository, target: MapTarget, state: GameState) -> String:
	match target.kind:
		MapTarget.Kind.PROVINCE:
			return target.code
		MapTarget.Kind.MANOR, MapTarget.Kind.LANDMARK:
			return MapManors.province_of(repo, target.cell, state)
		MapTarget.Kind.BURG:
			return repo.province_of_burg(target.code)
	var ground := MapEconomy.cell_at(repo, Vector2(target.at)) if target.at != MapTarget.NOWHERE else -1
	return MapManors.province_of(repo, ground, state) if ground >= 0 else ""


## The kingdom that holds it NOW, or whose unit it is; "" for none.
static func realm_in(repo: DataRepository, target: MapTarget, state: GameState) -> String:
	var realm := ""
	match target.kind:
		MapTarget.Kind.KING:
			return repo.resolve_realm("player_realm")
		MapTarget.Kind.REGIMENT, MapTarget.Kind.STACK:
			realm = Units.realm_of(repo, target.code, state)
		MapTarget.Kind.BURG, MapTarget.Kind.PROVINCE, MapTarget.Kind.MANOR, MapTarget.Kind.LANDMARK:
			var prov := province_in(repo, target, state)
			realm = MapOwnership.owner_of(repo, state, prov) if prov != "" else ""
	return realm if repo.kingdoms.has(realm) else ""
