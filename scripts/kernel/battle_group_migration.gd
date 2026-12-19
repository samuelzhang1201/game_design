class_name BattleGroupMigration
extends RefCounted
## A battle's groups brought to the current build: an older save's group size
## and geometry migrated, and groups placed onto open ground where they
## overlap (spec §6-§8). BattleGroups lays out and moves the groups.

## Explicit boundary migration; the caller publishes this private candidate atomically.
static func migrate_size(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	if not state.day_resolution.is_empty() or not (battle.get("pending_round", {}) as Dictionary).is_empty():
		return {"status": "deferred"}
	for current: Dictionary in state.battles:
		if not bool(current.get("ended", false)) and not bool(current.get("finished", false)) \
				and not (current.get("pending_round", {}) as Dictionary).is_empty():
			return {"status": "deferred"}
	if BattleGroups.saved_size(repo, battle) <= 0:
		return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group_size_version")}
	if int(battle.get("group_size_version", 0)) == 2 and not bool(battle.get("group_size_regroup_pending", false)):
		return {"status": "complete"}
	var size := int(repo.bal("battle_group_size"))
	if size <= 0:
		return {"status": "error", "error": Msg.diag("battle_groups.battle_group_size_positive")}
	if not battle.has("groups"):
		BattleGroups.refresh(repo, state, battle)
		return {"status": "complete"}
	if not battle.groups is Dictionary or not battle.get("group_facing", {}) is Dictionary:
		return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_battle_groups_facing")}
	for side: String in BattleSystem.SIDES:
		for code: String in battle.get(side, []):
			if not battle.groups.get(code) is Array or not BattleGroups.whole(battle.get("group_facing", {}).get(code)):
				return {"status": "error", "error": Msg.diag("battle_groups.missing_saved_groups_facing", {"detail": code})}
			var face := int(battle.group_facing[code])
			if face < 0 or face >= 360:
				return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group_facing", {"detail": code})}
			var rows: Array = battle.groups[code].duplicate(true)
			var total := 0
			var slots := {}
			var entry := Units.record(state, code)
			var next := int(entry.get("group_next_slot", 0))
			for i: int in rows.size():
				if not rows[i] is Dictionary:
					return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group_row", {"detail": code})}
				var row: Dictionary = rows[i]
				if not row.has("slot"): row.slot = i
				for field: String in ["count", "x_m", "y_m"]:
					if not BattleGroups.whole(row.get(field)):
						return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group", {"detail": field + ": " + code})}
				if int(row.count) <= 0 or int(row.count) > int(battle.get("group_size_men", 50)) \
						or row.get("role", "") not in ["front", "reserve"] \
						or not BattleGroups.whole(row.get("slot", i)) or int(row.get("slot", i)) < 0:
					return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group_count_role", {"detail": code})}
				row.slot = int(row.get("slot", i))
				if slots.has(row.slot):
					return {"status": "error", "error": Msg.diag("battle_groups.duplicate_saved_group_slot", {"detail": code})}
				slots[row.slot] = true
				next = maxi(next, int(row.slot) + 1)
				if row.has("path_m"):
					if not row.path_m is Array:
						return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group_path", {"detail": code})}
					for point: Variant in row.path_m:
						if not point is Array or point.size() != 2 or not BattleGroups.whole(point[0]) or not BattleGroups.whole(point[1]):
							return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_group_path_point", {"detail": code})}
				total += int(row.count)
			if total != ArmySystem.fit_count(repo, state, code):
				return {"status": "error", "error": Msg.diag("battle_groups.saved_groups_disagree_fit_personnel", {"detail": code})}
			rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.slot) < int(b.slot))
			var groups: Array = []
			var cursor := 0
			var consumed := 0
			for amount: int in BattleGroups.counts(total, size):
				var kept: Dictionary = rows[cursor].duplicate(true)
				kept.count = amount
				groups.append(kept)
				var left := amount
				while left > 0:
					var take := mini(left, int(rows[cursor].count) - consumed)
					left -= take
					consumed += take
					if consumed == int(rows[cursor].count):
						cursor += 1
						consumed = 0
			battle.groups[code] = groups
			entry.group_next_slot = next
	battle.erase("group_size_regroup_pending")
	battle.group_size_version = 2
	battle.group_size_men = size
	battle.group_size_reason = Msg.diag("battle_groups.regrouped_at_safe_boundary")
	return {"status": "complete"}


