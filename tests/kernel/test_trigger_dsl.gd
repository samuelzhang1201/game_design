extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)
	s.tick = 3

func test_always_and_metrics() -> void:
	assert_true(TriggerDsl.evaluate("always", s, data))
	s.metrics["grain"] = 10.0
	assert_true(TriggerDsl.evaluate("grain<30", s, data))
	assert_false(TriggerDsl.evaluate("grain>30", s, data))
	assert_true(TriggerDsl.evaluate("grain<30&unrest>-1", s, data))
	assert_false(TriggerDsl.evaluate("grain<30&treasury<1", s, data))

func test_season_year_seat_trait() -> void:
	assert_true(TriggerDsl.evaluate("season=spring", s, data))
	assert_false(TriggerDsl.evaluate("season=winter", s, data))
	assert_false(TriggerDsl.evaluate("year>=2", s, data))
	s.tick = 30
	assert_true(TriggerDsl.evaluate("year>=2", s, data))
	assert_true(TriggerDsl.evaluate("seat_filled=marshal", s, data))
	assert_false(TriggerDsl.evaluate("seat_filled=admiral", s, data))
	assert_true(TriggerDsl.evaluate("trait_at_court=paranoid", s, data))   # Quill
	# The Chancellor is venal (roles.csv), so venal IS at court; maimed is held by no one.
	assert_true(TriggerDsl.evaluate("trait_at_court=venal", s, data))
	assert_false(TriggerDsl.evaluate("trait_at_court=maimed", s, data))

func test_action_since_and_flags() -> void:
	EventState.edit_of(s).last_action_tick["LAW_tariff_rate"] = 3
	assert_true(TriggerDsl.evaluate("action_since=LAW_tariff_rate:24", s, data))
	s.tick = 40
	assert_false(TriggerDsl.evaluate("action_since=LAW_tariff_rate:24", s, data))
	assert_false(TriggerDsl.evaluate("flag=black_market", s, data))
	EventState.edit_of(s).flags.append("black_market")
	assert_true(TriggerDsl.evaluate("flag=black_market", s, data))

## EV-18's lender calls in a loan: with an empty purse and no loan there is nothing to call in.
func test_the_debt_that_comes_due_is_a_loan_the_crown_has() -> void:
	var trigger: String = data.events_by_id["ev_18"].trigger
	s.metrics["treasury"] = 0.0
	assert_false(TriggerDsl.evaluate(trigger, s, data))
	CrownLoans.borrow(data, s, "Harrow", 400, {})
	assert_true(TriggerDsl.evaluate("in_debt", s, data))
	assert_true(TriggerDsl.evaluate(trigger, s, data))

func test_host_hungry_reads_the_regiments() -> void:
	for c in s.regiments.keys():
		Regiment.edit_of(s, c).supplies = 0
	assert_true(TriggerDsl.evaluate("host_hungry", s, data))
	for c in s.regiments.keys():
		var use := ArmyStores.supply_use(data, Units.row(data, String(c)), s)
		Regiment.edit_of(s, c).supplies = ArmyStores.max_units(data, use)
	assert_false(TriggerDsl.evaluate("host_hungry", s, data))

## Hungry is under army_supply_low_days days in hand, the same
## line the morale loss starts at.
func test_host_hungry_is_under_the_low_days() -> void:
	var low := int(data.bal("army_supply_low_days"))
	var codes: Array = s.regiments.keys()
	codes.sort()
	var land := ""
	for c in codes:
		var reg := Units.row(data, String(c))
		Regiment.edit_of(s, c).supplies = ArmyStores.max_units(data, ArmyStores.supply_use(data, reg, s))
		if land == "" and not reg.is_naval:
			land = String(c)
	var use := ArmyStores.supply_use(data, Units.row(data, land), s)
	var at_low := 0
	while ArmyStores.days_in_hand(at_low, use) < low:
		at_low += 1
	Regiment.edit_of(s, land).supplies = at_low
	assert_false(TriggerDsl.evaluate("host_hungry", s, data), "%d days is not hungry" % low)
	Regiment.edit_of(s, land).supplies = at_low - 1
	assert_true(TriggerDsl.evaluate("host_hungry", s, data), "under %d days is" % low)

func _give_unique_trait(person_id: String, trait_code: String) -> void:
	assert_true(data.traits.has(trait_code), "fixture uses an authored trait")
	assert_true(s.characters.has(person_id), "fixture uses a campaign person")
	for person: Character in s.characters.values(): person.traits.erase(trait_code)
	s.characters[person_id].traits.append(trait_code)

func test_trait_at_court_excludes_unappointed_people_even_of_the_royal_family() -> void:
	for person_id: String in ["char_king_osric", "char_captain_hale", "char_princess"]:
		_give_unique_trait(person_id, "maimed")
		assert_false(TriggerDsl.evaluate("trait_at_court=maimed", s, data), person_id + " is not at court merely by existing")
		assert_true(TriggerDsl.evaluate("trait_of=" + person_id + ":maimed", s, data), "explicit person queries retain their meaning")

func test_trait_at_court_tracks_current_appointment_not_stale_character_seat() -> void:
	var minister := String(s.council["marshal"])
	_give_unique_trait(minister, "maimed")
	assert_true(TriggerDsl.evaluate("trait_at_court=maimed", s, data))
	s.council.erase("marshal")
	assert_eq(s.characters[minister].seat, "marshal", "old character seat deliberately remains")
	assert_false(TriggerDsl.evaluate("trait_at_court=maimed", s, data), "dismissal removes presence immediately")
	_give_unique_trait("char_envoy_petra", "maimed")
	s.council["marshal"] = "char_envoy_petra"
	assert_true(TriggerDsl.evaluate("trait_at_court=maimed", s, data), "an appointed foreign minister is at court")

