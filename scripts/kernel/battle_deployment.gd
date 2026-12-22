class_name BattleDeployment
extends RefCounted
## How the two sides stand in a battle: the deployment axis and each side's
## lines, the close front and a stand-off, where the lines meet, and the
## day's deployment steps.

## Every unit's target anchor on its side's deployment line. The axis runs from
## the defenders' mean anchor toward the attackers' (+x when they coincide);
## each line centre is the battle place +- axis * gap / 2 (att on the + side); a
## side's units stand abreast in sorted code order, each as wide as its front
## groups, the side centred. Pure; each target rounded to metres once.
static func deployment_axis(repo: DataRepository, state: GameState, battle: Dictionary) -> Vector2:
	if battle.has("deployment_axis_deg"):
		var saved: Variant = battle.deployment_axis_deg
		if not BattleGroups.whole(saved) or int(saved) < 0 or int(saved) >= 360: return Vector2.ZERO
		return WarFront.facing_vector(int(saved))
	if battle.att.is_empty() or battle.def.is_empty(): return Vector2.RIGHT
	var means := {}
	for side: String in BattleSystem.SIDES:
		var sum := Vector2i.ZERO
		for code: String in battle[side]: sum += Units.at_m(repo, state, code)
		@warning_ignore("integer_division")
		means[side] = sum / battle[side].size()
	var delta := Vector2(means.att - means.def)
	return delta.normalized() if delta != Vector2.ZERO else Vector2.RIGHT


