extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)
	s.tick = 3

func test_metric_gold_and_opinion_ops() -> void:
	var t0: float = s.metrics["treasury"]
	var o0: int = s.characters["char_chaplain"].opinion
	var res := EventEffects.apply(
		"gold:-30; metric:church_opinion:8; opinion:chaplain:4:blessed the gift", s, data)
	assert_eq(s.metrics["treasury"], t0 - 30.0)
	assert_eq(s.characters["char_chaplain"].opinion, o0 + 4)
	assert_string_contains(
		s.characters["char_chaplain"].opinion_log[-1].reason, "blessed the gift")
	assert_eq(res.size(), 3)

## A branch rule that names no event opens nothing: neither a beat on the
## schedule nor a line in the answer's results.
func test_a_branch_may_open_nothing() -> void:
	EventState.edit_of(s).scheduled.clear()
	s.metrics["unrest"] = 0.0
	s.metrics["peasant_contentment"] = 90.0
	assert_eq(StateRecord.save_list(EventEffects.apply("branch:c0_br_sermons", s, data)), [])
	assert_eq(s.event_state.scheduled, [])
	s.metrics["unrest"] = 90.0
	assert_eq(EventEffects.apply("branch:c0_br_sermons", s, data).size(), 1)
	assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": "c0_26", "due_tick": 4}])

func test_schedule_flag_promise_ops() -> void:
	# A new campaign already carries the prologue's opener on its schedule
	# (CampaignFactory.new_campaign); this test is about what the ops append.
	EventState.edit_of(s).scheduled.clear()
	EventEffects.apply("schedule:ev_test_followup:12; flag:omen_seen; promise:marshal:LEVY_RAISE:8", s, data)
	assert_eq(s.event_state.scheduled.size(), 1)
	assert_eq(s.event_state.scheduled[0].event_id, "ev_test_followup")
	assert_eq(s.event_state.scheduled[0].due_tick, 15)
	assert_true("omen_seen" in s.event_state.flags)
	assert_eq(s.promises.size(), 1)
	assert_eq(s.promises[0].to, "char_marshal")
	assert_eq(s.promises[0].due_tick, 11)

## The optional reason_label param stamps metric/gold results with a
## human reason (used by EventSystem.apply_choice to pass the choice label);
## omitted entirely when the caller doesn't pass one.
func test_reason_label_stamps_metric_and_gold_results() -> void:
	var res := EventEffects.apply("gold:-5; metric:unrest:1", s, data, "a choice's doing")
	for r in res:
		assert_eq(String(r.reason), "a choice's doing")

func test_no_reason_label_omits_reason_key() -> void:
	var res := EventEffects.apply("gold:-5; metric:unrest:1", s, data)
	for r in res:
		assert_false(r.to_dict().has("reason"))

## Going from the court empties the seat and the council chamber, keeps the
## person, happens once, and survives a save.
func test_leave_court_vacates_the_seat_and_the_chamber() -> void:
	var res := EventEffects.apply("leave_court:chancellor:the book was his", s, data)
	assert_eq(StateRecord.save_list(res), [{"kind": "leave_court", "character_id": "char_chancellor", "about": "chancellor", "reason": "the book was his"}])
	assert_false(s.council.has("chancellor"))
	assert_eq((s.characters["char_chancellor"] as Character).seat, "")
	assert_does_not_have(LocationSystem.occupants(data, s, "council_chamber"), "char_chancellor")
	assert_has(LocationSystem.occupants(data, s, "council_chamber"), "char_steward")
	assert_eq(StateRecord.save_list(EventEffects.apply("leave_court:char_chancellor:again", s, data)), [], "he goes once")
	assert_has(LocationSystem.occupants(data, s, "royal_apartments"), "char_lady_ysolde")
	EventEffects.apply("leave_court:char_lady_ysolde:sent north", s, data)
	assert_eq(s.council.size(), 4, "a person with no seat empties none")
	assert_does_not_have(LocationSystem.occupants(data, s, "royal_apartments"), "char_lady_ysolde")
	assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), SaveLoad.state_hash(s))

