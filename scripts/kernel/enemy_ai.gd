class_name EnemyAi
extends RefCounted
## The raider realm's hosts.
## A host is a row of the pack's raid_hosts.csv: its regiments stand in
## GameState.foes (never in `regiments`) at the assembly point, and its mind is
## a HostMind in GameState.ai_hosts. Pure and deterministic: no random number, no
## wall-clock; the commander is in the column, so a host's orders take effect
## at once, with no courier.

const MODE_ASSEMBLE := "ASSEMBLE"
const MODE_ADVANCE := "ADVANCE"
const MODE_DEPLOYING := "DEPLOYING"
const MODE_SIEGE := "SIEGE"
const MODE_RAID := "RAID"
const MODE_HOLD := "HOLD"
const MODE_RETREAT := "RETREAT"
const MODE_WITHDRAW := "WITHDRAW"
## A host that granted the crown a truce (BattleEnvoys): it camps where it stands and keeps its
## target, until the days its columns were let go for are out (`let_go_until`).
const MODE_TRUCE := "TRUCE"
## The modes in which a host's target is its own: another host counts it as
## taken (the overlap), and a host in one of them can be turned to RETREAT.
const TARGETING := [MODE_ADVANCE, MODE_DEPLOYING, MODE_SIEGE, MODE_RAID, MODE_HOLD]
## The modes of a host going home: it chooses nothing more.
const HOMEWARD := [MODE_RETREAT, MODE_WITHDRAW]

## arrival_mode's answer for a host reaching a town another host besieges.
const ARRIVAL_RETHINK := "RETHINK"
## arrival_mode's answer for a target the crown no longer holds: drop it and
## choose again the same day (think_day 0), never home for good on that alone.
const ARRIVAL_LOST := "LOST"

## should_retreat's answer for a host that lost a battle.
const BEATEN := "beaten: it lost a battle"

const KIND_TOWN := "town"
const KIND_MANOR := "manor"
const ROLE_MAIN := "main"
const ROLE_RAIDER := "raider"
const ROLE_RESERVE := "reserve"
## The roles of the second wave, the invasion itself (hosts_in).
const INVASION := ROLE_MAIN + "|" + ROLE_RESERVE


## Puts `host` (a DataRepository.raid_hosts row) in the field: a foe for each of
## its UNITS (host_units), in the same shape as a player unit's state and keyed
## by the unit's code, standing at the host's assembly point (whole metres of
## the pack's measure) with no order — the first unit ON it, the rest spread
## round it on the camp lattice in code order, each clear of the others and of
## whoever stands there already (ArmyGround.free_slot; the first too, when the
## point is held; stacked on it when that rule is off) — and a mind in ASSEMBLE. A unit leaves its
## camp: a seat it held is emptied and refilled from the camp it left
## (ArmyGround.refill), so no foe holds a town. Run it after the split (the
## roster in `state`).
static func spawn(repo: DataRepository, state: GameState, host: Dictionary) -> void:
	var code := String(host["host_code"])
	var start := ArmyRoute.pack_to_metres(repo,
		Vector2(float(host.get("start_x", 0)), float(host.get("start_y", 0))))
	var units := host_units(repo, state, host)
	var taken := ArmyGround.new_taken(repo)
	var all := ArmySystem.roster(repo, state)
	for c: String in all:
		if not c in units:
			ArmyGround.take_unit(repo, state, taken, all[c])
	var first := true
	for unit: String in units:
		var reg := Units.row(repo, unit, state)
		var at := start
		if ArmyGround.clearance_on(repo):
			if not first or not ArmyGround.is_clear(repo, taken, at, ArmyGround.unit_radius(repo, reg)):
				var arm := MapRegiments.regiment_arm(repo, reg)
				at = ArmyGround.free_slot(repo, start, arm, taken, "")
				if at == ArmyGround.NONE:
					at = ArmyGround.free_slot(repo, start, arm, taken, "", true)
				if at == ArmyGround.NONE:
					at = start
			ArmyGround.take(taken, at, ArmyGround.unit_radius(repo, reg))
			first = false
		# Initial rations use the live personnel and actual assembly terrain.
		var opening_reg := reg.clone() as Unit
		var opening_px := ArmyRoute.metres_to_pack(repo, at)
		opening_reg.x = opening_px.x
		opening_reg.y = opening_px.y
		var st := ArmySystem.starting_state(repo, opening_reg, state)
		st.x_m = at.x
		st.y_m = at.y
		st.dest_x_m = at.x
		st.dest_y_m = at.y
		st.order = ArmySystem.ORDER_STANDBY
		st.camp_town = ""
		st.host = code
		state.foes[unit] = st
	var towns := state.town_seat.keys()
	towns.sort()
	for town: String in towns:
		if ArmySystem.is_foe(state, String(state.town_seat[town])):
			state.town_seat.erase(town)
			ArmyGround.refill(repo, state, town)
	state.ai_hosts[code] = HostMind.make(MODE_ASSEMBLE)


