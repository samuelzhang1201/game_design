class_name SiegeGround
extends RefCounted
## Who sits before a town: the hosts and the crown's columns, and which of them stand close enough to
## count. Read only; what a siege does is SiegeSystem's.


static func active(repo: DataRepository, state: GameState, host: String) -> bool:
	var mind := HostMind.of(state, host)
	if mind == null or mind.mode != HostMind.MODE_SIEGE or mind.deployment == null or not mind.deployment.complete:
		return false
	var town := mind.target_id
	if mind.target_kind != HostMind.KIND_TOWN or town.is_empty():
		return false
	for c: String in ArmySystem.live_regiments(repo, state, host):
		if deployed_at(repo, state, c, town):
			return true
	return false


## True while any host sits in SIEGE before `town`.
static func besieged(repo: DataRepository, state: GameState, town: String) -> bool:
	for h: Variant in state.ai_hosts:
		if __sits_before(repo, state, String(h), town):
			return true
	return false


## The hosts in SIEGE before `town`, in code order.
static func besiegers(repo: DataRepository, state: GameState, town: String) -> Array:
	var out: Array = []
	for h: String in HostMind.host_codes(state):
		if __sits_before(repo, state, String(h), town):
			out.append(h)
	return out


## The host that keeps a town's siege: the first non-reserve host before it
## (code order), else the first; "" when none sits there.
static func lead_of(repo: DataRepository, state: GameState, town: String) -> String:
	var hosts := besiegers(repo, state, town)
	for h: String in hosts:
		if HostMind.role_of(repo, state, h) != RaidHost.ROLE_RESERVE:
			return h
	return "" if hosts.is_empty() else String(hosts[0])


static func __sits_before(repo: DataRepository, state: GameState, host: String, town: String) -> bool:
	return active(repo, state, host) and state.ai_hosts[host].target_id == town


## The crown's record a unit of the crown's besieges in, null for none. Read only.
static func crown_record_of(state: GameState, code: String) -> Siege:
	for id: String in state.sieges:
		if code in state.sieges[id].units:
			return state.sieges[id]
	return null


## Only a column actually stationed here contributes to investment or assault.
static func deployed_at(repo: DataRepository, state: GameState, code: String, town: String) -> bool:
	var e := Units.record(state, code)
	return e != null and e.order == ArmySystem.ORDER_GARRISON and e.tie.disengaging == 0 \
		and at_town(repo, state, code, town)


## True when a foe stands at the town: within battle_contact_km of its point
## or within its reach (data/army/army_town_reach.csv) — the ring arrival uses —
## or, with the clearance on, within army_spread_reach_m: a host's columns are
## spread round their target on the camp lattice (ArmyMarch.spread_foe), the
## outer rings further than the contact, and the whole host is at the town.
static func at_town(repo: DataRepository, state: GameState, code: String, town: String) -> bool:
	if Units.record(state, code) == null:
		return false
	var at := MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)
	var reach := maxi(int(round(repo.bal("battle_contact_km") * 1000.0)),
		int(round(CampSlots.town_reach_m(repo, town))))
	if CampSlots.clearance_on(repo):
		reach = maxi(reach, int(repo.bal("army_spread_reach_m")))
	var m := Units.at_m(repo, state, code)
	var dx := m.x - at.x
	var dy := m.y - at.y
	return dx * dx + dy * dy <= reach * reach


## Whether the column stands at any town of the map (at_town). A town farther off
## than the widest reach is passed over before the exact test.
static func at_any_town(repo: DataRepository, state: GameState, code: String) -> bool:
	if Units.record(state, code) == null:
		return false
	var widest_km := maxf(repo.bal("battle_contact_km"), repo.bal("army_spread_reach_m") / 1000.0)
	for group: String in repo.army_town_reach:
		widest_km = maxf(widest_km, float(repo.army_town_reach[group]))
	var here := MapCoords.metres_to_pack(repo, Units.at_m(repo, state, code))
	var far := widest_km * 1000.0 / MapCoords.metres_per_pack_px(repo) + 1.0   # a pixel over: positions are whole metres
	for town: String in repo.burgs:
		var off := repo.burgs[town].at - here
		if absf(off.x) <= far and absf(off.y) <= far \
				and at_town(repo, state, code, town):
			return true
	return false


## The town a unit of the crown's besieges (a record's `units`), "" for none. It meets the town's
## defenders only in the storm the king orders (SiegeStorm), the mirror of BattleContacts.siege_town_of.
static func investing(state: GameState, code: String) -> String:
	var rec := crown_record_of(state, code)
	return rec.town if rec != null else ""


## The foes the crown shuts up in a town it besieges, unit code -> town: the town's defenders
## (ArmyGround.defenders_of) once besiegers are stationed there, without a host that came to its relief.
static func shut_in(repo: DataRepository, state: GameState) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for id: String in state.sieges:
		var rec := state.sieges[id]
		if rec.units.is_empty() or stationed(repo, state, id).is_empty():
			continue
		for code: String in ArmyGround.defenders_of(repo, state, rec.town):
			var foe := state.foes[code] if state.foes.has(code) else null
			var mind := HostMind.of(state, foe.host) if foe != null and foe.host != "" else null
			if mind == null or mind.target_kind != HostMind.KIND_RELIEF:
				out[code] = rec.town
	return out


## The record's besieging units stationed at its town (deployed_at, fit men):
## the hosts' live columns, then its own `units`, in code order each.
static func stationed(repo: DataRepository, state: GameState, id: String) -> Array:
	var rec: Siege = state.sieges.get(id)
	if rec == null:
		return []
	var town := rec.town
	var out: Array = []
	for h: String in besiegers(repo, state, town):
		for c: String in ArmySystem.live_regiments(repo, state, h):
			if deployed_at(repo, state, c, town):
				out.append(c)
	for c: String in rec.units:
		if state.regiments.has(c) and ArmySystem.fit_count(repo, state, c) > 0 and deployed_at(repo, state, c, town):
			out.append(c)
	return out