## A person is taught a fact at a credibility, and never loses a surer hold on it.
func test_learn_teaches_a_fact() -> void:
	assert_false(KnowledgeBase.knows(s, "you", "fact_raider_muster"))
	var res := EventEffects.apply("learn:you:fact_raider_muster:60", s, data)
	assert_eq(StateRecord.save_list(res), [{"kind": "learn", "character_id": "you", "about": "fact_raider_muster"}])
	assert_eq(KnowledgeBase.credibility_of(s, "you", "fact_raider_muster"), 60.0)
	EventEffects.apply("learn:you:fact_raider_muster:90", s, data)
	EventEffects.apply("learn:you:fact_raider_muster:60", s, data)
	assert_eq(KnowledgeBase.credibility_of(s, "you", "fact_raider_muster"), 90.0)
	EventEffects.apply("learn:steward:fact_raider_muster:50", s, data)
	assert_true(KnowledgeBase.knows(s, "char_steward", "fact_raider_muster"), "a seat stands for who holds it")
	assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), SaveLoad.state_hash(s))

func test_clear_flag_ends_a_standing_fact() -> void:
	EventEffects.apply("flag:held; flag:other; clear_flag:held; clear_flag:never_set", s, data)
	assert_does_not_have(s.event_state.flags, "held")
	assert_has(s.event_state.flags, "other")

func test_unknown_op_is_loud_but_safe() -> void:
	var res := EventEffects.apply("frobnicate:9", s, data)
	assert_eq(res.size(), 0)

func test_event_state_round_trip() -> void:
	EventEffects.apply("schedule:ev_x:5; flag:f1", s, data)
	var s2 := GameState.from_dict(s.to_dict())
	assert_eq(SaveLoad.state_hash(s2), SaveLoad.state_hash(s))
	assert_true("f1" in s2.event_state.flags)

## Ledger ops: events reach the same fields orders do.
func test_world_and_attribute_ops_go_through_the_ledger() -> void:
	var before := int(WorldFigures.value_of(data, s, "military.kingdoms.player_realm.infantry"))
	var results := EventEffects.apply(
		"world:military.kingdoms.player_realm.infantry:-200:a plague in the barracks;"
		+ "attribute:you:prestige:-1:the court whispers", s, data)
	assert_eq(int(WorldFigures.value_of(data, s, "military.kingdoms.player_realm.infantry")),
		before - 200)
	assert_true(results[0] is Change.OfWorld)
	assert_eq(String(results[0].reason), "a plague in the barracks")
	assert_true(results[1] is Change.OfAttribute)
	assert_eq(String(s.characters["you"].attribute_log[-1].reason), "the court whispers")

func test_gold_and_metric_ops_take_an_optional_reason() -> void:
	var results := EventEffects.apply("gold:-5:the clerks;metric:grain:3:a gift", s, data)
	assert_eq(String(results[0].reason), "the clerks")
	assert_eq(String(results[1].reason), "a gift")

# --- the decree op ---------------------------------------------------------------

## A law decreed by an event costs what the LAWS screen's order costs, rides by
## the same couriers, and is in force nowhere until one arrives.
func test_a_decree_is_the_laws_screens_order() -> void:
	var twin := GameState.from_dict(s.to_dict())
	var quote := LawDecrees.preview(data, s, "grain_ration", "release")
	var purse := float(s.metrics["treasury"])
	var res := EventEffects.apply("decree:grain_ration:release", s, data)
	ActionSystem.new(data).execute(ActionRequest.make("LAW_SET", {"law": "grain_ration", "value": "release"}), twin)
	assert_eq(purse - float(s.metrics["treasury"]), float(quote.gold + quote.fee), "the quoted price")
	assert_eq(s.metrics["treasury"], twin.metrics["treasury"])
	assert_eq(StateRecord.save_table(s.law_decree), StateRecord.save_table(twin.law_decree))
	assert_eq(s.law_cooldown, twin.law_cooldown)
	assert_eq(StateRecord.save_list(s.couriers), StateRecord.save_list(twin.couriers))
	assert_eq(StateRecord.save_table(s.law_in_force), StateRecord.save_table(twin.law_in_force), "nothing is in force before a courier arrives")
	for code: String in MapOwnership.provinces_of(data, s, data.resolve_realm("player_realm")):
		assert_eq(LawSystem.value(data, s, "grain_ration", code), "market", code)
	var law: EventEffects.LawSet = res.filter(func(e: Effect) -> bool: return e is EventEffects.LawSet)[0]
	assert_eq([law.law, law.value, law.was, law.couriers], ["grain_ration", "release", "market", s.couriers.size()])
	assert_eq(law.days, quote.max_days)
	assert_eq(Msg.key_of(law.reason), "law.reason.decreed")


