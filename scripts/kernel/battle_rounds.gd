class_name BattleRounds
extends RefCounted
## A battle's arithmetic: tiers and odds, each unit's action and strength, a
## side's power, and a round's losses split and apportioned in whole men.
## Static and pure; BattleSystem runs the rounds, BattlePairs says who bears what.

## The roll's pull on the odds, per mille: odds + (roll - 500) x variance / 1000,
## held to 0..1000.
static func eff_permille(odds_permille_value: int, roll_value: int, variance_permille: int) -> int:
	@warning_ignore("integer_division")  # whole per-mille
	return clampi(odds_permille_value + (roll_value - 500) * variance_permille / 1000, 0, 1000)


## The outcome row (`data/battle/battle_outcomes.csv`) with eff_min <= eff < eff_max;
## 1000 belongs to the last row. {} with no table.
static func tier_of(repo: DataRepository, eff: int) -> Dictionary:
	var rows := repo.battle_outcomes
	for row: Dictionary in rows:
		if eff >= int(row["eff_min"]) and eff < int(row["eff_max"]):
			return row
	return {} if rows.is_empty() else rows.back()


## The attacker's share of the two sides' power, per mille; 500 when neither
## side has any.
static func odds_permille(attack_power: int, defend_power: int) -> int:
	if attack_power + defend_power <= 0:
		return 500
	@warning_ignore("integer_division")  # whole per-mille
	return 1000 * attack_power / (attack_power + defend_power)