func test_trait_at_court_includes_king_and_tolerates_missing_records() -> void:
	_give_unique_trait("you", "maimed")
	assert_true(TriggerDsl.evaluate("trait_at_court=maimed", s, data))
	# Duplicate membership and dangling references can occur in old saves.
	s.council["marshal"] = "you"
	s.council["chancellor"] = "you"
	s.council["spymaster"] = "absent_person"
	assert_true(TriggerDsl.evaluate("trait_at_court=maimed", s, data))
	s.characters.erase("you")
	assert_false(TriggerDsl.evaluate("trait_at_court=maimed", s, data))


## A law's clause reads what the crown has decreed, before any courier arrives.
func test_law_clauses_read_the_decree() -> void:
	assert_true(TriggerDsl.evaluate("law=grain_ration:market", s, data))
	assert_false(TriggerDsl.evaluate("law=grain_ration:release", s, data))
	LawDecrees.decree(data, s, "grain_ration", "release")
	assert_true(TriggerDsl.evaluate("law=grain_ration:release", s, data))
	assert_true(TriggerDsl.evaluate("law>=justice_severity:3", s, data))
	assert_false(TriggerDsl.evaluate("law>=justice_severity:4", s, data))
	assert_true(TriggerDsl.evaluate("!law>=justice_severity:4", s, data))
	LawDecrees.decree(data, s, "justice_severity", "5")
	assert_true(TriggerDsl.evaluate("law>=justice_severity:4&law=grain_ration:release", s, data))


func test_a_law_clause_that_names_no_law_is_false() -> void:
	for clause: String in ["law=no_such_law:on", "law>=no_such_law:0", "law=grain_ration", "law=grain_ration:feast"]:
		assert_false(TriggerDsl.evaluate(clause, s, data), clause)


func test_a_factions_stage_is_read_while_it_stands() -> void:
	assert_false(TriggerDsl.evaluate("faction>=half_brother:grumbling", s, data))
	FactionSystem.found(data, s, "half_brother", "petition", 60, [])
	assert_true(TriggerDsl.evaluate("faction>=half_brother:grumbling", s, data))
	assert_true(TriggerDsl.evaluate("faction>=half_brother:petition", s, data))
	assert_false(TriggerDsl.evaluate("faction>=half_brother:obstruction", s, data))
	FactionSystem.end(data, s, "half_brother", "over")
	assert_false(TriggerDsl.evaluate("faction>=half_brother:grumbling", s, data))


func test_how_a_story_ended_is_read() -> void:
	assert_false(TriggerDsl.evaluate("arc=spears:spears_turned", s, data))
	assert_false(TriggerDsl.evaluate("arc=spears:", s, data), "an open story has no ending to ask for")
	ChapterArc.edit_of(s, "spears").end("spears_turned", 23, Msg.make("data.chapter_arc.spears.3.reason"))
	assert_true(TriggerDsl.evaluate("arc=spears:spears_turned", s, data))
	assert_false(TriggerDsl.evaluate("arc=spears:border_lost", s, data))


func test_one_of_several_flags_and_who_is_at_court() -> void:
	assert_false(TriggerDsl.evaluate("flag=petition_granted|petition_split", s, data))
	assert_true(TriggerDsl.evaluate("!flag=petition_granted|petition_split", s, data))
	EventState.edit_of(s).flags.append("petition_split")
	assert_true(TriggerDsl.evaluate("flag=petition_granted|petition_split", s, data))
	assert_false(TriggerDsl.evaluate("!flag=petition_granted|petition_split", s, data))
	assert_true(TriggerDsl.evaluate("at_court=char_lady_corina", s, data))
	assert_false(TriggerDsl.evaluate("at_court=nobody", s, data))
	EventEffects.apply("leave_court:char_lady_corina:gone", s, data)
	assert_false(TriggerDsl.evaluate("at_court=char_lady_corina", s, data))


## The king has heard a scene once he has answered it, not while it waits before him.
func test_a_scene_is_heard_once_it_is_answered() -> void:
	const HEARD := "heard=c0_07|c0_08"
	assert_false(TriggerDsl.evaluate(HEARD, s, data))
	EventState.edit_of(s).once.append("c0_08")
	s.pending_event = PendingEvent.of("c0_08", "event_c0_08", "template")
	assert_false(TriggerDsl.evaluate(HEARD, s, data))
	s.pending_event = null
	assert_true(TriggerDsl.evaluate(HEARD, s, data))


## The stage the king was told of, wherever the faction stands by now.
func test_the_stage_told_is_not_the_stage_reached() -> void:
	assert_false(TriggerDsl.evaluate("faction_told=half_brother:petition", s, data))
	FactionSystem.found(data, s, "half_brother", "conspiracy", 60, [])
	assert_false(TriggerDsl.evaluate("faction_told=half_brother:conspiracy", s, data))
	s.factions["half_brother"].told = "petition"
	assert_true(TriggerDsl.evaluate("faction_told=half_brother:petition", s, data))
	assert_false(TriggerDsl.evaluate("faction_told=half_brother:conspiracy", s, data))