## The roster units a raid_hosts row raises, in code order: each entry of its
## `regiments` (the pack's regiment codes of the raider realm) is that unit
## when the roster has one by the code, else every LAND unit split from it
## (`parent_code`, ArmySplit: its foot, archers and horse; its guns are in its
## kingdom's royal train, which no host takes). An entry the roster does not
## know is left out; no unit is raised twice.
static func host_units(repo: DataRepository, state: GameState, host: Dictionary) -> Array:
	var all := ArmySystem.roster(repo, state)
	var codes := all.keys()
	codes.sort()
	var out: Array = []
	for rc: Variant in host["regiments"]:
		var entry := String(rc)
		var found: Array = []
		if all.has(entry):
			found.append(entry)
		else:
			for c: String in codes:
				var r: Unit = all[c]
				if r.parent_code == entry and not r.is_naval:
					found.append(c)
		for c: String in found:
			if not c in out:
				out.append(c)
	out.sort()
	return out


## Raises the hosts whose camp_day is today: their regiments leave their
## quarters and stand at the assembly point. On that day alone, and those of
## the opening day are CampaignFactory's, so a campaign that goes without a
## host (a fixture that cleared them) never gets it back.
static func __muster(repo: DataRepository, state: GameState) -> void:
	if state.absolute_day() <= 1:
		return
	for host: Dictionary in repo.raid_hosts:
		if int(host["camp_day"]) == state.absolute_day() and not state.ai_hosts.has(String(host["host_code"])):
			spawn(repo, state, host)


## One day of the hosts' minds, in host-code order, once the hosts whose
## camp_day it is have come to their camp (__muster) and their commanders have
## looked at the battles they are in (EnemyAnswer.look). A host beaten in its camp
## goes home from there. A host
## assembled until its appear_day (the campaign's absolute day, the pack's
## row) sets out on that day's end: ASSEMBLE becomes ADVANCE, unless
## ForeignCourts.keeps_home keeps it home that day; then its mind keeps the
## reason (kept_home) and it stays assembled for good. A host under a truce eats
## its own supplies and does nothing else; the day after its last it is in
## ADVANCE again. A host in the field then
##  1. reserves its day-end meal (assembling and town-holding hosts are fed locally);
##  2. in a TARGETING mode, turns to RETREAT when should_retreat gives a reason,
##     else to WITHDRAW once its doctrine's leave_after_days have passed since
##     its appear_day;
##  3. in ADVANCE, once its FIRST column reaches the target (arrival_mode),
##     starts DEPLOYING, RAIDs, or WITHDRAWs — or, at a town another host
##     already besieges, drops the target to choose again;
##  4. sends every idle column of its own on: those called to a fight for it, an
##     advancing, besieging or raiding host's others for the target, a homeward host's
##     for its start point (a battle halts a column; the host, not a courier, moves it on).
## Returns the day's events: {type: "host_advance", host, day} and
## {type: "host_mode", host, mode, why, day} for every change of mode.
## Run it once a day, BEFORE the day's tactical substeps (TickEngine); a column
## that arrives during them is arrival_substep's.
static func step_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	__muster(repo, state)
	EnemyHostMarch.ensure_deployments(repo, state, events)
	EnemyAnswer.look(repo, state)
	var today := state.absolute_day()
	for code: String in host_codes(state):
		var mind := HostMind.edit_of(state, code)
		var mode := mind.mode
		if mode == MODE_ASSEMBLE:
			if mind.kept_home == "" and __lost_battle(repo, state, code, live_regiments(repo, state, code)):
				set_mode(state, code, MODE_RETREAT, BEATEN, events)
				_march_host(repo, state, code)
				continue
			_march_host(repo, state, code)
			var row := row_of(repo, state, code)
			if row.is_empty() or today < int(row["appear_day"]) or mind.kept_home != "":
				continue
			var kept := ForeignCourts.keeps_home(repo, state, code)
			if kept != "":
				mind.keep_home(kept)
				continue
			mind.enter(MODE_ADVANCE, true)
			events.append({"type": "host_advance", "host": code, "day": today})
			continue
		if mode == MODE_TRUCE:
			if __truce_holds(state, code):
				mind.owe_meal(today)
				continue
			mode = MODE_ADVANCE
			set_mode(state, code, mode, "the truce is out", events)
		if mode != MODE_HOLD:
			mind.owe_meal(today)
		if mode in TARGETING:
			var why := should_retreat(repo, state, code, true)
			if why != "":
				set_mode(state, code, MODE_RETREAT, why, events)
				_march_host(repo, state, code)
				continue
			if _overstayed(repo, state, code, today):
				set_mode(state, code, MODE_WITHDRAW, "its days over the border are done", events)
				_march_host(repo, state, code)
				continue
		if mode == MODE_ADVANCE and mind.target_id != "":
			var next := arrival_mode(repo, state, code)
			if next == ARRIVAL_RETHINK:
				# another host already besieges it: drop it, choose again, and
				# stand aside today so no column of it fights the town alone
				mind.choose_again()
				_stand_aside(repo, state, code)
			elif next == ARRIVAL_LOST:
				# the crown no longer holds it: choose again today (think_day
				# runs after step_day); home only if nothing else is worth it
				mind.choose_again()
			elif next != "":
				set_mode(state, code, next, _arrival_why(next), events)
				if next == MODE_DEPLOYING:
					EnemyHostMarch.start_deployment(repo, state, code)
					Siege.ensure_for(repo, state, code)
		_march_host(repo, state, code)
		if mind.mode == MODE_DEPLOYING:
			EnemyHostMarch.update_deployment(repo, state, code, events)
	# a reserve besieging or holding beside a main host that turned home today
	# follows it now, before the day's battles
	SiegeSystem.follow_main(repo, state, events)
	return events