## This runs only on MilitaryReorganization's detached safe-boundary candidate.
static func migrate_geometry(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	if not BattleGroups.whole(battle.get("geometry_version", 0)) or int(battle.get("geometry_version", 0)) not in [0, 1]:
		return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_geometry_version")}
	if int(battle.get("geometry_version", 0)) == 1: return {"status": "complete"}
	if not state.day_resolution.is_empty(): return {"status": "deferred"}
	for current: Dictionary in state.battles:
		if not (current.get("pending_round", {}) as Dictionary).is_empty(): return {"status": "deferred"}
	var proposed := battle.duplicate(true)
	var anchors := {}
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			anchors[code] = Units.at_m(repo, state, code)
	var axis := BattleDeployment.deployment_axis(repo, state, proposed)
	if axis == Vector2.ZERO: return {"status": "error", "error": Msg.diag("battle_groups.invalid_saved_deployment_axis")}
	proposed.deployment_axis_deg = WarFront.facing_deg(axis)
	var error: Variant = relayout(repo, state, proposed, anchors, false)
	if not Msg.is_blank(error): return {"status": "error", "error": error}
	var admission := BattleGroups.placement(repo, state, proposed, false)
	if not admission.ok:
		if not bool(admission.get("overlap", false)): return {"status": "error", "error": admission.error}
		error = relayout(repo, state, proposed, anchors)
		if not Msg.is_blank(error): return {"status": "error", "error": error}
	admission = BattleGroups.placement(repo, state, proposed, false)
	if not admission.ok:
		if not bool(admission.get("overlap", false)): return {"status": "error", "error": admission.error}
		anchors = BattleDeployment.deployment(repo, state, proposed)
		if anchors.size() != proposed.att.size() + proposed.def.size():
			return {"status": "error", "error": Msg.diag("battle_groups.no_complete_legacy_geometry_deployment")}
		error = relayout(repo, state, proposed, anchors)
		if not Msg.is_blank(error): return {"status": "error", "error": error}
	admission = BattleGroups.placement(repo, state, proposed)
	if not admission.ok: return {"status": "error", "error": admission.error}
	for code: String in anchors:
		var at: Vector2i = anchors[code]
		var entry := Units.record(state, code)
		entry.x_m = at.x
		entry.y_m = at.y
		if entry.get("order", "") != ArmySystem.ORDER_MARCH:
			entry.dest_x_m = at.x
			entry.dest_y_m = at.y
		var charge: Dictionary = entry.get("charge", {})
		if not charge.is_empty():
			charge.x_m = at.x
			charge.y_m = at.y
			charge.origin_x_m = at.x
			charge.origin_y_m = at.y
			charge.runup_m = 0
			charge.phase = "approach" if charge.get("phase", "approach") == "approach" else "disengage"
			charge.impact_day = -1
	proposed.geometry_version = 1
	proposed.geometry_reason = Msg.diag("battle_groups.legacy_rows_admitted")
	battle.clear()
	battle.merge(proposed)
	return {"status": "complete"}


## Moves every `fresh` row (code -> {slot: true}) of `battle` standing on
## blocked ground to the nearest clear point of its unit's own pitch lattice
## (across and back from its facing) that overlaps no other row of this or any
## other field and stands on the same piece of open ground as its unit's anchor
## (MarchPath.joins: never across a river or scarp to the other side). The
## search reaches `battle_deploy_ground_cells` march-grid cells, as whole
## pitches: blocked ground comes in grid cells, so a reach counted in pitches
## alone would stop inside one cell wider than it. Rows go in unit-code then row
## order, candidates nearest first, then same rank, rear before front, across
## ascending. A clear or admitted row never moves. Returns "" or the reason no
## lawful deployment exists (callers then discard the candidate).
static func onto_ground(repo: DataRepository, state: GameState, battle: Dictionary, fresh: Dictionary) -> Variant:
	var grid := MarchPath.of_pack(repo)
	if grid == null: return ""
	var groups: Dictionary = battle.get("groups", {})
	var codes: Array = groups.keys()
	codes.sort()
	var discs: Array = []   # [row, radius]: every occupied disc a moved row must not overlap
	var radius := {}
	for field: Dictionary in state.battles:
		if int(field.get("id", -1)) == int(battle.get("id", -1)) or not field.get("groups", {}) is Dictionary: continue
		for code: String in field.groups:
			var footprint := BattleGroups.piece(repo, state, code)
			if not footprint.ok: return footprint.error
			for row: Dictionary in field.groups[code]: discs.append([row, int(footprint.radius_m)])
	for code: String in codes:
		var footprint := BattleGroups.piece(repo, state, code)
		if not footprint.ok: return footprint.error
		radius[code] = footprint
		for row: Dictionary in groups[code]: discs.append([row, int(footprint.radius_m)])
	for code: String in codes:
		var pitch := float(radius[code].pitch_m)
		var rings := maxi(1, ceili(float(repo.bal("battle_deploy_ground_cells")) * float(grid.cell_m) / maxf(pitch, 1.0)))
		var offsets := _ring_offsets(rings)
		var face := WarFront.facing_vector(int(battle.get("group_facing", {}).get(code, 0)))
		var across := Vector2(-face.y, face.x) * pitch
		var back := -face * pitch
		var home: Array = battle.get("group_anchor_m", {}).get(code, [])
		var anchor := Vector2i(int(home[0]), int(home[1])) if home.size() == 2 else Units.at_m(repo, state, code)
		for row: Dictionary in groups[code]:
			var at := Vector2i(int(row.x_m), int(row.y_m))
			if not fresh.get(code, {}).has(int(row.slot)) or grid.clear(at, at): continue
			var moved := false
			for offset: Vector2i in offsets:
				var point := at + Vector2i((across * offset.x + back * offset.y).round())
				if not grid.clear(point, point) or not grid.joins(anchor, point) or _crowded(discs, row, point, int(radius[code].radius_m)): continue
				row.x_m = point.x
				row.y_m = point.y
				moved = true
				break
			if not moved:
				return Msg.diag("battle_groups.no_open_ground", {"pitches": rings, "regiment_code": code, "at": str(at)})
	return ""


## The lattice steps (across, back) within `rings` of a row, nearest first,
## then same rank, rear before front, across ascending.
static func _ring_offsets(rings: int) -> Array:
	var offsets: Array = []
	for j: int in range(-rings, rings + 1):
		for i: int in range(-rings, rings + 1):
			if i != 0 or j != 0: offsets.append(Vector2i(i, j))
	offsets.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := a.length_squared()
		var db := b.length_squared()
		if da != db: return da < db
		if absi(a.y) != absi(b.y): return absi(a.y) < absi(b.y)
		if a.y != b.y: return a.y > b.y
		return a.x < b.x)
	return offsets


