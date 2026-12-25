extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

func test_orders_reserve_and_execute_once() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 924))
	var mine := state.regiments.keys()
	mine.sort()
	var code := String(mine[0])
	state.battles.append(Battle.from_dict({"id": 992, "att": [code], "def": [state.foes.keys()[0]], "rounds": 0}))
	_thousand(state, code)
	state.metrics["treasury"] = 98.0
	Regiment.edit_of(state, code).morale = 50
	var order := BattleOrder.Request.new("inspire-one", 992, "att", "inspire", state.absolute_day(), {"regiment": code})
	var issued := BattleOrders.issue(repo, state, order)
	assert_eq(issued.order.status, BattleOrder.PENDING)
	assert_eq(BattleOrders.available_gold(state), 91)
	var first := BattleOrders.deliver(repo, state, "inspire-one").to_dict()
	assert_eq(first["status"], "delivered")
	assert_eq(int(state.metrics["treasury"]), 91)
	var morale: int = state.regiments[code].morale
	assert_gt(morale, 50)
	assert_eq(BattleOrders.deliver(repo, state, "inspire-one").to_dict(), first)
	assert_eq(state.regiments[code].morale, morale)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	BattleOrders.deliver(repo, restored, "inspire-one")
	assert_eq(int(restored.metrics["treasury"]), 91)
	assert_eq(restored.regiments[code].morale, morale)

func _thousand(state: GameState, code: String) -> void:
	var roster: UnitRoster = state.military_rosters[code]
	var ids: Array = roster.cohort_ids
	var first := String(ids[0])
	for id: String in ids:
		if id != first:
			state.military_cohorts.erase(id)
	roster.cohort_ids = [first]
	roster.commander_id = ""
	var cohort: MilitaryCohort = state.military_cohorts[first]
	cohort.person_id = ""
	cohort.identity = "commoner"
	cohort.initial = 1000
	cohort.fit = 1000
	for status: String in ["wounded", "dead", "captured_current", "released"]:
		cohort[status] = 0

func _fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 925))
	var mine := state.regiments.keys()
	mine.sort()
	var code := String(mine[0])
	var battle := Battle.from_dict({"id": 993, "att": [code], "def": [state.foes.keys()[0]], "rounds": 0,
		"place_x_m": 0, "place_y_m": 0})
	state.battles.append(battle)
	_thousand(state, code)
	state.metrics["treasury"] = 100.0
	Regiment.edit_of(state, code).morale = 50
	state.king_state.x_m = 100000000
	state.king_state.y_m = 100000000
	repo.courier_kinds["ordinary"]["gold"] = 2
	return {"repo": repo, "state": state, "code": code, "battle": battle}

func _order(f: Dictionary, id: String, action: String) -> BattleOrder.Request:
	return BattleOrder.Request.new(id, 993, "att", action, f.state.absolute_day(), {"regiment": f.code})

func test_cancel_end_and_membership_release_only_unspent_reward() -> void:
	var f := _fixture()
	BattleOrders.issue(f.repo, f.state, _order(f, "cancel", "inspire"))
	assert_eq(BattleOrders.available_gold(f.state), 93)
	BattleOrders.invalidate(f.repo, f.state, "cancel", "The king cancels this reward.")
	assert_eq(BattleOrders.available_gold(f.state), 100)
	BattleOrders.deliver(f.repo, f.state, "cancel")
	assert_eq(int(f.state.metrics.treasury), 100)
	BattleOrders.issue(f.repo, f.state, _order(f, "end", "inspire"))
	BattleOrders.end_battle(f.repo, f.state, 993, "The battle has ended.")
	f.state.battles.clear()
	BattleOrders.deliver(f.repo, f.state, "end")
	assert_eq(BattleOrders.available_gold(f.state), 100)
	assert_eq(f.state.battle_orders.end.status, "invalid")
	f = _fixture()
	BattleOrders.issue(f.repo, f.state, _order(f, "member", "inspire"))
	f.battle.att.units.clear()
	assert_eq(BattleOrders.deliver(f.repo, f.state, "member").status, "invalid")
	assert_eq(BattleOrders.available_gold(f.state), 100)

