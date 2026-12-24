class_name TickEngine
extends RefCounted

## A day the engine ran, or how far it came.
class Day:
	extends Progress

	## What happened in it.
	var journal := DayJournal.new()
	## The day that ended, counted from the reign's first.
	var ended := 0
	## It was its month's last; `report` is the month's.
	var ticked := false
	var report: TickReport = null


	static func blocked(at: DayResolution) -> Day:
		var day := Day.new(Progress.BLOCKED, at.pending_decision.duplicate(true))
		day.journal = at.journal.clone() as DayJournal
		return day


	static func stopped(why: Variant) -> Day:
		var day := Day.new(Progress.FAILED)
		day.error = why
		return day


var data: DataRepository
var actions: ActionSystem
var suggestions: SuggestionGenerator
var events: EventSystem
var last_month_report: TickReport
## The day running in parts (resolve_day's `parts`), as its last part left it; null between days.
var __in_parts: DayResolution = null
## The next piece of the phase under way (__run_pieces); 0 between phases.
var __piece := 0

func _init(d: DataRepository) -> void:
	data = d
	actions = ActionSystem.new(d)
	suggestions = SuggestionGenerator.new(d, actions)
	events = EventSystem.new(d)

## One day (the smallest unit of time): the day now
## running (`state.day`) ENDS, and the next one begins. The thirtieth day's
## end is a tick. This compatibility adapter leaves an unstarted thirtieth
## day for advance(); the game itself uses resolve_day for every boundary.
## Returns the works finished today, [{cell, building}], or [] when blocked.
func advance_day(state: GameState) -> Array:
	if state.day >= Calendar.DAYS_PER_TICK and state.day_resolution == null:
		return []
	var out := resolve_day(state)
	return out.journal.works if out.status == Progress.COMPLETE else []


func resolve_decision(state: GameState, token: String, choice: String) -> DecisionReply:
	if state.day_resolution == null:
		return DecisionReply.new(DecisionReply.STALE)
	var refusal: Variant = state.day_resolution.refusal()
	if not refusal.is_empty():
		return DecisionReply.new(DecisionReply.FAILED, refusal)
	var pending := state.day_resolution.pending_decision
	var asked := String(pending.get("kind", "")) if pending.get("token", "") == token else ""
	if asked == BattleParley.KIND:
		var talked := BattleParley.choose(data, state, token, choice)
		if not talked.is_ok():
			return talked
		var today := DayResolution.edit_of(state)
		today.journal.battles.append_array(talked.events)
		var answered := today.acknowledge(token, choice)
		talked.status = answered.status
		talked.kind = answered.kind
		return talked   # with the envoys' talk: the battle it may have ended is no longer there to ask
	if asked == "battle_event" or asked == BattleTacticChoice.KIND:
		var result: DecisionReply = BattleEvents.choose(data, state, token, choice) if asked == "battle_event" \
			else BattleTacticChoice.choose(data, state, token, choice)
		if not result.is_ok():
			return result
		DayResolution.edit_of(state).allow(choice)
	return DayResolution.edit_of(state).acknowledge(token, choice)


## close_month retains advance()'s one-day-plus-month snapshot contract.
## Once begun, the saved transaction decides whether this day closes a month.
## `parts` > 0 runs that many parts (a phase, a piece of a long one, or of a tactical substep the march with its contacts, then each battle) and
## replies RUNNING while the day has more; 0 runs it to its end.
## A day run in parts ends as the same day run whole.
func resolve_day(state: GameState, close_month := false, parts := 0) -> Day:
	if __in_parts != null and is_same(__in_parts, state.day_resolution):
		return __run_phases(state, parts)   # what opens a day is not run again between its parts
	__in_parts = null
	__piece = 0
	# Where a fresh day starts, before anything moves: kept in the day's own
	# journal, so the day's news (works crossing a milestone, the
	# letters that came) is measured from it even across a pause and a save.
	var start: DayStart = DayStart.of(state) if state.day_resolution == null else null
	if state.day_resolution != null:
		var refusal: Variant = state.day_resolution.refusal()
		if not refusal.is_empty():
			return Day.stopped(refusal)
	var custody := PrisonerSystem.migrate_legacy(data, state)
	if not custody.is_ok():
		return Day.stopped(custody.error)
	custody = PrisonerSystem.settle_unguarded(data, state)
	if not custody.is_ok():
		return Day.stopped(custody.error)
	last_month_report = null
	if state.day_resolution != null and state.day_resolution.is_legacy():
		return _resolve_legacy_day(state)
	if state.day_resolution == null:
		var reorg := MilitaryReorganization.reconcile(data, state)
		if not reorg.is_ok():
			return Day.stopped(reorg.error)
		state.day_resolution = DayResolution.begin(state.day,
			close_month or state.day >= Calendar.DAYS_PER_TICK, state.absolute_day(), int(data.bal("battle_substeps")))
		state.day_resolution.journal.start = start
	__restore_day(state.day_resolution.journal)
	return __run_phases(state, parts)


## The day's phases from its cursor on: to the end, to a decision, or for `parts` parts.
func __run_phases(state: GameState, parts: int) -> Day:
	__in_parts = null
	var left := parts
	while state.day_resolution.phase_cursor < DayResolution.PHASES.size():
		if not state.day_resolution.pending_decision.is_empty():
			return Day.blocked(state.day_resolution)
		var cursor := state.day_resolution.phase_cursor
		var outcome := _resolve_phase(state, DayResolution.PHASES[cursor], parts > 0)
		if outcome.status != Progress.RUNNING:   # a phase under way keeps what it gathered
			__restore_day(state.day_resolution.journal)
		if not outcome.is_ok():
			return Day.stopped(outcome.error)
		if outcome.status == Progress.BLOCKED:
			return Day.blocked(state.day_resolution)
		if outcome.status != Progress.RUNNING:
			var today := DayResolution.edit_of(state)
			today.phase_cursor = cursor + 1
			today.phase = DayResolution.PHASES[mini(cursor + 1, DayResolution.PHASES.size() - 1)]
		left -= 1
		if left == 0 and state.day_resolution.phase_cursor < DayResolution.PHASES.size():
			__in_parts = state.day_resolution
			return Day.new(Progress.RUNNING)
	return __end_day(state, state.day_resolution.absolute_day, last_month_report)