## Apply physical arrivals after a tactical movement substep. Daily feeding,
## retreat checks and thinking remain in step_day.
static func arrival_substep(repo: DataRepository, state: GameState, march_entries: Dictionary[String, DayColumn] = {}) -> Array:
	var events: Array = []
	for code: String in host_codes(state):
		var mind := HostMind.edit_of(state, code)
		if mind.mode == MODE_ADVANCE and mind.target_id != "":
			var next := arrival_mode(repo, state, code)
			if next == ARRIVAL_RETHINK:
				mind.choose_again()
				_stand_aside(repo, state, code)
			elif next == ARRIVAL_LOST:
				mind.choose_again()
			elif next != "":
				set_mode(state, code, next, _arrival_why(next), events)
				if next == MODE_DEPLOYING:
					# no record here: a slice's work changes no body or personnel, so the
					# militia rises as the day's siege settles (SiegeSystem.settle_day)
					EnemyHostMarch.start_deployment(repo, state, code)
		var mode := mind.mode
		if mode not in [MODE_DEPLOYING, MODE_SIEGE]:
			continue
		var town := mind.target_id
		var occupation := ""
		if mode == MODE_SIEGE and SiegeSystem.garrison_fit(repo, state, town) == 0:
			occupation = EnemyHostMarch.occupation_column(repo, state, code, EnemyTargets.target_point_m(repo, KIND_TOWN, town))
		for c: String in live_regiments(repo, state, code):
			if EnemyAnswer.on_its_way(state, c):
				continue
			if EnemyHostMarch.station_at_town(repo, state, c, town, occupation) and march_entries.has(c):
				ArmyMarch.retire_column(march_entries[c], state.foes[c])
		if mode == MODE_DEPLOYING:
			EnemyHostMarch.update_deployment(repo, state, code, events)
	return events


## Every host's code, in dictionary order.
static func host_codes(state: GameState) -> Array:
	var codes: Array = state.ai_hosts.keys()
	codes.sort()
	return codes


## The regiment codes of a host's foes, in code order; [] for an unknown host.
static func regiments_of(state: GameState, host_code: String) -> Array:
	var out: Array = []
	for c: Variant in state.foes:
		if state.foes[c].host == host_code:
			out.append(String(c))
	out.sort()
	return out


