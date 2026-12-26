extends GutTest
const RunDir := preload("res://tests/run_dir.gd")
const StateRules := preload("res://tools/state_rules.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")
## StoryPeople: while the story still needs a commander (data/council/story_people.csv) war can wound
## that person, never kill or take them.

const SIX: Array[String] = ["char_captain_hale", "char_princess", "char_duke_tomas", "char_lady_corina", "char_lord_edgar", "char_lord_malvern"]
const PROLOGUE_MONTHS := 36
const AYMER := "char_aymer"
const PARTY := "half_brother"
const TITLES := ["Lord", "Lady", "Duke", "Queen", "Princess", "Captain", "Ser", "Father", "Master", "Guildmaster", "King"]

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)


func test_who_is_needed_until_when() -> void:
	var cast := data.commissions.keys().filter(func(id: String) -> bool: return BattleParley.is_story_cast(data, id))
	cast.sort()
	var six := SIX.duplicate()
	six.sort()
	assert_eq(cast, six, "the story's cast is the six the duel spares too")
	for who: String in data.commissions:
		assert_eq(data.story_needs.has(who), who in SIX or who == AYMER, who)
	assert_true(FactionSystem.found(data, s, PARTY, "petition", 50, []))
	for month: int in [1, PROLOGUE_MONTHS, PROLOGUE_MONTHS + 1]:
		s.tick = month
		for who: String in SIX:
			assert_eq(StoryPeople.needed(data, s, who), month <= PROLOGUE_MONTHS or who == "char_lord_malvern", "%s, month %d" % [who, month])


## The lords who are only in the scenes of the Duke's party are needed as long as it stands, and
## before it is founded.
func test_the_dukes_friends_are_needed_while_his_party_stands() -> void:
	for month: int in [13, 14, PROLOGUE_MONTHS]:
		var one := s.copy()
		one.tick = month
		assert_true(FactionSystem.found(data, one, PARTY, "petition", 50, []))
		for who: String in ["char_lady_corina", "char_lord_edgar", AYMER]:
			assert_true(StoryPeople.needed(data, one, who), "%s, month %d" % [who, month])
		FactionSystem.end(data, one, PARTY, "it broke up")
		for who: String in ["char_lady_corina", AYMER]:
			assert_eq(StoryPeople.needed(data, one, who), month < 14, "%s, over in month %d" % [who, month])


## Once the petition is answered Lady Corina can be done without, and Lord Edgar once the councils of the
## second wave are over as well. Neither while a scene of the party lies before the council.
func test_the_dukes_friends_can_be_taken_once_their_councils_are_over() -> void:
	assert_true(FactionSystem.found(data, s, PARTY, "petition", 50, []))
	s.tick = 24
	var both := func() -> Array: return ["char_lady_corina", "char_lord_edgar"].map(func(who: String) -> bool: return StoryPeople.needed(data, s, who))
	assert_eq(both.call(), [true, true])
	EventState.edit_of(s).raise_flag("petition_split")
	assert_eq(both.call(), [false, true])
	EventState.edit_of(s).raise_flag("border_burned")
	assert_eq(both.call(), [false, false])
	EventState.edit_of(s).schedule("c0_32", 25)
	assert_eq(both.call(), [true, true], "the scene that is coming names them")


## Whoever of the realm a scene of the chapter names has a row, so that a new scene cannot
## forget them; and a row names somebody there is.
func test_whoever_a_scene_names_has_a_row() -> void:
	var realm := data.resolve_realm("player_realm")
	for who: String in data.story_needs:
		assert_true(s.characters.has(who), who)
	for who: String in s.characters:
		var c: Character = s.characters[who]
		if c.kingdom != realm or c.category in ["player", "officer"] and not who in SIX:
			continue
		for scene: String in data.event_scenes_authored:
			if not scene.begins_with("ev_") and String(data.event_scenes_authored[scene]).contains(__called(c)):
				assert_true(data.story_needs.has(who), "%s is in %s" % [who, scene])


## Somebody the story is done with before the chapter ends is in no scene that can come after that:
## the king may have sent them away by then (Punishments).
func test_no_scene_comes_after_the_story_is_done_with_somebody_in_it() -> void:
	var first_after := {14: "c0_21", 16: "c0_23", 23: "c0_30", 26: "c0_32"}   # the first beat that comes in that month or later
	var spoken_of := {"char_chancellor": ["c0_36k"]}   # in the past
	for who: String in data.story_needs:
		var called := __called(s.characters[who])
		for need: StoryNeed in data.story_needs[who]:
			if need.from_tick > PROLOGUE_MONTHS or need.done_when == "never":
				continue
			assert_has(first_after, need.from_tick, "say which beat is the first after month %d" % need.from_tick)
			for scene: String in data.event_scenes_authored:
				if not scene.begins_with("c0_") or not String(data.event_scenes_authored[scene]).contains(called) \
						or scene in spoken_of.get(who, []):
					continue
				var in_time := scene < String(first_after[need.from_tick])
				assert_true(in_time or (need.done_when != "always" and FactionSystem.is_beat(data, scene)), "%s is in %s" % [who, scene])


