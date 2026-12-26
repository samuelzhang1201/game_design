extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 4301)
	var codes := state.regiments.keys()
	codes.sort()
	var code := String(codes[0])
	var foe := String(state.foes.keys()[0])
	var battle := Battle.from_dict({"id": 430, "att": [code], "def": [foe], "rounds": 1,
		"place_x_m": 0, "place_y_m": 0})
	state.battles.assign([battle])
	Regiment.edit_of(state, code).morale = 35
	state.metrics.treasury = 100.0
	state.king_state.x_m = 0
	state.king_state.y_m = 0
	return {"repo": repo, "state": state, "battle": battle, "code": code}

## A field battle after its first round: the crown's foot and its horse in their cells, both with
## nobles, the foot first in code order. `code` is the horse.
func _nobles_in_line() -> Dictionary:
	var f := Drawn.draw_up(Drawn.field(SuiteData.repo(), 4302, ["infantry", "cavalry"], ["infantry", "infantry"], 600))
	f["code"] = f.att[1]
	for code: String in f.att:
		for id: String in f.state.military_rosters[code].cohort_ids:
			f.state.military_cohorts[id].identity = "noble"
	f.battle.rounds = 1
	f.state.king_state.x_m = int(f.battle.spot.place_x_m)
	f.state.king_state.y_m = int(f.battle.spot.place_y_m)
	_only(f, "ev_32")
	return f

func _fighting_day(state: GameState) -> DayResolution:
	var tx := DayResolution.begin(state.day, false, state.absolute_day())
	tx.phase = "FIXED_TACTICAL_SUBSTEPS"
	tx.phase_cursor = DayResolution.PHASES.find(tx.phase)
	tx.battle_step = "fighting"
	tx.battle_ids = [430]
	tx.acknowledged_encounters = [430]
	return tx

func test_event_is_saved_and_reward_is_once() -> void:
	var api: GDScript = load("res://scripts/kernel/battle_events.gd")
	assert_not_null(api)
	if api == null:
		return
	var f := _fixture()
	_leave(f, "ev_31")
	f.repo.battle_events.ev_31.chance_permille = 1000
	f.repo.battle_events.ev_31.weight = 100
	var expected_rng := Rng.from_dict(f.state.rng.to_dict())
	var draw := expected_rng.randi_range(0, 99999)
	var event: Dictionary = api.offer(f.repo, f.state, 430).decision
	assert_eq(event.event_id, "ev_31")
	assert_eq(int(event.draw), draw)
	assert_eq(int(f.state.battle_events[event.token].draw), draw)
	assert_eq(int(f.battle.happenings.event_checks[str(f.state.absolute_day())].draw), draw)
	assert_eq(f.state.rng.to_dict(), expected_rng.to_dict(), "one opportunity consumes exactly one shared-stream draw")
	var rng: Dictionary = f.state.rng.to_dict()
	assert_eq(api.offer(f.repo, f.state, 430).decision, event)
	assert_eq(f.state.rng.to_dict(), rng)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(api.offer(f.repo, restored, 430).decision, event)
	assert_eq(restored.rng.to_dict(), rng, "JSON replay consumes no additional opportunity draw")
	var result: BattleEvents.Reply = api.choose(f.repo, restored, event.token, "rally")
	assert_eq(result.status, "accepted")
	assert_eq(restored.regiments[f.code].morale, 43)
	assert_eq(int(restored.metrics.treasury), 93)
	assert_eq(api.choose(f.repo, restored, event.token, "rally").status, "duplicate")
	assert_eq(int(restored.metrics.treasury), 93)
	assert_eq(restored.rng.to_dict(), rng, "reward and duplicate receipt consume no extra draw")

func test_invalid_choice_keeps_event_and_legal_fallback() -> void:
	var api: GDScript = load("res://scripts/kernel/battle_events.gd")
	if api == null:
		return
	var f := _fixture()
	_leave(f, "ev_31")
	f.repo.battle_events.ev_31.chance_permille = 1000
	var event: Dictionary = api.offer(f.repo, f.state, 430).decision
	f.state.metrics.treasury = 0.0
	assert_eq(api.choose(f.repo, f.state, event.token, "rally").status, "invalid")
	assert_eq(f.state.battle_events[event.token].selected, "")
	assert_eq(api.choose(f.repo, f.state, event.token, "contract").status, "accepted")