static func deployment(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	var size := BattleGroups.saved_size(repo, battle) if battle.has("groups") else int(repo.bal("battle_group_size"))
	if size <= 0: return {}
	if not BattleGroups.whole(battle.get("place_x_m")) or not BattleGroups.whole(battle.get("place_y_m")): return {}
	var axis := deployment_axis(repo, state, battle)
	if axis == Vector2.ZERO: return {}
	var across := Vector2(-axis.y, axis.x)
	var place := Vector2(int(battle.place_x_m), int(battle.place_y_m))
	var gap := float(repo.bal("battle_line_gap_m"))   # also the room between units abreast
	var standoff := standoff_on(repo, battle)
	# The stand-off lines stand battle_standoff_gap_m apart; attackers close once clear.
	var line_gap := float(repo.bal("battle_standoff_gap_m")) if standoff else gap
	var formed: Dictionary = battle.get("formed_day", {}) if standoff else {}
	var slots: Dictionary = battle.get("line_slot_m", {}) if standoff else {}
	var out := {}
	for side: String in BattleSystem.SIDES:
		var forward := -axis if side == "att" else axis
		var codes: Array = battle[side].duplicate()
		codes.sort()
		# Placed units hold their saved places (or, before any is saved, the formed ones are
		# centred); every other unit takes an end of the line (below).
		var slotted := codes.any(func(c: String) -> bool: return slots.has(c))
		var fresh: Array = codes.filter(func(c: String) -> bool:
			return not slots.has(c) if slotted else not formed.has(c))
		if fresh.size() == codes.size(): fresh = []
		var bounds := {}
		var fronts := {}   # each unit's reach ahead of its anchor
		var total := 0.0
		var front := -INF
		for code: String in codes:
			var footprint := BattleGroups.piece(repo, state, code)
			if not footprint.ok: return {}
			var face := int(battle.get("group_facing", {}).get(code, WarFront.facing_deg(forward)))
			var points: Array[Vector2i] = []
			var anchor := Units.at_m(repo, state, code)
			var rows: Array = battle.get("groups", {}).get(code, [])
			for row: Dictionary in rows:
				points.append(Vector2i(int(row.x_m), int(row.y_m)) - anchor)
			if rows.is_empty():
				points = BattleGroups.layout(repo, BattleGroups.counts(ArmySystem.fit_count(repo, state, code), size).size(),
					Vector2i.ZERO, face, int(footprint.pitch_m))
			if points.is_empty():
				bounds[code] = {"low": 0.0, "width": 0.0}
				continue
			var low := Vector2(points[0]).dot(across)
			var high := low
			for point: Vector2i in points:
				low = minf(low, Vector2(point).dot(across))
				high = maxf(high, Vector2(point).dot(across))
				fronts[code] = maxf(float(fronts.get(code, -INF)), Vector2(point).dot(forward) + float(footprint.radius_m))
				front = maxf(front, float(fronts[code]))
			var width := high - low + 2.0 * float(footprint.radius_m)
			bounds[code] = {"low": low - float(footprint.radius_m), "width": width}
			if not code in fresh and not slots.has(code): total += width + gap
		if is_inf(front):
			for code: String in codes: out[code] = Units.at_m(repo, state, code)
			continue
		var cursor := -(total - gap) / 2.0
		var back := front + line_gap / 2.0
		# A fixed opponent cannot supply its nominal half of the deployment gap.
		for enemy: String in battle["def" if side == "att" else "att"]:
			if ArmyGround.seated_in(repo, state, enemy) == "" and not bool(Units.record(state, enemy).get("captured", false)): continue
			var footprint := BattleGroups.piece(repo, state, enemy)
			if not footprint.ok: return {}
			var rows: Array = battle.get("groups", {}).get(enemy, []).duplicate(true)
			if rows.is_empty() and ArmySystem.fit_count(repo, state, enemy) > 0:
				var face := int(battle.get("group_facing", {}).get(enemy, WarFront.facing_deg(-forward)))
				for point: Vector2i in BattleGroups.layout(repo, BattleGroups.counts(ArmySystem.fit_count(repo, state, enemy), size).size(),
						Units.at_m(repo, state, enemy), face, int(footprint.pitch_m)):
					rows.append({"x_m": point.x, "y_m": point.y})
			for row: Dictionary in rows:
				back = maxf(back, front + float(footprint.radius_m) + line_gap -
					(Vector2(int(row.x_m), int(row.y_m)) - place).dot(forward))
		# Saved places: their front surface is the line a fresh unit dresses on.
		var surface := INF
		for code: String in slots:
			if code in codes and fronts.has(code):
				surface = minf(surface, float(slots[code][1]) - float(fronts[code]))
		var high_edge := -INF   # the placed units' extent across the line
		var low_edge := INF
		for code: String in codes.filter(func(c: String) -> bool: return not c in fresh) + fresh:
			if float(bounds[code].width) == 0.0:
				out[code] = Units.at_m(repo, state, code)
				continue
			var low := float(bounds[code].low)
			var width := float(bounds[code].width)
			var at: float   # the anchor's place across the line
			var depth := back   # and behind the battle's place
			if code in fresh:
				if not is_inf(surface): depth = surface + float(fronts[code])
				if is_inf(high_edge):
					high_edge = -gap / 2.0
					low_edge = gap / 2.0
				# The end nearer where it stands now (ties: the high end).
				if (Vector2(Units.at_m(repo, state, code)) - place).dot(across) >= 0.0:
					at = high_edge + gap - low
				else:
					at = low_edge - gap - width - low
			elif slots.has(code):
				at = float(slots[code][0])
				depth = float(slots[code][1])
			else:
				at = cursor - low
				cursor += width + gap
			out[code] = Vector2i((place - forward * depth + across * at).round())
			high_edge = maxf(high_edge, at + low + width)
			low_edge = minf(low_edge, at + low)
			if ArmyGround.seated_in(repo, state, code) != "" or bool(Units.record(state, code).get("captured", false)):
				out[code] = Units.at_m(repo, state, code)
	return out


## Staggered front rows can be outside contact even at their nominal line.
## Find the nearest actual front approach; exact disc/terrain checks admit its
## next bounded step, including the nine whole-metre rounding neighbours.
static func _close_front(repo: DataRepository, state: GameState, battle: Dictionary,
		code: String, from: Vector2i, budget: int, targets: Dictionary) -> Dictionary:
	var own := BattleGroups.piece(repo, state, code)
	if not own.ok: return {"target": from}
	var side := BattleRules.side_of(battle, code)
	# Only a unit in the round is closed on: one standing off is out of it.
	var enemies: Array = BattleRounds.participants(repo, state, battle, "def" if side == "att" else "att")
	enemies.sort()
	var best := INF
	var row_from := {}
	var row_to := {}
	var target := ""
	for row: Dictionary in battle.get("groups", {}).get(code, []):
		if row.role != "front" or int(row.count) <= 0: continue
		for enemy: String in enemies:
			# A moving, charging or flanking opponent retains its own approach.
			if not targets.has(enemy) or Units.at_m(repo, state, enemy) != targets[enemy]: continue
			var footprint := BattleGroups.piece(repo, state, enemy)
			if not footprint.ok: return {"target": from}
			for other: Dictionary in battle.get("groups", {}).get(enemy, []):
				var pair := BattleGroupGeometry.pair([row.x_m, row.y_m], int(own.radius_m),
					[other.x_m, other.y_m], int(footprint.radius_m), int(repo.bal("battle_group_contact_m")))
				if not pair.ok: return {"target": from}
				if pair.in_reach: continue
				var gap := sqrt(float(pair.distance_sq)) - float(own.radius_m) - float(footprint.radius_m) - repo.bal("battle_group_contact_m")
				if gap < best:
					best = gap
					row_from = row
					row_to = other
					target = enemy
	if target == "": return {}
	var direction := Vector2(Vector2i(int(row_to.x_m), int(row_to.y_m)) - Vector2i(int(row_from.x_m), int(row_from.y_m))).normalized()
	var rounded := Vector2i((direction * best).round())
	for rounding: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
			Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)]:
		var delta := rounded + rounding
		var proposed := row_from.duplicate()
		proposed.x_m = int(row_from.x_m) + delta.x
		proposed.y_m = int(row_from.y_m) + delta.y
		if not BattleGroups.in_reach(repo, state, code, proposed, target, row_to, int(repo.bal("battle_group_contact_m"))): continue
		var step := delta if Vector2(delta).length() <= budget else Vector2i(Vector2(delta).normalized() * budget)
		if BattleGroups.motion(repo, state, battle, code, from, step, budget): return {"target": from + delta}
	return {"target": from}