## The war's scenes come as late as the third year, whatever became of the Duke's party.
func test_whoever_a_scene_of_the_war_names_is_needed_to_the_end() -> void:
	s.tick = PROLOGUE_MONTHS
	var named := {}
	for who: String in data.story_needs:
		for scene: String in data.event_scenes_authored:
			if scene.begins_with("war_") and String(data.event_scenes_authored[scene]).contains(__called(s.characters[who])):
				named[who] = scene
				assert_true(StoryPeople.needed(data, s, who), "%s is in %s" % [who, scene])
	assert_has(named, "char_lord_edgar")


## The name the scenes call somebody by: the given name, after any title.
func __called(c: Character) -> String:
	for word in c.display_name.split(" ", false):
		if not word in TITLES:
			return word
	return c.display_name


## However many of a unit fall, as many fall as were to, and the one the story needs is not among them.
func test_another_falls_in_their_place() -> void:
	for who: String in SIX:
		var code := __command_of(who)
		var place := __place_of(who)
		var men := MilitaryRoster.fit(s, code)
		@warning_ignore("integer_division")
		var half := men / 2
		for n: int in [half, men - 1 - half]:
			var dead := __count(code, "dead")
			__kill(code, n)
			assert_eq(__count(code, "dead") - dead, n, who)
			assert_eq(s.military_cohorts[place].dead, 0, who)
		assert_eq(MilitaryRoster.fit(s, code), 1, who + " stands alone")
		__kill(code, 1)
		assert_eq([s.military_cohorts[place].wounded, s.military_cohorts[place].dead], [1, 0], who + ", the last, is wounded")
	assert_eq(StateRules.broken(data, s), [] as Array[String])


## Dead and wounded drawn together: the shares stay whole whoever they fall on.
func test_a_round_that_wounds_and_kills_everybody() -> void:
	for who: String in SIX:
		var code := __command_of(who)
		var place := __place_of(who)
		var men := MilitaryRoster.fit(s, code)
		@warning_ignore("integer_division")
		var dead := men / 2
		assert_true(MilitaryRoster.transfer_units(data, s, "round " + code, [MenMove.OfUnit.new(code, "fit", "dead", dead),
			MenMove.OfUnit.new(code, "fit", "wounded", men - dead)], "a round").is_ok())
		assert_eq(s.military_cohorts[place].dead, 0, who)
		assert_eq(__count(code, "dead") + __count(code, "wounded"), men, who)


func test_nobody_is_spared_once_the_story_is_done_with_them() -> void:
	s.tick = PROLOGUE_MONTHS + 1
	var code := __command_of("char_princess")
	var place := __place_of("char_princess")
	__kill(code, MilitaryRoster.fit(s, code))
	assert_eq(s.military_cohorts[place].dead, 1)


## A unit that gives itself up goes whole but for the one the story needs: they get
## away, nobody holds them, the regiment has no commander, and the reign goes on.
func test_they_get_away_when_their_unit_is_taken() -> void:
	for who: String in SIX:
		s = SuiteData.campaign(data, 42)
		var code := __command_of(who)
		var place := __place_of(who)
		var men := MilitaryRoster.fit(s, code)
		var foe := __foe()
		var all: Array[MenMove.OfCohort] = []
		for id: String in UnitRoster.cohort_ids_of(s, code):
			all.append(MenMove.OfCohort.new(id, "fit", "captured_current", s.military_cohorts[id].fit))
		var taking := PrisonerSystem.Capture.new("yield", 0, {foe: 1}, all, "they gave themselves up")
		var out := PrisonerSystem.capture(data, s, taking)
		assert_eq(out.men, men - 1, who)
		assert_eq(PrisonerSystem.held_counts(s, foe).total(), men - 1, who)
		assert_eq([s.military_cohorts[place].released, s.military_cohorts[place].captured_current], [1, 0], who)
		assert_eq((s.military_rosters[code] as UnitRoster).commander_id, "", who)
		assert_eq((s.military_rosters[code] as UnitRoster).appointments[-1]["reason"], Msg.make("army.personnel.got_away", {"character": who}), who)
		var before := SaveLoad.state_hash(s)
		assert_eq(PrisonerSystem.capture(data, s, taking).batch_ids, out.batch_ids, who)
		assert_eq(SaveLoad.state_hash(s), before, who + ": the same capture again changes nothing")
		assert_eq(StateRules.broken(data, s, false), [] as Array[String], who)
		assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), SaveLoad.state_hash(s), who)
		assert_eq(TickEngine.new(data).resolve_day(s).status, "complete", who)