## The day is over: what it leaves to tell, and the regiments that must be divided.
func __end_day(state: GameState, ended: int, report: TickReport) -> Day:
	var over := state.day_resolution
	state.day_resolution = null
	var organization := MilitaryReorganization.reconcile(data, state)
	if not organization.is_ok():
		return Day.stopped(organization.error)
	var out := Day.new()
	out.journal = over.journal
	out.ended = ended
	out.ticked = over.closes_month()
	out.report = report
	return out


func _offer_battle_event(state: GameState, id: int) -> Progress:
	var offer := BattleEvents.offer(data, state, id)
	if offer.status == Progress.BLOCKED:
		DayResolution.edit_of(state).pending_decision = offer.decision
		return offer
	if offer.status == Progress.COMPLETE:
		var event: Dictionary = offer.event
		var battle := BattleSystem.battle_by_id(state, id)
		if battle == null:
			battle = Battle.new()
		var today := DayResolution.edit_of(state)
		if not today.journal.has_battle_token(event.token):
			today.journal.battles.append({"kind": "battle_event", "battle_id": id,
				"token": event.token, "event_id": event.event_id, "receipt": event.receipt.duplicate(true),
				"unit": event.unit, "att": battle.codes("att"), "def": battle.codes("def"),
				"town": battle.town, "place_x_m": battle.at().x, "place_y_m": battle.at().y})
		today.pending_decision = {}
	return offer


## The battle's parley once its lines stand (BattleParley.offer): the king's choice blocks
## the day; a challenge the commander settled, or the king's answered one, goes into the
## day's battles once when it is news (BattleParley.is_news, as in its report), after what
## the envoys said to an absent king's commander. The king's own talk with them went in as he
## answered (resolve_decision).
func _offer_parley(state: GameState, id: int) -> Progress:
	var offer := BattleParley.offer(data, state, id)
	if offer.status == Progress.BLOCKED:
		DayResolution.edit_of(state).pending_decision = offer.decision
		return offer
	if offer.status == Progress.COMPLETE:
		var battle := BattleSystem.battle_by_id(state, id)
		var token := String(battle.talk.rites["token"])
		var today := DayResolution.edit_of(state)
		today.journal.battles.append_array(offer.events)
		if BattleParley.is_news(offer.duel) and not today.journal.has_battle_token(token):
			var line: Dictionary = offer.duel
			line.merge({"kind": "duel", "battle_id": id, "token": token, "crown_side": BattleParley.crown_side(state, battle),
				"att": battle.codes("att"), "def": battle.codes("def"),
				"town": battle.town, "place_x_m": battle.at().x, "place_y_m": battle.at().y}, true)
			today.journal.battles.append(line)
		today.pending_decision = {}
	return offer


## The day's lists as its journal has them.
func __restore_day(journal: DayJournal) -> void:
	day_arrivals = journal.arrivals.duplicate(true)
	day_couriers = journal.couriers.duplicate(true)
	day_battles = journal.battles.duplicate(true)
	day_siege = journal.sieges.duplicate(true)
	day_raid = journal.raids.duplicate(true)
	day_supply = journal.supply.duplicate(true)
	day_conduct = journal.conduct.duplicate(true)
	day_ai = journal.host_events.duplicate(true)