## The council proclaims the law that already stands: riders go out and are paid,
## and the law, which has not changed, is not paid for again.
func test_a_decree_of_the_standing_law_is_proclaimed() -> void:
	var purse := float(s.metrics["treasury"])
	var steward := (s.characters["char_steward"] as Character).opinion
	EventEffects.apply("decree:grain_ration:market", s, data)
	assert_eq(s.couriers.size(), LawDecrees.recipients(data, s, "grain_ration").size())
	assert_eq(purse - float(s.metrics["treasury"]), OrderCost.gold_of(data, "LAW_SET")
		+ s.couriers.size() * CourierSystem.fee_gold(data, CourierKind.ORDINARY))
	assert_eq((s.characters["char_steward"] as Character).opinion, steward)


## A council's matter is answered whatever was decreed a month ago: the
## cooldown that refuses an order does not refuse it, and it starts again.
func test_a_decree_is_not_refused_by_the_cooldown() -> void:
	EventEffects.apply("decree:grain_ration:ration", s, data)
	s.tick += 1
	assert_ne(LawDecrees.refusal(data, s, "grain_ration", "release"), Msg.ok(), "an order would be refused")
	EventEffects.apply("decree:grain_ration:release", s, data)
	assert_eq(LawSystem.decreed(data, s, "grain_ration"), "release")
	assert_eq(int(s.law_cooldown["grain_ration"]), s.tick + data.laws["grain_ration"].cooldown_ticks)


func test_a_decree_of_no_law_or_no_value_changes_nothing() -> void:
	var before := SaveLoad.state_hash(s)
	assert_eq(StateRecord.save_list(EventEffects.apply("decree:no_such_law:on; decree:grain_ration:feast", s, data)), [])
	assert_eq(SaveLoad.state_hash(s), before)

## Who is held is a mark on the person, in a cell or at court, and it is given once.
func test_whom_the_crown_holds_and_lets_go() -> void:
	var who := "char_aymer"
	assert_false(TriggerDsl.evaluate("held=" + who, s, data))
	assert_eq(StateRecord.save_list(EventEffects.apply("hold:%s:his father's sake" % who, s, data)),
		[{"kind": "hold", "character_id": who, "reason": "his father's sake"}])
	assert_true(TriggerDsl.evaluate("held=" + who, s, data))
	assert_true(FactionSystem.at_court(s, who), "under the king's eye")
	assert_eq(StateRecord.save_list(EventEffects.apply("hold:%s:again" % who, s, data)), [])
	EventEffects.apply("leave_court:%s:to a cell" % who, s, data)
	assert_true(GameState.from_dict(s.to_dict()).characters[who].is_held())
	assert_eq(StateRecord.save_list(EventEffects.apply("free:%s:let go" % who, s, data)),
		[{"kind": "free", "character_id": who, "reason": "let go"}])
	assert_false(TriggerDsl.evaluate("held=" + who, s, data))
	assert_eq(StateRecord.save_list(EventEffects.apply("free:%s:again" % who, s, data)), [])
	assert_false(TriggerDsl.evaluate("held=nobody", s, data))
	EventEffects.apply("hold:%s:taken; die:%s:a fever" % [who, who], s, data)
	assert_false(s.characters[who].is_held(), "nobody holds the dead")


## The way back from `leave_court`: the court finds the person again, and no
## seat comes back with them. One who never left is no news.
func test_return_court_brings_a_person_home() -> void:
	assert_eq(StateRecord.save_list(EventEffects.apply("return_court:char_lady_ysolde:home", s, data)), [], "she never left")
	EventEffects.apply("leave_court:char_lady_ysolde:sent north; leave_court:chancellor:the book was his", s, data)
	assert_eq(StateRecord.save_list(EventEffects.apply("return_court:char_lady_ysolde:home for the funeral; return_court:char_chancellor:forgiven", s, data)),
		[{"kind": "return_court", "character_id": "char_lady_ysolde", "reason": "home for the funeral"},
		{"kind": "return_court", "character_id": "char_chancellor", "reason": "forgiven"}])
	assert_has(LocationSystem.occupants(data, s, "royal_apartments"), "char_lady_ysolde")
	assert_does_not_have((s.characters["char_lady_ysolde"] as Character).flags, Character.LEFT_COURT)
	assert_false(s.council.has("chancellor"), "a seat is given, not kept")
	assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), SaveLoad.state_hash(s))

