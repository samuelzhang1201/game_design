class_name TownMilitia
extends RefCounted
## A besieged town's militia. A town with no defenders when its siege opens
## raises ONE unit from its townsfolk:
##
##   men(arm) = min(population x men_permille / 1000, men_cap), whole crews
##
## for each row of data/battle/town_militia.csv of the town's best works
## (citadel over walls over none), the arms in file order each taking at most
## what is left of what the province can still mobilise (MilitaryPopulation.
## available, urban) and of army_living_cap_men. The men are enlisted through
## MilitaryRoster.mobilize (no population debit: only a death debits it) and
## released when the siege ends ("militia of <town> stood down"). The unit is
## an ordinary one on the town's seat — in `regiments` for a crown town, in
## `foes` (host "") for any other — marked `militia_town`, and never marches.
## A foreign town's standing roster units are WOKEN as its defenders first
## (wake), and a town that has them raises none. The same units of a realm at war
## with the crown are woken when the crown sees them (Sight.meet), siege or none; one
## way in (rouse) and one way back (send_back). The enemy weighs
## the militia an empty town would raise (defend_power).

const FIELD := "urban_population"
## The figure a militia is drawn with: its roster row's `figure`, an
## army_art.csv row. Its piece (Units.piece_of: card, footprint, bodies)
## stays its first arm's.
const FIGURE := "militia"


## What the town's works (TownWalls.works_of) mean in a siege.
static func works_rule(repo: DataRepository, state: GameState, town: String) -> TownWorks:
	var known: TownWorks = repo.siege_tactics.get(TownWalls.works_of(repo, state, town))
	return known if known != null else TownWorks.new()


## Kingdom `k`'s land roster units with no state yet (in neither `foes` nor
## `regiments`) on `town`'s seat or camped by it (`camp_town`), in code order:
## the town's standing garrison.
static func standing_at(repo: DataRepository, state: GameState, town: String, k: String) -> Array:
	var seat := ArmySeats.seat_of(repo, state, town)
	var out: Array = []
	for c: String in state.army_roster:
		var r: Unit = state.army_roster[c]
		if r.kingdom_code == k and not r.is_naval \
				and not state.foes.has(c) and not state.regiments.has(c) \
				and (c == seat or r.camp_town == town):
			out.append(c)
	out.sort()
	return out


## The standing unit `code` of `town`'s garrison comes into the field where it stands: into `foes`
## with its ArmySystem.starting_state, `host` "" and `garrison_of` the town, an ordinary foe from
## then on (a seat holder keeps its seat, so it fights from the works). It has no host, so nothing
## orders it to march: whoever fights it has come to it.
static func rouse(repo: DataRepository, state: GameState, code: String, town: String) -> void:
	var entry := ArmySystem.starting_state(repo, state.army_roster[code], state)
	entry.host = ""
	entry.garrison_of = town
	state.foes[code] = entry


## Wakes siege `id`'s standing garrison (standing_at of the record's
## defender) when the defender is not the crown (its units always have
## state). The record's `woken` lists them, and with them those of the town
## that were met before and stand at their post. Returns their codes.
static func wake(repo: DataRepository, state: GameState, id: String) -> Array:
	var rec: Siege = state.sieges.get(id)
	var town := rec.town if rec != null else ""
	var defender := rec.defender if rec != null else ""
	if town == "" or defender == "" or defender == repo.resolve_realm("player_realm"):
		return []
	for c: String in standing_at(repo, state, town, defender):
		rouse(repo, state, c, town)
	var codes := state.foes.keys().filter(func(c: String) -> bool:
		return at_post(repo, state, c, town) and ArmySystem.realm_of(repo, c, state) == defender)
	codes.sort()
	Siege.edit_of(state, id).add_woken(codes)
	return codes