func test_last_delivered_action_wins_and_inspire_keeps_it() -> void:
	var f := _fixture()
	BattleOrders.issue(f.repo, f.state, _order(f, "old-attack", "attack"))
	BattleOrders.issue(f.repo, f.state, _order(f, "new-hold", "hold"))
	BattleOrders.deliver(f.repo, f.state, "new-hold")
	BattleOrders.deliver(f.repo, f.state, "old-attack")
	assert_eq(BattleOrders.kind(f.battle, "att"), "attack")
	BattleOrders.issue(f.repo, f.state, _order(f, "aid", "inspire"))
	BattleOrders.deliver(f.repo, f.state, "aid")
	assert_eq(BattleOrders.kind(f.battle, "att"), "attack")
	assert_false(BattleOrders.issue(f.repo, f.state, _order(f, "aid-two", "inspire")).is_ok())
	assert_eq(f.state.regiments[f.code].morale, 58)

func test_law_is_revalidated_at_send_and_arrival() -> void:
	var f := _fixture()
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	assert_false(BattleOrders.issue(f.repo, f.state, _order(f, "forbidden", "attack")).is_ok())
	f.battle.talk.parley = null
	BattleOrders.issue(f.repo, f.state, _order(f, "sent", "attack"))
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	assert_eq(BattleOrders.deliver(f.repo, f.state, "sent").status, "invalid")
	assert_eq(BattleOrders.kind(f.battle, "att"), "hold")

func test_action_replay_and_remote_fee_fixture() -> void:
	var f := _fixture()
	var actions := ActionSystem.new(f.repo)
	var req := ActionRequest.make("BATTLE_ORDER", {"regiment": f.code, "battle_id": 993,
		"kind": "inspire", "request_id": "paid"})
	assert_eq(actions.validate(req, f.state), Msg.ok())
	var first := actions.execute(req, f.state)
	assert_true(first.ok)
	assert_eq(int(f.state.metrics.treasury), 98)
	assert_eq(BattleOrders.available_gold(f.state), 91)
	var count: int = f.state.recent_outcomes.size()
	assert_eq(actions.execute(req, f.state).to_dict(), first.to_dict())
	assert_eq(f.state.recent_outcomes.size(), count)
	var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(actions.execute(req, saved).to_dict(), first.to_dict())
	var rider: Courier = f.state.couriers.back()
	Regiment.edit_of(f.state, f.code).order_id = int(rider.id) + 99
	CourierSystem.deliver(f.repo, f.state, rider)
	assert_eq(int(f.state.metrics.treasury), 91)
	assert_eq(BattleOrders.available_gold(f.state), 91)
	assert_eq(f.state.regiments[f.code].morale, 58)
	CourierSystem.deliver(f.repo, f.state, rider)
	assert_eq(f.state.regiments[f.code].morale, 58)
	req.params.kind = "hold"
	assert_false(actions.execute(req, f.state).ok)

func test_local_king_and_same_courier_batch() -> void:
	var f := _fixture()
	var at := ArmyRoute.pack_to_metres(f.repo, ArmyRoute.position_of(f.repo, f.state, Units.row(f.repo, f.code, f.state)))
	f.state.king_state.x_m = at.x
	f.state.king_state.y_m = at.y
	f.battle.spot.place_x_m = at.x
	f.battle.spot.place_y_m = at.y
	var actions := ActionSystem.new(f.repo)
	var req := ActionRequest.make("BATTLE_ORDER", {"regiment": f.code, "battle_id": 993,
		"kind": "inspire", "request_id": "local"})
	actions.execute(req, f.state)
	assert_eq(f.state.couriers.size(), 0)
	assert_eq(int(f.state.metrics.treasury), 93)
	assert_eq(f.state.regiments[f.code].morale, 62)
	f = _fixture()
	actions = ActionSystem.new(f.repo)
	for action: String in ["attack", "hold", "retreat"]:
		actions.execute(ActionRequest.make("BATTLE_ORDER", {"regiment": f.code, "battle_id": 993,
			"kind": action, "request_id": action}), f.state)
	assert_eq(f.state.couriers.size(), 1)
	CourierSystem.deliver(f.repo, f.state, f.state.couriers[0])
	assert_eq(BattleOrders.kind(f.battle, "att"), "retreat")