## What `code` does in its battle today: its task's action, else its side's. A unit held in reserve
## holds until it is committed or has a task of its own.
## Pending personnel retries use the actual actions frozen with their casualty plan.
static func unit_action(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Dictionary:
	var saved: Dictionary = battle.get("pending_round", {}).get("unit_actions", {}).get(code, {})
	if not saved.is_empty():
		return saved.duplicate(true)
	if not (battle.get("pending_round", {}) as Dictionary).is_empty() and not battle["pending_round"].has("unit_actions"):
		var kind := BattleOrders.kind(battle, BattleRules.side_of(battle, code))
		return {"kind": kind, "task_id": "", "reason": Msg.make("battle.reason.legacy_round")}
	var action := BattleTaskSystem.combat_action(repo, state, battle, code)
	if action["kind"] == "attack" and (ArmySystem.fit_count(repo, state, code) <= 0 or not can_attack(repo, state, code)):
		action["kind"] = "hold"
		action["reason"] = Msg.make("battle.reason.task_holds")
	if action["kind"] == "attack" and action["task_id"] == "" and battle.get("reserves", {}).has(code):
		action["kind"] = "hold"
		action["reason"] = battle["reserves"][code]["reason"]
	if action["kind"] == "attack" and not action.has("pursuit_target") and BattleRanged.defends(repo, state, battle, code):
		action["kind"] = "hold"
		action["reason"] = Msg.make("battle.reason.ranged_defends")
		action["close_defence"] = true
	return action


## `battle[side]` in order without the units still forming or standing off:
## they neither deal nor take a round.
static func participants(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> Array:
	return (battle[side] as Array).filter(func(code: String) -> bool:
		return Msg.is_blank(BattleDeployment.standing_off(repo, state, battle, code)))


## The supplies `code` eats today.
static func bite_of(repo: DataRepository, state: GameState, code: String) -> int:
	return ArmyStores.day_bite(ArmyStores.supply_use(repo, Units.row(repo, code, state), state), state.day)


## Whether `code` carries the day's food and what an attack takes besides.
static func can_attack(repo: DataRepository, state: GameState, code: String) -> bool:
	var bite := bite_of(repo, state, code)
	return int(Units.record(state, code).get("supplies", 0)) >= bite + attack_supply(repo, bite)


static func attack_supply(repo: DataRepository, bite: int) -> int:
	@warning_ignore("integer_division")
	return (bite * int(repo.battle_orders["attack"]["extra_supply_permille"]) + 999) / 1000


## One side's power: each regiment's ArmyPower.power in the attack or defend
## stance on the ground it stands on, scaled by the height factor against the
## MEAN height of `enemy_codes` (none given: no height factor); a DEFENDING
## regiment's power is further scaled by its stance's defence_permille
## (`stance_fn` is a Callable code -> stance name; an unknown stance is 1000).
static func side_power(repo: DataRepository, state: GameState, codes: Array, stance_fn: Callable,
		attacking: bool, enemy_codes: Array = []) -> int:
	var total := 0
	for raw: Variant in codes:
		var battle := BattleSystem.battle_of(state, String(raw))
		var active_attack := attacking
		if not battle.is_empty():
			var action := unit_action(repo, state, battle, String(raw))
			if action["task_id"] != "" or action["kind"] == "retreat" or action.get("close_defence", false) or action.get("living_hold", false):
				active_attack = action["kind"] == "attack"
		var result := unit_strength(repo, state, String(raw), stance_fn, active_attack, enemy_codes)
		if result.has("error"):
			return 0
		total += int(result["power"])
	return total


static func unit_strength(repo: DataRepository, state: GameState, code: String, stance_fn: Callable,
		attacking: bool, enemy_codes: Array = []) -> Dictionary:
	var battle := BattleSystem.battle_of(state, code)
	var action: Dictionary = {} if battle.is_empty() else unit_action(repo, state, battle, code)
	if not action.is_empty() and (action["task_id"] != "" or action["kind"] == "retreat" or action.get("close_defence", false) or action.get("living_hold", false)):
		attacking = action["kind"] == "attack"
	var factors: Array[Dictionary] = []
	var enemy_m := 0
	for enemy: String in enemy_codes:
		enemy_m += ArmyTerrain.elevation_of(repo, Units.row(repo, enemy, state), state)
	if not enemy_codes.is_empty():
		@warning_ignore("integer_division")
		enemy_m /= enemy_codes.size()
		var delta := ArmyTerrain.elevation_of(repo, Units.row(repo, code, state), state) - enemy_m
		factors.append({"source": "ground:height", "category": "formation_terrain",
			"permille": ArmyTerrain.height_factor(repo, delta), "reason": Msg.make("battle.reason.height")})
		factors.append(BattleMatchup.factor(repo, state, code, enemy_codes, attacking))
	if not attacking:
		var stance := String(stance_fn.call(code)) if stance_fn.is_valid() else BattleSystem.stance_of(state, code)
		factors.append({"source": "stance:defence", "category": "formation_terrain",
			"permille": int(BattleSystem.stance_row(repo, stance).get("defence_permille", 1000)), "reason": Msg.make("battle.reason.stance_defence")})
		factors.append({"source": "camp:defence", "category": "formation_terrain",
			"permille": CampSystem.defence_factor(repo, state, code), "reason": Msg.make("battle.reason.camp")})
	if not battle.is_empty():
		factors.append_array(BattleEvents.factors(state, battle, code))
		var kind := String(action["kind"])
		var row: Dictionary = repo.battle_orders.get(kind, {})
		if BattleTacticUse.of(battle, code) != "" and kind != "retreat" and not enemy_codes.is_empty():
			factors.append(BattleTacticUse.factor(repo, state, battle, code, String(enemy_codes[0])))
		else:
			factors.append({"source": "order:" + kind, "category": "action",
				"permille": int(row.get("attack_permille" if attacking else "defence_permille", 1000)),
				"reason": action["reason"]})
	return BattleStrength.unit(repo, state, code, attacking, factors)


## A side's `fit` heads lost at `loss_permille`, and the lost part's split:
## {lost, wounded, dead} with lost = fit x permille / 1000, wounded = lost x
## share / 1000 and dead the rest.
static func split_losses(fit: int, loss_permille: int, wounded_share_permille: int) -> Dictionary:
	@warning_ignore("integer_division")  # whole heads
	var lost := maxi(0, fit) * loss_permille / 1000
	@warning_ignore("integer_division")  # whole heads
	var wounded := lost * wounded_share_permille / 1000
	return {"lost": lost, "wounded": wounded, "dead": lost - wounded}


## `total` shared out over `weights` by largest remainder (the method of
## MapManors.apportion, in whole numbers only): each gets the floor of its
## share, the units left go to the largest remainders, ties to the earlier
## index. All zeros when there is nothing to give or no weight to give by.
static func apportion(weights: Array, total: int) -> Array:
	var out: Array = []
	var sum := 0
	for w: Variant in weights:
		sum += maxi(0, int(w))
	out.resize(weights.size())
	out.fill(0)
	if total <= 0 or sum <= 0:
		return out
	var rem: Array = []
	var given := 0
	for i in weights.size():
		var share := total * maxi(0, int(weights[i]))
		@warning_ignore("integer_division")  # the floor of the share
		out[i] = share / sum
		rem.append(share % sum)
		given += int(out[i])
	var order: Array = range(weights.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return a < b if rem[a] == rem[b] else rem[a] > rem[b])
	for k in total - given:
		out[order[k]] += 1
	return out


## The state entry a round writes: a foe's own, else the player's regiment's
## (seeded if it has none yet); {} for a code that is neither.
static func _entry_of(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	if ArmySystem.is_foe(state, code):
		return state.foes[code]
	ArmySystem.ensure(repo, state)
	return state.regiments.get(code, {})


## Plan both sides before committing any casualties or morale. A failed originating population
## write leaves the entire round untouched. `tier` names what `side` loses, and may name it for a
## unit: `unit_loss_permille`, `unit_morale` (whole points) and `unit_morale_permille` (a share of
## the side's).
static func _plan_side(repo: DataRepository, state: GameState, codes: Array, side: String, tier: Dictionary,
		reason: Variant, out: Dictionary, orders: Array[MenMove.OfUnit], stance_fn: Callable) -> Dictionary:
	var side_rate := int(tier.get("attacker_loss_permille" if side == "att" else "defender_loss_permille", 0))
	var groups := {}   # who shares one loss: a unit with its own morale stands alone, others by their rate
	for code: String in codes:
		var rate := int(tier.get("unit_loss_permille", {}).get(code, side_rate))
		var key: Variant = code if tier.get("unit_morale", {}).has(code) else rate
		groups.get_or_add(key, {"rate": rate, "codes": []})["codes"].append(code)
	for key: Variant in groups:
		var result := __plan_group(repo, state, groups[key]["codes"], int(groups[key]["rate"]), side, tier, reason, out, orders, stance_fn)
		if result.has("error"):
			return result
	return {"status": "planned"}


static func __plan_group(repo: DataRepository, state: GameState, codes: Array, loss_permille: int, side: String,
		tier: Dictionary, reason: Variant, out: Dictionary, orders: Array[MenMove.OfUnit], stance_fn: Callable) -> Dictionary:
	var side_morale := int(tier.get("attacker_morale" if side == "att" else "defender_morale", 0))
	var unit_morale: Dictionary = tier.get("unit_morale_permille", {})
	var fits: Array = []
	var total_fit := 0
	for code: String in codes:
		var entry := Units.record(state, code)
		if entry.is_empty() or not state.military_rosters.has(code):
			return {"error": Msg.diag("battle_system.battle_participant_no_active_personnel", {"detail": code})}
		var ids: Array = state.military_rosters[code].cohort_ids
		if ids.is_empty():
			return {"error": Msg.diag("battle_system.battle_participant_no_personnel_cohorts", {"detail": code})}
		for id: String in ids:
			if not state.military_cohorts.has(id):
				return {"error": Msg.diag("battle_system.battle_participant_missing_personnel_cohort", {"detail": id})}
		var fit := MilitaryRoster.fit(state, code)
		fits.append(fit)
		total_fit += fit
	var split := split_losses(total_fit, loss_permille, int(tier.get("wounded_share_permille", 0)))
	var lost_each := apportion(fits, int(split["lost"]))
	var wounded_each := apportion(lost_each, int(split["wounded"]))
	for i: int in codes.size():
		var code := String(codes[i])
		var entry := Units.record(state, code)
		var wounded := int(wounded_each[i])
		var dead := int(lost_each[i]) - wounded
		if wounded > 0:
			orders.append(MenMove.OfUnit.new(code, "fit", "wounded", wounded))
		if dead > 0:
			orders.append(MenMove.OfUnit.new(code, "fit", "dead", dead))
		var before := int(entry.get("morale", 0))
		var fall := int(tier.get("unit_morale", {}).get(code, side_morale))
		if fall < 0 and unit_morale.has(code):
			@warning_ignore("integer_division")
			fall = fall * int(unit_morale[code]) / 1000
		if fall < 0 and stance_fn.is_valid():
			@warning_ignore("integer_division")
			fall = fall * int(BattleSystem.stance_row(repo, String(stance_fn.call(code))).get("morale_decay_permille", 1000)) / 1000
		var battle := BattleSystem.battle_of(state, code)
		if fall < 0 and not battle.is_empty():
			var row: Dictionary = repo.battle_orders.get(unit_action(repo, state, battle, code)["kind"], {})
			@warning_ignore("integer_division")
			fall = fall * int(row.get("morale_decay_permille", 1000)) / 1000
			if state.absolute_day() < int(battle.get("inspire_until", {}).get(BattleRules.side_of(battle, code), 0)):
				@warning_ignore("integer_division")
				fall = fall * int(repo.battle_orders.get("inspire", {}).get("inspire_morale_decay_permille", 1000)) / 1000
		out[code] = {"dead": dead, "wounded": wounded,
			"morale": clampi(before + fall, 0, 100) - before, "reason": reason}
	return {"status": "planned"}


## The round token is stable across saves, independent of surviving headcount.
## An exact retry returns its original result; conflicting reuse is refused.
static func apply_round(repo: DataRepository, state: GameState, codes_att: Array, codes_def: Array,
		tier: Dictionary, reason: Variant, stance_fn: Callable = Callable(), event_id: String = "") -> Dictionary:
	if event_id.strip_edges().is_empty() or Msg.is_blank(reason):
		return {"error": Msg.diag("battle_system.battle_round_needs_stable_event")}
	var att := codes_att.duplicate()
	var def := codes_def.duplicate()
	att.sort()
	def.sort()
	var seen: Dictionary = {}
	for code: String in att + def:
		if seen.has(code):
			return {"error": Msg.diag("battle_system.unit_cannot_participate_twice_same")}
		seen[code] = true
	var request := {"kind": "battle_round", "att": att, "def": def,
		"tier": tier.duplicate(true), "reason": reason}
	if state.military_events.has(event_id):
		var previous: Dictionary = state.military_events[event_id]
		if previous["request"] != request:
			return {"error": Msg.diag("battle_system.battle_round_id_was_already")}
		return previous["result"].duplicate(true)
	var out: Dictionary = {}
	var orders: Array[MenMove.OfUnit] = []
	for side: String in BattleSystem.SIDES:
		var planned := _plan_side(repo, state, att if side == "att" else def, side, tier, reason, out, orders, stance_fn)
		if planned.has("error"):
			return planned
	if not orders.is_empty():
		var applied := MilitaryRoster.transfer_units(repo, state, event_id + ":personnel", orders, reason)
		if applied.has("error"):
			return applied
	for code: String in out:
		var entry := Units.record(state, code)
		entry["morale"] = int(entry.get("morale", 0)) + int(out[code]["morale"])
	# Zero-loss rounds still consume their morale effect exactly once.
	state.military_events[event_id] = {"request": request, "result": out.duplicate(true)}
	return out
