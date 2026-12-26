class_name CampLaws
extends RefCounted
## The laws of the camps (LawRule.for_camps): what a unit follows, in camp and on the march, and what it
## takes with it. A courier writes a town's entry or a unit's (LawDecrees).


## The value in force for the unit `code` under a camp law: the newer of its own entry and that of the
## town it camps by, so a newer decree it carried in is not forgotten; in the field or on the march its
## own. What LawSystem.standing gives where neither has one.
static func value(repo: DataRepository, state: GameState, law: String, code: String) -> String:
	return LawSystem.standing(repo, state, law, camp_read(state, ArmySeats.camped_by(repo, state, code), code, law))


## Snapshot exactly the version received here, never a decree still riding.
static func received(repo: DataRepository, state: GameState, law: String, code: String) -> LawVersion:
	var entry := camp_read(state, ArmySeats.camped_by(repo, state, code), code, law)
	if Units.is_foe(state, code):
		# Foreign columns have independent received policies; crown decrees do not bind them.
		var foe: Regiment = state.foes.get(code)
		entry = foe.received_laws.get(law) if foe != null else null
	if entry != null:
		return entry
	var d := LawSystem.def(repo, law)
	return LawVersion.new(d.default_value if d != null else "")


## A unit has settled into a camp (ArmyGround.settle, take_seat): it takes,
## law by law, the newer of its own decree and the camp's. The town's entry
## is a courier's alone to write.
static func on_settle(repo: DataRepository, state: GameState, code: String) -> void:
	__take_camp(repo, state, code, ArmySeats.camped_by(repo, state, code))


## A unit is leaving its camp (ArmyGround.leave, before its camp_town is
## cleared — its march order already stands): what it read there becomes its
## own entry, so it marches on under the same laws.
static func on_leave(repo: DataRepository, state: GameState, code: String) -> void:
	var entry: Regiment = state.regiments.get(code)
	var reg := Units.row(repo, code, state)
	var town := entry.camp_town if entry != null else ""
	if town == "" or reg == null or not ArmySeats.holds(repo, state, reg.kingdom_code, town):
		return
	__take_camp(repo, state, code, town)


## The day's forgetting (TickEngine, after each ArmyGround.reconcile): a
## province the realm no longer holds loses its entries — retaken, it reads
## the default until a courier reaches it — and so does a town the realm no
## longer holds or that has no camp left; the realm's units still camped round
## a lost town first keep what they followed there (another kingdom's never
## take a law). A unit's entry goes with the unit (gone, or no land unit of
## the realm's any more).
static func reconcile(repo: DataRepository, state: GameState) -> void:
	var realm := repo.resolve_realm("player_realm")
	var camped := __camped_towns(repo, state)
	var keys := state.law_in_force.keys()
	keys.sort()
	for k in keys:
		var key := String(k)
		if key.begins_with(LawsHeld.PROVINCE_PREFIX):
			if MapOwnership.owner_of(repo, state, key.trim_prefix(LawsHeld.PROVINCE_PREFIX)) != realm:
				state.law_in_force.erase(key)
		elif key.begins_with(LawsHeld.TOWN_PREFIX):
			var town := key.trim_prefix(LawsHeld.TOWN_PREFIX)
			if camped.has(town):
				continue
			var codes := state.regiments.keys()
			codes.sort()
			for c in codes:
				if state.regiments[c].camp_town == town \
						and __realm_land(repo, state, String(c)):
					__take_camp(repo, state, String(c), town)
			state.law_in_force.erase(key)
		elif key.begins_with(LawsHeld.UNIT_PREFIX):
			if not __realm_land(repo, state, key.trim_prefix(LawsHeld.UNIT_PREFIX)):
				state.law_in_force.erase(key)


## Whether a held town has a camp: a land unit of the realm camped by it.
static func has_camp(repo: DataRepository, state: GameState, town: String) -> bool:
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if not r.is_naval \
				and ArmySeats.camped_by(repo, state, r.regiment_code) == town:
			return true
	return false


## What a unit camped by `town` ("" for none) follows of a camp law: the
## entry with the HIGHER decree_id of the town's and its own (the town's on a
## tie); its own alone out of camp. Null for neither.
static func camp_read(state: GameState, town: String, code: String, law: String) -> LawVersion:
	var own := LawsHeld.at(state, LawsHeld.UNIT_PREFIX + code, law)
	if town == "":
		return own
	var camp := LawsHeld.at(state, LawsHeld.TOWN_PREFIX + town, law)
	if camp == null or (own != null and own.decree_id > camp.decree_id):
		return own
	return camp


## The unit `code` makes what it follows round `town` its own entry, law by
## law: the higher decree of its own and the camp's.
static func __take_camp(repo: DataRepository, state: GameState, code: String, town: String) -> void:
	if town == "":
		return
	for law in repo.laws:
		if not repo.laws[law].for_camps:
			continue
		var read := camp_read(state, town, code, law)
		if read != null and not read.same_as(LawsHeld.at(state, LawsHeld.UNIT_PREFIX + code, law)):
			LawsHeld.follow(state, LawsHeld.UNIT_PREFIX + code, law, read.clone())


## The held towns with a camp: those a land unit of the realm is camped by.
static func __camped_towns(repo: DataRepository, state: GameState) -> Dictionary:
	var out := {}
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if not r.is_naval:
			var town := ArmySeats.camped_by(repo, state, r.regiment_code)
			if town != "":
				out[town] = true
	return out


## Whether `code` is a land unit of the realm: the only units a camp law
## binds (fleets, foes and other kingdoms' columns follow none).
static func __realm_land(repo: DataRepository, state: GameState, code: String) -> bool:
	var reg := Units.row(repo, code, state)
	return reg != null and not Units.is_foe(state, code) and not reg.is_naval \
		and reg.kingdom_code == repo.resolve_realm("player_realm")