func test_other_spenders_cannot_use_reserved_gold() -> void:
	var f := _fixture()
	f.state.metrics.treasury = 10.0
	BattleOrders.issue(f.repo, f.state, _order(f, "reserved", "inspire"))
	var actions := ActionSystem.new(f.repo)
	assert_ne(actions.validate(ActionRequest.make("GOODS_BUY", {"pool": "strategic", "gold": 4}), f.state), Msg.ok())

func test_surrender_refusal_preserves_action_acceptance_captures_wounded() -> void:
	var f := _fixture()
	var enemy := String(f.battle.def.units[0])
	Regiment.edit_of(f.state, enemy).received_laws = {"quarter": LawVersion.new("refuse", 1)}
	BattleOrders.issue(f.repo, f.state, _order(f, "attack-first", "attack"))
	BattleOrders.deliver(f.repo, f.state, "attack-first")
	BattleOrders.issue(f.repo, f.state, _order(f, "refused", "surrender"))
	var refusal := BattleOrders.deliver(f.repo, f.state, "refused")
	assert_eq(refusal.status, "refused")
	assert_eq(BattleOrders.kind(f.battle, "att"), "attack")
	var cohort_id := String(f.state.military_rosters[f.code].cohort_ids[0])
	MilitaryRoster.transition(f.repo, f.state, "wounded-before", [MenMove.OfCohort.new(cohort_id, "fit", "wounded", 1)], "Wounded before surrender.")
	var living := MilitaryRoster.living(f.state, f.code)
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"surrender": {"policy": "accept"}}})
	BattleOrders.issue(f.repo, f.state, _order(f, "accepted", "surrender"))
	var accepted := BattleOrders.deliver(f.repo, f.state, "accepted")
	assert_eq(accepted.status, "delivered")
	var captured := 0
	for id: String in f.state.military_rosters[f.code].cohort_ids:
		captured += int(f.state.military_cohorts[id].captured_current)
	assert_eq(captured, living)
	assert_eq(MilitaryRoster.living(f.state, f.code), 0)
	assert_true(BattleSystem.battle_by_id(f.state, f.battle.id).att.units.is_empty())
	assert_eq(BattleOrders.kind(BattleSystem.battle_by_id(f.state, f.battle.id), "att"), "surrender", "the live battle keeps the order")
	assert_eq(accepted.result.capture_handoff.captor_unit, enemy)
	assert_false(accepted.result.capture_handoff.units[0].equipment.is_empty())
	assert_eq(BattleOrders.deliver(f.repo, f.state, "accepted").to_dict(), accepted.to_dict())

func test_lost_and_expired_couriers_release_reservations() -> void:
	for lost: bool in [true, false]:
		var f := _fixture()
		var actions := ActionSystem.new(f.repo)
		actions.execute(ActionRequest.make("BATTLE_ORDER", {"regiment": f.code, "battle_id": 993,
			"kind": "inspire", "request_id": "lost"}), f.state)
		var rider: Courier = f.state.couriers[0]
		if lost:
			f.state.regiments.erase(f.code)
		else:
			rider.days = int(f.repo.bal("courier_max_days"))
		var events: Array = []
		CourierSystem.ride_one(f.repo, f.state, rider, f.state.absolute_day(), events)
		assert_eq(f.state.battle_orders.lost.status, "invalid")
		assert_eq(int(f.state.metrics.treasury), 98)
		assert_eq(BattleOrders.available_gold(f.state), 98)

func test_reward_scales_with_living_personnel_hand_values() -> void:
	var repo := SuiteData.repo()
	assert_eq(BattleOrders.reward_gold(repo, 1000), 7, "ceil(1000 × 7 / 1000)")
	assert_eq(BattleOrders.reward_gold(repo, 500), 4, "ceil(500 × 7 / 1000)")
	assert_eq(BattleOrders.reward_gold(repo, 1), 1)
	assert_eq(BattleOrders.reward_gold(repo, 0), 0)