## Rounds of battle that wear the crown's regiment down to nobody: its commander falls
## in one of them, unless the story needs them; then the wound is all, and every other
## man falls.
func test_the_rounds_of_a_lost_battle_leave_them_alive() -> void:
	for needed: bool in [false, true]:
		var who := __into_battle(needed)
		var code := __command_of(who)
		var place := __place_of(who)
		var men := MilitaryRoster.fit(s, code)
		var dead := __count(code, "dead")
		for n in 6:
			var out := BattleRounds.apply_round(data, s, [code], [s.foes.keys()[0]],
				PendingRound.Toll.from_dict({"attacker_loss_permille": 700 if n < 5 else 1000, "wounded_share_permille": 0}), "a round", Callable(), "round %d" % n)
			assert_false(out.has("error"), str(out.get("error")))
		var spared := 0 if not needed else 1
		assert_eq(MilitaryRoster.fit(s, code), 0)
		assert_eq([s.military_cohorts[place].dead, s.military_cohorts[place].wounded], [1 - spared, spared], "needed: %s" % needed)
		assert_eq(__count(code, "dead") - dead, men - spared)
		assert_eq(StateRules.broken(data, s, false), [] as Array[String])


## Every kind of fight a day of battle holds, fought until nobody of the unit stands: between the
## lines, in the storm of a town, and run down as they leave. The commander falls in each, unless
## the story needs them.
func test_no_kind_of_fight_kills_them() -> void:
	for kind: String in ["line", "storm", "pursuit"]:
		for needed: bool in [false, true]:
			var said := "%s, needed: %s" % [kind, needed]
			var who := __into_battle(needed)
			var code := __command_of(who)
			var place := __place_of(who)
			var men := MilitaryRoster.fit(s, code)
			var dead := __count(code, "dead")
			var spared := 0 if not needed else 1
			Drawn.fixed_losses(data, 1000)
			for scale: String in ["shock", "ranged", "pursuit"]:
				data.balance["battle_context_%s_permille" % scale] = 1000   # a fight costs every man, never more
			var round_event := __fight(kind, code)
			assert_eq(round_event.get("pairs", []).map(func(pair: Dictionary) -> String: return pair["kind"]), [kind], said)
			assert_eq([s.military_cohorts[place].dead, s.military_cohorts[place].wounded], [1 - spared, spared], said)
			assert_eq(__count(code, "dead") - dead, men - spared, said)
			assert_eq(StateRules.broken(data, s, false), [] as Array[String], said)


## The order to surrender: its report names as taken only those who were.
func test_a_surrender_reports_only_the_taken() -> void:
	var who := __into_battle(true)
	var place := __place_of(who)
	var men := MilitaryRoster.living(s, __command_of(who))
	var battle: Battle = s.battles[0]
	battle.talk.parley = ParleyTerms.from_dict({"agreed": {"surrender": {"policy": "accept"}}})
	var side := "att" if __command_of(who) in battle.att.units else "def"
	var out := BattleOrders.surrender(data, s, battle, side, "yield")
	assert_true(out.is_ok() and out.handoff.accepted, str(out.error))
	var named := 0
	for men_moved in out.handoff.personnel:
		assert_ne(men_moved.cohort_id, place)
		named += men_moved.count
	assert_eq([named, PrisonerSystem.held_counts(s, out.handoff.captor_unit).total()], [men - 1, men - 1])
	assert_eq(s.military_cohorts[place].released, 1)


func test_one_taken_alone_leaves_no_prisoner() -> void:
	var place := __place_of("char_captain_hale")
	var foe := __foe()
	var out := PrisonerSystem.capture(data, s, PrisonerSystem.Capture.new("alone", 0, {foe: 1},
		[MenMove.OfCohort.new(place, "fit", "captured_current", 1)], "taken", {"char_captain_hale": foe}))
	assert_eq([out.is_ok(), out.men, out.batch_ids.size()], [true, 0, 0], str(out.error))
	assert_true(s.prisoner_batches.is_empty())
	assert_eq(s.military_cohorts[place].released, 1)


