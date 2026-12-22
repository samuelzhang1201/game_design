class_name BattleGroups
extends RefCounted
## A battle unit's fit personnel as representative groups of at most
## `battle_group_size`, each with a saved whole-metre position laid out by the
## unit's formation around its anchor.


## Group sizes for `n` people: full groups, the last one the remainder.
static func counts(n: int, size: int) -> Array[int]:
	var out: Array[int] = []
	var left := maxi(0, n)
	while left > 0:
		out.append(mini(size, left))
		left -= size
	return out


## A saved version fixes its people-per-group contract; metadata cannot override it.
static func saved_size(repo: DataRepository, battle: Dictionary) -> int:
	var version: Variant = battle.get("group_size_version", 1)
	if not whole(version) or int(version) not in [1, 2]: return -1
	var expected := 50 if int(version) == 1 else int(repo.bal("battle_group_size"))
	var size: Variant = battle.get("group_size_men", expected)
	if expected <= 0 or not whole(size) or int(size) != expected: return -1
	return expected


## Whole-metre positions of `count` groups around `anchor`, always the one
## fixed block of `BattleFormation.slots` (a
## unit has no internal tactical shape). Slot x runs across
## the front, slot y away from the enemy; facing is a WarFront angle (0 = +x,
## y down, degrees), so across = the facing turned +90 degrees and back = -facing.
## Each position is rounded to whole metres once.
static func layout(repo: DataRepository, count: int, anchor: Vector2i,
		facing_deg: int, pitch_m := 0) -> Array[Vector2i]:
	var face := WarFront.facing_vector(facing_deg)
	var across := Vector2(-face.y, face.x) * (float(pitch_m) if pitch_m > 0 else float(repo.bal("battle_group_spacing_m")))
	var back := -face * (float(pitch_m) if pitch_m > 0 else float(repo.bal("battle_group_depth_m")))
	var out: Array[Vector2i] = []
	for slot: Vector2 in BattleFormation.slots(count):
		out.append(anchor + Vector2i((across * slot.x + back * slot.y).round()))
	return out


