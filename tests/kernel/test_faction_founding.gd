extends GutTest
## Grievances and FactionFounding: the factions that form by themselves (COUNCIL_SYSTEM.md, "Factions that
## form by themselves"), and their petitions (RANDOM_EVENTS.md, EV-37 to EV-40).

const SuiteData := preload("res://tests/suite_data.gd")

const STEWARD := "char_steward"
const CHAPLAIN := "char_chaplain"
const MARSHAL := "char_marshal"
const SPYMASTER := "char_spymaster"
const EDGAR := "char_lord_edgar"
const QUEEN := "char_queen"
const DUKE := "char_duke_tomas"
const WEARY := "war_weary"
const DUKES := "half_brother"

var data: DataRepository
var s: GameState


func before_all() -> void:
	data = SuiteData.repo()


func before_each() -> void:
	s = SuiteData.campaign(data, 7)
	s.tick = int(data.bal("faction_found_from_tick"))
	EventState.edit_of(s).scheduled.clear()


## The king's decision has cost him `points` with `who` on `axis`, and `who` thinks nothing of him.
func __wrong(who: String, axis: String, points := 45) -> void:
	var c: Character = s.characters[who]
	c.opinion = -10 + points
	c.change_opinion(-points, Msg.make(OpinionDrift.REASON, {"label": "the levy", "stance": "opposes", "axis": axis}), s.tick)


func __found() -> void:
	FactionFounding.settle_month(data, s)


func __month() -> void:
	s.tick += 1
	FactionFounding.end_spent(data, s)
	FactionCourse.settle_month(data, s)
	__found()


## The Steward and the Chaplain stand together against the war.
func __weary() -> Faction:
	__wrong(STEWARD, "militarism")
	__wrong(CHAPLAIN, "militarism")
	__found()
	return s.factions.get(WEARY)


func __reason_over(faction: String) -> String:
	return Msg.key_of(s.factions[faction].history.back()["reason"])


func test_a_grievance_is_what_a_year_of_decisions_took_on_one_axis() -> void:
	var rule := data.factions[WEARY]
	__wrong(STEWARD, "militarism", 42)
	assert_eq(Grievances.weight(data, s, STEWARD, "militarism"), 42)
	assert_eq(Grievances.weight(data, s, STEWARD, "centralism"), 0)
	assert_true(Grievances.has(data, s, STEWARD, rule))
	var other := FactionRule.new()
	other.axis = rule.axis
	other.side = -rule.side
	assert_false(Grievances.has(data, s, STEWARD, other), "she wants no more war than there is")
	__wrong(STEWARD, "militarism", -5)
	assert_eq(Grievances.weight(data, s, STEWARD, "militarism"), 37, "what pleased her counts against it")
	assert_false(Grievances.has(data, s, STEWARD, rule))
	s.tick += int(data.bal("grievance_months"))
	assert_eq(Grievances.weight(data, s, STEWARD, "militarism"), 0, "and a year heals it")


func test_nobody_who_thinks_well_of_the_king_has_one() -> void:
	__wrong(STEWARD, "militarism")
	s.characters[STEWARD].opinion = 1
	assert_false(Grievances.has(data, s, STEWARD, data.factions[WEARY]))


func test_two_who_share_a_grievance_found_a_faction() -> void:
	var f := __weary()
	assert_not_null(f)
	assert_eq(FactionSystem.leader_of(data, s, WEARY), STEWARD, "the Chaplain is loyal, and founds nothing")
	assert_eq(f.member_ids(), [CHAPLAIN, STEWARD] as Array[String])
	assert_eq(f.stage, "grumbling")
	assert_eq(s.factions.size(), 1)


func test_none_forms_in_the_months_of_the_dukes_petition() -> void:
	s.tick -= 1
	assert_null(__weary())


func test_one_alone_founds_nothing_unless_nothing_stops_him() -> void:
	__wrong(STEWARD, "militarism")
	__found()
	assert_eq(s.factions.size(), 0)
	(s.characters[STEWARD] as Character).traits.append("amb_ruthless")
	__found()
	assert_eq(s.factions[WEARY].member_ids(), [STEWARD] as Array[String])
	__month()
	assert_true(FactionSystem.stands(s, WEARY), "and needs nobody to go on")