func test_no_trigger_and_no_event_do_not_reroll() -> void:
	var api: GDScript = load("res://scripts/kernel/battle_events.gd")
	if api == null:
		return
	var f := _fixture()
	_leave(f, "ev_36")
	assert_eq(api.offer(f.repo, f.state, 430).status, "none")
	var rng: Dictionary = f.state.rng.to_dict()
	assert_eq(api.offer(f.repo, f.state, 430).status, "none")
	assert_eq(f.state.rng.to_dict(), rng)

## The table keeps `id` alone.
func _leave(f: Dictionary, id: String) -> void:
	for other: String in f.repo.battle_events.keys():
		if other != id:
			f.repo.battle_events.erase(other)


func _only(f: Dictionary, id: String) -> void:
	_leave(f, id)
	f.repo.battle_events[id].chance_permille = 1000

func test_reward_respects_reservations_and_reports_actual_clamp() -> void:
	var f := _fixture()
	_only(f, "ev_31")
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	f.state.metrics.treasury = 10.0
	f.state.battle_orders.test = BattleOrder.new()
	f.state.battle_orders.test.reserved_gold = 4
	assert_eq(Purses.available_gold(f.state), 6)
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "rally").status, "invalid")
	f.state.battle_orders.clear()
	Regiment.edit_of(f.state, f.code).morale = 96
	var result := BattleEvents.choose(f.repo, f.state, event.token, "rally")
	assert_eq(result.status, "accepted")
	assert_eq(f.state.regiments[f.code].morale, 100)
	assert_eq(int(result.receipt.effects[1].delta), 4)

func test_the_nobles_who_ask_to_charge_are_horse_in_their_line() -> void:
	var f := _nobles_in_line()
	assert_lt(String(f.att[0]), String(f.code), "the foot comes first in code order")
	assert_eq(BattleEvents.offer(f.repo, f.state, Drawn.ID).decision.unit, f.code, "the horse asks, not the foot")
	for change: String in ["still walking to its place", "leaving the field", "its tactic is given", "a truce is agreed"]:
		var g := _nobles_in_line()
		match change:
			"leaving the field":
				Regiment.edit_of(g.state, g.code).tie.battle_retreat = true
			"still walking to its place":
				g.battle.ground.formed_day.erase(g.code)
			"its tactic is given":  # it keeps to it, so nobody could let them charge
				g.battle.conduct.tactics = {g.code: "strike_flank"}
			"a truce is agreed":
				g.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
		assert_eq(BattleEvents.offer(g.repo, g.state, Drawn.ID).status, "none", change)

func test_a_battle_has_two_events_at_most_three_rounds_apart() -> void:
	var f := _fixture()
	_only(f, "ev_31")
	f.repo.battle_events.ev_31.cooldown_days = 0
	var rounds: Array[int] = []
	for round: int in range(1, 13):
		f.battle.rounds = round
		f.state.day += 1
		Regiment.edit_of(f.state, f.code).morale = 35
		var offered := BattleEvents.offer(f.repo, f.state, 430)
		if offered.status == "blocked":
			rounds.append(round)
			BattleEvents.choose(f.repo, f.state, offered.decision.token, "contract")
	assert_eq(rounds, [1, 4] as Array[int])

func test_bold_commander_obeys_law_and_hidden_enemy_changes_are_inert() -> void:
	var f := _nobles_in_line()
	var commander := String(f.state.characters.keys()[0])
	f.state.military_rosters[f.code].commander_id = commander
	var person: Character = f.state.characters[commander]
	person.attributes.boldness = 100
	var battle: Battle = f.battle
	battle.talk.parley = ParleyTerms.from_dict({"agreed": {"tactics": {"policy": "restrained"}}})
	f.state.king_state.x_m = 10000000
	var event := BattleEvent.from_dict({"token": "hand", "battle_id": Drawn.ID, "event_id": "ev_32", "side": "att", "unit": f.code, "commander_id": commander})
	assert_eq(BattleEvents.commander_choice(f.repo, f.state, event), "organize")
	battle.talk.parley = null
	var chosen := BattleEvents.commander_choice(f.repo, f.state, event)
	for foe: Regiment in f.state.foes.values():
		foe.morale = 0
		foe.supplies = 0
		foe.x_m = 99999999
	assert_eq(BattleEvents.commander_choice(f.repo, f.state, event), chosen)
	var offered := BattleEvents.offer(f.repo, f.state, Drawn.ID)
	assert_eq(offered.status, "complete")
	assert_eq(offered.event.selected, chosen)
	assert_eq(offered.event.received_day, -1)