## One phase; with `in_parts` the pieces of a long phase and of a tactical substep run one a call (RUNNING while more are left).
func _resolve_phase(state: GameState, phase: String, in_parts := false) -> Progress:
	match phase:
		"WORKS":
			var finished := ManorBuildings.advance_works(data, state)
			DayResolution.edit_of(state).journal.works = finished
		"MARCH_ORDERS_AND_ROUTE_SETUP":
			ArmySystem.ensure(data, state)
			for said: Dictionary in ArmyAttack.follow_day(data, state):
				DayResolution.edit_of(state).journal.attacks_ended.append(said)
				MissiveLog.add(data, state, MissiveWriter.attack_ended(data, state, said))
			BattleTaskSystem.track_day(data, state)
			ArmyTasks.step_day(data, state)
			var columns: Dictionary[String, DayColumn] = {}
			for table: Dictionary in [state.regiments, state.foes]:
				var codes: Array = table.keys()
				codes.sort()
				for code_value: Variant in codes:
					var code := String(code_value)
					if BattleRetreat.may_withdraw(state, code):
						ArmyMarch.resume_departure(data, state, code, table[code])
						BattleWayRound.look_ahead(data, state, code)
					var unit: Regiment = table[code]
					if unit.order == ArmySystem.ORDER_MARCH:
						var column := DayColumn.of_unit(unit, ArmyMarch.day_walk_budget(data, state, code))
						column.finish_today = column.day_budget_m >= int(ceil(MarchRoute.length_from(unit.at(),
							ArmyRoute.path_of(unit))))
						columns[code] = column
			DayResolution.edit_of(state).march_entries = columns
		"COURIERS":
			var rode := CourierSystem.ride_day(data, state)
			DayResolution.edit_of(state).journal.couriers = rode
		"AI_AND_SCOUT":
			return __run_pieces([
				func() -> void:
					day_ai = EnemyAi.step_day(data, state)
					day_ai.append_array(EnemyAi.think_day(data, state)),
				func() -> void: HouseLevies.defend_day(data, state),
				func() -> void:
					for m: Dictionary in EnemyAi.warnings(data, state):
						MissiveLog.add(data, state, m)
					__keep_host_events(state),
			], in_parts)
		"SIGHTING_AND_INTEL_REFRESH":
			Sighting.scout_day(data, state)
		"FIXED_TACTICAL_SUBSTEPS":
			return _resolve_battles(state, in_parts)
		"SIEGES":
			day_siege = SiegeSystem.settle_day(data, state, day_battles)
			DayResolution.edit_of(state).journal.sieges = day_siege.duplicate(true)
		"RAIDS":
			var raids := RaidSystem.settle_day(data, state, day_battles)
			DayResolution.edit_of(state).journal.raids = raids
			day_raid = raids.duplicate(true)
			day_ai.append_array(day_siege.filter(func(e: Dictionary) -> bool: return e.has("type")))
			day_ai.append_array(day_raid.filter(func(e: Dictionary) -> bool: return e.has("type")))
			__keep_host_events(state)
			# a raiding host that has left the crown's land leaves its beat
			WarBeats.settle_day(data, state, day_battles)
		"CAMPS_AND_SIGHTING":
			if state.day_resolution.protocol_version == 3:
				KingSystem.step_day(data, state)
			CampSystem.finish_day(data, state, state.absolute_day())
			Sighting.update(data, state)
		"SUPPLY_AND_CONDUCT":
			return __run_pieces([
				func() -> void:
					day_supply = SupplyLines.set_out_events(day_couriers)
					day_supply.append_array(SupplyLines.day_step(data, state)),
				func() -> void:
					ArmyStores.eat_day(data, state)
					EnemyHostMarch.eat_day(data, state),
				func() -> void: ArmyStores.hunger_day(data, state),
				func() -> void:
					day_conduct = ArmyConduct.day_step(data, state)
					RecruitmentSystem.step_day(data, state),
				func() -> void:
					day_supply.append_array(SupplyLines.warn_day(data, state))
					var today := DayResolution.edit_of(state)
					today.journal.supply = day_supply.duplicate(true)
					today.journal.conduct = day_conduct.duplicate(true),
			], in_parts)
		"DAILY_ECONOMY":
			RealmEconomy.step_day(data, state)
			HouseContract.step_day(data, state)
			ForeignCourts.step_day(data, state)
			ArmyPay.step_day(data, state)
			HouseLevies.step_day(data, state)
			ArmyPay.unpaid_leave(data, state)
		"REPORTS":
			var host_news := MissiveWriter.host_news(data, state, day_ai)
			if not host_news.is_empty():
				MissiveLog.add(data, state, host_news)
			var fights: Array = day_battles + SiegeSystem.news(day_siege) + RaidSystem.news(day_raid)
			BattleLetters.route(data, state, fights)
			if not day_supply.is_empty():
				SupplyLetters.file(data, state, day_supply)
			if not day_conduct.is_empty():
				MissiveLog.add(data, state, MissiveWriter.conduct_dispatch(data, state, day_conduct))
		"MONTH_END_IF_NEEDED":
			if state.day_resolution.closes_month():
				var pieces := __month_pieces(state)
				pieces.append(func() -> void: last_month_report.finished_works = state.day_resolution.journal.works.duplicate(true))
				return __run_pieces(pieces, in_parts)
		"CALENDAR":
			if not state.day_resolution.closes_month():
				state.day = mini(state.day_resolution.day + 1, Calendar.DAYS_PER_TICK)
		"COMPLETE":
			pass
	return Progress.new()


## Runs a phase's pieces in order from the one it is at; with `in_parts` one a call.
func __run_pieces(pieces: Array[Callable], in_parts: bool) -> Progress:
	while __piece < pieces.size():
		pieces[__piece].call()
		__piece += 1
		if in_parts and __piece < pieces.size():
			return Progress.new(Progress.RUNNING)
	__piece = 0
	return Progress.new()


func _resolve_battles(state: GameState, in_parts := false) -> Progress:
	while state.day_resolution.substep_index < state.day_resolution.substep_count:
		if state.day_resolution.battle_step == "":
			__open_substep(state)
		if state.day_resolution.protocol_version == 3:
			for battle_id in state.day_resolution.substep_battle_ids:
				if battle_id in state.day_resolution.acknowledged_encounters:
					continue
				if state.day_resolution.pending_decision.is_empty():
					DayResolution.edit_of(state).block_on_encounter(battle_id)
				return Progress.new(Progress.BLOCKED, state.day_resolution.pending_decision)
		if state.day_resolution.battle_step != "fighting":
			var ids: Array[int] = []
			for battle: Battle in state.battles:
				if not battle.id in state.day_resolution.over_battle_ids \
						and not battle.id in state.day_resolution.processed_battle_ids:
					ids.append(battle.id)
			ids.sort()
			var today := DayResolution.edit_of(state)
			today.battle_ids = ids
			today.battle_index = 0
			today.battle_step = "fighting"
			if in_parts and not ids.is_empty():
				return Progress.new(Progress.RUNNING)
		while state.day_resolution.battle_index < state.day_resolution.battle_ids.size():
			var fought := __fight_next(state)
			if fought.status != Progress.COMPLETE:
				return fought
			if in_parts and state.day_resolution.battle_index < state.day_resolution.battle_ids.size():
				return Progress.new(Progress.RUNNING)
		var over := state.day_resolution.over_battle_ids
		if not over.is_empty():
			state.battles = state.battles.filter(func(b: Battle) -> bool: return not b.id in over)
		DayResolution.edit_of(state).end_substep()
		if in_parts and state.day_resolution.substep_index < state.day_resolution.substep_count:
			return Progress.new(Progress.RUNNING)
	BattleSystem.finish_day(data, state)
	return Progress.new()


## A substep up to its contacts: the columns and the king go their way, the hosts arrive, and
## who has met whom is found.
func __open_substep(state: GameState) -> void:
	var today := DayResolution.edit_of(state)
	var index := today.substep_index
	var arrivals := ArmyMarch.untold_arrivals(data, state,
		ArmyMarch.march_day_saved(data, state, today.substep_count, index, today.march_entries))
	DayResolution.edit_of(state).journal.arrivals.append_array(arrivals)
	ArmyGround.reconcile(data, state)
	LawSystem.reconcile(data, state)
	if state.day_resolution.protocol_version >= 4:
		KingSystem.step_substep(data, state)
	var host_arrivals := EnemyAi.arrival_substep(data, state, DayResolution.edit_of(state).march_entries)
	if not host_arrivals.is_empty():
		day_ai.append_array(host_arrivals)
		__keep_host_events(state)
	var contacts := BattleContacts.prepare_day(data, state) if index == 0 \
		else BattleContacts.discover_contacts(data, state)
	var paused := ArmyTasks.pause_battles(state)
	today = DayResolution.edit_of(state)
	for code: String in paused:
		today.march_entries.erase(code)
	__keep_battle_events(today, contacts)
	today.substep_battle_ids = []
	for event: Dictionary in contacts:
		if String(event.get("kind", "")) == "start":
			today.substep_battle_ids.append(int(event["battle_id"]))
	today.battle_step = "contacted"


