class_name ArmyPower
extends RefCounted
## A unit's fighting power: each arm's heads times its hidden monthly base,
## the training, morale and terrain factors, rounded once (spec
## 2026-09-17-regiment-state-design). Static and pure.

## --- Hidden strength (spec §5) ------------------------------------------

## A regiment's hidden value against an arm floats round its base, month by
## month: a hash of (regiment, arm, tick), never a draw from the kernel's
## RNG stream, so it is deterministic and moves no other seeded roll.
static func float_factor(repo: DataRepository, code: String, vs_arm: String, tick: int) -> int:
	var spread := int(repo.bal("army_float_permille"))
	return 1000 - spread + posmod(("%s|%s|%d" % [code, vs_arm, tick]).hash(), spread * 2 + 1)

## An arm's base, per mille: the mean over its matchups of (attack +
## defense) / 2, each scaled by the month's float — none (1000) for an empty
## code, a host the crown cannot know the float of (a supposed one).
static func arm_base(repo: DataRepository, code: String, arm: String, tick: int) -> int:
	var rows: Array = repo.army_matchups.get(arm, [])
	if rows.is_empty():
		return 1000
	var sum := 0
	for m: Dictionary in rows:
		var f := 1000 if code == "" else float_factor(repo, code, String(m["vs"]), tick)
		@warning_ignore("integer_division")  # whole per-mille: the arms' mean, then the float factor
		sum += (int(m["attack"]) + int(m["defense"])) / 2 * f / 1000
	@warning_ignore("integer_division")  # the arms' whole mean
	return sum / rows.size()

## A regiment's power where it stands, in the given stance ("defend" or
## "attack"): each arm's heads less its share of the wounded and the dead, times the arm's
## base, the training and morale factors and the terrain. 0 for a regiment
## without state.
static func power(repo: DataRepository, state: GameState, code: String, stance: String) -> int:
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return 0
	return power_on(repo, state, code, stance, ArmyTerrain.terrain_of(repo, reg, state), ArmyTerrain.works_of(repo, reg, state))


## power(), on a given ground: `terrain` (terrain_at's words) and `works`
## ("citadel", "walls", "town" or ""). The WAR ROOM's slip reads a regiment
## on ground it does not stand on (spec 2026-10-07-war-room-scale-hover §4.1).
static func power_on(repo: DataRepository, state: GameState, code: String, stance: String,
		terrain: String, works: String) -> int:
	var reg := Units.row(repo, code, state)
	var st := Units.record_or_start(repo, state, code)
	if reg.is_empty() or st.is_empty():
		return 0
	var fit := ArmySystem.fit_count(repo, state, code) - PrisonerBurden.guard_count(repo, state, code)
	var realm := ArmySystem.realm_of(repo, code, state)
	var base := power_of_arms(repo, reg, fit, int(st["training"]), int(st["morale"]), stance, terrain, works,
		code, 0 if state == null else state.tick, DevelopmentSystem.arm_permille(repo, state, realm))
	# Identity modifies the equipment-based result once, never the crew count.
	var quality := 1000 if state == null else int(MilitaryQuality.profile(repo, state, code)["power_permille"])
	@warning_ignore("integer_division")
	return base * quality / 1000


## The power of equipment `arms` (arm -> elements, a regiment's row will do) with
## `fit` of its heads fit, at a training and a morale, on a ground — the body
## of power_on, for a host with no state: the WAR ROOM's supposed enemy (spec
## 2026-10-07-war-room-annotations-and-planning-pieces §1.2). `float_code`
## names whose hidden monthly float to apply at `tick`; "" applies none.
## `dev_permille` (arm -> per mille, DevelopmentSystem.arm_permille) scales each
## arm's term inside the same pipeline, rounded once at the end; an arm it does
## not name, or {}, is 1000 (unchanged).
static func power_of_arms(repo: DataRepository, arms: Dictionary, fit: int, training: int, morale: int,
		stance: String, terrain: String, works: String, float_code := "", tick := 0,
		dev_permille: Dictionary = {}) -> int:
	return _power_of_counts(repo, arms, ArmySystem.personnel_capacity(repo, arms), fit, training, morale,
		stance, terrain, works, float_code, tick, dev_permille)