func test_authority_is_frozen_across_king_arrival_departure_and_save() -> void:
	var f := _fixture()
	_only(f, "ev_31")
	var first := BattleEvents.offer(f.repo, f.state, 430)
	assert_eq(first.status, "blocked")
	f.state.king_state.x_m = 10000000
	assert_eq(BattleEvents.offer(f.repo, f.state, 430).status, "blocked")
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(BattleEvents.offer(f.repo, loaded, 430).decision, first.decision)
	f = _fixture()
	_only(f, "ev_31")
	f.state.king_state.x_m = 10000000
	var remote := BattleEvents.offer(f.repo, f.state, 430)
	assert_eq(remote.status, "complete")
	var before := SaveLoad.state_hash(f.state)
	f.state.king_state.x_m = 0
	assert_eq(BattleEvents.offer(f.repo, f.state, 430).event.selected, remote.event.selected)
	assert_ne(SaveLoad.state_hash(f.state), before, "only king position changed")
	assert_eq(f.state.battle_events[remote.event.token].received_day, -1)

func test_local_decision_revalidates_before_consuming_day_token() -> void:
	var f := _fixture()
	_only(f, "ev_31")
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	f.state.day_resolution = _fighting_day(f.state)
	f.state.day_resolution.pending_decision = event
	var engine := TickEngine.new(f.repo)
	f.state.metrics.treasury = 0.0
	assert_eq(engine.resolve_decision(f.state, event.token, "rally").status, "invalid")
	assert_false(event.token in f.state.day_resolution.consumed_tokens)
	assert_eq(engine.resolve_decision(f.state, event.token, "contract").status, "accepted")
	assert_true(event.token in f.state.day_resolution.consumed_tokens)
	assert_eq(engine.resolve_decision(f.state, event.token, "contract").status, "duplicate")

## Who meets the foe on the day of contact came with the rest: only one who joins later, or once blows
## have been struck, is a reinforcement.
func test_nobody_reinforces_on_the_day_of_contact() -> void:
	var f := _fixture()
	SuiteData.open_country(f.repo)
	_only(f, "ev_33")
	f.battle.start_day = f.state.absolute_day()
	f.battle.rounds = 0
	var others: Array = f.state.regiments.keys().filter(func(code: String) -> bool:
		return code != f.code and ArmySystem.fit_count(f.repo, f.state, code) > 0)
	assert_true(BattleContacts.join(f.repo, f.state, 430, others[0], "att"))
	assert_eq(BattleEvents.offer(f.repo, f.state, 430).status, "none")
	assert_eq(f.battle.happenings.event_reinforcements, [])
	f.battle.rounds = 1
	assert_true(BattleContacts.join(f.repo, f.state, 430, others[1], "att"))
	assert_eq(f.battle.happenings.event_reinforcements, [others[1]])


## The unit that joined, kept in reserve, holds: it strikes nobody and still defends itself. An order
## to attack commits it.
func test_a_joiner_kept_in_reserve_holds_until_it_is_committed() -> void:
	var f := _fixture()
	SuiteData.open_country(f.repo) # The one who joins needs a way to the battle, which the pack's shore may bar.
	_only(f, "ev_33")
	var other := ""
	for code: String in f.state.regiments:
		if code != f.code and ArmySystem.fit_count(f.repo, f.state, code) > 0:
			other = code
			break
	assert_ne(other, "")
	f.battle.start_day = f.state.absolute_day() - 1
	assert_true(BattleContacts.join(f.repo, f.state, 430, other, "att"))
	assert_eq(f.battle.happenings.reinforcement_evidence[0].unit, other)
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	assert_eq(event.unit, other)
	var total_fit := ArmySystem.fit_count(f.repo, f.state, f.code) + ArmySystem.fit_count(f.repo, f.state, other)
	f.battle.att.order = Battle.Order.new("attack")
	f.battle.def.order = Battle.Order.new("hold")
	for code: String in [f.code, other]:
		Regiment.edit_of(f.state, code).supplies = 1000000
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, other).kind, "attack")
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "reserve").status, "accepted")
	var held := BattleRounds.unit_action(f.repo, f.state, f.battle, other)
	assert_eq([held.kind, held.reason], ["hold", f.battle.ground.reserves[other].reason])
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.code).kind, "attack", "the other goes on")
	assert_eq(ArmySystem.fit_count(f.repo, f.state, f.code) + ArmySystem.fit_count(f.repo, f.state, other), total_fit)
	BattleOrders.issue(f.repo, f.state, BattleOrder.Request.new("commit-reserve", 430, "att", "attack", 0, {"regiment": f.code}))
	BattleOrders.deliver(f.repo, f.state, "commit-reserve")
	assert_false(f.battle.ground.reserves.has(other))
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, other).kind, "attack")