## The next battle's step in this substep, or the question that comes before it.
func __fight_next(state: GameState) -> Progress:
	var today := state.day_resolution
	var battle_id := today.battle_ids[today.battle_index]
	if battle_id in today.substep_battle_ids and not battle_id in today.acknowledged_encounters:
		return Progress.new(Progress.BLOCKED, DayResolution.edit_of(state).block_on_encounter(battle_id))
	var parley := _offer_parley(state, battle_id)
	if parley.status == Progress.BLOCKED:
		return parley
	var tactics := BattleTacticChoice.offer(data, state, battle_id)
	if tactics.status == Progress.BLOCKED:
		DayResolution.edit_of(state).pending_decision = tactics.decision
		return tactics
	var offer := _offer_battle_event(state, battle_id)
	if offer.status == Progress.BLOCKED:
		return offer
	var result := BattleSystem.step_battle(data, state, battle_id)
	if not result.is_ok():
		return result
	today = DayResolution.edit_of(state)
	__keep_battle_events(today, result.events)
	today.processed_battle_ids.append(battle_id)
	today.battle_index += 1
	return Progress.new()


func __keep_host_events(state: GameState) -> void:
	DayResolution.edit_of(state).journal.host_events = day_ai.duplicate(true)


func __keep_battle_events(today: DayResolution, battle_events: Array) -> void:
	for event: Dictionary in battle_events:
		var recorded := event.duplicate(true)
		recorded["substep_index"] = today.substep_index
		today.journal.battles.append(recorded)


## A day an older save began without a protocol, by its own phases (DayResolution.LEGACY_PHASES).
func _resolve_legacy_day(state: GameState) -> Day:
	if state.day_resolution.phase == "prepare":
		var done := _before_battles(state)
		__capture_day(state)
		var contacts := BattleContacts.prepare_day(data, state)
		var today := DayResolution.edit_of(state)
		today.journal.works = done
		today.journal.battles = contacts
		today.battle_ids.assign(state.battles.map(func(b: Battle) -> int: return b.id))
		today.battle_ids.sort()
		today.phase = "encounters"
	if state.day_resolution.phase == "encounters":
		var today := DayResolution.edit_of(state)
		for event: Dictionary in today.journal.battles:
			if event["kind"] != "start":
				continue
			var token := "%d:encounter:%d" % [today.day, int(event["battle_id"])]
			if token in today.consumed_tokens:
				continue
			today.pending_decision = {"token": token, "kind": "encounter",
				"battle_id": int(event["battle_id"]), "choices": ["continue"], "selected": ""}
			return Day.blocked(today)
		today.pending_decision = {}
		today.phase = "battles"
	if state.day_resolution.phase == "battles":
		while state.day_resolution.battle_index < state.day_resolution.battle_ids.size():
			var id := state.day_resolution.battle_ids[state.day_resolution.battle_index]
			if _offer_battle_event(state, id).status == Progress.BLOCKED:
				return Day.blocked(state.day_resolution)
			var step := BattleSystem.step_battle(data, state, id)
			if not step.is_ok():
				return Day.stopped(step.error)
			var today := DayResolution.edit_of(state)
			today.journal.battles.append_array(step.events)
			today.battle_index += 1
		BattleSystem.finish_day(data, state)
		DayResolution.edit_of(state).phase = "finish"
	__restore_day(state.day_resolution.journal)
	_after_battles(state)
	__capture_day(state)
	var report: TickReport = null
	if state.day_resolution.month_end:
		report = _settle_month(state)
		report.finished_works = state.day_resolution.journal.works.duplicate(true)
	else:
		state.day += 1
	return __end_day(state, state.day_resolution.day, report)


func __capture_day(state: GameState) -> void:
	var journal := DayResolution.edit_of(state).journal
	journal.arrivals = day_arrivals.duplicate(true)
	journal.couriers = day_couriers.duplicate(true)
	journal.supply = day_supply.duplicate(true)
	journal.conduct = day_conduct.duplicate(true)
	journal.host_events = day_ai.duplicate(true)
	journal.sieges = day_siege.duplicate(true)
	journal.raids = day_raid.duplicate(true)