func test_surrender_cost_is_personnel_without_a_local_filing_fee() -> void:
	for accepts: bool in [true, false]:
		var f := _fixture()
		var at := ArmyRoute.pack_to_metres(f.repo, ArmyRoute.position_of(f.repo, f.state, Units.row(f.repo, f.code, f.state)))
		f.state.king_state.x_m = at.x
		f.state.king_state.y_m = at.y
		var enemy := String(f.battle.def.units[0])
		Regiment.edit_of(f.state, enemy).received_laws = {"quarter": LawVersion.new("give" if accepts else "refuse", 1)}
		var outcome := ActionSystem.new(f.repo).execute(ActionRequest.make("BATTLE_ORDER", {"regiment": f.code,
			"battle_id": 993, "kind": "surrender", "request_id": "no-extra-fee"}), f.state)
		assert_true(outcome.ok)
		assert_eq(int(f.state.metrics.treasury), 100)

func test_reinforcement_does_not_enlarge_the_promised_reward() -> void:
	var f := _fixture()
	BattleOrders.issue(f.repo, f.state, _order(f, "limited", "inspire"))
	var mine: Array = f.state.regiments.keys()
	mine.erase(f.code)
	var extra := String(mine[0])
	Regiment.edit_of(f.state, extra).morale = 40
	f.battle.att.units.append(extra)
	BattleOrders.deliver(f.repo, f.state, "limited")
	assert_eq(int(f.state.metrics.treasury), 93)
	assert_eq(f.state.regiments[extra].morale, 40)

func test_later_delivered_hold_stops_an_active_withdrawal_route() -> void:
	var f := _fixture()
	var entry := Regiment.edit_of(f.state, f.code)
	entry.tie.battle_retreat = true
	entry.tie.disengaging = 1
	entry.order = ArmySystem.ORDER_MARCH
	entry.march.departure = Regiment.Departure.new(Vector2i(100000, 100000))
	BattleOrders.issue(f.repo, f.state, _order(f, "hold-again", "hold"))
	assert_eq(BattleOrders.deliver(f.repo, f.state, "hold-again").status, "delivered")
	assert_false(entry.tie.battle_retreat)
	assert_ne(entry.order, ArmySystem.ORDER_MARCH)
	assert_false(entry.march.departure != null)

func test_captured_unit_cannot_receive_regular_orders_or_march() -> void:
	var f := _fixture()
	Regiment.edit_of(f.state, f.code).tie.captured = true
	var entry := Regiment.edit_of(f.state, f.code)
	var at := Vector2i(entry.x_m, entry.y_m)
	var request := ActionRequest.make("ARMY_GARRISON", {"regiment": f.code})
	assert_ne(ActionSystem.new(f.repo).validate(request, f.state), Msg.ok())
	entry.order = ArmySystem.ORDER_MARCH
	entry.dest_x_m = at.x + 100000
	entry.dest_y_m = at.y
	assert_false(ArmyMarch.march_one(f.repo, f.state, f.code, entry, f.state.absolute_day()).arrived)
	assert_eq(Vector2i(entry.x_m, entry.y_m), at)

## A surrender charges the captured nobles' house like any other capture, and the
## battle's book says so.
func test_a_surrender_moves_the_captured_nobles_house() -> void:
	var f := _fixture()
	var realm: String = f.repo.resolve_realm("player_realm")
	var ids: Array = f.state.characters.keys()
	ids.sort()
	var kin: Character = null
	for id: String in ids:
		var person: Character = f.state.characters[id]
		if kin == null and id != "you" and person.kingdom == realm and not person.family_name.is_empty():
			kin = person
	var kin_id := kin.id
	var cohort: MilitaryCohort = f.state.military_cohorts[f.state.military_rosters[f.code].cohort_ids[0]]
	cohort.identity = "noble"
	cohort.family_name = kin.family_name
	var before := kin.opinion
	BattleOrders.issue(f.repo, f.state, _order(f, "given-up", "surrender"))
	assert_eq(BattleOrders.deliver(f.repo, f.state, "given-up").status, "delivered")
	assert_lt((f.state.characters[kin_id] as Character).opinion, before)
	var book := BattleSystem.battle_by_id(f.state, 993).book
	assert_eq(book.family_loss_ids, ["capture:battle_surrender:given-up"] as Array[String])
	assert_false(book.family_changes.is_empty())