## Lord Edgar has no seat, so no decision moves him; he is the Marshal's kinsman, and leans his way.
func test_somebody_without_a_seat_stands_with_his_kin() -> void:
	__wrong(MARSHAL, "tax_incidence")
	s.characters[EDGAR].opinion = 5
	__found()
	assert_eq(s.factions.size(), 0, "he thinks well of the king")
	s.characters[EDGAR].opinion = -5
	(s.characters[EDGAR] as Character).hold(true)
	__found()
	assert_eq(s.factions.size(), 0, "he is in a cell")
	(s.characters[EDGAR] as Character).hold(false)
	__found()
	assert_eq(s.factions["lords_burden"].member_ids(), [EDGAR, MARSHAL] as Array[String])


func test_one_whose_demand_is_met_does_not_form() -> void:
	LawDecrees.impose(data, s, "guild_charter", "granted")
	assert_null(__weary())


func test_one_stands_at_a_time_and_each_forms_once() -> void:
	__weary()
	__wrong(SPYMASTER, "centralism")
	s.characters[SPYMASTER].traits.append("amb_ruthless")
	__found()
	assert_eq(s.factions.keys(), [WEARY])
	FactionSystem.end(data, s, WEARY, "over")
	__found()
	assert_true(FactionSystem.stands(s, "crown_rights"))
	FactionSystem.end(data, s, "crown_rights", "over")
	__found()
	assert_false(FactionSystem.stands(s, WEARY), "not a second time")


func test_it_is_over_when_it_has_what_it_asked_for() -> void:
	__weary()
	LawDecrees.impose(data, s, "guild_charter", "granted")
	__month()
	assert_false(FactionSystem.stands(s, WEARY))
	assert_eq(__reason_over(WEARY), "faction.reason.has_it")


func test_it_is_over_when_its_leader_has_made_peace_with_the_king() -> void:
	__weary()
	s.characters[STEWARD].opinion = int(data.bal("faction_found_peace_opinion"))
	__month()
	assert_eq(__reason_over(WEARY), "faction.reason.made_peace")


func test_it_is_over_when_nobody_stands_with_its_leader() -> void:
	__weary()
	FactionSystem.leave(data, s, WEARY, CHAPLAIN, "bought")
	__month()
	assert_eq(__reason_over(WEARY), "faction.reason.alone")


## Its petition comes before the council in its season; it goes no further before that, and no further than
## obstruction ever. The king has a letter about each stage that he can see.
func test_none_obstructs_without_the_letter_that_warned_of_it() -> void:
	s.council.erase("spymaster")
	__weary()
	FactionSystem.join(s, WEARY, QUEEN, 90, "she signed too")
	for who: String in [STEWARD, CHAPLAIN, QUEEN]:
		s.characters[who].opinion = -80
	var told: Array[String] = []
	var season := 0
	for i in 20:
		__month()
		for who: String in [STEWARD, CHAPLAIN, QUEEN]:
			s.factions[WEARY].members[who].commitment = 100
		if s.factions[WEARY].told != "" and (told.is_empty() or told.back() != s.factions[WEARY].told):
			told.append(s.factions[WEARY].told)
		if season == 0 and s.factions[WEARY].heard.has("petition"):
			season = s.tick
			assert_eq(s.factions[WEARY].stage, "petition")
			assert_eq(s.event_state.scheduled.map(func(beat: EventState.Beat) -> String: return beat.event_id), ["ev_37"])
		EventState.edit_of(s).scheduled.clear()
	assert_eq(season, 19)
	assert_eq(told, ["petition", "obstruction"] as Array[String])
	assert_eq(s.factions[WEARY].stage, "obstruction", "its cap")
	assert_eq(s.missives.filter(func(m: Missive) -> bool: return m.kind == "faction").size(), 2)
	assert_true(FactionSystem.obstructing(data, s).has("Weighhouse"), "the Steward's house holds back its dues")