## The day `state.day` ends (the date shown
## is the day being played, and all of it happens as that day ends): works
## step, the columns march, the couriers ride, the host eats. Returns the
## works finished.
func _before_battles(state: GameState) -> Array:
	day_supply = []
	day_conduct = []
	day_siege = []
	day_raid = []
	var done := ManorBuildings.advance_works(data, state)
	# A day on the road for every regiment under a march order.
	# The arrivals go on day_arrivals rather than into the
	# return value, which is the finished WORKS and is asserted as such by
	# tests/kernel/test_tick_engine.gd.
	day_arrivals = ArmyMarch.untold_arrivals(data, state, ArmyMarch.march_day(data, state))
	# A seat whose town has fallen is cleared.
	ArmyGround.reconcile(data, state)
	# Following reads the column's actual endpoint after its march and settlement.
	if not state.day_resolution.journal.king_advanced:
		KingSystem.step_day(data, state)
		var journal := DayResolution.edit_of(state).journal
		journal.king_advanced = true
		journal.king_state = state.king_state.duplicate(true)
	if state.king_state.is_empty():
		state.king_state = state.day_resolution.journal.king_state.duplicate(true)
	# A province or a camp the realm lost, or a camp left empty, forgets its
	# laws.
	LawSystem.reconcile(data, state)
	# The couriers ride AFTER the columns march (a one-day
	# courier arrives as the day ENDS): he reaches the column where its day
	# left it, and the order he delivers is marched on from tomorrow.
	day_couriers = CourierSystem.ride_day(data, state)
	# The raider realm's hosts, ONCE
	# a day: after the march and the couriers, so a host reads the places and
	# the garrisons the day's battles will read; BEFORE the battles, so a column
	# that marched into a garrisoned town's reach today has put its host in
	# SIEGE before the contacts are taken. step_day (the meal, retreat, arrival,
	# the columns sent on) then think_day the same day, so a host that set out
	# or stood aside today chooses before its columns march tomorrow.
	day_ai = EnemyAi.step_day(data, state)
	day_ai.append_array(EnemyAi.think_day(data, state))
	for m: Dictionary in EnemyAi.warnings(data, state):
		MissiveLog.add(data, state, m)
	var news := MissiveWriter.host_news(data, state, day_ai)
	if not news.is_empty():
		MissiveLog.add(data, state, news)
	# The scouts' and contact letters, once a day after the hosts have moved and before the battles: a
	# foe at hand of a column of ours is told BEFORE the battle letter that its
	# contact may start.
	Sighting.scout_day(data, state)
	return done


func _after_battles(state: GameState) -> void:
	# The sieges' day right AFTER the battles, once: an assault is that day's
	# town battle, and its outcome moves the siege. The siege's news rides in
	# the same battle letter, after the fighting.
	day_siege = SiegeSystem.settle_day(data, state, day_battles)
	# The raids' day right after the sieges, once: a host the day's battles
	# beat pays its spoils, a raiding host takes its day (a siege whose
	# garrison left has just turned its host RAID), one that stripped its manor
	# sets out again. Its own events (TickEngine.day_raid); its news rides in
	# the same battle letter, after the siege's.
	day_raid = RaidSystem.settle_day(data, state, day_battles)
	# A line held another day, read after the stances have settled.
	CampSystem.finish_day(data, state, state.absolute_day())
	# the sieges' and the raids' mode changes (EnemyAi.set_mode's host_mode
	# events) join the day's record of the hosts; their news is the battle letter's
	day_ai.append_array(day_siege.filter(func(e: Dictionary) -> bool: return e.has("type")))
	day_ai.append_array(day_raid.filter(func(e: Dictionary) -> bool: return e.has("type")))
	var fights: Array = day_battles + SiegeSystem.news(day_siege) + RaidSystem.news(day_raid)
	BattleLetters.route(data, state, fights)
	# The crown's sight, once a day
	# when every column has marched and fought: the rumour's host ghost on its
	# day, each foe the crown sees refreshed where it stands, the stale and
	# the destroyed forgotten.
	Sighting.update(data, state)
	# The supply lines' day: the towns
	# refill their garrisons, the wagons roll, before the host eats.
	# a supply warrant a courier delivered today sets its wagons out: said first
	day_supply = SupplyLines.set_out_events(day_couriers)
	day_supply.append_array(SupplyLines.day_step(data, state))
	# The host eats a day of its month.
	ArmyStores.eat_day(data, state)
	EnemyHostMarch.eat_day(data, state)
	# A hungry host loses heart every day.
	ArmyStores.hunger_day(data, state)
	# Living off the land and desertion: after the meal, so the warnings below
	# read what foraging left.
	day_conduct = ArmyConduct.day_step(data, state)
	# Assembly completes at the day-end; the new unit first acts tomorrow.
	RecruitmentSystem.step_day(data, state)
	# The day's supply warnings, read off what the host has left after eating.
	day_supply.append_array(SupplyLines.warn_day(data, state))
	# The month's economy is computed a bucket a day.
	RealmEconomy.step_day(data, state)
	HouseContract.step_day(data, state)
	# a foreign host across the border drops its realm's standing
	ForeignCourts.step_day(data, state)
	ArmyPay.step_day(data, state)
	# after the day's pay, so the last free day is still the house's
	HouseLevies.step_day(data, state)
	# a house's unpaid regiment held by a battle goes home the day it is free
	ArmyPay.unpaid_leave(data, state)
	# day_supply holds all of the day's supply news now
	if not day_supply.is_empty():
		SupplyLetters.file(data, state, day_supply)
	if not day_conduct.is_empty():
		MissiveLog.add(data, state, MissiveWriter.conduct_dispatch(data, state, day_conduct))

## The regiments that came to rest on the last day and were not told of before
## (ArmyMarch.untold_arrivals), for the news bar.
var day_arrivals: Array = []

## The couriers' events of the last day (CourierSystem.ride_day), for the news bar.
var day_couriers: Array = []

## The supply lines' events of the last day (SupplyLines.day_step), for the
## marshal's dispatches.
var day_supply: Array = []

## The foraging and desertion events of the last day (ArmyConduct.day_step),
## for the marshal's report.
var day_conduct: Array = []

## The battles' events of the last day (BattleSystem.settle_day), for the
## battle report.
var day_battles: Array = []

## The sieges' events of the last day (SiegeSystem.settle_day), the quiet
## siege_day included; the battle letter carries SiegeSystem.news of them.
var day_siege: Array = []

## The raids' events of the last day (RaidSystem.settle_day: raid_spoils,
## raid_begin, the quiet raid_day, host_mode); the battle letter carries
## RaidSystem.news of them.
var day_raid: Array = []

## The hosts' events of the last day (EnemyAi.step_day then think_day:
## host_advance, host_mode), for the host-news letter.
var day_ai: Array = []

## The buildings the last advance() left idle that were working the month before,
## [{cell, building, missing}] in cell then code order, for
## the news bar, ONCE per spell idle; never in the TickReport.
var newly_idle: Array = []

## The families that began to withhold dues in the month last settled
## (HouseContract.settle_month), read by _settle_month after the tick has moved;
## never saved.
var began_withholding: Array = []