## Every woken unit (a foe with `garrison_of`) no siege record lists and in no
## battle, in code order. Alive, at its post (at_post) and its kingdom still
## holding the town, it goes back to a standing roster unit (its `foes` entry erased; its losses
## stay in its personnel roster, its seat is kept) once the crown neither sees it nor
## remembers where it was and it holds no prisoners, event {kind
## "garrison_returned", unit, town, day}; until then it stands where it is. Otherwise it is an
## ordinary foe and loses the mark. Run right after the day's sight (Sight.update), which
## leaves in `sightings` everybody seen or remembered.
static func send_back(repo: DataRepository, state: GameState) -> Array:
	var listed := {}
	for id: String in state.sieges:
		for c: String in state.sieges[id].woken:
			listed[String(c)] = true
	var codes: Array = []
	for c: String in state.foes:
		if state.foes[c].garrison_of != "" and not listed.has(c) \
				and Battle.of(state, c) == null:
			codes.append(c)
	codes.sort()
	var events: Array = []
	for code: String in codes:
		var town: String = state.foes[code].garrison_of
		if MilitaryRoster.living(state, code) <= 0 or not at_post(repo, state, code, town) \
				or MapOwnership.town_holder(repo, state, town) != ArmySystem.realm_of(repo, code, state):
			Regiment.edit_of(state, code).unset("garrison_of")
			continue
		if state.sightings.has(code) or PrisonerSystem.held_counts(state, code).total() > 0:
			continue
		state.foes.erase(code)
		events.append({"kind": "garrison_returned", "unit": code, "town": town, "day": state.absolute_day()})
	return events


## True when woken unit `code` stands at its post for `town`: woken for it
## (`garrison_of`), not on the march, and in the town or within battle_contact_km of it or of its own camp
## spot (its roster row's point) — a camp is invested with its town, as a crown camp is
## (ArmySeats.camped_by). The wide ring of a host's camps (SiegeGround.at_town) is not its post: the
## next town, where it stays once it is broken, can lie inside that ring.
static func at_post(repo: DataRepository, state: GameState, code: String, town: String) -> bool:
	var e: Regiment = state.foes.get(code)
	if e == null or e.garrison_of != town or e.order == ArmySystem.ORDER_MARCH:
		return false
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	if CampSlots.in_reach(repo, town, e.at()) or MapCoords.within_m(e.at(), MapManors.town_point_m(repo, town), reach):
		return true
	var r: Unit = state.army_roster.get(code)
	return MapCoords.within_m(e.at(), MapCoords.pack_to_metres(repo, r.at_px() if r != null else Vector2.ZERO), reach)


## The defence the enemy reads in the militia `town` would raise
## (EnemyTargets.gather): ArmyPower.power_of_arms "defend" of size's men
## (whole crews as elements), at the start training and morale, on the town's
## ground behind its works at full strength. 0 for no militia.
static func defend_power(repo: DataRepository, state: GameState, town: String) -> int:
	var arms := size(repo, state, town)
	if arms.is_empty():
		return 0
	var elements := {}
	var men := 0
	for arm: String in arms:
		@warning_ignore("integer_division")  # size gave whole crews
		elements[arm] = int(arms[arm]) / repo.arms[arm].crew
		men += int(arms[arm])
	return ArmyPower.power_of_arms(repo, elements, men, int(repo.bal("army_start_training")),
		int(repo.bal("army_start_morale")), "defend", ArmyTerrain.terrain_at(repo, repo.burgs[town].at),
		TownWalls.works_of(repo, state, town))


## The militia `town` would raise: arm -> men, in table order, arms with no men
## left out. `state` null reads the table alone (no province bound).
static func size(repo: DataRepository, state: GameState, town: String) -> Dictionary:
	var burg: Burg = repo.burgs.get(town)
	if burg == null:
		return {}
	var people := burg.population
	var works := TownWalls.works_of(repo, state, town)
	var left := int(repo.bal("army_living_cap_men"))
	if state != null:
		left = mini(left, MilitaryPopulation.available(repo, state, burg.province_code, FIELD))
	var out: Dictionary = {}
	for rule in repo.town_militia:
		if rule.works != works:
			continue
		var crew := repo.arms[rule.arm].crew
		@warning_ignore("integer_division")  # whole men, whole crews
		var men := mini(mini(people * rule.men_permille / 1000, rule.men_cap), maxi(0, left)) / crew * crew
		if men > 0:
			out[rule.arm] = int(out.get(rule.arm, 0)) + men
			left -= men
	return out


