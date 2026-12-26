class_name RevoltHostage
extends RefCounted
## The rebels' own whom the king holds (COUNCIL_SYSTEM.md, "Open revolt"): somebody who would go with
## one of them (data/council/revolt_kin.csv). While he is held their host stays in its camp for
## `revolt_hostage_days` from the rising (data/council/balance.csv) instead of its muster_days, once.
## The wait is the day the host is said to have begun to gather (HostMind.think_day), put off.


## On the day they rise: the host waits, if the king holds one of theirs.
static func hold_back(repo: DataRepository, state: GameState) -> void:
	if __holds_one(repo, state):
		HostMind.edit_of(state, state.revolt.host).think_on(__put_off(repo, state))


## The day of an open revolt: a host that waits for somebody the king no longer holds waits no longer.
static func step_day(repo: DataRepository, state: GameState) -> void:
	if __waits(repo, state) and not __holds_one(repo, state):
		let_loose(repo, state)


## The rebels' host has gathered long enough and sets out today, if it is still at its first muster. True
## when it was waiting.
static func let_loose(repo: DataRepository, state: GameState) -> bool:
	if not __waits(repo, state):
		return false
	HostMind.edit_of(state, state.revolt.host).think_on(state.absolute_day() - __muster_days(repo, state))
	return true


## The kin of a faction that is over without a war, whom the king still holds: he lets them go.
static func release(repo: DataRepository, state: GameState, faction: String) -> void:
	if state.revolt != null and state.revolt.faction == faction:
		return
	for kin in repo.revolt_kin:
		if kin.faction_id == faction and state.characters.has(kin.person) and (state.characters[kin.person] as Character).is_held():
			(state.characters[kin.person] as Character).hold(false)
			MissiveLog.add(repo, state, RealmLetters.kin_let_go(repo, state, faction, kin.person))


static func __waits(repo: DataRepository, state: GameState) -> bool:
	if state.revolt == null or not state.revolt.is_open() or not state.ai_hosts.has(state.revolt.host):
		return false
	var mind := state.ai_hosts[state.revolt.host]
	return mind.mode == HostMind.MODE_ASSEMBLE and mind.think_day == __put_off(repo, state) \
		and state.absolute_day() < state.revolt.day + int(repo.bal("revolt_hostage_days"))


static func __holds_one(repo: DataRepository, state: GameState) -> bool:
	return repo.revolt_kin.any(func(kin: RevoltKin) -> bool:
		return kin.faction_id == state.revolt.faction and state.characters.has(kin.person) \
			and (state.characters[kin.person] as Character).is_held())


static func __put_off(repo: DataRepository, state: GameState) -> int:
	return state.revolt.day + int(repo.bal("revolt_hostage_days")) - __muster_days(repo, state)


static func __muster_days(repo: DataRepository, state: GameState) -> int:
	return HostMind.doctrine_of(repo, state, state.revolt.host).muster_days