## What the month last settled put into the treasury from the houses' dues and
## the crown's share, less the ministers' salaries, and the trade tolls: the
## month's income the Steward weighs the pay against
## (ConcernScanner.treasury_months); never saved. The loans due are settled
## before the tolls come in, so CrownLoans.settle_month weighs the debt against
## the first part alone.
var treasury_income := 0
## The crown's civil goods of the month less the court's ration, for the same warnings; never saved.
var grain_income := 0

## The month's hazard news (Hazards: the toll, then the endings), for the news bar.
var month_hazard_news: Array = []

func _newly_idle(state: GameState, was_idle: Dictionary) -> Array:
	var out: Array = []
	var keys: Array = state.idle_buildings.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))
	for key: String in keys:
		var codes: Array = (state.idle_buildings[key] as Array).duplicate()
		codes.sort()
		for code: String in codes:
			if not code in (was_idle.get(key, []) as Array):
				out.append({"cell": int(key), "building": code,
					"missing": IndustrySystem.missing_of(data, state, int(key), code)})
	return out


func advance(state: GameState) -> TickReport:
	if state.tick == 0 and state.day_resolution == null:
		__restore_day(DayJournal.new())
		return _settle_month(state)
	var out := resolve_day(state, true)
	return out.report if out.status == Progress.COMPLETE else null


func _settle_month(state: GameState) -> TickReport:
	for piece: Callable in __month_pieces(state):
		piece.call()
	return last_month_report


## The month's settlement, in order, into a new `last_month_report`.
func __month_pieces(state: GameState) -> Array[Callable]:
	return [
		func() -> void:
			last_month_report = TickReport.new()
			__month_goods(state, last_month_report),
		func() -> void: __month_towns(state),
		func() -> void: ArmySystem.settle_month(data, state),   # wounded return, morale drifts toward what the stores just refilled allow, training grows
		func() -> void: __month_houses(state, last_month_report),
		func() -> void: __month_laws(state, last_month_report),
		func() -> void: __month_supply(state),
		func() -> void: __month_turn(state, last_month_report),
	]


func __month_goods(state: GameState, r: TickReport) -> void:
	# The month that just ended is settled BEFORE the tick moves: its lines
	# are the month's own (growth of tick t), and the ledger reasons carry
	# its tick.
	_settle_economy(state, r)
	# Buildings eat: with this month's goods in, the lord's input buildings buy
	# next month's inputs, or stand idle. The province key and
	# the realm signature carry idle_buildings, so only a
	# province whose idle set moved goes stale — and the tick below stales them
	# all anyway, to be recomputed by the day buckets, not in one lump at the
	# month's turn.
	var was_idle: Dictionary = state.idle_buildings.duplicate(true)
	for line in IndustrySystem.settle_month(data, state):
		_apply(r, state, line.metric, line.delta, line.reason)
	newly_idle = _newly_idle(state, was_idle)
	# The war workshops: this
	# month's civil goods are in; turn the lord's share into arms before the
	# supply lines ship.
	for line in WorkshopSystem.settle_month(data, state):
		_apply(r, state, line.metric, line.delta, line.reason)
	# The trade tolls: after the workshops, with the month's other flows. A
	# toll reads only ownership, the deals and the steward, and pays into the
	# TREASURY, which neither the workshops (the lord's goods) nor the supply
	# lines (the strategic goods) touch — so its place among them changes no
	# figure; it stands here, before the supply lines. The month's dues and
	# the loans due and salaries (_settle_economy) are settled before it, so a
	# toll is in the treasury for the month's tribute
	# (ForeignCourts.settle_month) and for next month's loans.
	for line in MarketSystem.settle_month(data, state):
		_apply(r, state, line.metric, line.delta, line.reason)
		treasury_income += int(line.delta)


func __month_towns(state: GameState) -> void:
	# The provinces' wealth tiers are settled with the month: state, so
	# no reader's timing can decide what a spy's report says.
	Intel.settle_wealth_tiers(data, state)
	# Whatever else moved the strategic pools this month (the workshops'
	# lines, the industry's inputs) is settled into the towns.
	TownStores.reconcile(data, state)
	# The steward's report on the month just settled: ground
	# truth. The reign's OPENING tick (tick 0, run once at the
	# start before any day is played) settles no real month, so it files no
	# report — tick is 0 here only on that one call;
	# every later settled month has already been incremented past it.
	if state.tick > 0:
		MissiveLog.add(data, state, MissiveWriter.monthly(data, state, state.tick))
	# The houses that began to withhold are told in ONE letter, the opening
	# tick's too: a house may open the reign ill-disposed.
	if not began_withholding.is_empty():
		MissiveLog.add(data, state, MissiveWriter.dues_withheld(data, state, began_withholding))


func __month_houses(state: GameState, r: TickReport) -> void:
	# What a house remembers of the month's service and pay, after the pay.
	HouseLevies.settle_month(data, state)
	# A house's regiments pass with the province they were raised from
	# (ECONOMY_SYSTEM.md §5.1), after the month's pay, so the days a house kept
	# a regiment are charged to that house.
	HouseLevies.settle_owners(data, state)
	# The month abroad (ECONOMY_SYSTEM.md §7): trade moves each foreign realm's
	# standing and its treasury refills, after the men's pay (§8); the tribute's
	# treasury lines are the month's report's.
	r.metric_deltas.append_array(ForeignCourts.settle_month(data, state))
	# The columns that lived off the land settle their month right after it, so
	# the drift and the wound recovery above do not undo the foraging's gain
	# and wounds. Once per advance: once a month, the reign's opening tick
	# included (no unit has foraged then).
	ArmyConduct.settle_units(data, state)


func __month_laws(state: GameState, r: TickReport) -> void:
	# The camp laws' month: each realm line scaled by the share of the
	# host's men under its value.
	for line in LawEffects.month_lines(data, state):
		_apply(r, state, line.metric, line.delta, line.reason)
	# The development axes' month: the
	# laws' drift and the untended decay, one DEVELOPMENT outcome.
	DevelopmentSystem.settle_month(data, state)
	# Their tier effects pay AFTER the settlement, so a tier reached this month
	# pays this month.
	for line in DevelopmentSystem.month_lines(data, state):
		_apply(r, state, line.metric, line.delta, line.reason)