## Raises the militia of siege `id`'s town when it has no defenders
## (ArmyGround.defenders_of) and no unit on its seat (a standing one
## is woken instead): one unit "militia:<id>" of the size (size), for the record's
## defender, its men one commoner cohort enlisted from the town's province
## (MilitaryRoster.mobilize, reason "militia of <town> raised"), an army_roster
## row with its equipment and its `figure` (FIGURE), standing on the town's
## seat. The record's `militia` lists it. Returns the unit's code, "" when none is raised.
static func raise(repo: DataRepository, state: GameState, id: String) -> String:
	var rec: Siege = state.sieges.get(id)
	var town := rec.town if rec != null else ""
	if town == "" or not ArmyGround.defenders_of(repo, state, town).is_empty() \
			or ArmySeats.seat_of(repo, state, town) != "":
		return ""
	var arms := size(repo, state, town)
	if arms.is_empty():
		return ""
	var burg := repo.burgs[town]
	var prov := burg.province_code
	var code := "militia:" + id
	var total := 0
	for arm: String in arms:
		total += int(arms[arm])
	var enlisted := MilitaryRoster.mobilize(repo, state, code, [
		MilitaryCohort.of(code + ":commoner", code, prov, FIELD, "commoner", total)], Msg.make("army.personnel.militia_raised", {"town": town}))
	if not enlisted.is_ok():
		return ""
	var defender := rec.defender
	var row := Unit.from_row({"regiment_code": code, "label": "%s militia" % burg.label, "kingdom_code": defender,
		"province_code": prov, "organization_arm": String(arms.keys()[0]), "camp_town": town,
		"figure": FIGURE, "source_parts": []})
	row.put_px(burg.at)
	for arm: String in arms:
		var crew := repo.arms[arm].crew
		@warning_ignore("integer_division")  # size gave whole crews
		var elements := int(arms[arm]) / crew
		row.set(arm, elements)
		row.source_parts.append(Unit.Part.of({"regiment_code": code, "province_code": prov, "arm": arm,
			"equipment_count": elements, "crew_per_element": crew}))
	state.army_roster[code] = row
	var entry := ArmySystem.starting_state(repo, row, state)
	ArmyGround.put(entry, _stand(repo, state, code, town, row.organization_arm))
	entry.camp_town = town
	entry.militia_town = town
	var crown := defender == repo.resolve_realm("player_realm")
	if crown:
		# the king's wherever it was raised (ECONOMY_SYSTEM.md §5.1), from its first day as every regiment is
		var service := entry.house_service
		service.house = MapManors.crown(state)
		service.free_days = int(repo.bal("house_free_days"))
		state.regiments[code] = entry
	else:
		entry.host = ""
		state.foes[code] = entry
	state.town_seat[town] = code
	if crown:
		CampLaws.on_settle(repo, state, code)
	Siege.edit_of(state, id).add_militia(code)
	return code


## Where the militia `code` stands: the town's point, or with the clearance
## rule on the nearest free slot round it (a host column may already stand on
## the point: the record opens as it arrives), as EnemyAi.spawn places a host.
static func _stand(repo: DataRepository, state: GameState, code: String, town: String, arm: String) -> Vector2i:
	var at := MapManors.town_point_m(repo, town)
	if not CampSlots.clearance_on(repo):
		return at
	var taken := ArmyGround.held_taken(repo, state, code)
	var slot := CampSlots.free_slot(repo, at, arm, taken, "")
	if slot == CampSlots.NONE:
		slot = CampSlots.free_slot(repo, at, arm, taken, "", true)
	return at if slot == CampSlots.NONE else slot


## A militia beaten in battle breaks up into its town instead of withdrawing
## (it never marches; BattleRetreat.start_retreat asks this first): its fit
## and wounded are released at once (event "<code>:broke", reason "militia of
## <town> broke"), so the battle reads it broken and it leaves; its husk
## stands down with its siege (stand_down). Returns the men released.
static func disperse(repo: DataRepository, state: GameState, code: String) -> int:
	var town := Regiment.militia_town_of(state, code)
	if town == "" or state.military_events.has(code + ":broke"):
		return 0
	return __release(repo, state, code, code + ":broke", Msg.make("army.personnel.militia_broke", {"town": town})).men


## A militia's people sent home, or why not.
class Release:
	extends Answer

	var men := 0
	## Those of it an enemy still holds.
	var captives := 0