func test_event_factor_hand_calculation_and_expiry() -> void:
	var f := _fixture()
	f.battle.happenings.event_modifiers.clear()
	StateRecord.load_list([{"unit": f.code, "token": "event-one", "until_day": f.state.absolute_day(), "permille": 1100, "exposure_permille": 1000, "reason": "An event reinforces the line."}], f.battle.happenings.event_modifiers)
	var factors := BattleEvents.factors(f.state, f.battle, f.code)
	for factor: Dictionary in factors:
		factor.min_permille = 0
		factor.max_permille = 3000
	assert_eq(BattleStrength.combine(630, factors).power, 693)
	factors.append({"source": "order", "category": "action", "permille": 900, "min_permille": 0, "max_permille": 3000, "reason": "An order diverts the same action category."})
	assert_eq(BattleStrength.combine(630, factors).power, 630)
	f.state.day += 1
	assert_eq(BattleEvents.factors(f.state, f.battle, f.code), [])

func test_wounded_delay_uses_real_march_gate() -> void:
	var f := _fixture()
	_only(f, "ev_34")
	var cohort: MilitaryCohort = f.state.military_cohorts[f.state.military_rosters[f.code].cohort_ids[0]]
	cohort.fit -= 1
	cohort.wounded += 1
	f.battle.att.order = Battle.Order.new("retreat")
	f.battle.def.order = null
	Regiment.edit_of(f.state, f.code).order = "march"
	Regiment.edit_of(f.state, f.code).dest_x_m = 1000000
	Regiment.edit_of(f.state, f.code).dest_y_m = 1000000
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "wait").status, "accepted")
	assert_false(CampSystem.can_march(f.state, f.code, f.state.absolute_day()))
	assert_false(CampSystem.can_march(f.state, f.code, f.state.absolute_day() + 1))
	assert_true(CampSystem.can_march(f.state, f.code, f.state.absolute_day() + 2))
	assert_eq(f.state.regiments[f.code].morale, 33)

func test_abandoned_food_has_single_source_and_collection_conserves_it() -> void:
	var f := _fixture()
	_only(f, "ev_35")
	var foe := String(f.battle.def.units[0])
	var source := Regiment.edit_of(f.state, foe)
	source.supplies = 100
	source.order = "march"
	f.repo.balance.battle_retreat_supply_loss_permille = 250
	var at := Units.at_m(f.repo, f.state, foe)
	Regiment.edit_of(f.state, f.code).x_m = at.x
	Regiment.edit_of(f.state, f.code).y_m = at.y
	assert_true(BattleRetreat.start_retreat(f.repo, f.state, foe, f.battle))
	assert_eq(source.supplies, 75)
	var caches: Dictionary = f.battle.flight.abandoned_supplies
	var key := String(caches.keys()[0])
	assert_eq(int(caches[key].amount), 25)
	BattleRetreat.start_retreat(f.repo, f.state, foe, f.battle)
	assert_eq(int(caches[key].amount), 25, "retreat replay creates no second cache")
	var capacity := ArmyStores.max_units(f.repo, ArmyStores.supply_use(f.repo, Units.row(f.repo, f.code, f.state), f.state))
	Regiment.edit_of(f.state, f.code).supplies = capacity - 20
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	assert_eq(event.food_source, key)
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "collect").status, "accepted")
	assert_eq(f.state.regiments[f.code].supplies, capacity)
	assert_eq(int(caches[key].amount), 5)
	assert_eq(source.supplies, 75)
	assert_eq(source.supplies + int(caches[key].amount) + f.state.regiments[f.code].supplies, capacity + 80)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(BattleEvents.choose(f.repo, restored, event.token, "collect").status, "duplicate")
	assert_eq(restored.regiments[f.code].supplies, capacity)
	f.state.day += 6
	f.battle.rounds = 7
	var later: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	var result := BattleEvents.choose(f.repo, f.state, later.token, "destroy")
	assert_eq(result.status, "accepted")
	assert_eq(int(caches[key].amount), 0)
	assert_eq(int(result.receipt.effects[0].destroyed), 5)