func __month_supply(state: GameState) -> void:
	# The marshal's month: his
	# report, his skims banked, the lines' counters reset.
	var supply_rows := SupplyLines.settle_month(data, state)
	if state.tick > 0:
		MissiveLog.add(data, state, MissiveWriter.marshal_report(data, state, state.tick, supply_rows))
	# The hazards take their month's toll.
	month_hazard_news = Hazards.settle_regiments(data, state)


## The tick moves; what follows belongs to the month that begins.
func __month_turn(state: GameState, r: TickReport) -> void:
	state.tick += 1
	state.day = 1
	month_hazard_news.append_array(Hazards.settle_month(data, state))
	r.tick = state.tick
	r.season = state.season()
	r.year = state.year()
	r.outcomes = state.recent_outcomes
	state.recent_outcomes = []
	_drift(state, r)
	r.relationship_deltas = RelationshipGraph.drift(state, data)
	r.claim_resolutions = ClaimLedger.resolve_due(data, state, state.tick)
	for at in state.promises.size():
		if state.promises[at].is_open() and state.promises[at].months_left(state) < 0:
			var promise := RoyalPromise.settle(state, at, RoyalPromise.BROKEN)
			var who := promise.to
			if state.characters.has(who):
				var c: Character = state.characters[who]
				c.change_opinion(int(data.bal("promise_broken_opinion")),
					Msg.make("opinion.reason.promise_broken", {"code": promise.order}), state.tick)
				if not "grudge" in c.flags:
					c.flags.append("grudge")
			r.promise_events.append(promise)
	# After the month's opinions have moved, before the council's matter is chosen; the new
	# tie first, since a faction holds together by its members' ties.
	r.relationship_deltas.append_array(CourtTies.settle_month(data, state))
	FactionSystem.settle_month(data, state)
	ChapterArcs.settle_month(data, state)
	r.concerns = ConcernScanner.scan(state, data, treasury_income, grain_income)
	r.suggestions = suggestions.generate(state, r.concerns)
	SuggestionGenerator.remember(state, r.suggestions)
	Bond.open_month(data, state)
	r.event = events.roll(state)
	MilitaryRoster.forget_spent(state)
	r.purses = Purses.close_month(state)

## The month's settlement: the tax of the crown's own manors to the lord's
## purse, the dues of every house of the realm to the crown's treasury
## (HouseContract.settle_month moves the houses' purses), the crown's share of
## the other goods, less the loans due (CrownLoans.settle_month), the ministers'
## salaries and the court's ration; the
## harvest in autumn. Whole gold, from RealmEconomy's sums. Fills
## `began_withholding` with the families that began to withhold this month.
func _settle_economy(state: GameState, r: TickReport) -> void:
	# Every key is there: CampaignFactory.default_metrics is the one place a
	# metric's presence is settled, for a fresh campaign and an old save alike.
	var m := state.metrics
	HouseContract.ensure(data, state)
	var p := RealmEconomy.purses(data, state)
	began_withholding = HouseContract.settle_month(data, state, p["houses"])
	var lord: Dictionary = p["lord"]
	var crown_share: Dictionary = p["realm_share"]
	# Two purses. The LORD's: the tax of the manors the player's house holds and
	# the goods of the provinces it controls, in full.
	_apply(r, state, "lord_gold", float(int(lord["tax"])), Msg.make("world.month.lord_tax"))
	_apply(r, state, "lord_strategic", float(int(lord["strategic"])), Msg.make("world.month.lord_strategic"))
	_apply(r, state, "lord_civil", float(int(lord["civil"])), Msg.make("world.month.lord_civil"))
	# The CROWN's treasury and stores: the houses' dues, and its share of every
	# other province's goods.
	_apply(r, state, "treasury", float(int(crown_share["tax"])), Msg.make("world.month.crown_tax"))
	_apply(r, state, "strategic", float(int(crown_share["strategic"])),
		Msg.make("world.month.crown_strategic"))
	_apply(r, state, "grain", float(int(crown_share["civil"])), Msg.make("world.month.crown_civil"))
	# ...and the same goods into the towns that hold them: the metrics just
	# raised are the towns' sums.
	TownStores.deposit_month(data, state)
	_set_metric(r, m, "tax_income", float(int(lord["tax"]) + int(crown_share["tax"])), Msg.make("world.month.tax_income"))
	# The court is the crown's: its ministers and its table.
	var paid := salaries(data, state)
	treasury_income = int(crown_share["tax"]) - paid
	# Loans due are paid before the ministers (ECONOMY_SYSTEM.md §8), weighed
	# against the month's income for the church.
	r.metric_deltas.append_array(CrownLoans.settle_month(data, state, treasury_income))
	_apply(r, state, "treasury", float(-paid), Msg.make("world.month.salaries"))
	var people := court_people(data, state)
	var ration := ration_of(data, state)
	_apply(r, state, "grain", float(-ration), Msg.make("world.month.ration"))
	grain_income = int(crown_share["civil"]) - ration
	# The harvest and the buildings are the lord's own fields and walls.
	if Calendar.season_name(state.tick + 1) == "Autumn":
		_apply(r, state, "lord_civil", float(int(roundf(float(people) / 1000.0 * data.bal("harvest_civil_per_1000")))),
			Msg.make("world.month.harvest"))
	var built := ManorBuildings.crown_building_effects(data, state)
	_apply(r, state, "lord_gold", float(int(built["treasury"])), Msg.make("world.month.rents"))
	_apply(r, state, "lord_civil", float(int(built["grain"])), Msg.make("world.month.mills"))
	# The floor is a line like any other (invariant 4): what could not be
	# eaten is written off with its reason, never cut silently.
	for pool: String in ["grain", "lord_civil"]:
		if m[pool] < 0.0:
			_apply(r, state, pool, -m[pool], Msg.make("world.month.floor"))
	if data.bal("economy_check_full") > 0.0:
		var bad := RealmEconomy.check_full(data, state)
		if not bad.is_empty():
			push_error("economy_check_full: %d province(s) differ from the cache: %s" % [bad.size(), str(bad[0])])