## How far an attacking ranged unit stands back of its line target `to` (it is at `from` now):
## half of (`battle_ranged_reach_m` - `battle_line_gap_m`), cut so the best-placed pair of its
## front rows and the foes' rows, lateral stagger included, stays within reach (both radii plus
## reach) once moved. NEGATIVE when no pair is in reach from the line (a stand-off line whose rows
## stagger): it steps IN just far enough for that pair, never into contact. 0 when no pair lies
## ahead within reach across. Each round to metres takes up to sqrt(2) of the margin. Measured
## against the foes' rows where they stand now.
static func standoff_back(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		from: Vector2i, to: Vector2i) -> float:
	var half := maxf(0.0, float(repo.bal("battle_ranged_reach_m") - repo.bal("battle_line_gap_m")) / 2.0 - sqrt(2.0))
	var axis := WarFront.facing_vector(int(battle.get("group_facing", {}).get(code, 0)))
	var own := float(BattleGroups.piece(repo, state, code).get("radius_m", 0))
	var best := -INF
	for row: Dictionary in battle.get("groups", {}).get(code, []):
		if int(row.count) <= 0 or String(row.get("role", "front")) != "front": continue
		var at := Vector2(int(row.x_m) - from.x + to.x, int(row.y_m) - from.y + to.y)
		for foe: String in battle["def" if BattleRules.side_of(battle, code) == "att" else "att"]:
			var reach := float(repo.bal("battle_ranged_reach_m")) + own + float(BattleGroups.piece(repo, state, foe).get("radius_m", 0))
			for other: Dictionary in battle.get("groups", {}).get(foe, []):
				if int(other.count) <= 0: continue
				var d := Vector2(int(other.x_m), int(other.y_m)) - at
				var lateral := absf(d.cross(axis))
				if d.dot(axis) <= 0.0 or lateral >= reach: continue
				best = maxf(best, sqrt(reach * reach - lateral * lateral) - d.dot(axis) - sqrt(2.0))
	return minf(best, half) if best > -INF else 0.0


