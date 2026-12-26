class_name BattleDay
extends RefCounted
## The day of the battles as the day's loop steps it: what the morning settles for all of them, the storm of a
## besieged town among it, and then each battle a step.


## The day's battles: contacts, then one round for every battle in id
## order, then who leaves and which battles end; then today's delivered
## stances take hold. Returns the day's events, for the battle report:
## {kind: "start", battle_id, att, def, town, place_x_m, place_y_m},
## {kind: "join", battle_id, code, side},
## {kind: "declined", ...} (`_decline`),
## {kind: "round", battle_id, round, att_power, def_power, odds, roll, eff, tier
##  (the day's one outcome, BattlePairs.verdict), pairs (each fight resolved, BattlePairs.resolve),
##  results (apply_round's), left [{code, side, why}], att, def (who fought it,
##  before anyone left), town, place_x_m, place_y_m} and
## {kind: "end", battle_id, why ("rout_attacker" / "rout_defender" / "emptied" /
##  "rounds": a draw / "withdrawn": the foes' host went home / "truce", "terms_foe",
##  "terms_crown": the envoys agreed, BattleEnvoys.ENDS), winner ("att" / "def" / ""), att, def (the survivors), rounds,
##  town, place_x_m, place_y_m}.
static func prepare_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	for battle: Battle in Battle.edit_all(state):
		BattleRules.freeze(repo, state, battle)
		BattleFormation.ensure(battle)
		BattleDeployment.deploy_day(repo, state, battle)
	events.append_array(BattleMerge.day(repo, state))
	BattleRetreat.withdraw_homeward(repo, state, events)
	SiegeStorm.day(repo, state, events)
	BattleContacts.detect(repo, state, events, ArmyTasks.besiegers(state))
	for battle: Battle in Battle.edit_all(state):
		SiegeStorm.close_in(repo, state, battle)
	return events


## One step of a battle. Before its lines first stand, the companies are brought into order
## (MilitaryReorganization), which may take more than one call.
static func step(repo: DataRepository, state: GameState, battle_id: int) -> BattleSystem.Step:
	var battle := Battle.by_id(state, battle_id)
	if battle != null and battle.pending_round == null and not battle.ground.cells_version > 0:
		var admission := MilitaryReorganization.reconcile(repo, state)
		if not admission.is_ok():
			return BattleSystem.Step.stopped(admission.error)
		if admission.status == Progress.RUNNING:
			return BattleSystem.Step.new()
	return BattleSystem.step_battle(repo, state, battle_id)


## Non-interactive battle arithmetic helper. The game uses TickEngine's
## transaction and confirms all contacts before invoking step.
static func settle_day(repo: DataRepository, state: GameState) -> Array:
	if state.day_resolution != null:
		return []  # an active daily transaction exclusively owns battle stepping
	var events := prepare_day(repo, state)
	var order: Array = state.battles.map(func(b: Battle) -> int: return b.id)
	order.sort()
	for id: int in order:
		var result := step(repo, state, id)
		if not result.is_ok():
			events.append({"kind": "error", "battle_id": id, "reason": result.error})
			return events
		events.append_array(result.events)
	BattleSystem.finish_day(repo, state)
	return events