static func _power_of_counts(repo: DataRepository, arms: Dictionary, heads: int, fit: int,
		training: int, morale: int, stance: String, terrain: String, works: String,
		float_code := "", tick := 0, dev_permille: Dictionary = {}) -> int:
	if heads <= 0:
		return 0
	var training_f := int(repo.bal("army_training_base_permille")) + training * int(repo.bal("army_training_step_permille"))
	var morale_f := int(repo.bal("army_morale_base_permille")) + morale * int(repo.bal("army_morale_step_permille"))
	var total := 0
	for arm: String in repo.world_table("military", "unit_types"):
		var n := int(float(arms.get(arm, 0)))
		if n <= 0:
			continue
		# Carry precision through the chain (2026-09-17 review): the
		# naive n * fit / heads truncated to 0 whenever an arm's fit heads
		# were a small share of the regiment (a 1-ship fleet, a 1-gun
		# artillery train), which then zeroed every factor after it. Scale
		# the head-fraction up to milli-heads before applying the per-mille
		# factors, so each /1000 below loses at most a thousandth instead of
		# the whole value, and take the CEILING (not the floor) of the
		# division that removes the extra digit at the end, so any arm that
		# truly contributes something — even a lone ship at low training —
		# never rounds all the way down to 0 (every intermediate stays far
		# inside int64: heads <= ~4564, factors <= ~1500 each).
		@warning_ignore("integer_division")  # milli-heads, whole (see the note above)
		var p := n * fit * 1000 / heads
		@warning_ignore("integer_division")  # whole per-mille
		p = p * arm_base(repo, float_code, arm, tick) / 1000
		@warning_ignore("integer_division")  # whole per-mille
		p = p * training_f / 1000
		@warning_ignore("integer_division")  # whole per-mille
		p = p * morale_f / 1000
		@warning_ignore("integer_division")  # whole per-mille
		p = p * ArmyTerrain.terrain_factor(repo, terrain, arm, stance, works) / 1000
		# The development factor joins here, so the one ceiling below rounds it
		# with the milli-head digit (1000 changes nothing).
		var dev := maxi(0, int(dev_permille.get(arm, 1000)))
		@warning_ignore("integer_division")  # the ceiling of the milli-head digit and the per-mille
		total += (p * dev + 999999) / 1000000
	return total


## The attacker's power in the attack stance over both sides' powers, each on
## its own ground, as a float for a single pair. A battle's round is
## BattleSystem (spec 2026-10-07-enemy-ai-and-battle §4.2), which sums whole
## sides and settles in per mille with the same height factor (spec
## 2026-09-19-map3d-heights §2): the higher side's power is scaled up and the
## lower side's down by the same height_factor.
static func battle_odds(repo: DataRepository, state: GameState, attacker_code: String, defender_code: String) -> float:
	var delta := ArmyTerrain.elevation_of(repo, Units.row(repo, attacker_code, state), state) \
		- ArmyTerrain.elevation_of(repo, Units.row(repo, defender_code, state), state)
	@warning_ignore("integer_division")  # whole power, per-mille height factor
	var a := power(repo, state, attacker_code, "attack") * ArmyTerrain.height_factor(repo, delta) / 1000
	@warning_ignore("integer_division")  # whole power, per-mille height factor
	var d := power(repo, state, defender_code, "defend") * ArmyTerrain.height_factor(repo, -delta) / 1000
	if a + d <= 0:
		return 0.5
	return float(a) / float(a + d)

## Explicit hypothetical personnel preview; production power reads equipment.
static func power_of_personnel(repo: DataRepository, people: Dictionary, fit: int, training: int,
		morale: int, stance: String, terrain: String, works: String) -> int:
	var heads := 0
	for arm: String in repo.world_table("military", "unit_types"):
		heads += int(people.get(arm, 0))
	return _power_of_counts(repo, people, heads, fit, training, morale, stance, terrain, works)