## The host's foes that can still fight: land regiments with fit men
## (ArmySystem.fit_count > 0), in code order.
static func live_regiments(repo: DataRepository, state: GameState, host_code: String) -> Array:
	var out: Array = []
	for c: String in regiments_of(state, host_code):
		var reg := Units.row(repo, c, state)
		if reg == null or reg.is_naval:
			continue
		if ArmySystem.fit_count(repo, state, c) > 0:
			out.append(c)
	return out


## The host's role (raid_hosts.csv: main / raider / reserve), "" for none.
static func role_of(repo: DataRepository, state: GameState, host_code: String) -> String:
	return String(row_of(repo, state, host_code).get("role", ""))


## The host's doctrine: its role's row of data/battle/ai_doctrines.csv; a blank one, which wants
## nothing, for a host with no role.
static func doctrine_of(repo: DataRepository, state: GameState, host_code: String) -> AiDoctrine:
	var known: AiDoctrine = repo.ai_doctrines.get(role_of(repo, state, host_code))
	return known if known != null else AiDoctrine.new()


## Where the host goes home to: its start point (raid_hosts.csv start_x /
## start_y, PACK px), in whole metres.
static func home_m(repo: DataRepository, state: GameState, host_code: String) -> Vector2i:
	var row := row_of(repo, state, host_code)
	return ArmyRoute.pack_to_metres(repo,
		Vector2(float(row.get("start_x", 0)), float(row.get("start_y", 0))))


## --- choosing -------------------------------------------------------

## A host's decision; returns its events ({type: "host_mode", host, mode,
## why, day} when it turns to WITHDRAW, else none). Only a host in ADVANCE
## thinks. A reserve follows the first main host EVERY call: it takes the main
## host's target (WITHDRAWs when the main host goes home, waits while it has
## none). Any other host chooses only when it has no target or ai_think_days
## have passed since its last decision (think_day); between, it keeps its
## target, so the player can read its intent. While the column it measures from
## is held in a battle it puts the choice off: nothing is in that column's reach
## until the battle lets it go. It takes rank's best of its
## candidates, a target another host holds paying the overlap
## (ai_target_overlap_permille, 1000: a ban); with none worth more than 0 it
## WITHDRAWs. A chosen target sends every column of the host marching for it at
## once (no courier); a withdrawal sends it home.
static func think(repo: DataRepository, state: GameState, host_code: String) -> Array:
	var events: Array = []
	if not state.ai_hosts.has(host_code):
		return events
	var mind := HostMind.edit_of(state, host_code)
	if mind.mode != MODE_ADVANCE:
		return events
	var today := state.absolute_day()
	var pick: Dictionary = {}
	var why := "nothing within reach is worth taking"
	if role_of(repo, state, host_code) == ROLE_RESERVE:
		var lead := _main_mind(repo, state)
		if lead == null:
			return events                # no main host out yet: the reserve waits
		if lead.mode in HOMEWARD:
			why = "the main host is going home"
		elif lead.target_id == "":
			return events
		else:
			pick = {"kind": lead.target_kind, "id": lead.target_id}
		mind.think_on(today)
	else:
		if mind.target_id != "" and today - mind.think_day < int(repo.bal("ai_think_days")):
			return events
		if not BattleRetreat.may_withdraw(state, EnemyTargets.anchor_of(repo, state, host_code)):
			return events
		mind.think_on(today)
		pick = EnemyTargets.choose_target(repo, state, host_code)
	if pick.is_empty():
		mind.aim("", "")
		set_mode(state, host_code, MODE_WITHDRAW, why, events)
	else:
		mind.aim(String(pick["kind"]), String(pick["id"]))
	_march_host(repo, state, host_code)
	return events


## Every host's decision of the day: the hosts with targets of their own in
## code order, one that holds a town deciding whether to go on from it
## (EnemyGarrison.move_on), then the reserves, so a reserve follows today's main target.
## Returns the decisions' events.
static func think_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	var reserves: Array = []
	for h: String in host_codes(state):
		if role_of(repo, state, h) == ROLE_RESERVE:
			reserves.append(h)
		elif state.ai_hosts[h].mode == MODE_HOLD:
			EnemyGarrison.move_on(repo, state, h, events)
		else:
			events.append_array(think(repo, state, h))
	for h: String in reserves:
		events.append_array(think(repo, state, h))
	return events