static func _crowded(discs: Array, own: Dictionary, point: Vector2i, own_radius: int) -> bool:
	for disc: Array in discs:
		if is_same(disc[0], own): continue
		var pair := BattleGroupGeometry.pair([point.x, point.y], own_radius,
			[int(disc[0].x_m), int(disc[0].y_m)], int(disc[1]), 0)
		if not pair.ok or pair.overlap: return true
	return false


## Whether two rows of `battle` itself overlap (the seed's overlap-only retry test).
static func overlapping(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	var discs: Array = []
	for code: String in battle.get("groups", {}):
		var footprint := BattleGroups.piece(repo, state, code)
		if not footprint.ok: return false
		for row: Dictionary in battle.groups[code]: discs.append([row, int(footprint.radius_m)])
	for disc: Array in discs:
		if _crowded(discs, disc[0], Vector2i(int(disc[0].x_m), int(disc[0].y_m)), int(disc[1])): return true
	return false


static func relayout(repo: DataRepository, state: GameState, battle: Dictionary, anchors: Dictionary, rebuild := true) -> Variant:
	if not battle.get("groups", {}) is Dictionary or not battle.get("group_facing", {}) is Dictionary:
		return Msg.diag("battle_groups.invalid_saved_geometry_groups_facings")
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			var footprint := BattleGroups.piece(repo, state, code)
			if not footprint.ok: return footprint.error
			var saved: Variant = battle.get("groups", {}).get(code, [])
			if not saved is Array: return Msg.diag("battle_groups.invalid_geometry_row_array", {"detail": code})
			var rows: Array = saved
			var face: Variant = battle.get("group_facing", {}).get(code)
			if not BattleGroups.whole(face) or int(face) < 0 or int(face) >= 360: return Msg.diag("battle_groups.invalid_geometry_facing", {"detail": code})
			var positions := BattleGroups.layout(repo, rows.size(), anchors[code], int(face), int(footprint.pitch_m))
			var total := 0
			var slots := {}
			for i: int in rows.size():
				if not rows[i] is Dictionary: return Msg.diag("battle_groups.invalid_geometry_row", {"detail": code})
				var row: Dictionary = rows[i]
				if not row.has("slot"): row.slot = i
				for field: String in ["count", "slot", "x_m", "y_m"]:
					if not BattleGroups.whole(row.get(field)): return Msg.diag("battle_groups.invalid_geometry_row_2", {"detail": field + ": " + code})
				if int(row.count) <= 0 or int(row.count) > BattleGroups.saved_size(repo, battle) or int(row.slot) < 0 or slots.has(int(row.slot)) \
						or row.get("role", "") not in ["front", "reserve"]:
					return Msg.diag("battle_groups.invalid_geometry_count_repeated_slot", {"detail": code})
				slots[int(row.slot)] = true
				total += int(row.count)
				if not rebuild: positions[i] = Vector2i(int(row.x_m), int(row.y_m))
				var delta := positions[i] - Vector2i(int(row.x_m), int(row.y_m))
				if row.has("path_m"):
					if not row.path_m is Array: return Msg.diag("battle_groups.invalid_geometry_row_path", {"detail": code})
					for point: Variant in row.path_m:
						if not point is Array or point.size() != 2 or not BattleGroups.whole(point[0]) or not BattleGroups.whole(point[1]): return Msg.diag("battle_groups.invalid_geometry_row_path", {"detail": code})
						point[0] = int(point[0]) + delta.x
						point[1] = int(point[1]) + delta.y
				row.x_m = positions[i].x
				row.y_m = positions[i].y
			if total != ArmySystem.fit_count(repo, state, code): return Msg.diag("battle_groups.geometry_rows_disagree_fit_personnel", {"detail": code})
			battle.get_or_add("group_anchor_m", {})[code] = [anchors[code].x, anchors[code].y]
	return ""