## A death of age or illness: the person goes from the court and from every
## office, and a commander's one place in his regiment is a death on its roster
## and in the province he came from. It happens once, and nobody comes back.
func test_die_takes_a_person_from_court_and_command() -> void:
	var who := "char_lord_malvern"
	var code := __command_of(who)
	assert_ne(code, "", "he commands at the start")
	var cohort: MilitaryCohort = s.military_cohorts[(s.military_rosters[code] as UnitRoster).commander_cohort_id]
	var id := cohort.id
	var people := __people_of(cohort)
	assert_eq(MapManors.house_voice(data, s, "Malvern"), who)
	assert_eq(StateRecord.save_list(EventEffects.apply("die:%s:he was old" % who, s, data)),
		[{"kind": "die", "character_id": who, "reason": "he was old"}])
	var c: Character = s.characters[who]
	assert_true(c.is_dead())
	assert_has(c.flags, Character.LEFT_COURT)
	assert_eq(c.attribute_log[-1].reason, "he was old")
	assert_eq((s.military_rosters[code] as UnitRoster).commander_id, "", "the regiment has no commander")
	assert_eq(s.military_cohorts[id].dead, 1)
	assert_eq(__people_of(s.military_cohorts[id]), people - 1, "his province counts him")
	assert_false(Msg.is_ok(MilitaryCommanders.candidate_error(data, s, who)), "nobody appoints him")
	var heir := MapManors.house_voice(data, s, "Malvern")
	assert_true(heir != "" and heir != who, "another of the house speaks for it")
	assert_eq(StateRecord.save_list(EventEffects.apply("die:%s:again; return_court:%s:walks again" % [who, who], s, data)), [])
	assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), SaveLoad.state_hash(s))

## A captive's death closes his batch in the same step: nobody holds a dead man, and the next day ends.
func test_a_captive_who_dies_leaves_no_prisoner_behind() -> void:
	var who := "char_lord_malvern"
	var foe := __take_prisoner(who)
	var batch: PrisonerBatch = s.prisoner_batches.values()[0]
	EventEffects.apply("die:%s:he was old" % who, s, data)
	assert_eq(PrisonerSystem.held_counts(s, foe).total(), 0, "nobody holds a dead man")
	batch = s.prisoner_batches[batch.id]
	assert_eq([batch.disposition, batch.holder_code, batch.named_ids.size(), batch.initial_count], ["dead", "", 0, 1])
	assert_eq(TickEngine.new(data).resolve_day(s).status, "complete", "the next day ends")
	assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), SaveLoad.state_hash(s))


## A ransom agreed for a man who then dies moves no money: there is nobody to give up.
func test_a_ransom_for_a_captive_who_died_is_refused() -> void:
	var who := "char_lord_malvern"
	var foe := __take_prisoner(who)
	var realm := ArmySystem.realm_of(data, foe, s)
	var ours := data.resolve_realm("player_realm")
	var asked := PrisonerDisposition.propose(data, s, {"id": "ransom", "kind": "ransom", "reason": "agreed", "money": 1,
		"batches": [{"batch_id": s.prisoner_batches.keys()[0], "count": 1, "named_ids": [who]}],
		"parties": {"proposer": realm, "payer": ours}})
	assert_true(asked.is_ok(), str(asked.error))
	PrisonerDisposition.respond(s, "ransom", ours, true)
	EventEffects.apply("die:%s:he was old" % who, s, data)
	var before := SaveLoad.state_hash(s)
	assert_false(PrisonerDisposition.settle(data, s, "ransom").is_ok())
	assert_eq(SaveLoad.state_hash(s), before, "nothing was paid")
	assert_eq(TickEngine.new(data).resolve_day(s).status, "complete")