func test_capture_revalidates_access_and_protected_withdrawal() -> void:
	var f := _fixture()
	_only(f, "ev_35")
	f.battle.flight.abandoned_supplies = {"cache": {"unit": f.battle.def.units[0], "side": "def", "x_m": 0, "y_m": 0, "amount": 25, "reason": "Rear guard abandoned actual stores."}}
	Regiment.edit_of(f.state, f.code).x_m = 0
	Regiment.edit_of(f.state, f.code).y_m = 0
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"safe_withdrawal": {"policy": "protect"}}})
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "collect").status, "invalid")
	assert_eq(int(f.battle.flight.abandoned_supplies.cache.amount), 25)
	# A lawful report/leave choice must remain available if seizure becomes barred.
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "leave").status, "accepted")
	assert_eq(int(f.battle.flight.abandoned_supplies.cache.amount), 25)

func test_reports_route_each_battle_and_only_arrival_publishes_frozen_receipts() -> void:
	var f := _fixture()
	var state: GameState = f.state
	state.day = 10
	state.couriers.clear()
	state.missives.clear()
	state.king_state.x_m = 0
	state.king_state.y_m = 0
	var fights: Array = []
	for id: int in [430, 431]:
		var token := "test-report-%d" % id
		var receipt := {"choice": "organize", "reason": "The commander obeyed the agreement.", "effects": [], "day": 10}
		state.battle_events[token] = BattleEvent.from_dict({"token": token, "battle_id": id, "event_id": "ev_32", "selected": "organize", "authority": "commander", "received_day": -1, "receipt": receipt})
		fights.append({"kind": "battle_event", "battle_id": id, "token": token, "event_id": "ev_32", "receipt": receipt.duplicate(true),
			"att": [f.code], "def": [f.battle.def.units[0]], "unit": f.code, "town": "", "place_x_m": 120000, "place_y_m": id - 430})
		fights.append({"kind": "break", "battle_id": id, "codes": [f.code], "att": [f.code], "def": [f.battle.def.units[0]],
			"town": "", "place_x_m": 120000, "place_y_m": id - 430})
	BattleLetters.route(f.repo, state, fights)
	assert_eq(state.couriers.size(), 2)
	assert_eq(state.missives.size(), 0, "remote decisions do not file immediate battle letters")
	assert_eq(state.king_state.battle_reports, [])
	for courier in state.couriers:
		var payload: KingReport = courier.first().report
		assert_eq(payload.event_tokens.size(), 1)
		assert_eq(payload.battle_id, int(courier.first().battle_id))
		assert_eq(payload.facts.size(), 2, "no other battlefield's fact rides on this courier")
	# Mutation after dispatch cannot rewrite the letter already on the road.
	fights[0].receipt.reason = "CHANGED AFTER DISPATCH"
	var frozen: KingReport = state.couriers[0].first().report
	assert_false(str(frozen.to_dict()).contains("CHANGED AFTER DISPATCH"))
	var courier: Courier = state.couriers[0]
	state.day = 12
	CourierArrivals.deliver(f.repo, state, courier)
	assert_eq(state.king_state.battle_reports.size(), 1)
	assert_eq(state.battle_events["test-report-430"].received_day, 12)
	assert_eq(state.battle_events["test-report-431"].received_day, -1)
	state.battles.clear()
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(restored.battle_events["test-report-430"].receipt.choice, "organize")

