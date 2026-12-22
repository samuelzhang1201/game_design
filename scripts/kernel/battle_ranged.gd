class_name BattleRanged
extends RefCounted
## Direct fire uses saved group positions; no projectile or camera decides a hit.

static func share(repo: DataRepository, state: GameState, code: String) -> int:
	var row := Units.row(repo, code, state)
	var total := 0
	var ranged := 0
	for arm: String in repo.world_table("military", "unit_types"):
		var definition: Dictionary = repo.world_table("military", "unit_types")[arm]
		var people := int(row.get(arm, 0)) * int(definition["crew"])
		total += people
		if definition["type"] in ["ranged", "machinery"]:
			ranged += people
	@warning_ignore("integer_division")
	return ranged * 1000 / total if total > 0 else 0


## Whether a unit's shots fly flat, so its friends block them: any machinery crew (the cannon)
## does; bows and crossbows (`ranged`) loose arcing volleys over their own lines.
## ponytail: by arm type; a trebuchet arm (machinery that arcs) needs a per-arm flag when it lands.
static func flat(repo: DataRepository, state: GameState, code: String) -> bool:
	var row := Units.row(repo, code, state)
	for arm: String in repo.world_table("military", "unit_types"):
		if repo.world_table("military", "unit_types")[arm]["type"] == "machinery" and int(row.get(arm, 0)) > 0:
			return true
	return false


static func point(row: Dictionary) -> Vector2i:
	return Vector2i(int(row["x_m"]), int(row["y_m"]))


static func touching(repo: DataRepository, battle: Dictionary, code: String, state: GameState) -> bool:
	var side := BattleRules.side_of(battle, code)
	if side == "":
		return false
	var reach := int(repo.bal("battle_group_contact_m"))
	var rows: Array = battle.get("groups", {}).get(code, [])
	var own := BattleGroups.radius(repo, state, code)
	for foe: String in battle["def" if side == "att" else "att"]:
		var others: Array = battle.get("groups", {}).get(foe, [])
		var theirs := BattleGroups.radius(repo, state, foe)
		if own < 0 or theirs < 0 or BattleGroupGeometry.apart(rows, own, others, theirs, reach):
			continue    # a unit far along the line: none of its rows is in reach of any of ours
		for row: Dictionary in rows:
			for other: Dictionary in others:
				if int(row["count"]) > 0 and int(other["count"]) > 0 \
						and BattleGroups.rows_in_reach(repo, row, own, other, theirs, reach):
					return true
	return false


## Inclusive reach and cone edge; a friendly disc tangent to the open segment blocks.
static func clear_shot(repo: DataRepository, from: Vector2i, to: Vector2i,
		facing: Vector2i, friends: Array[Vector2i], radius_from := 0, radius_to := 0, discs: Array = []) -> bool:
	var blockers: Array = discs.duplicate()
	for at: Vector2i in friends:
		blockers.append({"x_m": at.x, "y_m": at.y, "radius_m": int(repo.bal("battle_ranged_block_radius_m"))})
	var checked := shot(repo, from, to, facing, radius_from, radius_to, blockers)
	return checked.ok and checked.clear


## `clear_shot` with its geometry errors kept apart from "no clear shot": `{ok, clear}`.
static func shot(repo: DataRepository, from: Vector2i, to: Vector2i, facing: Vector2i,
		radius_from: int, radius_to: int, blockers: Array) -> Dictionary:
	var d := to - from
	var reach := int(repo.bal("battle_ranged_reach_m"))
	var close := int(repo.bal("battle_group_contact_m"))
	var contact := BattleGroupGeometry.pair([from.x, from.y], radius_from, [to.x, to.y], radius_to, close)
	var range_ := BattleGroupGeometry.pair([from.x, from.y], radius_from, [to.x, to.y], radius_to, reach)
	if not contact.ok or not range_.ok: return {"ok": false, "clear": false}
	if contact.in_reach or not range_.in_reach: return {"ok": true, "clear": false}
	var forward := d.x * facing.x + d.y * facing.y
	var cross := d.x * facing.y - d.y * facing.x
	if forward <= 0 or absi(cross) * 1000 > forward * int(repo.bal("battle_ranged_cone_permille")):
		return {"ok": true, "clear": false}
	for blocker: Dictionary in blockers:
		var hit := BattleGroupGeometry.segment_disc([from.x, from.y], [to.x, to.y],
			[blocker.x_m, blocker.y_m], int(blocker.radius_m))
		if not hit.ok: return {"ok": false, "clear": false}
		if hit.blocked: return {"ok": true, "clear": false}
	return {"ok": true, "clear": true}


