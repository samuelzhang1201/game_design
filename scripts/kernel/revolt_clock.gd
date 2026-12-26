class_name RevoltClock
extends RefCounted
## Whom time works against in a revolt (COUNCIL_SYSTEM.md, "Open revolt"): the realm waits so long for a
## king who gets nowhere, and each field their host loses costs the lords who rose some of their heart.
## Figures: revolt_patience_days, revolt_first_warning_days, revolt_last_warning_days and
## revolt_defeat_commitment in data/council/balance.csv.


## The day of an open revolt: the king is told when the realm's patience runs low.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var left := days_left(repo, state)
	if left in [int(repo.bal("revolt_first_warning_days")), int(repo.bal("revolt_last_warning_days"))]:
		MissiveLog.add(repo, state, RealmLetters.revolt_drags_on(repo, state, left))


## The days the realm still waits for the king; 0 or less, it waits no longer. Counted from his last
## success: a chief town of a province in arms that he holds now, from the day he took it, or a province
## that came home since they rose; with neither, from the day they rose.
static func days_left(repo: DataRepository, state: GameState) -> int:
	var ours := repo.resolve_realm("player_realm")
	var last := state.revolt.day
	for town: String in state.occupations:
		var province := repo.province_of_burg(town)
		if state.occupations[town].occupier == ours and province != "" and repo.provinces[province].capital_burg == town \
				and MapOwnership.owner_of(repo, state, province) == state.revolt.realm:
			last = maxi(last, state.occupations[town].day)
	for moved in state.territory_log:   # it knows the month, not the day: the month's last counts
		if moved.from == state.revolt.realm and moved.to == ours and moved.tick >= Calendar.tick_of_day(state.revolt.day):
			last = maxi(last, mini(Calendar.absolute_day(moved.tick), state.absolute_day()))
	return last + int(repo.bal("revolt_patience_days")) - state.absolute_day()


## `host` was beaten in the battle that `end` closes (WarBeats). If it is the rebels', those of a house in
## arms who stand with the faction for all to see go less far from today. One it leaves cold goes home as any
## other (FactionCourse), and his house after him (Revolts). A storm of theirs that a town threw back costs
## nothing: its walls did that, not the king.
static func note_beaten(repo: DataRepository, state: GameState, host: String, end: Dictionary) -> void:
	if state.revolt == null or not state.revolt.is_open() or state.revolt.host != host or __is_a_storm_of(state, host, end):
		return
	var f := state.factions[state.revolt.faction]
	for who in f.member_ids():
		if not f.members[who].hidden and (state.characters[who] as Character).family_name in state.revolt.houses:
			FactionSystem.commit(state, state.revolt.faction, who, int(repo.bal("revolt_defeat_commitment")),
				Msg.make("faction.reason.field_lost"))


static func __is_a_storm_of(state: GameState, host: String, end: Dictionary) -> bool:
	return end["town"] != "" and (end["att"] as Array).any(func(code: String) -> bool:
		return state.foes.has(code) and state.foes[code].host == host)
