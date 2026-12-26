class_name HostSieges
extends RefCounted
## The sieges' day: the hosts' deployments, the reserve behind its main host, each host's siege or
## the town it holds, then the crown's own sieges. What a day before a town does to it is
## SiegeSystem's; here stands what a host does about it.


## The sieges' day, run once a day right AFTER BattleDay.settle_day (an
## assault is in that day's `battle_events`). In order:
##  1. a reserve follows its main host: out of a SIEGE when it goes home
##     (WITHDRAW, RETREAT) or takes the town (HOLD), out of a HOLD when it goes
##     home;
##  2. each town's siege, by its leading host (SiegeGround.lead_of; every besieger joins
##     the town's one record, SiegeOpening.ensure_for — a reserve that sat down
##     first opened it — and a reserve beside its main host adds its columns): the town no longer the
##     crown's → the besiegers WITHDRAW (no capture); today's
##     storm: won, by a round that takes the walls (a tier `breach`) or by the besiegers
##     keeping the field, the town falls, but while a defender is still on its feet
##     the storm is owed again tomorrow; over and not won, it is thrown back and the
##     ladders are lost; with no fit defenders left a real column must reach its
##     gate to occupy it; else the men's work, the blockade and hunger,
##     and when the leading host wants to storm (SiegeStorm.wanted) an assault is
##     owed, armed for tomorrow's battles (the flag stands while the assault's battle lasts,
##     and an owed assault that found no battle is tried again the next day);
##  3. a HOLD host whose town's manor another house holds again (taken back),
##     or with no live column left, RETREATs; a host that took a town and
##     holds it no more gives the manors back (liberated);
##  4. a host that left its siege any other way (beaten, hungry: EnemyAi) has
##     it told once as lifted.
## Every mode change is HostMind.set_mode's, its host_mode event ({type}) among
## the returned events. The siege's own events: {kind, host, town, day,
## ...}: siege_begin and siege_day {attack, defend, starving, ways, closed},
## {open_share, stores} (SiegeBlockade.day; stores 0 for a crown town, whose
## food is TownStores), siege_breached, siege_ladders (they are ready), siege_starving,
## siege_repulsed {ladders: some were lost}, siege_fallen {days, reason,
## garrison_out}, siege_lifted {why}, siege_liberated {why};
## after a siege_fallen, its cost (DefeatSystem.on_town_lost: defeat_town_lost).
static func settle_day(repo: DataRepository, state: GameState, battle_events: Array = []) -> Array:
	var events: Array = []
	var besieged := TownMilitia.listed(state)
	EnemyHostMarch.ensure_deployments(repo, state, events)
	if state.ai_hosts.is_empty():
		events.append_array(TownMilitia.stand_down(repo, state, besieged))
		events.append_array(TownMilitia.send_back(repo, state))
		return events
	follow_main(repo, state, events)
	for h: String in HostMind.host_codes(state):
		var mind := HostMind.of(state, h)
		var mode := mind.mode
		if mode == HostMind.MODE_SIEGE:
			var town := mind.target_id
			if SiegeGround.lead_of(repo, state, town) == h or mind.target_kind != HostMind.KIND_TOWN:
				for x: String in SiegeSystem.siege_day(repo, state, h, "", battle_events, events):
					EnemyAi.march_host(repo, state, x)
		elif mode == HostMind.MODE_DEPLOYING:
			continue
		elif mode == HostMind.MODE_HOLD:
			__hold_day(repo, state, h, events)
		else:
			if SiegeSystem.occupation_of_host(state, h) != null:
				SiegeSystem.liberate(repo, state, h, mode.to_lower(), events)
			if HostMind.of(state, h).siege_id != "":
				SiegeSystem.lifted(repo, state, h, mode.to_lower(), events)
	SiegeSystem.crown_sieges(repo, state, battle_events, events)
	# a siege over, its militia stand down and its woken units go back
	events.append_array(TownMilitia.stand_down(repo, state, besieged))
	events.append_array(TownMilitia.send_back(repo, state))
	return events


## A reserve follows its main host: out of a SIEGE when the main host goes
## home (WITHDRAW, RETREAT) or holds the town it took (HOLD); out of a HOLD
## when the main host goes home. Run by settle_day and again at the end of
## EnemyAi.step_day, so a reserve follows its main host home the SAME day,
## before the day's battles (a host going home strikes no more blows).
static func follow_main(repo: DataRepository, state: GameState, events: Array) -> void:
	var lead := HostMind.main_host(repo, state)
	if lead == "":
		return
	var main_mode: String = state.ai_hosts[lead].mode
	for h: String in HostMind.host_codes(state):
		if HostMind.role_of(repo, state, h) != RaidHost.ROLE_RESERVE:
			continue
		var mode: String = state.ai_hosts[h].mode
		if mode == HostMind.MODE_SIEGE and main_mode == HostMind.MODE_HOLD:
			HostMind.set_mode(state, h, HostMind.MODE_HOLD, "holds the town with the main host", events)
			Siege.drop(state, h)
		elif mode in [HostMind.MODE_DEPLOYING, HostMind.MODE_SIEGE, HostMind.MODE_HOLD] and main_mode in [HostMind.MODE_WITHDRAW, HostMind.MODE_RETREAT]:
			BattleRetreat.send_host_home(repo, state, h, main_mode, "the main host is going home", events)


## A HOLD host: when the town's manor is another house's again (taken back)
## or it has no live column left to hold it, it RETREATs and gives back what
## it took.
static func __hold_day(repo: DataRepository, state: GameState, h: String, events: Array) -> void:
	var town: String = state.ai_hosts[h].target_id
	var why := ""
	var occ := SiegeSystem.occupation_of_host(state, h)
	var house := occ.house if occ != null else ""
	var cell := MapManors.target_cell(repo, HostMind.KIND_TOWN, town)
	if house != "" and cell >= 0 and occ.took_cell(cell) and MapManors.owner_of(repo, state, cell) != house:
		why = "the town was taken back"
	elif ArmySystem.live_regiments(repo, state, h).is_empty():
		why = "no column left to hold the town"
	if why == "":
		return
	BattleRetreat.send_host_home(repo, state, h, HostMind.MODE_RETREAT, why, events)
	SiegeSystem.liberate(repo, state, h, "retreat", events)