## Count each group once. An optional other field retains both sources' commands and terms.
static func counts(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		target := "", opposing_battle: Dictionary = {}, incoming_context := false, active_round := false) -> Dictionary:
	var out := {"firing": 0, "melee": 0, "fit": 0}
	var rows: Array = battle.get("groups", {}).get(code, [])
	for row: Dictionary in rows:
		out["fit"] += int(row["count"])
	var side := BattleRules.side_of(battle, code)
	if side == "" or rows.is_empty() or not Units.can_fight(repo, state, code) \
			or bool(Units.record(state, code).get("captured", false)):
		return out
	if not Msg.is_blank(BattleDeployment.standing_off(repo, state, battle, code)):
		return out   # out of the round: it neither shoots nor shoots back
	var action := BattleRounds.unit_action(repo, state, battle, code)
	var in_melee := touching(repo, battle, code, state)
	if (action["kind"] == "retreat" and not (incoming_context and in_melee)) or (not in_melee and battle.get("reserves", {}).has(code) and action["task_id"] == ""):
		return out
	var task := BattleTaskSystem.current(state, code)
	var designated := String(task.get("request", {}).get("target_unit", "")) if action["task_id"] != "" else ""
	var opponents := battle if opposing_battle.is_empty() else opposing_battle.duplicate(true)
	var friendly := side if opposing_battle.is_empty() else BattleContacts.side_for(state, opponents, code)
	var other := "def" if friendly == "att" else "att"
	var close := int(repo.bal("battle_group_contact_m"))
	var sight := int(repo.bal("ai_sight_km" if ArmySystem.is_foe(state, code) else "player_sight_km") * 1000)
	var axis := Vector2i((WarFront.facing_vector(int(battle.get("group_facing", {}).get(code, 0))) * 1000).round())
	var own_radius := BattleGroups.radius(repo, state, code)
	var shoots := share(repo, state, code) > 0
	var foe_kinds := {}   # foe -> its action's kind
	var open := {}        # foe -> whether `code` may fight it now (__may_engage)
	var radii := {}       # foe -> its piece radius
	var friends: Array = []
	for member: String in (battle[side] if flat(repo, state, code) else []):
		for row: Dictionary in battle.get("groups", {}).get(member, []):
			if int(row["count"]) > 0:
				friends.append({"x_m": row.x_m, "y_m": row.y_m,
					"radius_m": BattleGroups.piece(repo, state, member).get("radius_m", -1)})
	if not opposing_battle.is_empty() and flat(repo, state, code):
		for member: String in opponents[friendly]:
			for row: Dictionary in opponents.get("groups", {}).get(member, []):
				if int(row["count"]) > 0:
					friends.append({"x_m": row.x_m, "y_m": row.y_m,
					"radius_m": BattleGroups.piece(repo, state, member).get("radius_m", -1)})
	for row: Dictionary in rows:
		if int(row["count"]) <= 0:
			continue
		var from := point(row)
		var blockers: Array = friends.duplicate()
		blockers.erase({"x_m": from.x, "y_m": from.y, "radius_m": own_radius})  # exclude this shooter, retaining any overlapping other group
		var inside := true
		var region := String(action.get("pursuit_region", ""))
		if region != "":
			var at := ArmyRoute.metres_to_pack(repo, from)
			inside = MapManors.province_of(repo, MapEconomy.cell_at(repo, at), state) in region.split("|")
		for foe: String in opponents[other]:
			if target != "" and target != foe:
				continue
			if not foe_kinds.has(foe):
				foe_kinds[foe] = String(BattleRounds.unit_action(repo, state, opponents, foe)["kind"])
			var foe_attacks: bool = foe_kinds[foe] == "attack"
			var self_defence: bool = in_melee and foe_attacks
			# Return fire: a holder shoots back at a same-field foe that attacks.
			var returning: bool = not in_melee and foe_attacks and action["kind"] != "attack" and opposing_battle.is_empty()
			if active_round and action["kind"] != "attack" and not self_defence and not returning:
				continue # A remote attack cannot authorize this holding pair to hurt each other.
			if not self_defence and not returning and (not inside or (designated != "" and designated != foe)):
				continue
			if not open.has(foe):
				open[foe] = __may_engage(repo, state, battle, opponents, code, foe, side, other, foe_kinds[foe],
					not opposing_battle.is_empty(), incoming_context, sight)
				radii[foe] = BattleGroups.radius(repo, state, foe)
			if not open[foe]:
				continue
			var engaged := false
			for enemy: Dictionary in opponents.get("groups", {}).get(foe, []):
				if int(enemy["count"]) <= 0:
					continue
				var to := point(enemy)
				if in_melee:
					if row["role"] == "front" and BattleGroups.rows_in_reach(repo, row, own_radius, enemy, int(radii[foe]), close):
						out["melee"] += int(row["count"])
						engaged = true
				elif (action["kind"] == "attack" or returning) and shoots and clear_shot(repo, from, to, axis, [],
						own_radius, int(radii[foe]), blockers):
					out["firing"] += int(row["count"])
					engaged = true
				if engaged:
					break
			if engaged:
				break
	return out


