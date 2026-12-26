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


## `code`'s strength in `battle`. A foe's is the seers' estimate (Sight.about) in whole steps. An
## own unit out of the king's reach stands as its last report has it, before the first as it came (a
## battle that never counted it in: as it is).
static func of(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Reading:
	var out := Reading.new()
	if Units.is_foe(state, code) and not DevMode.on:
		var came := __brought(battle.book.personnel_entries, code, ["fit", "wounded"])
		out.estimate = true
		out.men = __stepped(repo, Sight.men_of(repo, state, code))
		out.brought = maxi(out.men, __stepped(repo, came))
		return out
	out.brought = __brought(battle.book.personnel_entries, code, ["fit"])
	var remote := not Units.is_foe(state, code) and out.brought > 0 and awaits_report(repo, state, code)
	var known := known_unit(repo, state, code) if remote else null
	# a round fought since the last word of it: what the king knows is no longer what stands
	out.stale = remote and battle.rounds > 0 and int(battle.last_resolved_day) > (known.day if known != null else -1)
	if remote and known == null:
		out.men = out.brought
		return out
	out.men = known.fit if remote else ArmySystem.fit_count(repo, state, code)
	out.brought = maxi(out.men, out.brought)
	var record := Units.record_or_start(repo, state, code)
	var morale := known.morale if remote else (record.morale if record != null else 0)
	out.shaken = morale <= int(repo.bal("battle_break_morale")) + int(repo.bal("battle_shaken_margin"))
	return out


## The men the map draws `code` with in no battle: a foe's as in one, in the seers' whole steps; an
## own unit's fit men, or, while word of its last battle is still on the road, what the king last
## heard. 0 for one with no fit man, who is not drawn.
static func men_drawn(repo: DataRepository, state: GameState, code: String) -> int:
	var fit := ArmySystem.fit_count(repo, state, code)
	if fit == 0 or DevMode.on:
		return fit
	if Units.is_foe(state, code):
		return __stepped(repo, Sight.men_of(repo, state, code))
	if not awaits_report(repo, state, code):
		return fit
	var known := known_unit(repo, state, code)
	if known != null:
		return known.fit
	var last: BattleRecord = null
	for record: BattleRecord in state.battle_records.values():
		if record.participants.any(func(unit: Variant) -> bool: return unit.code == code) \
				and (last == null or record.battle_id > last.battle_id):
			last = record
	var came := __brought(last.entries, code, ["fit"]) if last != null else 0
	return came if came > 0 else fit


## What the crown knows of the foe on `side` once a battle is over, out of its record
## (BattleReport.snapshot): what he brought and how many fled, unit by unit in the same whole steps as
## his bar; the dead and the wounded as our men count them on the field, a span; the captured as they
## are, for the crown holds them. A record that does not say who fled leaves `fled` out.
static func of_record(repo: DataRepository, record: BattleRecord, side: String) -> Dictionary:
	var foe := record.personnel.side(side)
	var out := {"dead": fallen(repo, foe.dead), "wounded": fallen(repo, foe.wounded),
		"captured": foe.captured, "brought": 0}
	for unit in record.participants:
		if unit.side == side:
			out["brought"] += __stepped(repo, __brought(record.entries, unit.code, ["fit", "wounded"]))
			if unit.fled != null:
				out["fled"] = int(out.get("fled", 0)) + __stepped(repo, int(unit.fled))
	return out


## The units of the foe on `side` that our men met hand to hand in a battle, out of its record's rounds,
## code -> true. One that only shot from behind his line, or never came to blows, is not among them.
static func met_in_record(record: BattleRecord, side: String) -> Dictionary:
	var out := {}
	for event: Dictionary in record.events:
		if event.get("kind", "") == "round":
			for pair: Dictionary in event.get("pairs", []):
				for code in LinePair.from_dict(pair).fighters(side):
					out[code] = true
	return out


## `men` of the foe who fell, dead or wounded, as our own men count them on the field: {lo, hi}.
static func fallen(repo: DataRepository, men: int) -> Dictionary:
	var span := SpySystem.estimate(repo, men, int(repo.bal("battle_foe_estimate_quality")), 0,
		SpySystem.fact_of(repo, "foe_losses").round_to)
	return {"lo": int(span[0]), "hi": int(span[1])}


## The men of `code` in these `states` when it came to the battle with these `entries` (BattleReport.enroll).
static func __brought(entries: Dictionary[String, BattleRecord.PersonnelEntry], code: String,
		states: Array[String]) -> int:
	var out := 0
	for entry: BattleRecord.PersonnelEntry in entries.values():
		if entry.unit_code == code:
			for state: String in states:
				out += int(entry.counts[state])
	return out


## `men` as the crown reckons a foe it sees, to the nearest of the steps a full unit is counted in;
## never under one step for a unit with men.
@warning_ignore("integer_division")  # whole men
static func __stepped(repo: DataRepository, men: int) -> int:
	if men <= 0:
		return 0
	var full := int(repo.bal("battle_unit_full_men"))
	var steps := int(repo.bal("battle_foe_strength_steps"))
	var about := Sight.about(repo, men, int(repo.bal("player_sight_estimate_quality")), 0)
	return clampi((about * steps + full / 2) / full, 1, steps) * full / steps


## Shared by the map's regiment card and the military panel: remote live losses are private.
static func awaits_report(repo: DataRepository, state: GameState, code: String) -> bool:
	if state == null or local_unit(repo, state, code): return false
	for battle: Battle in state.battles:
		for side: String in Battle.SIDES:
			if code in battle.side(side).units: return true
	for record: BattleRecord in state.battle_records.values():
		var involved := false
		for row in record.participants:
			if row.code == code: involved = true
		if not involved: continue
		var received := false
		for report in state.king_state.battle_reports:
			if report.details != null and report.details.battle_id == record.battle_id: received = true
		if not received: return true
	return false


## What the king knows of `code`: how it stands, or, while its report has not come, the last
## reading he has of it; null for none.
static func known_unit(repo: DataRepository, state: GameState, code: String) -> KingReport.UnitReading:
	var entry := Units.record_or_start(repo, state, code)
	if not awaits_report(repo, state, code):
		var now := KingReport.UnitReading.new()
		now.fit = MilitaryRoster.fit(state, code)
		now.wounded = MilitaryRoster.living(state, code) - now.fit
		now.morale = entry.morale if entry != null else 0
		now.supplies = entry.supplies if entry != null else 0
		now.day = state.absolute_day()
		return now
	var known: KingReport.UnitReading = null
	for report in state.king_state.battle_reports:
		var reading: KingReport.UnitReading = report.unit_readings.get(code)
		if reading != null and (known == null or reading.day > known.day):
			known = reading.clone() as KingReport.UnitReading
	return known


## Whether the king sees unit `code` with his own eyes: he is by it, or it is his and he is at the
## battle it fights in.
static func local_unit(repo: DataRepository, state: GameState, code: String) -> bool:
	var unit := Units.record_or_start(repo, state, code)
	return unit != null and (MapCoords.within_m(KingSystem.position(state),
		unit.at(), int(repo.bal("king_command_radius_m")))
		or KingSystem.attends_battle_of(repo, state, code))