## The stand-off rules a FIELD battle begun under
## it: one with the `standoff` flag, or not yet fought (a battle already fighting
## with no flag is a save from before it).
static func standoff_on(repo: DataRepository, battle: Dictionary) -> bool:
	return int(repo.bal("battle_standoff_days")) > 0 and String(battle.get("town", "")) == "" \
		and (battle.has("standoff") or int(battle.get("rounds", 0)) == 0)


## "" when `code` may fight; else why it holds, a message (a battle reason):
## still forming (no formed day), or standing off until `battle_standoff_days`
## after the day it was formed. Test it with Msg.is_blank.
static func standing_off(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Variant:
	if not standoff_on(repo, battle): return ""
	var formed: Dictionary = battle.get("formed_day", {})
	if not formed.has(code): return Msg.make("battle.reason.forming")
	var from := int(formed[code]) + int(repo.bal("battle_standoff_days"))
	if state.absolute_day() >= from: return ""
	return Msg.make("battle.reason.standing_off", {"formed": int(formed[code]), "from": from})


## The fight is joined in the MIDDLE of the stand-off's ground, which
## the figures charge into once the battle starts. `lines` is `deployment`'s targets; once both sides have a unit in the round
## and one of them attacks hand to hand — and from then on, a round once fought (no falling back
## to the lines in a lull or a pursuit) — every unit of both sides that is clear of its stand-off
## and free to close steps (`battle_standoff_gap_m` - `battle_group_contact_m`) / 2 whole metres
## forward of its line, so the fronts meet about the battle's place. A ranged unit keeps its own
## distance (standoff_back), a reserve and a unit under any task but an attacking advance keep
## their line, a seated or captured one its place. Returns `lines` itself when nobody steps up.
static func meeting(repo: DataRepository, state: GameState, battle: Dictionary, lines: Dictionary) -> Dictionary:
	if not standoff_on(repo, battle): return lines
	@warning_ignore("integer_division")
	var advance := (int(repo.bal("battle_standoff_gap_m")) - int(repo.bal("battle_group_contact_m"))) / 2
	var axis := deployment_axis(repo, state, battle)
	if advance <= 0 or axis == Vector2.ZERO: return lines
	var ranged := int(repo.bal("battle_context_arm_threshold_permille"))
	var joined := int(battle.get("rounds", 0)) > 0
	var free: Array = []
	for side: String in BattleSystem.SIDES:
		var clear: Array = BattleRounds.participants(repo, state, battle, side)
		if clear.is_empty(): return lines   # no round without a unit of each side in it
		for code: String in clear:
			if BattleRanged.share(repo, state, code) >= ranged: continue
			var action := BattleRounds.unit_action(repo, state, battle, code)
			var attacks: bool = action["kind"] == "attack" and not action.has("pursuit_target")
			joined = joined or attacks
			var task := BattleTaskSystem.current(state, code)
			if lines.has(code) and not battle.get("reserves", {}).has(code) \
					and (task.is_empty() or (attacks and task.get("request", {}).get("task", "") == "advance")) \
					and ArmyGround.seated_in(repo, state, code) == "" \
					and not bool(Units.record(state, code).get("captured", false)):
				free.append(code)
	if not joined: return lines
	var out := lines.duplicate()
	for code: String in free:
		var forward := -axis if BattleRules.side_of(battle, code) == "att" else axis
		out[code] = Vector2i((Vector2(lines[code]) + forward * float(advance)).round())
	return out


## Where `code`'s saved place on its stand-off line lies from where it stands now, whole metres:
## ZERO with no saved place (still forming, a town battle, an older save). The view draws the
## battlefield between the two LINES, wherever the fight has taken the units since.
static func line_offset_m(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Vector2i:
	var slot: Variant = battle.get("line_slot_m", {}).get(code)
	if not slot is Array or (slot as Array).size() != 2 or not BattleGroups.whole(battle.get("place_x_m")) or not BattleGroups.whole(battle.get("place_y_m")):
		return Vector2i.ZERO
	var axis := deployment_axis(repo, state, battle)
	if axis == Vector2.ZERO: return Vector2i.ZERO
	var forward := -axis if BattleRules.side_of(battle, code) == "att" else axis
	var place := Vector2(int(battle.place_x_m), int(battle.place_y_m))
	return Vector2i((place - forward * float(slot[1]) + Vector2(-axis.y, axis.x) * float(slot[0])).round()) \
		- Units.at_m(repo, state, code)


## One deployment step, once per absolute day (`battle.deployed_day`, the last day the battle
## stepped; while a unit withdraws, only a day somebody pursued: pursue): every unit
## but a withdrawing, captured, fitless or town-seated one steps its anchor
## toward its target by at most `battle_deploy_step_m` whole metres. The groups
## are refreshed by the caller.
static func deploy_day(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	var today := state.absolute_day()
	if int(battle.get("deployed_day", -1)) == today:
		return
	var standoff := standoff_on(repo, battle)
	if standoff and not battle.has("standoff"):
		battle["standoff"] = true
		# The lines face as they met: a later arrival never turns them (it takes a line end).
		if not battle.has("deployment_axis_deg"):
			var axis := deployment_axis(repo, state, battle)
			if axis != Vector2.ZERO: battle["deployment_axis_deg"] = WarFront.facing_deg(axis)
	var formed: Dictionary = battle.get("formed_day", {})
	var pending := not (battle.get("pending_round", {}) as Dictionary).is_empty()
	if BattleGroups.withdrawing(state, battle) or pending:
		# No line to step to today: every unit is formed where it stands, and only a pursuer in the
		# field moves. At a town the defenders keep their posts, and SiegeStorm brings the stormers up.
		if standoff:
			for side: String in BattleSystem.SIDES:
				for code: String in battle[side]:
					if not formed.has(code): formed[code] = today
			battle["formed_day"] = formed
		if not pending and String(battle.get("town", "")) == "" and pursue(repo, state, battle):
			battle["deployed_day"] = today
		return
	battle["deployed_day"] = today
	var lines := deployment(repo, state, battle) if String(battle.get("town", "")) == "" else __places(repo, state, battle)
	var targets := meeting(repo, state, battle, lines)
	var before := {}
	for code: String in targets: before[code] = Units.at_m(repo, state, code)
	if not _deploy_steps(repo, state, battle, targets, lines) or not standoff: return
	# Formed: the first day a unit's anchor does not move — on its line, or stopped short of it.
	for code: String in targets:
		if not formed.has(code) and Units.at_m(repo, state, code) == before[code]:
			formed[code] = today
	battle["formed_day"] = formed
	# A formed unit keeps its place: [across the line, behind the battle's place], whole
	# metres, so a later unit forming never re-centres or re-depths it.
	var axis := deployment_axis(repo, state, battle)
	if axis == Vector2.ZERO: return
	var across := Vector2(-axis.y, axis.x)
	var place := Vector2(int(battle.place_x_m), int(battle.place_y_m))
	var slots: Dictionary = battle.get("line_slot_m", {})
	var codes: Array = targets.keys()
	codes.sort()
	for code: String in codes:
		if formed.has(code) and not slots.has(code):
			var forward := -axis if BattleRules.side_of(battle, code) == "att" else axis
			var offset := Vector2(lines[code]) - place
			slots[code] = [int(roundf(offset.dot(across))), int(roundf(-offset.dot(forward)))]
	battle["line_slot_m"] = slots


## The day's pursuit in a field battle, while a unit of it withdraws and the lines are given up: every unit
## that attacks, is clear of its stand-off and touches nobody steps toward the nearest enemy row it
## may lawfully follow, at most `battle_deploy_step_m` and within its pursuit task's bounds. A ranged
## unit stops within its reach. True when somebody stepped: the pursuit is closing (BattleSystem.fight).
static func pursue(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	if not BattleGroups.refresh(repo, state, battle): return false
	var budget := int(repo.bal("battle_deploy_step_m"))
	var stepped := false
	for side: String in BattleSystem.SIDES:
		var codes := BattleRounds.participants(repo, state, battle, side)
		codes.sort()
		for code: String in codes:
			var entry := Units.record(state, code)
			if ArmySystem.fit_count(repo, state, code) <= 0 or bool(entry.get("captured", false)) \
					or battle.get("reserves", {}).has(code) or ArmyGround.seated_in(repo, state, code) != "" \
					or BattleRounds.unit_action(repo, state, battle, code)["kind"] != "attack" \
					or BattleGroups.engaged_counts(repo, state, battle, code).x > 0:
				continue
			var from := Units.at_m(repo, state, code)
			var to := __pursuit_target(repo, state, battle, code, from, budget)
			if to == from: continue
			var walked := BattleTaskSystem.pursuit_walk(repo, state, code, entry, from, [to],
				mini(budget, ceili(Vector2(to - from).length())))
			var step: Vector2i = walked["at"] - from
			if Vector2(step).length() > budget:   # rounding a diagonal to metres can add one
				step = Vector2i(Vector2(step).normalized() * budget)
			var moved := step != Vector2i.ZERO and BattleGroups.translate(repo, state, battle, code, step, budget)
			stepped = stepped or moved
			BattleTaskSystem.credit_pursuit(repo, state, code, ceili(Vector2(step).length()) if moved else 0,
				walked["pursuit_reason"])
	if stepped: BattleGroups.refresh(repo, state, battle)
	return stepped


## Where `code` closes to in a pursuit: contact with the nearest enemy row it may lawfully attack or
## pursue, or for a ranged unit the edge of its reach; `from` when there is none or no way to it.
static func __pursuit_target(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		from: Vector2i, budget: int) -> Vector2i:
	var side := BattleRules.side_of(battle, code)
	var other := "def" if side == "att" else "att"
	var action := BattleRounds.unit_action(repo, state, battle, code)
	var foes := {}
	for foe: String in BattleRounds.participants(repo, state, battle, other):
		if not Units.can_fight(repo, state, foe) or not String(action.get("pursuit_target", "")) in ["", foe]: continue
		var leaving: bool = BattleRounds.unit_action(repo, state, battle, foe)["kind"] == "retreat"
		if ("pursue" if leaving else "attack") in BattleRules.legal_actions(repo, state, int(battle["id"]), side, code, foe):
			foes[foe] = Units.at_m(repo, state, foe)
	var to: Vector2i = _close_front(repo, state, battle, code, from, budget, foes).get("target", from)
	if BattleRanged.share(repo, state, code) < int(repo.bal("battle_context_arm_threshold_permille")):
		return to
	# _close_front ends in contact; two metres inside the reach, for the rounding
	var stand_off := repo.bal("battle_ranged_reach_m") - repo.bal("battle_group_contact_m") - 2.0
	var way := Vector2(to - from)
	return from + Vector2i((way.normalized() * maxf(0.0, way.length() - stand_off)).round())


## Where every unit of `battle` stands: a storm forms no line. The defenders hold their seat
## and camps, and the stormers come up to them (SiegeStorm.close_in).
static func __places(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	var out := {}
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			out[code] = Units.at_m(repo, state, code)
	return out


## False when the rows cannot be refreshed (nothing moved, so nothing is formed).
## `lines` are the units' line targets where `targets` (`meeting`) steps some up to
## the middle: those step first, both sides, so a closing front finds its foe there the same day.
static func _deploy_steps(repo: DataRepository, state: GameState, battle: Dictionary, targets: Dictionary,
		lines: Dictionary = {}) -> bool:
	var step := int(repo.bal("battle_deploy_step_m"))
	var grid := MarchPath.of_pack(repo)   # the land grid: no step into water or over a scarp
	var charges := {}
	if not BattleGroups.refresh(repo, state, battle): return false
	var left := {}   # what a unit that stepped up has left of today's step
	for code: String in targets:
		if targets[code] == lines.get(code, targets[code]) or ArmySystem.fit_count(repo, state, code) <= 0 \
				or BattleCharge.target(repo, state, battle, code) != "" or BattleGroups.engaged_counts(repo, state, battle, code).x > 0:
			continue
		var from := Units.at_m(repo, state, code)
		var d := Vector2(targets[code] - from)
		var moved: Vector2i = targets[code] if d.length() <= step else from + Vector2i(d.normalized() * step)
		if (grid == null or grid.clear(from, moved, [grid.cell_of(from)])) and BattleGroups.translate(repo, state, battle, code, moved - from, step):
			left[code] = step - ceili(Vector2(moved - from).length())
	if not left.is_empty() and not BattleGroups.refresh(repo, state, battle): return false
	for code: String in targets:
		var e := Units.record(state, code)
		if e.is_empty() or bool(e.get("captured", false)) or ArmySystem.fit_count(repo, state, code) <= 0 \
				or ArmyGround.seated_in(repo, state, code) != "":
			continue
		var budget := int(left.get(code, step))
		var foe := BattleCharge.target(repo, state, battle, code)
		if foe != "":
			charges[code] = foe
			continue
		# Interruptions discard unfinished momentum, never the obligation to regroup.
		var charge: Dictionary = e.get("charge", {})
		if charge.get("phase", "approach") == "approach":
			e.erase("charge")
		elif charge["phase"] == "impact":
			charge["phase"] = "disengage"
		if BattleTaskSystem.deploy_flank(repo, state, battle, code):
			continue
		var from := Units.at_m(repo, state, code)
		var to: Vector2i = targets[code]
		var action := BattleRounds.unit_action(repo, state, battle, code)
		# An engaged unit holds its ground; one standing off draws back to its line.
		if BattleGroups.engaged_counts(repo, state, battle, code).x > 0 and Msg.is_blank(standing_off(repo, state, battle, code)): continue
		var ranged_standoff: bool = action["kind"] == "attack" and not action.has("pursuit_target") \
			and BattleRanged.share(repo, state, code) >= int(repo.bal("battle_context_arm_threshold_permille"))
		if ranged_standoff:
			var back := standoff_back(repo, state, battle, code, from, to)
			to -= Vector2i((WarFront.facing_vector(int(battle["group_facing"][code])) * back).round())
		var forward := -deployment_axis(repo, state, battle) if BattleRules.side_of(battle, code) == "att" else deployment_axis(repo, state, battle)
		var task := BattleTaskSystem.current(state, code)
		var close_line: bool = task.is_empty() or (task.get("request", {}).get("task", "") == "advance" and action["kind"] == "attack")
		# Under the stand-off only a unit clear of it and attacking closes.
		if standoff_on(repo, battle) and (action["kind"] != "attack" or not Msg.is_blank(standing_off(repo, state, battle, code))):
			close_line = false
		if close_line and not ranged_standoff and not action.has("pursuit_target") and not battle.get("reserves", {}).has(code) \
				and Vector2(from - to).dot(forward) >= 0.0:
			var approach := _close_front(repo, state, battle, code, from, budget, targets)
			if approach.has("target"): to = approach.target
		var d := Vector2(to - from)
		var moved := to if d.length() <= budget else from + Vector2i(d.normalized() * budget)
		# ponytail: a blocked straight step waits in place; a routed approach round water is later work
		if grid != null and not grid.clear(from, moved, [grid.cell_of(from)]):
			continue
		BattleGroups.translate(repo, state, battle, code, moved - from, budget)

	BattleGroups.refresh(repo, state, battle)
	for code: String in charges:
		BattleCharge.move(repo, state, battle, code, String(charges[code]))
	return true
