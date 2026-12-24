class_name KnownStrength
extends RefCounted
## What the crown knows of a unit's strength in a battle: the one number its block and its bar on
## the map are both drawn from, so counting the men drawn never tells more than the bar. And, once the
## battle is over, what its report may tell of the foe: his numbers, and which of his units were met.


class Reading:
	var men := 0  ## the men it has: an own unit's fit men, a foe's as the crown reckons them
	var brought := 0  ## the men it brought to the battle, reckoned the same way
	var estimate := false  ## a foe's: a step count, never a head count
	var stale := false  ## an own unit that has fought since the king last had word of it
	var shaken := false  ## an own unit close to breaking, as far as the king knows


## `code`'s strength in `battle`. A foe's is the seers' estimate (Sighting.about) in whole steps. An
## own unit out of the king's reach stands as its last report has it, before the first as it came (a
## battle that never counted it in: as it is).
static func of(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Reading:
	var out := Reading.new()
	if ArmySystem.is_foe(state, code) and not Intel.dev_all:
		var came := __brought(battle.get("personnel_entries", {}), code, ["fit", "wounded"])
		out.estimate = true
		out.men = __stepped(repo, Sighting.men_of(repo, state, code))
		out.brought = maxi(out.men, __stepped(repo, came))
		return out
	out.brought = __brought(battle.get("personnel_entries", {}), code, ["fit"])
	var remote := not ArmySystem.is_foe(state, code) and out.brought > 0 and BattlePresentation.awaits_report(repo, state, code)
	var known := BattlePresentation.known_unit(repo, state, code) if remote else {}
	# a round fought since the last word of it: what the king knows is no longer what stands
	out.stale = remote and int(battle.get("rounds", 0)) > 0 and int(battle.get("last_resolved_day", -1)) > int(known.get("day", -1))
	if remote and known.is_empty():
		out.men = out.brought
		return out
	out.men = int(known["fit"]) if remote else ArmySystem.fit_count(repo, state, code)
	out.brought = maxi(out.men, out.brought)
	var record := Units.record_or_start(repo, state, code)
	var morale := int(known["morale"]) if remote else (record.morale if record != null else 0)
	out.shaken = morale <= int(repo.bal("battle_break_morale")) + int(repo.bal("battle_shaken_margin"))
	return out


## What the crown knows of the foe on `side` once a battle is over, out of its record
## (BattleReport.snapshot): what he brought and how many fled, unit by unit in the same whole steps as
## his bar; the dead and the wounded as our men count them on the field, a span; the captured as they
## are, for the crown holds them. A record that does not say who fled leaves `fled` out.
static func of_record(repo: DataRepository, record: Dictionary, side: String) -> Dictionary:
	var foe: Dictionary = record["personnel"][side]
	var out := {"dead": fallen(repo, int(foe["dead"])), "wounded": fallen(repo, int(foe["wounded"])),
		"captured": int(foe["captured"]), "brought": 0}
	for unit: Dictionary in record["participants"]:
		if unit["side"] == side:
			out["brought"] += __stepped(repo, __brought(record["entries"], unit["code"], ["fit", "wounded"]))
			if unit.has("fled"):
				out["fled"] = int(out.get("fled", 0)) + __stepped(repo, int(unit["fled"]))
	return out


## The units of the foe on `side` that our men met hand to hand in a battle, out of its record's rounds,
## code -> true. One that only shot from behind his line, or never came to blows, is not among them.
static func met_in_record(record: Dictionary, side: String) -> Dictionary:
	var out := {}
	for event: Dictionary in record["events"]:
		if event.get("kind", "") == "round":
			for pair: Dictionary in event.get("pairs", []):
				for code: String in BattlePairs.fighters(pair, side):
					out[code] = true
	return out


## `men` of the foe who fell, dead or wounded, as our own men count them on the field: {lo, hi}.
static func fallen(repo: DataRepository, men: int) -> Dictionary:
	var span := SpySystem.estimate(repo, men, int(repo.bal("battle_foe_estimate_quality")), 0,
		int((repo.intel_facts.get("foe_losses", {}) as Dictionary).get("round_to", 1)))
	return {"lo": int(span[0]), "hi": int(span[1])}


## The men of `code` in these `states` when it came to the battle with these `entries` (BattleReport.enroll).
static func __brought(entries: Dictionary, code: String, states: Array[String]) -> int:
	var out := 0
	for entry: Dictionary in entries.values():
		if entry["unit_code"] == code:
			for state: String in states:
				out += int(entry["counts"][state])
	return out


## `men` as the crown reckons a foe it sees, to the nearest of the steps a full unit is counted in;
## never under one step for a unit with men.
@warning_ignore("integer_division")  # whole men
static func __stepped(repo: DataRepository, men: int) -> int:
	if men <= 0:
		return 0
	var full := int(repo.bal("battle_unit_full_men"))
	var steps := int(repo.bal("battle_foe_strength_steps"))
	var about := Sighting.about(repo, men, int(repo.bal("player_sight_estimate_quality")), 0)
	return clampi((about * steps + full / 2) / full, 1, steps) * full / steps