## A day's events may carry no place: the letter still says where, and a king who
## stands there needs no courier.
func test_a_day_whose_events_carry_no_place_is_reported_from_the_battle() -> void:
	for over: bool in [false, true]:
		var f := _fixture()
		var state: GameState = f.state
		state.couriers.clear()
		state.missives.clear()
		f.battle.town = ""
		f.battle.spot = Battle.Spot.new(Vector2i(480000, 310000))
		state.king_state.x_m = 480000
		state.king_state.y_m = 310000
		if over:
			state.battle_records["430"] = BattleRecord.from_dict(f.battle.to_dict())
			state.battles.clear()
		else:   # he rides with his unit, which stands off the battle's place
			var drawn := Regiment.edit_of(state, f.code)
			drawn.x_m = 700000
			drawn.y_m = 310000
			state.king_state.x_m = 700000
		BattleLetters.route(f.repo, state, [{"kind": "join", "battle_id": 430, "side": "att", "code": f.code},
			{"kind": "break", "battle_id": 430, "codes": [f.code]}])
		assert_eq(state.couriers.size(), 0, "the king is there")
		assert_eq(state.missives.size(), 1)
		if state.missives.is_empty():
			continue
		var place := Words.text(f.repo, state, MapManors.field_label(f.repo, state, f.battle.town, f.battle.at()))
		assert_ne(place, "")
		var letter: Missive = state.missives[0]
		assert_eq(Words.text(f.repo, state, letter.title), "Field report: " + place)
		assert_string_ends_with(Words.text(f.repo, state, letter.facts[0].told()), " joined the attackers at %s." % place)

func test_report_rides_two_real_days_and_json_resume_does_not_publish_early() -> void:
	var f := _fixture()
	var state: GameState = f.state
	state.day = 10
	state.couriers.clear()
	state.missives.clear()
	state.king_state.x_m = 0
	state.king_state.y_m = 0
	for weather: WeatherKind in f.repo.weather_kinds.values():
		weather.speed_permille = 1000
	f.repo.balance.courier_base_km_per_day = 100
	f.repo.road_speed.sea = 1000
	var token := "two-day-report"
	state.battle_events[token] = BattleEvent.from_dict({"received_day": -1, "selected": "organize", "event_id": "ev_32", "receipt": {"reason": "The commander held the nobles."}})
	var payload := {"battle_id": 430, "day": 10, "event_tokens": [token], "title": "Frozen report", "facts": [Missive.Said.new("decision", "Decision", "The commander held the nobles.").to_dict()]}
	var courier := CourierSystem.dispatch_king_report(f.repo, state, 430, KingReport.from_dict(payload),
		{"place_x_m": 200000, "place_y_m": 0})
	courier.path = [[0, 0, "sea"]]
	assert_eq(CourierSystem.days_left(f.repo, state, courier), 2)
	state.day = 11
	CourierArrivals.ride_day(f.repo, state)
	assert_eq(state.missives.size(), 0)
	assert_eq(state.battle_events[token].received_day, -1)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	state.battles.clear()
	state.day = 12
	CourierArrivals.ride_day(f.repo, state)
	assert_eq(state.couriers.size(), 0)
	assert_eq(state.missives.size(), 1)
	assert_eq(state.battle_events[token].received_day, 12)
	assert_eq(state.king_state.battle_reports[0].title, "Frozen report")

func test_failed_round_retry_keeps_one_event_and_one_paid_receipt() -> void:
	var f := _fixture()
	_only(f, "ev_31")
	f.battle.town = ""
	f.battle.att.order = Battle.Order.new("attack")
	f.battle.def.order = null
	Regiment.edit_of(f.state, f.code).supplies = 100000
	# The lines are drawn up before the day whose round fails.
	SuiteData.open_country(f.repo)
	var foe := String(f.battle.def.units[0])
	Drawn.stand(f.state, f.code, Vector2i(11550, 10000))
	Drawn.stand(f.state, foe, Vector2i(8450, 10000))
	f.state.king_state.x_m = 10000
	f.state.king_state.y_m = 10000
	BattleFormation.ensure(f.battle)
	BattleDeployment.choose_ground(f.repo, f.state, f.battle)
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(BattleEngagement.pairs(f.repo, f.state, f.battle).size(), 1)
	f.state.day_resolution = _fighting_day(f.state)
	var engine := TickEngine.new(f.repo)
	var blocked := engine.resolve_day(f.state)
	assert_eq(blocked.status, "blocked")
	var token := String(blocked.decision.token)
	assert_eq(engine.resolve_decision(f.state, token, "rally").status, "accepted")
	PersonnelReceipt.file(f.state, "battle:430:round:2", {"conflict": true})
	assert_eq(engine.resolve_day(f.state).status, "error")
	var once := SaveLoad.state_hash(f.state)
	assert_eq(engine.resolve_day(f.state).status, "error")
	assert_eq(SaveLoad.state_hash(f.state), once)
	assert_eq(f.state.day_resolution.journal.battles.size(), 1)
	assert_eq(int(f.state.metrics.treasury), 93)