## --- the warnings -----------------------------------------------

## The letters the crown hears of the hosts TODAY, for TickEngine to file: the
## border rumour (MissiveWriter.raid_rumour) of each wave, about the host that
## opens it (rumoured_host). Today only, so it comes once a wave. The spy's count
## of a column near his point is SpySystem's (foe facts).
static func warnings(repo: DataRepository, state: GameState) -> Array[Missive]:
	var first := rumoured_host(repo, state)
	if first == "":
		return []
	return [MissiveWriter.raid_rumour(repo, state, home_m(repo, state, first))]


## The host the border rumour is about TODAY, "" for none: the one that opens a
## wave in raid_rumour_lead_days. Hosts of this campaign (state.ai_hosts; a save
## without hosts hears nothing) that cross within raid_rumour_lead_days of one
## another are one wave, opened by the first to cross (ties to the earlier
## code). The rumour's letter (warnings) and its ghost (Sighting.update) both
## ask this.
static func rumoured_host(repo: DataRepository, state: GameState) -> String:
	var lead := int(repo.bal("raid_rumour_lead_days"))
	var crossing := state.absolute_day() + lead
	var opens := ""
	for h: String in host_codes(state):
		var row := row_of(repo, state, h)
		if row.is_empty():
			continue
		var day := int(row["appear_day"])
		if day < crossing and day >= crossing - lead:
			return ""                    # its wave has been told of already
		if day == crossing and opens == "":
			opens = h
	return opens


## --- engage and retreat ---------------------------------------------------

## Whether the host takes a fight of `columns` with the player regiments it sees: their
## odds (BattleRounds.odds_permille of their side_power attacking against the others'
## defending, each against the other's height) at least the doctrine's
## engage_odds_permille. Nothing seen is a fight it takes; without a column it
## takes none. EnemyAnswer says which columns and which regiments count.
static func engages(repo: DataRepository, state: GameState, host_code: String, columns: Array, seen_player_codes: Array) -> bool:
	if columns.is_empty():
		return false
	var stance := func(c: String) -> String: return BattleSystem.stance_of(state, c)
	var att := BattleRounds.side_power(repo, state, columns, stance, true, seen_player_codes)
	var def := BattleRounds.side_power(repo, state, seen_player_codes, stance, false, columns)
	return BattleRounds.odds_permille(att, def) >= doctrine_of(repo, state, host_code).engage_odds_permille


## Why the host turns for home, "" when it holds on: it was beaten
## (__lost_battle; one column that broke in a battle still going on, or one its
## side won, or a fight lost by a small part of it, is no reason); its live columns' mean
## morale below the doctrine's retreat_morale; or its hungriest live column's
## days in hand (ArmyStores.days_in_hand) below ai_retreat_supply_days — but a
## host that HOLDs a town it took lives off the town and never goes home hungry.
static func should_retreat(repo: DataRepository, state: GameState, host_code: String, after_meal := false) -> String:
	var live := live_regiments(repo, state, host_code)
	if __lost_battle(repo, state, host_code, live):
		return BEATEN
	if live.is_empty():
		return ""
	var morale := 0
	for c: String in live:
		morale += state.foes[c].morale
	var least := EnemyTargets.least_days(repo, state, host_code, after_meal)
	@warning_ignore("integer_division")  # whole points
	morale /= live.size()
	var floor_morale := doctrine_of(repo, state, host_code).retreat_morale
	if morale < floor_morale:
		return "morale %d below %d" % [morale, floor_morale]
	var floor_days := int(repo.bal("ai_retreat_supply_days"))
	var mind := HostMind.of(state, host_code)
	if least < floor_days and (mind == null or mind.mode != MODE_HOLD):
		return "supplies for %d days, below %d" % [least, floor_days]
	return ""


## Whether the host is beaten: it left the crown a field (WarBeats' `field_lost_day`) or its side is
## routed in a battle not over yet, with enough of its men in it (EnemyAnswer.beaten_by), or every
## one of its `live` columns is falling back.
static func __lost_battle(repo: DataRepository, state: GameState, host_code: String, live: Array) -> bool:
	var mind := HostMind.of(state, host_code)
	if mind != null and mind.field_lost_day >= 0:
		return true
	var own := func(c: String) -> bool: return state.foes.has(c) and state.foes[c].host == host_code
	for battle: Battle in state.battles:
		if battle.flight.routed_side != "" and battle.side(battle.flight.routed_side).units.any(own) \
				and EnemyAnswer.beaten_by(repo, state, host_code, battle.id, battle.side(battle.flight.routed_side).units.filter(own)):
			return true
	return not live.is_empty() and live.all(func(c: String) -> bool:
		return state.foes[c].tie.disengaging == 1)