## A reign saved while all six were already prisoners: every beat of the chapter opens and
## takes every answer, the state stays sound, and a death at court ends the captivity.
func test_the_chapter_plays_on_in_a_save_that_holds_them_captive() -> void:
	var path := RunDir.dir("story_people").path_join("reign.json")
	var foe := __foe()
	for who: String in SIX:
		data.story_needs.erase(who)
		assert_true(PrisonerSystem.capture(data, s, PrisonerSystem.Capture.new("taken " + who, 0, {foe: 1},
			[MenMove.OfCohort.new(__place_of(who), "fit", "captured_current", 1)], "taken", {who: foe})).is_ok(), who)
	assert_true(SaveLoad.save_game(s, path))
	data = SuiteData.repo()
	var events := EventSystem.new(data)
	var saved := SaveLoad.load_game(path)
	var opened := 0
	for beat: StoryEvent in data.events_by_id.values().filter(func(e: StoryEvent) -> bool: return e.event_id.begins_with("c0_")):
		for c: EventChoice in data.event_choices_all().filter(func(row: EventChoice) -> bool: return row.event_id == beat.event_id):
			var old := saved.copy()
			EventState.edit_of(old).scheduled = [EventState.Beat.new(beat.event_id, old.tick)]
			events.roll(old)
			if events.apply_choice(c.choice_id, old) == null:
				continue   # an answer this state does not offer
			opened += 1
			var said := "%s/%s" % [beat.event_id, c.choice_id]
			assert_eq(StateRules.broken(data, old, false), [] as Array[String], said)
			if c.effects.contains("die:") or c.effects.contains("_court:"):
				assert_eq(TickEngine.new(data).resolve_day(old).status, "complete", said)
	assert_gt(opened, 100, "the chapter's answers were taken")
	DirAccess.remove_absolute(path)


## Puts a crown regiment and a raider one into a battle in `s`, and returns the crown's
## commander there, whom the story needs or not.
func __into_battle(needed: bool) -> String:
	data = SuiteData.repo()
	s = Scenario.contact(data, 10)
	BattleContacts.detect_contacts(data, s)
	var crown: String = (s.battles[0].att.units + s.battles[0].def.units).filter(func(c: String) -> bool: return s.regiments.has(c))[0]
	var who := UnitRoster.commander_of(s, crown)
	data.story_needs.erase(who)
	if needed:
		var always := StoryNeed.new()
		always.done_when = "never"
		data.story_needs[who] = [always] as Array[StoryNeed]
	return who


## One day's fight of `kind` between `code` and its foe in the battle of `s`: its round event.
func __fight(kind: String, code: String) -> Dictionary:
	var battle: Battle = s.battles[0]
	var f := {"repo": data, "state": s, "battle": battle}
	var foe: String = (battle.att.units + battle.def.units).filter(func(c: String) -> bool: return c != code)[0]
	battle.att.order = Battle.Order.new("attack")
	battle.def.order = Battle.Order.new("attack")
	for unit: String in [code, foe]:
		s.law_in_force["unit:" + unit] = LawsHeld.new({"battle_tactics": LawVersion.new("unrestricted", 0)})
	if kind == "line":
		Drawn.draw_up(f)
	else:
		Drawn.stand(s, foe, Units.at_m(data, s, code) + Vector2i(BattleCells.cell_m(data), 0))
	if kind == "storm":
		battle.town = String(data.burgs.keys()[0])
	elif kind == "pursuit":
		Regiment.edit_of(s, code).tie.battle_retreat = true
	return Drawn.fight(f)


func __command_of(who: String) -> String:
	for code: String in s.military_rosters:
		if (s.military_rosters[code] as UnitRoster).commander_id == who:
			return code
	fail_test(who + " commands nobody")
	return ""


func __place_of(who: String) -> String:
	return (s.military_rosters[__command_of(who)] as UnitRoster).commander_cohort_id


func __count(code: String, status: String) -> int:
	var total := 0
	for id: String in UnitRoster.cohort_ids_of(s, code):
		total += s.military_cohorts[id].count_of(status)
	return total


func __kill(code: String, n: int) -> void:
	var out := MilitaryRoster.transfer_units(data, s, "round %s %d" % [code, MilitaryRoster.fit(s, code)],
		[MenMove.OfUnit.new(code, "fit", "dead", n)], "a round")
	assert_true(out.is_ok(), str(out.get("error")))


## A raider regiment that stands on the map.
func __foe() -> String:
	var raiders := data.resolve_realm("raider_realm")
	var foe: String = s.army_roster.keys().filter(func(c: String) -> bool:
		return ArmySystem.realm_of(data, c, s) == raiders and MilitaryRoster.fit(s, c) > 100)[0]
	s.foes[foe] = ArmySystem.starting_state(data, s.army_roster[foe], s)
	return foe