## A prisoner who goes from the court is still a prisoner, and so is one the court finds again.
func test_a_captive_who_leaves_the_court_stays_a_prisoner() -> void:
	var who := "char_lord_malvern"
	var foe := __take_prisoner(who)
	for op: String in ["leave_court", "return_court"]:
		EventEffects.apply("%s:%s:his place is elsewhere" % [op, who], s, data)
		assert_eq(PrisonerSystem.held_counts(s, foe).total(), 1, op)
		assert_eq(TickEngine.new(data).resolve_day(s).status, "complete", op)


## A man who fell in battle is dead as one who died in his bed is: another speaks for
## his house, and neither a second death nor a way home does anything.
func test_a_commander_who_fell_is_dead() -> void:
	var who := "char_lord_malvern"
	var place := (s.military_rosters[__command_of(who)] as UnitRoster).commander_cohort_id
	assert_true(MilitaryRoster.transition(data, s, "battle", [MenMove.OfCohort.new(place, "fit", "dead", 1)], "he fell").is_ok())
	assert_true(MilitaryIndex.is_dead(s, who))
	assert_ne(MapManors.house_voice(data, s, "Malvern"), who)
	assert_eq(StateRecord.save_list(EventEffects.apply("leave_court:%s:he fell; die:%s:again; return_court:%s:walks again" % [who, who, who], s, data)),
		[{"kind": "leave_court", "character_id": who, "reason": "he fell"}])


## A save written while a dead man was still held plays on: the load closes his batch.
func test_a_save_that_still_holds_a_dead_man_plays_on() -> void:
	var who := "char_lord_malvern"
	__take_prisoner(who)
	var place := MilitaryIndex.cohorts_of(s, who)[0] as String
	MilitaryRoster.transition(data, s, "died", [MenMove.OfCohort.new(place, "captured_current", "dead", 1)], "he was old")
	assert_eq(TickEngine.new(data).resolve_day(GameState.from_dict(s.to_dict())).status, "error", "the state is stuck")
	var path := RunDir.dir("event_effects_held_dead").path_join("reign.json")
	assert_true(SaveLoad.save_game(s, path))
	var kernel := Kernel.new(data)
	kernel.post(&"load_campaign", [path])
	kernel.step()
	assert_eq(kernel.state.prisoner_batches.values()[0].disposition, "dead")
	assert_eq(TickEngine.new(data).resolve_day(GameState.from_dict(kernel.state.to_dict())).status, "complete")
	DirAccess.remove_absolute(path)


## Gives `who` as a prisoner to a raider regiment that stands on the map; its code.
func __take_prisoner(who: String) -> String:
	data.story_needs.erase(who)   # as in a reign from before the story kept its people (StoryPeople)
	var raiders := data.resolve_realm("raider_realm")
	var foe: String = s.army_roster.keys().filter(func(c: String) -> bool:
		return ArmySystem.realm_of(data, c, s) == raiders and MilitaryRoster.fit(s, c) > 100)[0]
	s.foes[foe] = ArmySystem.starting_state(data, s.army_roster[foe], s)
	var place := (s.military_rosters[__command_of(who)] as UnitRoster).commander_cohort_id
	var taken := PrisonerSystem.capture(data, s, PrisonerSystem.Capture.new("taken", 900001, {foe: 1},
		[MenMove.OfCohort.new(place, "fit", "captured_current", 1)], "taken", {who: foe}))
	assert_true(taken.is_ok(), str(taken.error))
	return foe


func test_a_minister_who_dies_leaves_his_seat_empty() -> void:
	assert_eq(StateRecord.save_list(EventEffects.apply("die:chaplain:a fever", s, data)),
		[{"kind": "die", "character_id": "char_chaplain", "about": "chaplain", "reason": "a fever"}])
	assert_false(s.council.has("chaplain"))
	assert_does_not_have(LocationSystem.occupants(data, s, "council_chamber"), "char_chaplain")

func __command_of(who: String) -> String:
	for code: String in s.military_rosters:
		if (s.military_rosters[code] as UnitRoster).commander_id == who:
			return code
	return ""

func __people_of(cohort: MilitaryCohort) -> int:
	return int(WorldFigures.value_of(data, s, WorldField.people_path(cohort.source_province, cohort.source_population_field)))