## Each can be warned of, bargained with and ended: its row has a demand, a petition with a scene and a way
## to answer it that grants the demand, and no stage past obstruction.
func test_every_faction_that_forms_by_itself_is_whole() -> void:
	var there := 0
	for faction: String in data.factions:
		var rule := data.factions[faction]
		if not rule.forms_by_itself():
			assert_ne(rule.leader, "", "the story says who leads " + faction)
			continue
		there += 1
		assert_eq(rule.leader, "", faction)
		assert_has(AuthoredPerson.AXES, rule.axis, faction)
		assert_eq(absi(rule.side), 1, faction)
		assert_gt(rule.least, 0, faction)
		assert_true(data.faction_leverage.any(func(given: FactionLeverage) -> bool: return given.faction_id == faction), faction)
		assert_eq(rule.stage_cap, data.faction_stages["obstruction"].rank, faction)
		var beats := data.faction_beats.filter(func(beat: FactionBeat) -> bool: return beat.faction_id == faction)
		assert_eq(beats.map(func(beat: FactionBeat) -> String: return beat.stage), [rule.bargain_after], faction)
		var event_id: String = data.chapter_branches[beats[0].branch][0].event_id
		assert_eq(FactionSystem.brought_by(data, event_id), faction)
		for law: Array in [["justice_severity", "5" if rule.side < 0 else "1"], ["guild_charter", "none"], ["tariff_rate", "8"]]:
			LawDecrees.impose(data, s, law[0], law[1])
		var asked := FactionOrders.demand(data, s, faction)
		assert_not_null(asked, faction)
		var one := s.copy()
		assert_true(FactionSystem.found(data, one, faction, "petition", 60, [CHAPLAIN], STEWARD))
		EventState.edit_of(one).scheduled = [EventState.Beat.new(event_id, one.tick)]
		var events := EventSystem.new(data)
		events.roll(one)
		var refused := one.copy()
		assert_eq(ConversationBeats.presenter_of(one.pending_event, one, data), STEWARD, "its leader brings it")
		events.apply_choice("grant", one)
		assert_eq(LawSystem.decreed(data, one, asked.law), asked.value, faction)
		assert_eq(one.factions[faction].members[STEWARD].commitment, 30, faction)
		FactionFounding.end_spent(data, one)
		assert_false(FactionSystem.stands(one, faction), faction)
		events.apply_choice("refuse", refused)
		assert_eq(refused.factions[faction].members[STEWARD].commitment, 72, faction)
	assert_eq(there, 4)


## Its page wears the arms of its leader's house, or for one without a house the first letter of his name.
func test_its_page_is_its_leaders() -> void:
	FactionSystem.found(data, s, "crown_rights", "petition", 60, [CHAPLAIN], SPYMASTER)
	s.factions["crown_rights"].told = "petition"
	s.factions["crown_rights"].heard["petition"] = s.tick
	var page := FactionCards.card(data, s, "crown_rights")
	assert_eq([page.house, page.initial], ["", (s.characters[SPYMASTER] as Character).display_name.left(1)])
	assert_eq(page.actions.size(), 2, "its demand granted, or the Chaplain bought: a step of the severity has no half")


## Nobody stands in two factions, and the Duke's party has the first call on everybody.
func test_whom_the_duke_draws_in_has_left_the_other() -> void:
	FactionSystem.found(data, s, DUKES, "grumbling", 60, [])
	__weary()
	FactionSystem.join(s, DUKES, CHAPLAIN, 40, "asked to dinner")
	assert_eq(s.factions[WEARY].member_ids(), [STEWARD] as Array[String])
	FactionSystem.join(s, DUKES, STEWARD, 40, "asked to dinner")
	assert_false(FactionSystem.stands(s, WEARY), "its leader is gone")
	assert_eq(__reason_over(WEARY), "faction.reason.went_over")
	assert_eq(FactionSystem.all_of(s, STEWARD), [DUKES] as Array[String])


func test_nobody_of_the_dukes_party_founds_another() -> void:
	FactionSystem.found(data, s, DUKES, "grumbling", 60, [STEWARD])
	assert_null(__weary())