## The hosts whose role is one of `roles` ("main", or several: "main|reserve"), in code order.
static func hosts_in(repo: DataRepository, state: GameState, roles: String) -> Array[String]:
	var wanted := roles.split("|")
	var out: Array[String] = []
	for h: String in host_codes(state):
		if role_of(repo, state, h) in wanted:
			out.append(h)
	return out


## Whether the crown has beaten a host of `roles`: it lost a battle that sent it
## home (WarBeats' `field_lost_day`), or a column of it gave itself up.
static func beaten(repo: DataRepository, state: GameState, roles: String) -> bool:
	for h: String in hosts_in(repo, state, roles):
		if state.ai_hosts[h].field_lost_day >= 0 or regiments_of(state, h).any(
				func(c: String) -> bool: return state.foes[c].tie.captured):
			return true
	return false


## The plunder the hosts of `roles` carry, whole gold.
static func plunder_of(repo: DataRepository, state: GameState, roles: String) -> int:
	var gold := 0
	for h: String in hosts_in(repo, state, roles):
		gold += state.ai_hosts[h].plunder
	return gold


## Whether a host has been over the border its doctrine's leave_after_days
## (0: it never leaves on that account).
static func _overstayed(repo: DataRepository, state: GameState, host_code: String, today: int) -> bool:
	var days := doctrine_of(repo, state, host_code).leave_after_days
	return days > 0 and today >= int(row_of(repo, state, host_code).get("appear_day", today)) + days


## --- arrival --------------------------------------------------------------

## What an ADVANCING host does now, "" for nothing new. Nothing while any of
## its live columns is in a battle (the battle decides first). At a town a
## player regiment GARRISONS (ArmyGround.garrison_town): once its FIRST live
## column touches the town as a battle would (within battle_contact_km of a
## garrisoning regiment or of the town's point, or within the town's reach) →
## DEPLOYING, so BattleSystem holds off an isolated assault while the
## other columns come up (a reserve deploys beside its main host so) — or, for a
## NON-reserve host, ARRIVAL_RETHINK when another non-reserve host already
## besieges that town (no second siege). Else, once its first live
## column stands within battle_contact_km of the target's point: the player no
## longer holds the target → ARRIVAL_LOST (choose again); a player regiment it sees stands at the
## target → nothing (contact fights it); else a town with no garrison →
## DEPLOYING (its militia defends it) and an open manor → RAID. A host that
## turns DEPLOYING in the morning's step opens the town's record at once
## (Siege.ensure_for); one that arrives in a body-day slice opens it as
## the day's siege settles, before any assault or fall.
static func arrival_mode(repo: DataRepository, state: GameState, host_code: String) -> String:
	var mind := HostMind.of(state, host_code)
	var kind := mind.target_kind
	var id := mind.target_id
	var live := live_regiments(repo, state, host_code)
	if id == "" or live.is_empty():
		return ""
	for c: String in live:
		if BattleSystem.battle_of(state, c) != null:
			return ""
	var at := EnemyTargets.target_point_m(repo, kind, id)
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	if kind == KIND_TOWN:
		var garrison := garrison_of(repo, state, id)
		if not garrison.is_empty():
			var town_m := int(round(ArmyGround.town_reach_m(repo, id)))
			for c: String in live:
				var here := place_m(repo, state, c)
				var touches := within_m(here, at, maxi(reach, town_m))
				for p: String in garrison:
					touches = touches or within_m(here, place_m(repo, state, p), reach)
				if touches:
					if role_of(repo, state, host_code) != ROLE_RESERVE and _besieged_by_another(repo, state, host_code, id):
						return ARRIVAL_RETHINK
					return MODE_DEPLOYING
			return ""
	var come := false
	for c: String in live:
		come = come or within_m(place_m(repo, state, c), at, reach)
	if not come:
		return ""
	if not EnemyTargets.target_held(repo, state, kind, id):
		return ARRIVAL_LOST
	if not EnemyTargets.defenders_of(repo, state, kind, id, EnemyTargets.seen_by(repo, state, host_code)).is_empty():
		return ""
	if kind == KIND_TOWN:
		# an empty town is besieged, its militia raised
		if role_of(repo, state, host_code) != ROLE_RESERVE and _besieged_by_another(repo, state, host_code, id):
			return ARRIVAL_RETHINK
		return MODE_DEPLOYING
	return MODE_RAID