func test_newly_affordable_choice_revalidates_without_partial_consumption() -> void:
	var f := _fixture()
	_only(f, "ev_31")
	f.state.metrics.treasury = 0.0
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	assert_false("rally" in event.choices)
	f.state.day_resolution = _fighting_day(f.state)
	f.state.day_resolution.pending_decision = event
	f.state.metrics.treasury = 100.0
	var engine := TickEngine.new(f.repo)
	assert_eq(engine.resolve_decision(f.state, event.token, "rally").status, "accepted")
	assert_true(event.token in f.state.day_resolution.consumed_tokens)
	assert_eq(int(f.state.metrics.treasury), 93)

func test_commander_score_hand_values_and_stable_choice_tie() -> void:
	var f := _fixture()
	var commander := String(f.state.military_rosters[f.code].commander_id)
	var person: Character = f.state.characters[commander]
	person.attributes.boldness = 10
	person.attributes.compassion = 0
	person.skills.sk_martial = 5
	var event := BattleEvent.from_dict({"token": "hand", "battle_id": 430, "event_id": "ev_32", "side": "att", "unit": f.code, "known_context": {"morale": 100}})
	assert_eq(BattleEvents.commander_choice(f.repo, f.state, event), "charge", "charge 0+2*10+1*5=25; organize 2-10+5=-3")
	for row: BattleChoice in f.repo.battle_event_choices:
		if row.event_id == "ev_32":
			row.score = 0
			row.boldness = 0
			row.martial = 0
			row.compassion = 0
	f.repo.battle_event_choices.reverse()
	assert_eq(BattleEvents.commander_choice(f.repo, f.state, event), "charge", "Stable ID sorts charge before organize when both score zero")

func test_charge_exposure_hand_calculation_and_protection() -> void:
	var f := Drawn.draw_up(Drawn.field(SuiteData.repo(), 4301, ["infantry"], ["infantry"]))
	var code: String = f.att[0]
	f.battle.happenings.event_modifiers.clear()
	StateRecord.load_list([{"unit": code, "token": "charge", "until_day": f.state.absolute_day(), "permille": 1150, "exposure_permille": 1150, "reason": "Nobles expose the charging line."}], f.battle.happenings.event_modifiers)
	assert_eq(Drawn.context(f, code).loss_permille, 1150, "1000 * 1150 / 1000 = 1150 incoming exposure")
	assert_eq(Drawn.context(f, f.def[0]).loss_permille, 1000, "his alone")
	f.battle.att.order = Battle.Order.new("retreat")
	f.battle.def.order = Battle.Order.new("attack")
	assert_eq(Drawn.context(f, code).loss_permille, 1725, "1500 * 1150 / 1000, as he is pursued")
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"safe_withdrawal": {"policy": "protect"}}})
	assert_null(Drawn.pair_of(f, code), "Exposure cannot revive casualties forbidden by safe withdrawal")

func test_missing_or_captured_target_has_contextual_zero_cost_report_fallback() -> void:
	for change: String in ["removed", "captured", "battle_ended"]:
		var f := _fixture()
		_only(f, "ev_31")
		var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
		f.state.day_resolution = _fighting_day(f.state)
		f.state.day_resolution.pending_decision = event
		match change:
			"removed": f.state.regiments.erase(f.code)
			"captured": Regiment.edit_of(f.state, f.code).tie.captured = true
			"battle_ended": f.state.battles.clear()
		var options := BattleEvents.choices_for(f.repo, f.state, f.state.battle_events[event.token])
		var legal: Array = options.filter(func(option: DecisionView.Option) -> bool: return option.legal)
		assert_eq(options.size(), 1, change + " projects only the terminal report")
		assert_eq(legal.size(), 1, change)
		assert_eq(legal[0].id, "report", change)
		var engine := TickEngine.new(f.repo)
		assert_eq(engine.resolve_decision(f.state, event.token, "rally").status, "invalid")
		assert_eq(int(f.state.metrics.treasury), 100)
		assert_eq(engine.resolve_decision(f.state, event.token, "report").status, "accepted")
		assert_eq(int(f.state.metrics.treasury), 100)
		assert_eq(f.state.battle_events[event.token].receipt.effects[0].cancelled, true)
		assert_true(event.token in f.state.day_resolution.consumed_tokens)