## Whether `code` may fight `foe` now, whichever of its rows asks: both able, the terms allow it, and in sight.
static func __may_engage(repo: DataRepository, state: GameState, battle: Dictionary, opponents: Dictionary,
		code: String, foe: String, side: String, other: String, foe_kind: String, other_field: bool,
		incoming_context: bool, sight: int) -> bool:
	if not Units.can_fight(repo, state, foe) or bool(Units.record(state, foe).get("captured", false)) \
			or not Msg.is_blank(BattleDeployment.standing_off(repo, state, opponents, foe)):
		return false
	var legal := BattleRules.legal_actions(repo, state, int(battle["id"]), side, code, foe)
	if other_field:
		# Source-scoped parties can bind a target now fighting on another field.
		if BattleRules.binds(opponents, "ceasefire", "protect", state.absolute_day(), [code], foe):
			legal.erase("attack")
		if BattleRules.binds(opponents, "safe_withdrawal", "protect", state.absolute_day(), [code], foe) \
				or BattleRules.binds(opponents, "tactics", "restrained", state.absolute_day(), [code], foe):
			legal.erase("pursue")
	if not "attack" in legal:
		return false
	var withdrawing := BattleOrders.kind(opponents, other) == "retreat" or bool(Units.record(state, foe).get("battle_retreat", false))
	if other_field:
		withdrawing = foe_kind == "retreat"
	# combat_context already suppresses the bound opponent's power share once.
	var protected_share := incoming_context and BattleRules.binds(battle,
		"safe_withdrawal", "protect", state.absolute_day(), [foe], code)
	if withdrawing and not "pursue" in legal and not protected_share:
		return false
	var visible := Units.at_m(repo, state, foe) - Units.at_m(repo, state, code)
	if visible.length_squared() > sight * sight:
		return false
	return true


static func active_permille(count: Dictionary) -> int:
	@warning_ignore("integer_division")
	return (int(count["firing"]) + int(count["melee"])) * 1000 / int(count["fit"]) if int(count["fit"]) > 0 else 0


## Each equipment share contributes only where its actual personnel can reach.
static func incoming_permille(repo: DataRepository, state: GameState, battle: Dictionary,
		side: String, target := "", active_round := true) -> int:
	# Arithmetic adapters/old records retain their context until production refreshes groups.
	if not battle.has("groups"):
		return 1000
	var total := 0
	var active := 0
	for code: String in BattleRounds.participants(repo, state, battle, "def" if side == "att" else "att"):
		var fit := ArmySystem.fit_count(repo, state, code)
		var ranged := share(repo, state, code)
		var actual := counts(repo, state, battle, code, target, {}, true, active_round)
		var factor := active_permille(actual)
		@warning_ignore("integer_division")
		var melee := int(actual.melee) * 1000 / int(actual.fit) if int(actual.fit) > 0 else 0
		total += fit
		@warning_ignore("integer_division")
		active += fit * ((1000 - ranged) * melee / 1000 + ranged * factor / 1000)
	@warning_ignore("integer_division")
	return active / total if total > 0 else 1000