## The player's regiments that GARRISON a town (ArmyGround.garrison_town), in
## code order.
static func garrison_of(repo: DataRepository, state: GameState, town: String) -> Array:
	var out: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		if ArmyGround.garrison_town(repo, state, String(c)) == town:
			out.append(String(c))
	return out


## --- inside ------------------------------------------------------------------------

## The host's row of repo.raid_hosts, a garrison's its parent's (EnemyGarrison), {} for none.
static func row_of(repo: DataRepository, state: GameState, host_code: String) -> Dictionary:
	var parent := EnemyGarrison.parent_of(state, host_code)
	for row: Dictionary in repo.raid_hosts:
		if String(row["host_code"]) == parent:
			return row
	return {}


## The first main host's mind (code order), null when none is out of ASSEMBLE. Read only.
static func _main_mind(repo: DataRepository, state: GameState) -> HostMind:
	return HostMind.of(state, main_host(repo, state))


## The first main host (code order) out of ASSEMBLE, the one a reserve
## follows; "" when none.
static func main_host(repo: DataRepository, state: GameState) -> String:
	for h: String in host_codes(state):
		if role_of(repo, state, h) == ROLE_MAIN and state.ai_hosts[h].mode != MODE_ASSEMBLE:
			return h
	return ""


## The host keeps the terms its commander gave (BattleEnvoys), all its columns `parley_truce_days`
## out of reach of any battle with `foes` or another: it goes `home`, or it halts and camps under
## the truce. A column in another battle fights that one out.
static func keep_terms(repo: DataRepository, state: GameState, host_code: String, foes: Array, home: bool) -> void:
	set_mode(state, host_code, MODE_WITHDRAW if home else MODE_TRUCE, "the terms its commander gave", [])
	for c: String in regiments_of(state, host_code):
		if BattleSystem.battle_of(state, c) != null:
			continue
		BattleBreak.let_go(repo, state, c, foes, int(repo.bal("parley_truce_days")))
		if not home:
			BattleContacts.halt(state, c)
	if home:
		_march_host(repo, state, host_code)


## Whether a day of the host's truce is left: the last its columns were let go for.
static func __truce_holds(state: GameState, host_code: String) -> bool:
	return regiments_of(state, host_code).any(func(c: String) -> bool:
		return state.foes[c].tie.let_go_until >= state.absolute_day())


## Halts every live column of the host that is in no battle where it stands
## (order garrison, destination its own place) and keeps it out of contact for
## the rest of today (`disengaged_until` = today, the pause's last day, never shortening a longer
## pause): a host that found its town besieged by another stands aside while it
## chooses again.
static func _stand_aside(repo: DataRepository, state: GameState, host_code: String) -> void:
	var today := state.absolute_day()
	for c: String in live_regiments(repo, state, host_code):
		if BattleSystem.battle_of(state, c) != null:
			continue
		var e := Regiment.edit_of(state, c)
		e.order = ArmySystem.ORDER_GARRISON
		e.dest_x_m = e.x_m
		e.dest_y_m = e.y_m
		e.tie.disengaged_until = maxi(e.tie.disengaged_until, today)


## True when a non-reserve host other than `host_code` sits in SIEGE at `town`.
static func _besieged_by_another(repo: DataRepository, state: GameState, host_code: String, town: String) -> bool:
	for h: String in host_codes(state):
		if h == host_code or role_of(repo, state, h) == ROLE_RESERVE:
			continue
		var m := HostMind.of(state, h)
		if m.mode in [MODE_DEPLOYING, MODE_SIEGE] and m.target_kind == KIND_TOWN and m.target_id == town:
			return true
	return false


