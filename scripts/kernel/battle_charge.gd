class_name BattleCharge
extends RefCounted
## Horse on the attack charge the block before them. The unit keeps its cell: the ride out and back
## is the view's. A charge needs the stand-off's open ground before the first impact and a day to
## regroup after each; horse that relieve a front come into it without one.

static func mounted_share(repo: DataRepository, state: GameState, code: String) -> int:
	var row := Units.row(repo, code, state)
	if row == null:
		return 0
	var total := 0
	var mounted := 0
	for arm: String in repo.world_table("military", "unit_types"):
		var definition: Dictionary = repo.world_table("military", "unit_types")[arm]
		var people := row.men(arm) * int(definition["crew"])
		total += people
		if definition["type"] == "mounted":
			mounted += people
	@warning_ignore("integer_division")
	return mounted * 1000 / total if total > 0 else 0


## Whether `code` charges `foe` today, the block it faces in the line. Where units have tactics, only
## those whose tactic is the charge do.
static func charging(repo: DataRepository, state: GameState, battle: Battle, code: String, foe: String) -> bool:
	if not battle.ground.joined_day >= 0 or String(battle.town) != "" \
			or mounted_share(repo, state, code) < int(repo.bal("battle_context_arm_threshold_permille")) \
			or BattleLines.cell_of(battle, code).get("line", BattleCells.SECOND) != BattleCells.FRONT \
			or state.absolute_day() < ready_day(state, battle, code) or not BattleTacticUse.of(battle, code) in ["", "charge"]:
		return false
	var action := BattleRounds.unit_action(repo, state, battle, code)
	return action["kind"] == "attack" and not action.has("pursuit_target") \
		and "charge" in BattleRules.legal_actions(repo, state, int(battle.id), BattleRules.side_of(battle, code), code, foe)


## The first day `code` may charge: the day the lines closed for horse that stood in them, the day
## after it formed for horse that came up later, and never sooner than its last charge lets it.
static func ready_day(state: GameState, battle: Battle, code: String) -> int:
	var joined := int(battle.ground.joined_day)
	var formed := int(battle.ground.formed_day.get(code, joined))
	var r := Units.record(state, code)
	return maxi(joined if formed <= joined else formed + 1, (r.tie.charge.ready_day if r.tie.charge != null else 0) if r != null else 0)


## `code` charged on `day`: it regroups the next, and may charge the day after.
static func spent(repo: DataRepository, state: GameState, code: String, day: int) -> void:
	var r := Regiment.edit_of(state, code)
	if r != null:
		r.tie.charge = Regiment.Charge.new(BattleTactics.ready_after(repo, "charge", day))