## Reconciles fit counts without moving surviving physical rows. Legacy rows
## acquire identities once; only a unit without rows seeds its formation.
## `why.reason`, when given, names why a refusal admitted nothing.
static func refresh(repo: DataRepository, state: GameState, battle: Dictionary, why: Dictionary = {}) -> bool:
	why.reason = Msg.diag("battle_groups.rows_not_admitted")
	if not (battle.get("pending_round", {}) as Dictionary).is_empty():
		return false
	var size := saved_size(repo, battle) if battle.has("groups") else int(repo.bal("battle_group_size"))
	if not battle.has("groups") and not state.day_resolution.is_empty():
		for current: Dictionary in state.battles:
			if current.has("groups") and not bool(current.get("ended", false)) and not bool(current.get("finished", false)) \
					and saved_size(repo, current) == 50:
				size = 50
	if size <= 0: return false
	var initial_axis := BattleDeployment.deployment_axis(repo, state, battle)
	if initial_axis == Vector2.ZERO: return false
	var groups := {}
	var facing := {}
	var snapshots := {}
	var anchors := {}
	var next_slots := {}
	var fresh := {}   # code -> {slot: true}: rows this call creates, the only ones the ground shift may move
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			anchors[code] = Units.at_m(repo, state, code)
	for side: String in BattleSystem.SIDES:
		var other: Array = battle["def" if side == "att" else "att"]
		var mean := Vector2i.ZERO
		for foe: String in other:
			mean += anchors[foe]
		var codes: Array = (battle[side] as Array).duplicate()
		codes.sort()
		for code: String in codes:
			var anchor: Vector2i = anchors[code]
			var face := 0
			if not other.is_empty():
				@warning_ignore("integer_division")
				face = WarFront.facing_deg(Vector2(mean / other.size() - anchor))
			face = int(Units.record(state, code).get("facing_deg", battle.get("group_facing", {}).get(code, face)))
			var task := BattleTaskSystem.current(state, code)
			var known: Dictionary = task.get("flank", {}).get("known", {})
			if task.get("status", "") == "received" and task.get("request", {}).get("task", "") == "flank" \
					and BattleSystem.canonical(state, int(task["request"]["battle_id"])) == int(battle.get("id", -1)) and not known.is_empty():
				face = WarFront.facing_deg(Vector2(Vector2i(int(known["x_m"]), int(known["y_m"])) - anchor))
			var footprint := piece(repo, state, code)
			if not footprint.ok: return false
			var old: Array = battle.get("groups", {}).get(code, []).duplicate(true)
			var left := ArmySystem.fit_count(repo, state, code)
			var sizes: Array[int] = []
			# Partial migration rows keep their people; only losses trim the tail.
			for row: Dictionary in old:
				if left <= 0: break
				var kept := mini(left, int(row["count"]))
				sizes.append(kept)
				left -= kept
			if left > 0 and not sizes.is_empty():
				var added := mini(left, maxi(0, size - sizes[-1]))
				sizes[-1] += added
				left -= added
			sizes.append_array(counts(left, size))
			var at := layout(repo, sizes.size(), anchor, face, int(footprint.pitch_m))
			var slots := BattleFormation.slots(sizes.size())
			var front := 0.0
			for slot: Vector2 in slots:
				front = minf(front, slot.y)
			var entry := Units.record(state, code)
			var next := int(entry.get("group_next_slot", 0))
			for row: Dictionary in old:
				next = maxi(next, int(row.get("slot", -1)) + 1)
			var rows: Array = []
			var back := -WarFront.facing_vector(face)
			var rear := 0.0
			for row: Dictionary in old:
				rear = maxf(rear, Vector2(Vector2i(int(row["x_m"]), int(row["y_m"])) - anchor).dot(back))
			for i: int in sizes.size():
				var row: Dictionary
				if i < old.size():
					row = old[i]
				else:
					var point: Vector2i = at[i]
					if not old.is_empty():
						rear += float(footprint.pitch_m)
						point = anchor + Vector2i((back * rear).round())
					row = {"role": "reserve" if not old.is_empty() else (
						"front" if is_equal_approx(slots[i].y, front) else "reserve"),
						"x_m": point.x, "y_m": point.y}
				if not row.has("slot"):
					row["slot"] = next
					next += 1
				row["count"] = sizes[i]
				if i >= old.size(): fresh.get_or_add(code, {})[int(row.slot)] = true
				rows.append(row)
			next_slots[code] = next
			groups[code] = rows
			facing[code] = face
			snapshots[code] = battle.get("group_anchor_m", {}).get(code, [anchor.x, anchor.y])
	var seeded_anchors := {}
	if not battle.has("groups") or int(battle.get("geometry_version", 0)) == 1:
		var proposed := battle.duplicate()   # its rows, facings and anchors are this call's own
		proposed.groups = groups
		proposed.group_facing = facing
		proposed.group_anchor_m = snapshots
		if not battle.has("groups"):
			proposed.group_size_version = 2 if size == int(repo.bal("battle_group_size")) else 1
			proposed.group_size_men = size
		var ground: Variant = BattleGroupMigration.onto_ground(repo, state, proposed, fresh)
		# a ground failure among overlapping seed rows still earns the complete deployment
		var admission := placement(repo, state, proposed, false) if Msg.is_blank(ground) \
			else {"ok": false, "overlap": BattleGroupMigration.overlapping(repo, state, proposed), "error": ground}
		if not admission.ok:
			why.reason = admission.error
			if not bool(admission.get("overlap", false)): return false
			seeded_anchors = BattleDeployment.deployment(repo, state, proposed)
			if seeded_anchors.size() != anchors.size(): return false
			if battle.has("groups"):
				# A joiner (no saved rows) takes its own deployment target — its side's
				# line end once places are saved; every unit already on the field holds.
				for code: String in seeded_anchors.keys():
					if battle.groups.has(code): seeded_anchors.erase(code)
				if seeded_anchors.is_empty(): return false
				for code: String in seeded_anchors:
					var shift: Vector2i = seeded_anchors[code] - anchors[code]
					for row: Dictionary in proposed.groups[code]:
						row.x_m = int(row.x_m) + shift.x
						row.y_m = int(row.y_m) + shift.y
					proposed.group_anchor_m[code] = [seeded_anchors[code].x, seeded_anchors[code].y]
			elif not Msg.is_blank(BattleGroupMigration.relayout(repo, state, proposed, seeded_anchors)): return false
			ground = BattleGroupMigration.onto_ground(repo, state, proposed, fresh)
			if not Msg.is_blank(ground):
				why.reason = ground
				return false
			if not placement(repo, state, proposed, false).ok: return false
			groups = proposed.groups
			snapshots = proposed.group_anchor_m
		if not placement(repo, state, proposed).ok: return false
		battle.geometry_version = 1
	for code: String in seeded_anchors:
		var at: Vector2i = seeded_anchors[code]
		var entry := Units.record(state, code)
		entry.x_m = at.x
		entry.y_m = at.y
	for code: String in next_slots:
		Units.record(state, code)["group_next_slot"] = next_slots[code]
	if not battle.has("groups"):
		battle["group_size_version"] = 2 if size == int(repo.bal("battle_group_size")) else 1
		battle["group_size_men"] = size
	battle["groups"] = groups
	battle["group_facing"] = facing
	battle["group_anchor_m"] = snapshots
	if int(battle.get("geometry_version", 0)) == 1 and not battle.has("deployment_axis_deg"):
		battle.deployment_axis_deg = WarFront.facing_deg(initial_axis)
	return true