## What the seated ministers draw from the treasury a month.
static func salaries(repo: DataRepository, state: GameState) -> int:
	var out := 0
	for seat: String in state.council:
		out += int(float((repo.seats.get(seat, {}) as Dictionary).get("salary_gold", 0)))
	return out

## The people of the provinces the crown controls — the mouths the court's
## ration feeds and the harvest is counted by. Also read by the LEDGER.
static func court_people(repo: DataRepository, state: GameState) -> int:
	var people := 0
	for code: String in MapManors.controlled_provinces(repo, state):
		people += RealmEconomy.figure(repo, state, "economy.provinces.%s.rural_population" % code)
		people += RealmEconomy.figure(repo, state, "economy.provinces.%s.urban_population" % code)
	return people

## The province the court sits in, whose grain law rations its table: the
## realm's capital's province while the realm holds it, else the crown's
## home province (MapManors.home_province).
static func court_province(repo: DataRepository, state: GameState) -> String:
	var realm := repo.resolve_realm("player_realm")
	var cap := String((repo.kingdoms.get(realm, {}) as Dictionary).get("capital_burg", ""))
	var code := String((repo.burgs.get(cap, {}) as Dictionary).get("province_code", ""))
	if code != "" and MapOwnership.owner_of(repo, state, code) == realm:
		return code
	return MapManors.home_province(repo, state)

## The court's ration of civil goods this month, halved while the grain law
## in force where the court sits is `ration` (`market` and `release` feed it
## in full). Whole gold (invariant 11).
static func ration_of(repo: DataRepository, state: GameState) -> int:
	var ration := int(roundf(float(court_people(repo, state)) / 1000.0 * repo.bal("ration_gold_per_1000")))
	if LawSystem.value(repo, state, "grain_ration", court_province(repo, state)) == "ration":
		@warning_ignore("integer_division")  # whole gold (invariant 11)
		ration = ration / 2
	return ration

func _drift(state: GameState, r: TickReport) -> void:
	var m := state.metrics
	var cap := data.bal("admin_base")
	if state.council.has("chancellor"):
		var ch: Character = state.characters[state.council["chancellor"]]
		var capacity_bonus_per_skill: float = float(data.seats["chancellor"]["capacity_bonus_per_skill"])
		cap += ch.skills["sk_admin"] * capacity_bonus_per_skill
	else:
		cap -= data.bal("chancellor_vacancy_penalty")
	# an empty seat and a strong faction together may take more than there is
	cap = maxf(0.0, cap + FactionSystem.admin_capacity(data, state))
	_set_metric(r, m, "admin_capacity", cap, Msg.make("world.month.admin"))
	# What the crown's finished buildings do each tick: a
	# chapel's sermons, a hall's order, its walls (the gold and the goods
	# are settled with the month, in _settle_economy).
	var built := ManorBuildings.crown_building_effects(data, state)
	_apply(r, state, "church_opinion", float(built["church_opinion"]), Msg.make("world.month.chapels"))
	_apply(r, state, "peasant_contentment", float(built["peasant_contentment"]), Msg.make("world.month.lords_in_residence"))
	_apply(r, state, "unrest", float(built["unrest"]), Msg.make("world.month.walls"))
	# The hazards' toll on the realm (a lean year's hunger, PROLOGUE_ACTS.md §3.4).
	for toll in Hazards.realm_toll(data, state):
		_apply(r, state, toll.metric, toll.delta, toll.reason)
	# the tax in force across the realm, weighted by each province's people
	# (laws), not the decreed mirror
	var taxed := LawSystem.weighted_number(data, state, "tax_rate")
	var unrest_delta: float = (taxed - data.bal("unrest_tax_pivot")) * data.bal("unrest_tax_pressure") - data.bal("unrest_decay")
	if m["grain"] <= 0.0:
		unrest_delta += data.bal("unrest_famine")
	_apply(r, state, "unrest", unrest_delta, Msg.make("world.month.tax_pressure"))
	_drift_toward(r, state, "peasant_contentment", data.bal("drift_baseline"), data.bal("contentment_drift"), Msg.make("world.month.life_goes_on"))
	var name_rate := "legitimacy_mend" if m["legitimacy"] < data.bal("drift_baseline") else "legitimacy_drift"
	_drift_toward(r, state, "legitimacy", data.bal("drift_baseline"), data.bal(name_rate), Msg.make("world.month.memory_settles"))
	_drift_toward(r, state, "church_opinion", data.bal("drift_baseline"), data.bal("church_drift"), Msg.make("world.month.sermons_soften"))
	if m["army_quality"] > data.bal("army_floor"):
		_apply(r, state, "army_quality", -data.bal("army_decay"), Msg.make("world.month.drills_lapse"))
	# what the month's orders, laws and events summed to is cut only here, so that they weigh against one another
	for metric: String in m:
		if WorldLedger.in_points(data, metric):
			m[metric] = clampf(m[metric], 0.0, 100.0)

## `reason` is a sentence, or a message (Msg) — a law's month line is one.
func _apply(r: TickReport, state: GameState, metric: String, delta: float, reason: Variant) -> void:
	if is_zero_approx(delta):
		return
	Purses.move(state, metric, delta, reason)
	r.metric_deltas.append(Change.OfMetric.new(metric, delta, reason))

func _set_metric(r: TickReport, m: Dictionary, metric: String, value: float, reason: Variant) -> void:
	var delta: float = value - m[metric]
	m[metric] = value
	if not is_zero_approx(delta):
		r.metric_deltas.append(Change.OfMetric.new(metric, delta, reason))

func _drift_toward(r: TickReport, state: GameState, metric: String, baseline: float, rate: float, reason: Variant) -> void:
	var delta := clampf(baseline - float(state.metrics[metric]), -rate, rate)
	_apply(r, state, metric, delta, reason)