## Releases every fit and wounded man of unit `code` (MilitaryRoster.
## transition, event `event`, `reason`), or none, when it is refused.
static func __release(repo: DataRepository, state: GameState, code: String, event: String, reason: Variant) -> Release:
	var changes: Array[MenMove.OfCohort] = []
	var release := Release.new()
	for cid: String in UnitRoster.cohort_ids_of(state, code):
		var co: MilitaryCohort = state.military_cohorts[cid]
		release.captives += co.captured_current
		for st: String in ["fit", "wounded"]:
			if co.count_of(st) > 0:
				changes.append(MenMove.OfCohort.new(cid, st, "released", co.count_of(st)))
				release.men += co.count_of(st)
	if not changes.is_empty():
		var out := MilitaryRoster.transition(repo, state, event, changes, reason)
		if not out.is_ok():
			release.error = out.error
			release.men = 0
	return release


static func _label(repo: DataRepository, town: String) -> String:
	return repo.burg_label(town)


## The prisoners the militia `code` holds go to the nearest unit of its own realm with fit men at the
## town (SiegeGround.at_town); with none there nobody can guard them, and they are released.
static func __hand_over(repo: DataRepository, state: GameState, code: String, town: String) -> Answer:
	var realm := ArmySystem.realm_of(repo, code, state)
	var beside := (state.regiments.keys() + state.foes.keys()).filter(func(c: String) -> bool:
		return c != code and Regiment.militia_town_of(state, c) == "" and ArmySystem.realm_of(repo, c, state) == realm \
			and PrisonerSystem.live_holder(repo, state, c) and SiegeGround.at_town(repo, state, c, town))
	return PrisonerSystem.holder_defeated(repo, state, code, PrisonerSystem.nearest(repo, state, code, beside))


## The militia units the siege records list, code -> true.
static func listed(state: GameState) -> Dictionary:
	var out := {}
	for id: String in state.sieges:
		for c: String in state.sieges[id].militia:
			out[c] = true
	return out


## Every militia unit no siege record lists (its siege is over) and in no
## battle stands down, in code order: its prisoners are handed over
## (__hand_over), its fit and wounded are released
## (MilitaryRoster.transition, event "<code>:stood_down", reason "militia of
## <town> stood down"; release adds no one to the population, a death alone
## took one off); with no captive of it left (PrisonerSystem holds those), its
## entry, roster row, personnel roster, cohorts and seat go. Run at the end of
## HostSieges.settle_day; `besieged`: the militia listed as that day began, so that one kept for
## its captives with no man left to release is told of on the day its siege ends, once.
## Events {kind "militia_stood_down", unit, town,
## released, ours, prisoners, to, day}: `ours`, a militia of the crown with news for the king, in a
## town the crown still holds or with prisoners it had; `prisoners` and `to`, how many it held and
## who took them from it, in its last fight or now (PrisonerSystem.given_up).
static func stand_down(repo: DataRepository, state: GameState, besieged := {}) -> Array:
	var still := listed(state)
	var codes: Array = []
	for c: String in state.regiments.keys() + state.foes.keys():
		if Regiment.militia_town_of(state, c) != "" and not still.has(c) and Battle.of(state, c) == null:
			codes.append(c)
	codes.sort()
	var events: Array = []
	for code: String in codes:
		var town := Regiment.militia_town_of(state, code)
		var ids: Array = UnitRoster.cohort_ids_of(state, code)
		var handed := __hand_over(repo, state, code, town)
		if not handed.is_ok():
			continue
		var prisoners := PrisonerSystem.given_up(state, code)
		var crown := repo.resolve_realm("player_realm")
		var ours := ArmySystem.realm_of(repo, code, state) == crown \
			and (MapOwnership.town_holder(repo, state, town) == crown or prisoners.count > 0)
		var gone := __release(repo, state, code, code + ":stood_down", Msg.make("army.personnel.militia_stood_down", {"town": town}))
		if not gone.is_ok():
			continue
		if gone.captives == 0:
			for cid: String in ids:
				state.military_cohorts.erase(cid)
				MilitaryIndex.removed(state)
			state.military_rosters.erase(code)
			state.army_roster.erase(code)
			state.regiments.erase(code)
			state.foes.erase(code)
			if String(state.town_seat.get(town, "")) == code:
				state.town_seat.erase(town)
		elif gone.men == 0 and not besieged.has(code):
			continue   # ponytail: a husk kept for its captives is swept daily; cheap while militia are few
		events.append({"kind": "militia_stood_down", "unit": code, "town": town, "released": gone.men,
			"ours": ours, "prisoners": prisoners.count, "to": prisoners.to, "day": state.absolute_day()})
	return events