## A change of mode, told as a host_mode event {type, host, mode, why, day}
## in `events` — EnemyAi's own and SiegeSystem's (every mode change goes
## through here). Leaving a SIEGE clears the siege's figures and its assault
## flag (SiegeSystem.clear; SiegeSystem tells the siege lifted).
static func set_mode(state: GameState, host_code: String, mode: String, why: String, events: Array) -> void:
	var mind := HostMind.edit_of(state, host_code)
	var leaves := mind.mode in [MODE_DEPLOYING, MODE_SIEGE] and mode not in [MODE_DEPLOYING, MODE_SIEGE]
	if leaves:
		SiegeSystem.clear(state, host_code)
	mind.enter(mode, not leaves)
	events.append({"type": "host_mode", "host": host_code, "mode": mode, "why": why,
		"day": state.absolute_day()})


static func _arrival_why(mode: String) -> String:
	match mode:
		MODE_DEPLOYING:
			return "first column arrived; remaining columns are deploying"
		MODE_SIEGE:
			return "leading columns deployed at the town"
		MODE_RAID:
			return "reached an undefended target"
	return "the target is no longer the enemy's"


## Sends the host's columns where its mode wants them (_march_host), for
## SiegeSystem: a host it sends home marches at once.
static func march_host(repo: DataRepository, state: GameState, host_code: String) -> void:
	_march_host(repo, state, host_code)


## Sends the columns called to a fight there (EnemyAnswer.called), and the host's others where its
## mode wants them: ADVANCE, DEPLOYING, SIEGE and RAID
## for its target (the columns behind the first come up), RETREAT / WITHDRAW
## for its start point (a column falling back from a battle
## too: the host owns its retreat), ASSEMBLE and HOLD back to the camp or the town a
## fight drew them from; any other mode, or ADVANCE with no target,
## leaves them. A column in a battle is never ordered (an order would take it
## out of the fight); one with no fit man cannot move; one already there stays.
static func _march_host(repo: DataRepository, state: GameState, host_code: String) -> void:
	var mind := HostMind.of(state, host_code)
	var mode := mind.mode
	var to := Vector2i.ZERO
	var homeward := mode in HOMEWARD
	var stays := mode in [MODE_ASSEMBLE, MODE_HOLD]
	var called := EnemyAnswer.called(repo, state, host_code)
	for c in called:
		EnemyHostMarch.aim_with_camp_gate(repo, state, c, called[c])
	if homeward or mode == MODE_ASSEMBLE:
		to = home_m(repo, state, host_code)
	elif mode in TARGETING and mind.target_id != "":
		to = EnemyTargets.target_point_m(repo, mind.target_kind, mind.target_id)
	else:
		return
	var occupation := ""
	if mode == MODE_SIEGE and SiegeSystem.garrison_fit(repo, state, mind.target_id) == 0:
		occupation = EnemyHostMarch.occupation_column(repo, state, host_code, to)
	for c: String in live_regiments(repo, state, host_code):
		var e: Regiment = state.foes[c]
		if BattleSystem.battle_of(state, c) != null or called.has(c):
			continue
		if not homeward and e.tie.disengaging == 1:
			continue
		if stays and e.order != ArmySystem.ORDER_MARCH and within_m(e.at(), to, int(repo.bal("army_spread_reach_m"))):
			continue
		if c == occupation and BattleContacts.town_contact(repo, state, mind.target_id, c) == "":
			EnemyHostMarch.aim_with_camp_gate(repo, state, c, to)
			continue
		if mode in [MODE_DEPLOYING, MODE_SIEGE] and EnemyHostMarch.station_at_town(repo, state, c, mind.target_id, occupation):
			continue
		if e.x_m == to.x and e.y_m == to.y:
			continue
		if EnemyHostMarch.stands_halted(repo, state, c, e, to):
			continue      # a standoff before the crown (or a slot round the target) holds while its aim does
		# round ground it cannot climb, as the crown's columns go (MarchPath)
		EnemyHostMarch.aim_with_camp_gate(repo, state, c, to)


## A regiment's place in whole metres: its stored state's, else the pack's.
static func place_m(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var e := Regiment.of(state, code)
	if e != null:
		return e.at()
	return ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, Units.row(repo, code, state)))


## True when two points are no more than `metres` apart (whole numbers).
static func within_m(a: Vector2i, b: Vector2i, metres: int) -> bool:
	var dx := int(b.x) - int(a.x)
	var dy := int(b.y) - int(a.y)
	return dx * dx + dy * dy <= metres * metres