static func whole(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == float(int(value))


static func piece(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var result := BattleGroupGeometry.footprint(repo, Units.row(repo, code, state))
	if not result.ok: return {"ok": false, "error": result.reason}
	return result


static func in_reach(repo: DataRepository, state: GameState, code: String, row: Dictionary,
		foe: String, other: Dictionary, reach: int) -> bool:
	return rows_in_reach(repo, row, radius(repo, state, code), other, radius(repo, state, foe), reach)


## A unit's piece radius in metres, -1 when it has no valid footprint. A loop over rows
## reads it once and asks rows_in_reach.
static func radius(repo: DataRepository, state: GameState, code: String) -> int:
	return int(piece(repo, state, code).get("radius_m", -1))


## `in_reach` for two rows whose units' radii are known; never for a radius of -1.
static func rows_in_reach(repo: DataRepository, row: Dictionary, own_radius: int,
		other: Dictionary, other_radius: int, reach: int) -> bool:
	if own_radius < 0 or other_radius < 0: return false
	var ax: Variant = row.x_m
	var ay: Variant = row.y_m
	var bx: Variant = other.x_m
	var by: Variant = other.y_m
	if ax is int and ay is int and bx is int and by is int and reach >= 0 \
			and absi(ax) < PLAIN_M and absi(ay) < PLAIN_M and absi(bx) < PLAIN_M and absi(by) < PLAIN_M \
			and own_radius < PLAIN_M and other_radius < PLAIN_M and reach < PLAIN_M:
		var dx: int = bx - ax
		var dy: int = by - ay
		var limit := own_radius + other_radius + reach
		if absi(dx) > limit or absi(dy) > limit or dx * dx + dy * dy > limit * limit: return false
	else:
		var pair := BattleGroupGeometry.pair([ax, ay], own_radius, [bx, by], other_radius, reach)
		if not pair.ok or not pair.in_reach: return false
	var grid := MarchPath.of_pack(repo)
	return grid == null or grid.clear(Vector2i(int(row.x_m), int(row.y_m)), Vector2i(int(other.x_m), int(other.y_m)))


## Under it a coordinate or a radius is "plain": two such rows' squared distance and squared
## reach stay inside 64 bits, so `placement` and `rows_in_reach` test them without BattleGroupGeometry.pair's
## checked arithmetic (the same answer; the checked path remains for anything larger).
const PLAIN_M := 1 << 30


## Validate the complete proposed rows before publishing any slot or anchor.
static func placement(repo: DataRepository, state: GameState, battle: Dictionary, include_other_fields := true) -> Dictionary:
	# The battle's own rows, by column: every later row is tested against these alone (a row of
	# another field never against another field's). `plain`: whole numbers under PLAIN_M, whose
	# squares cannot overflow, so the overlap is BattleGroupGeometry.pair's test done in place.
	var xs := PackedInt64Array()
	var ys := PackedInt64Array()
	var rs := PackedInt64Array()
	var plains := PackedByteArray()
	var points: Array = []
	var owners: Array = []
	var low := Vector2i(PLAIN_M, PLAIN_M)     # the plain own rows' discs' bounds: a row of another
	var high := Vector2i(-PLAIN_M, -PLAIN_M)  # field outside them overlaps none of those rows
	var all_plain := true
	var overlap_error := {}
	var grid := MarchPath.of_pack(repo)
	var fields: Array = [battle]
	if include_other_fields:
		for other: Dictionary in state.battles:
			if int(other.get("id", -1)) != int(battle.get("id", -1)):
				fields.append(other)
	for field: Dictionary in fields:
		if not field.get("groups", {}) is Dictionary: return {"ok": false, "error": Msg.diag("battle_groups.invalid_occupied_group_dictionary")}
		var own := is_same(field, battle)
		var codes: Array = field.get("groups", {}).keys()
		codes.sort()
		for code: String in codes:
			var footprint := piece(repo, state, code)
			if not footprint.ok: return footprint
			if not field.groups[code] is Array: return {"ok": false, "error": Msg.diag("battle_groups.invalid_occupied_row_array", {"detail": code})}
			for value: Variant in field.groups[code]:
				if not value is Dictionary: return {"ok": false, "error": Msg.diag("battle_groups.invalid_occupied_row", {"detail": code})}
				var row: Dictionary = value
				var radius := int(footprint.radius_m)
				var plain := radius < PLAIN_M and whole(row.get("x_m")) and whole(row.get("y_m")) \
					and absi(int(row.x_m)) < PLAIN_M and absi(int(row.y_m)) < PLAIN_M
				if not plain:   # a plain row is a valid envelope: whole, and no sum can overflow
					var bounds := BattleGroupGeometry.envelope([row], radius)
					if not bounds.ok: return {"ok": false, "error": bounds.reason}
				if not whole(row.get("count")) or int(row.count) <= 0:
					return {"ok": false, "error": Msg.diag("battle_groups.invalid_occupied_row_count", {"detail": code})}
				var point := [row.get("x_m"), row.get("y_m")]
				var at := Vector2i(int(point[0]), int(point[1]))
				if own and grid != null and not grid.clear(at, at):
					return {"ok": false, "error": Msg.diag("battle_groups.occupied_battle_row_blocked_ground", {"detail": code + " " + str(at)})}
				if own or not plain or not all_plain or (at.x + radius > low.x and at.x - radius < high.x
						and at.y + radius > low.y and at.y - radius < high.y):
					for i: int in xs.size():
						var overlap: bool
						if plain and plains[i] == 1:
							var dx := at.x - xs[i]
							var dy := at.y - ys[i]
							var reach := radius + rs[i]
							overlap = dx * dx + dy * dy < reach * reach
						else:
							var pair := BattleGroupGeometry.pair(point, radius, points[i], rs[i], 0)
							if not pair.ok: return {"ok": false, "error": pair.reason}
							overlap = pair.overlap
						if overlap and overlap_error.is_empty():
							overlap_error = {"ok": false, "overlap": true, "error": Msg.diag("battle_groups.occupied_battle_discs_overlap", {"detail": code + " / " + String(owners[i])})}
				if own:
					xs.append(at.x)
					ys.append(at.y)
					rs.append(radius)
					plains.append(1 if plain else 0)
					points.append(point)
					owners.append(code)
					all_plain = all_plain and plain
					if plain:
						low = Vector2i(mini(low.x, at.x - radius), mini(low.y, at.y - radius))
						high = Vector2i(maxi(high.x, at.x + radius), maxi(high.y, at.y + radius))
	# A layout retry is safe only after every proposed row has passed ground/schema checks.
	return {"ok": true} if overlap_error.is_empty() else overlap_error


## A pure precommit check, also used for every leg of legacy/saved marches.
static func motion(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		from: Vector2i, movement: Vector2i, budget: int) -> bool:
	if not (battle.get("pending_round", {}) as Dictionary).is_empty(): return false
	var footprint := piece(repo, state, code)
	if not footprint.ok: return false
	var rows: Array = battle.get("groups", {}).get(code, []).duplicate(true)
	if rows.is_empty(): return true
	var snapshot: Array = battle.get("group_anchor_m", {}).get(code, [from.x, from.y])
	var shift := from - Vector2i(int(snapshot[0]), int(snapshot[1]))
	# The rows' sweep (every row's start and end), grown by the piece radius: a plain row (PLAIN_M)
	# whose disc lies wholly outside it cannot be struck, since rigid_step blocks only strictly
	# inside the two radii, and is left out of the blockers. Anything not plain is handed over.
	var radius := int(footprint.radius_m)
	var plain := radius < PLAIN_M and absi(movement.x) < PLAIN_M and absi(movement.y) < PLAIN_M
	var low_x := PLAIN_M * 4
	var low_y := PLAIN_M * 4
	var high_x := -PLAIN_M * 4
	var high_y := -PLAIN_M * 4
	for row: Dictionary in rows:
		row.x_m = int(row.x_m) + shift.x
		row.y_m = int(row.y_m) + shift.y
		plain = plain and absi(int(row.x_m)) < PLAIN_M and absi(int(row.y_m)) < PLAIN_M
		low_x = mini(low_x, int(row.x_m) + mini(movement.x, 0) - radius)
		low_y = mini(low_y, int(row.y_m) + mini(movement.y, 0) - radius)
		high_x = maxi(high_x, int(row.x_m) + maxi(movement.x, 0) + radius)
		high_y = maxi(high_y, int(row.y_m) + maxi(movement.y, 0) + radius)
	var blockers: Array = []
	var fields: Array = [battle]
	for other: Dictionary in state.battles:
		if int(other.get("id", -1)) != int(battle.get("id", -1)): fields.append(other)
	for field: Dictionary in fields:
		for other_code: String in field.get("groups", {}):
			if other_code == code: continue
			var other_piece := piece(repo, state, other_code)
			if not other_piece.ok: return false
			var reach := int(other_piece.radius_m)
			for row: Dictionary in field.groups[other_code]:
				if plain and reach < PLAIN_M and whole(row.get("x_m")) and whole(row.get("y_m")):
					var x := int(row.x_m)
					var y := int(row.y_m)
					if absi(x) < PLAIN_M and absi(y) < PLAIN_M and (x + reach <= low_x or x - reach >= high_x
							or y + reach <= low_y or y - reach >= high_y):
						continue
				blockers.append({"x_m": row.x_m, "y_m": row.y_m, "radius_m": other_piece.radius_m})
	var check := BattleGroupGeometry.rigid_step(rows, int(footprint.radius_m),
		[movement.x, movement.y], budget, blockers)
	if not check.ok or not check.allowed: return false
	var grid := MarchPath.of_pack(repo)
	for row: Dictionary in rows:
		var start := Vector2i(int(row.x_m), int(row.y_m))
		if grid != null and not grid.clear(start, start + movement, [grid.cell_of(start)]): return false
	return true


## Commit an already validated rigid step; movement has one anchor writer.
static func translate(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		movement: Vector2i, budget := -1) -> bool:
	var from := Units.at_m(repo, state, code)
	if not motion(repo, state, battle, code, from, movement,
			budget if budget >= 0 else ceili(Vector2(movement).length())): return false
	var entry := Units.record(state, code)
	var at := Units.at_m(repo, state, code) + movement
	battle.get_or_add("group_anchor_m", {})[code] = [from.x, from.y]
	entry["x_m"] = at.x
	entry["y_m"] = at.y
	return follow_anchor(repo, state, battle, code)


## Whether rows of `code`, standing at `points`, have room there: over no other unit's row in
## any battle, each on clear ground that the ground at `from` joins.
static func room(repo: DataRepository, state: GameState, code: String, points: Array[Vector2i], from: Vector2i) -> bool:
	var radius := int(piece(repo, state, code)["radius_m"])
	var grid := MarchPath.of_pack(repo)
	for field: Dictionary in state.battles:
		for other: String in field.get("groups", {}):
			if other == code:
				continue
			var apart := radius + int(piece(repo, state, other)["radius_m"])
			for taken: Dictionary in field["groups"][other]:
				var at := Vector2i(int(taken["x_m"]), int(taken["y_m"]))
				if points.any(func(point: Vector2i) -> bool: return MarchClearance.dist2(point, at) < apart * apart):
					return false
	return grid == null or points.all(func(point: Vector2i) -> bool: return grid.clear(point, point) and grid.joins(from, point))


## Move a unit and its rows by `movement` to ground it has marched to round the others, not
## through them: only where it ends is checked (`room`). Whether it moved; a refusal changes nothing.
static func transfer(repo: DataRepository, state: GameState, battle: Dictionary, code: String, movement: Vector2i) -> bool:
	var from := Units.at_m(repo, state, code)
	var points: Array[Vector2i] = []
	for row: Dictionary in battle["groups"][code]:
		points.append(Vector2i(int(row["x_m"]), int(row["y_m"])) + movement)
	if not room(repo, state, code, points, from):
		return false
	for i: int in points.size():
		battle["groups"][code][i]["x_m"] = points[i].x
		battle["groups"][code][i]["y_m"] = points[i].y
	var entry := Units.record(state, code)
	entry["x_m"] = from.x + movement.x
	entry["y_m"] = from.y + movement.y
	battle["group_anchor_m"][code] = [from.x + movement.x, from.y + movement.y]
	return true


## Follow a live march commit, never a private forecast. This does not move the
## anchor or reconcile a pending round's personnel, and replaying it is inert.
static func follow_anchor(repo: DataRepository, state: GameState, battle: Dictionary, code: String, passed: Array = []) -> bool:
	if not battle.get("groups", {}).has(code):
		return true
	var at := Units.at_m(repo, state, code)
	if not battle.has("group_anchor_m"):
		battle["group_anchor_m"] = {}
	var pair: Array = battle["group_anchor_m"].get(code, [at.x, at.y])
	var delta := at - Vector2i(int(pair[0]), int(pair[1]))
	if delta != Vector2i.ZERO:
		var from := at - delta
		for point: Vector2i in passed + [at]:
			var leg := point - from
			if not motion(repo, state, battle, code, from, leg, ceili(Vector2(leg).length())): return false
			from = point
		for row: Dictionary in battle["groups"][code]:
			row["x_m"] = int(row["x_m"]) + delta.x
			row["y_m"] = int(row["y_m"]) + delta.y
			if row.has("path_m"):
				for point: Array in row["path_m"]:
					point[0] = int(point[0]) + delta.x
					point[1] = int(point[1]) + delta.y
	battle["group_anchor_m"][code] = [at.x, at.y]
	return true


## Saved front-group contact, with active pursuit restricted to its received
## region. An attacking opponent still permits self-defence outside it.
## A pursuit_target asks only for pursuit contact with that enemy, not defence.
static func engaged_counts(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		pursuit_target := "") -> Vector2i:
	var rows: Array = battle.get("groups", {}).get(code, [])
	var side := BattleRules.side_of(battle, code)
	if rows.is_empty() or side == "":
		return Vector2i.ZERO
	var reach := int(repo.bal("battle_group_contact_m"))
	var grid := MarchPath.of_pack(repo)
	var action := BattleRounds.unit_action(repo, state, battle, code)
	var region := String(action.get("pursuit_region", "")) if action["kind"] == "attack" else ""
	var foes: Array = battle["def" if side == "att" else "att"] if pursuit_target == "" else [pursuit_target]
	var own_radius := radius(repo, state, code)
	var radii := {}
	for foe: String in foes:
		radii[foe] = radius(repo, state, foe)
	var fit := 0
	var engaged := 0
	for row: Dictionary in rows:
		fit += int(row["count"])
		if String(row["role"]) != "front":
			continue
		var inside := true
		if region != "":
			var at := ArmyRoute.metres_to_pack(repo, Vector2i(int(row["x_m"]), int(row["y_m"])))
			inside = MapManors.province_of(repo, MapEconomy.cell_at(repo, at), state) in region.split("|")
		var touching := false
		for foe: String in foes:
			if not inside:
				if pursuit_target != "":
					continue
				var incoming := BattleRounds.unit_action(repo, state, battle, foe)
				if incoming["kind"] != "attack":
					continue
			for other: Dictionary in battle["groups"].get(foe, []):
				if rows_in_reach(repo, row, own_radius, other, int(radii[foe]), reach):
					if grid != null and not grid.clear(Vector2i(int(row["x_m"]), int(row["y_m"])),
							Vector2i(int(other["x_m"]), int(other["y_m"]))):
						continue
					touching = true
					break
			if touching:
				break
		if touching:
			engaged += int(row["count"])
	return Vector2i(engaged, fit)


## The share of a unit's fit people that fight in full, in permille:
## engaged people count whole, every other fit person (reserve ranks, a front
## still approaching) counts `battle_reserve_permille`. 1000 with no groups.
static func engaged_permille(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> int:
	var c := engaged_counts(repo, state, battle, code)
	if c.y <= 0:
		return 1000
	@warning_ignore("integer_division")
	return (c.x * 1000 + (c.y - c.x) * int(repo.bal("battle_reserve_permille"))) / c.y


## True while any side is ordered to retreat or any of its units is withdrawing:
## the battle then goes to separation: the lines are given up and only a pursuer steps up
## (BattleDeployment.pursue).
static func withdrawing(state: GameState, battle: Dictionary) -> bool:
	for side: String in BattleSystem.SIDES:
		if BattleOrders.kind(battle, side) == "retreat":
			return true
		for code: String in battle[side]:
			var e := Units.record(state, code)
			if bool(e.get("battle_retreat", false)) or e.has("disengaging"):
				return true
	return false