## Reinforcements that still muster in their town are not on the field: the
## regiment surrenders without them, and they stay with the crown.
func test_a_regiment_surrenders_without_the_recruits_still_mustering() -> void:
	var f := _fixture()
	var first: MilitaryCohort = f.state.military_cohorts[f.state.military_rosters[f.code].cohort_ids[0]]
	var recruits := first.clone()
	recruits.stage = "assembling"
	recruits.initial = 50
	recruits.fit = 50
	f.state.military_cohorts["recruits"] = recruits
	f.state.military_rosters[f.code].cohort_ids.append("recruits")
	BattleOrders.issue(f.repo, f.state, _order(f, "with-recruits", "surrender"))
	var done := BattleOrders.deliver(f.repo, f.state, "with-recruits")
	assert_eq(done.status, "delivered", str(done.reason))
	assert_eq(int(f.state.military_cohorts[f.state.military_rosters[f.code].cohort_ids[0]].captured_current), 1000)
	assert_eq(int(f.state.military_cohorts["recruits"].fit), 50, "never taken")

func test_surrender_includes_an_army_with_only_wounded_survivors() -> void:
	var f := _fixture()
	assert_true(MilitaryRoster.transfer_units(f.repo, f.state, "all-wounded", [MenMove.OfUnit.new(f.code, "fit", "wounded", 1000)], "The last fit personnel are wounded").is_ok())
	var issued := BattleOrders.issue(f.repo, f.state, _order(f, "wounded-surrender", "surrender"))
	assert_true(issued.is_ok())
	assert_eq(BattleOrders.deliver(f.repo, f.state, "wounded-surrender").status, "delivered")
	assert_eq(MilitaryRoster.living(f.state, f.code), 0)
	var count := 0
	for id: String in f.state.military_rosters[f.code].cohort_ids:
		count += int(f.state.military_cohorts[id].captured_current)
	assert_eq(count, 1000)

func test_free_local_surrender_survives_underfunded_reward_reservation() -> void:
	for accepts: bool in [true, false]:
		var f := _fixture()
		assert_true(BattleOrders.issue(f.repo, f.state, _order(f, "pending-reward", "inspire")).is_ok())
		f.state.metrics.treasury = 3.0
		assert_eq(BattleOrders.available_gold(f.state), -4)
		var at := ArmyRoute.pack_to_metres(f.repo, ArmyRoute.position_of(f.repo, f.state, Units.row(f.repo, f.code, f.state)))
		f.state.king_state.x_m = at.x
		f.state.king_state.y_m = at.y
		var enemy := String(f.battle.def.units[0])
		Regiment.edit_of(f.state, enemy).received_laws = {"quarter": LawVersion.new("give" if accepts else "refuse", 1)}
		var actions := ActionSystem.new(f.repo)
		assert_eq(BattleOrders.preview(f.repo, f.state, _order(f, "free-preview", "surrender")).error, Msg.ok())
		assert_eq(BattleOrders.preview(f.repo, f.state, _order(f, "hold-preview", "hold")).error, Msg.ok())
		for kind: String in ["hold", "inspire"]:
			var paid := ActionRequest.make("BATTLE_ORDER", {"regiment": f.code, "battle_id": 993,
				"kind": kind, "request_id": "blocked-" + kind})
			assert_ne(actions.validate(paid, f.state), Msg.ok())
			assert_false(actions.execute(paid, f.state).ok)
		assert_ne(actions.validate(ActionRequest.make("GOODS_BUY", {"pool": "strategic", "gold": 1}), f.state), Msg.ok())
		var request := ActionRequest.make("BATTLE_ORDER", {"regiment": f.code, "battle_id": 993,
			"kind": "surrender", "request_id": "free-underfunded"})
		assert_eq(actions.validate(request, f.state), Msg.ok())
		assert_true(actions.execute(request, f.state).ok)
		assert_eq(int(f.state.metrics.treasury), 3)
		assert_eq(f.state.couriers.size(), 0)
		assert_eq(f.state.battle_orders["pending-reward"].status, "pending")
		assert_eq(int(f.state.battle_orders["pending-reward"].reserved_gold), 7)
		assert_eq(BattleOrders.available_gold(f.state), -4)
		assert_true(f.state.battle_orders.has("free-underfunded"))
		if f.state.battle_orders.has("free-underfunded"):
			assert_eq(f.state.battle_orders["free-underfunded"].status, "delivered" if accepts else "refused")