## The Marshal is one whom the Duke's party may yet draw in: he founds his own once it is over, or once
## the king has bought him out of it.
func test_nobody_founds_one_whom_the_duke_may_yet_draw_in() -> void:
	FactionSystem.found(data, s, DUKES, "grumbling", 60, [])
	__wrong(MARSHAL, "centralism")
	(s.characters[MARSHAL] as Character).traits.append("amb_ruthless")
	__found()
	assert_false(s.factions.has("old_liberties"))
	var bought := s.copy()
	FactionSystem.join(bought, DUKES, MARSHAL, 40, "asked to dinner")
	FactionSystem.leave(data, bought, DUKES, MARSHAL, "bought")
	FactionFounding.settle_month(data, bought)
	assert_true(FactionSystem.stands(bought, "old_liberties"))
	FactionSystem.end(data, s, DUKES, "over")
	__found()
	assert_true(FactionSystem.stands(s, "old_liberties"))


## A petition is taken back once there is nothing left to ask, whether it waits in the queue or before the king.
func test_a_petition_without_a_cause_is_not_heard() -> void:
	FactionSystem.found(data, s, WEARY, "petition", 60, [CHAPLAIN], STEWARD)
	EventState.edit_of(s).scheduled = [EventState.Beat.new("ev_37", s.tick)]
	var met := s.copy()
	LawDecrees.impose(data, met, "guild_charter", "granted")
	var events := EventSystem.new(data)
	events.roll(met)
	assert_ne(PendingEvent.id_of(met.pending_event), "ev_37", "its demand was met while it lay in the queue")
	events.roll(s)
	events.withdraw_settled(s)
	assert_eq(PendingEvent.id_of(s.pending_event), "ev_37", "it waits while its cause stands")
	var over := s.copy()
	FactionSystem.end(data, over, WEARY, "over")
	events.withdraw_settled(over)
	assert_null(over.pending_event, "nobody stands behind it any more")
	LawDecrees.impose(data, s, "guild_charter", "granted")
	events.withdraw_settled(s)
	assert_null(s.pending_event)


## The same through the king's order, as he gives it with the petition before him.
func test_an_order_that_meets_the_demand_takes_the_petition_back() -> void:
	FactionSystem.found(data, s, WEARY, "petition", 60, [CHAPLAIN], STEWARD)
	s.factions[WEARY].heard["petition"] = s.tick
	s.factions[WEARY].told = "petition"
	EventState.edit_of(s).scheduled = [EventState.Beat.new("ev_37", s.tick)]
	EventSystem.new(data).roll(s)
	s.metrics["treasury"] = 50000.0
	var kernel := Kernel.new(data)
	kernel.post(&"adopt_state", [s])
	var id := kernel.post(&"try_execute", [ActionRequest.make("FACTION_NEGOTIATE", {"faction": WEARY, "terms": "all"})])
	kernel.step()
	var reply: OrderOutcome = kernel.drain_outbox().filter(func(m: Dictionary) -> bool: return int(m["id"]) == id)[0]["reply"]
	assert_true(Msg.is_ok(reply.error), str(reply.error))
	assert_eq(LawSystem.decreed(data, kernel.state, "guild_charter"), "granted")
	assert_null(kernel.state.pending_event)


## A petition that waits for its council holds up no scene of the Duke's party.
func test_the_dukes_scenes_do_not_wait_for_a_petition() -> void:
	FactionSystem.found(data, s, DUKES, "petition", 75, ["char_lady_corina", EDGAR])
	EventState.edit_of(s).scheduled = [EventState.Beat.new("ev_37", s.tick)]
	FactionCourse.settle_month(data, s)
	assert_true(s.factions[DUKES].heard.has("petition"))
	assert_true(FactionSystem.scene_waits(data, s))


func test_the_save_keeps_who_leads() -> void:
	__weary()
	FactionSystem.found(data, s, DUKES, "grumbling", 60, [])
	var save: Dictionary = JSON.parse_string(JSON.stringify(s.to_dict(), "", false))
	var back := GameState.from_dict(save)
	assert_eq(FactionSystem.leader_of(data, back, WEARY), STEWARD)
	assert_eq(back.fingerprints()["factions"], s.fingerprints()["factions"])
	save["factions"][DUKES].erase("leader")
	assert_eq(FactionSystem.leader_of(data, GameState.from_dict(save), DUKES), DUKE, "an earlier save: the row says so")
