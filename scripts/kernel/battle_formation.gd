class_name BattleFormation
extends RefCounted

const DEFAULT := "double_rank"

static func ensure(battle: Dictionary) -> void:
	if not battle.has("formations"):
		battle["formations"] = {}
	for side: String in BattleSystem.SIDES:
		if not battle["formations"].has(side):
			battle["formations"][side] = {"current": DEFAULT, "previous": DEFAULT, "target": DEFAULT,
				"progress": 0, "required_progress": 0, "disorder_until": 0,
				"last_progress_day": -1, "reason": Msg.make("battle.reason.first_deployment"), "order_id": -1}


static func of_unit(state: GameState, code: String) -> String:
	var battle := BattleSystem.battle_of(state, code)
	if battle.is_empty():
		return ""
	for side: String in BattleSystem.SIDES:
		if code in battle[side]:
			return String(_deployment(battle, side, code).get("current", DEFAULT))
	return ""


static func _deployment(battle: Dictionary, side: String, unit := "") -> Dictionary:
	return battle.get("unit_formations", {}).get(unit, battle.get("formations", {}).get(side, {}))


static func context(repo: DataRepository, state: GameState, battle: Dictionary, side: String, unit := "") -> Dictionary:
	var out := {"width_m": 0, "terrain": "", "centre": "", "arms": [],
		"morale": 100, "training": 100, "flanked": false, "missiles": false}
	var narrow: PackedStringArray = String(repo.battle_formations.get("line", {}).get("narrow_terrains", "")).split("|", false)
	var place := Vector2i(int(battle["place_x_m"]), int(battle["place_y_m"]))
	var members: Array = battle[side] if unit == "" else [unit]
	for code: String in members:
		var reg := Units.row(repo, code, state)
		var entry := Units.record(state, code)
		var terrain := ArmyTerrain.terrain_of(repo, reg, state)
		if out["terrain"] == "" or terrain in narrow:
			out["terrain"] = terrain
		out["arms"].append(MapRegiments.regiment_arm(repo, reg))
		out["morale"] = mini(int(out["morale"]), int(entry.get("morale", 0)))
		out["training"] = mini(int(out["training"]), int(entry.get("training", 0)))
		if ArmySystem.wounded_count(repo, state, code) > 0:
			out["centre"] = "wounded:" + code
		if not ArmySystem.is_foe(state, code) and Vector2(KingSystem.position(state)).distance_to(Vector2(place)) <= repo.bal("king_command_radius_m"):
			out["centre"] = "king"
	var other := "def" if side == "att" else "att"
	out["flanked"] = BattleEngagement.flanked(repo, state, battle, members)
	for code: String in battle[other]:
		var reg := Units.row(repo, code, state)
		if MapRegiments.regiment_arm(repo, reg) in ["archers", "artillery"]:
			out["missiles"] = true
	return out


## A unit has no internal tactical formation, so no formation order is
## ever accepted and no deployment changes a battle's odds. Saved formation
## records stay readable. The key of the refusal every formation order gets
## (a Msg with no params).
const RETIRED := "order.refused.formation_retired"


static func refusal(repo: DataRepository, state: GameState, battle_id: int, side: String, _formation: String, unit := "") -> Dictionary:
	var battle := BattleSystem.battle_by_id(state, battle_id)
	if battle.is_empty() or not side in BattleSystem.SIDES or (battle[side] as Array).is_empty():
		return Msg.make("order.refused.formation_army_left")
	if unit != "" and (not unit in battle[side] or not Units.can_fight(repo, state, unit)
			or bool(Units.record(state, unit).get("captured", false))):
		return Msg.make("order.refused.formation_unit_gone")
	return Msg.make(RETIRED)