func test_local_charge_law_revoked_keeps_ordered_safe_fallback() -> void:
	var f := _nobles_in_line()
	f.battle.att.order = Battle.Order.new("attack")
	f.battle.def.order = null
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, Drawn.ID).decision
	assert_true("charge" in event.choices)
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "charge").status, "invalid")
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "organize").status, "accepted")
	assert_eq(BattleOrders.kind(f.battle, "att"), "hold")

func test_tunnel_authorship_defines_material_reroute_and_declared_risk_boundary() -> void:
	var f := _fixture()
	var choices: Dictionary = {}
	for row: BattleChoice in f.repo.battle_event_choices:
		if row.event_id == "ev_36": choices[row.choice_id] = row
	assert_eq(choices.shore.material, "timber")
	assert_gt(choices.shore.material_units, 0)
	assert_gt(choices.reroute.progress_loss, 0)
	assert_gt(choices.continue.risk_permille, 0)
	assert_ne(choices.continue.risk_text, "")
	_only(f, "ev_36")
	assert_eq(BattleEvents.offer(f.repo, f.state, 430).status, "none", "P6 connects the real engineering trigger")


func test_destroy_abandoned_food_respects_authored_amount_cap() -> void:
	var f := _fixture()
	_only(f, "ev_35")
	f.battle.flight.abandoned_supplies = {"cache": {"unit": f.battle.def.units[0], "side": "def", "x_m": 0, "y_m": 0, "amount": 250, "reason": "The departing column abandoned its stores."}}
	Regiment.edit_of(f.state, f.code).x_m = 0
	Regiment.edit_of(f.state, f.code).y_m = 0
	var supplies: int = f.state.regiments[f.code].supplies
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, 430).decision
	var result := BattleEvents.choose(f.repo, f.state, event.token, "destroy")
	assert_eq(result.status, "accepted")
	assert_eq(int(f.battle.flight.abandoned_supplies.cache.amount), 150, "250 cache - 100 authored destruction cap")
	assert_eq(int(result.receipt.effects[0].destroyed), 100)
	assert_eq(int(result.receipt.effects[0].cache_delta), -100)
	assert_eq(f.state.regiments[f.code].supplies, supplies, "Destruction credits no food")
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "destroy").status, "duplicate")
	assert_eq(int(f.battle.flight.abandoned_supplies.cache.amount), 150)


func test_noble_charge_cannot_resume_a_routed_line_and_fallback_preserves_retreat() -> void:
	var f := _nobles_in_line()
	var event: Dictionary = BattleEvents.offer(f.repo, f.state, Drawn.ID).decision
	f.battle.flight.routed_side = "att"
	f.battle.att.order = Battle.Order.new("retreat", "The line broke and must withdraw.")
	f.battle.def.order = null
	Regiment.edit_of(f.state, f.code).tie.battle_retreat = true
	var warrant := BattleOrder.Request.new("routed-charge", Drawn.ID, "att", "attack", 0, {"regiment": f.code})
	var refusal := BattleOrders.refusal(f.repo, f.state, warrant)
	assert_eq(refusal, Msg.make("order.refused.warrant_side_broken"))
	var options := BattleEvents.choices_for(f.repo, f.state, f.state.battle_events[event.token])
	var charge: DecisionView.Option = options.filter(func(option: DecisionView.Option) -> bool: return option.id == "charge")[0]
	assert_false(charge.legal)
	assert_eq(charge.reason, refusal)
	var before := SaveLoad.state_hash(f.state)
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "charge").status, "invalid")
	assert_eq(SaveLoad.state_hash(f.state), before, "The refused charge applies no cost, modifier or action")
	assert_eq(BattleEvents.commander_choice(f.repo, f.state, f.state.battle_events[event.token]), "organize")
	assert_eq(BattleEvents.choose(f.repo, f.state, event.token, "organize").status, "accepted")
	assert_eq(BattleOrders.kind(f.battle, "att"), "retreat")
	assert_true(f.state.regiments[f.code].tie.battle_retreat)


## A save may say under `evidence` whom an event is about: read into the event's own keys.
func test_an_older_rows_evidence_is_read_into_the_event() -> void:
	var told := {"unit": "a", "side": "att", "food_source": "cache"}
	var event := BattleEvent.from_dict({"token": "old", "battle_id": 1, "day": 2, "event_id": "ev_32", "selected": "", "received_day": -1,
		"evidence": told})
	assert_eq([event.unit, event.side, event.food_source], ["a", "att", "cache"])
	assert_false(event.to_dict().has("evidence"))
