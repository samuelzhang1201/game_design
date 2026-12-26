extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## The invasion's two beats and the chest behind them (WarBeats,
## docs/design/PROLOGUE_ACTS.md §4.1 and §6b): C0-28 (W-03) once the second wave
## has crossed, C0-29 (W-04) once it is over or its time is up, each variant from
## a state built for it, and twist 1 (W-05) found and not found. The invasion
## played day by day with no orders is tests/simulation/test_invasion_beats_run.gd.

const SPEARS := ["war_03w", "war_03h", "war_03r", "war_03ws", "war_03hs", "war_03rs"]
const AFTER := ["war_04l", "war_04s", "war_04b", "war_04p", "war_04tk", "war_04tn", "war_04tm", "war_04t", "war_04q"]
const CHEST := "war_05"
const OUTCOMES := ["border_lost", "border_burned", "spears_turned", "spears_never_came"]

var repo: DataRepository
var s: GameState
var main: String
var reserve: String


func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 7)
	EventState.edit_of(s).scheduled.clear()
	main = Play.host(repo, RaidHost.ROLE_MAIN)
	reserve = Play.host(repo, RaidHost.ROLE_RESERVE)
	s.ai_hosts[Play.host(repo, RaidHost.ROLE_RAIDER)].beat_day = 1  # the foray is over and told


## --- helpers ----------------------------------------------------------------

func _at_day(absolute: int) -> void:
	@warning_ignore("integer_division")
	s.tick = 1 + (absolute - 1) / Calendar.DAYS_PER_TICK
	s.day = 1 + (absolute - 1) % Calendar.DAYS_PER_TICK


func _appear(host: String) -> int:
	return HostMind.row_of(repo, s, host).appear_day


func _due() -> Array:
	return s.event_state.scheduled.map(func(e: EventState.Beat) -> String: return e.event_id)


## Both columns over the border and the news of it told; the reserve kept home
## where the road is closed. Leaves the clock in the month after, nothing due.
func _crossed() -> void:
	for host: String in [main, reserve]:
		_at_day(_appear(host))
		EnemyAi.step_day(repo, s)
	WarBeats.settle_day(repo, s)
	EventState.edit_of(s).scheduled.clear()
	_at_day(_appear(reserve) + Calendar.DAYS_PER_TICK)


## Every host that crossed on its way home, over its own border.
func _all_home() -> void:
	for host: String in [main, reserve]:
		if String(s.ai_hosts[host].mode) == HostMind.MODE_ASSEMBLE:
			continue
		s.ai_hosts[host].mode = HostMind.MODE_WITHDRAW
		for c: String in HostMind.regiments_of(s, host):
			Play.place(repo, s, c, HostMind.home_m(repo, s, host), ArmySystem.ORDER_STANDBY)


## A battle of `code`'s with the main host, or its first `columns`, which left it the field.
func _field_lost_to(code: String, columns := 99) -> Dictionary:
	var theirs := HostMind.regiments_of(s, main).slice(0, columns)
	var at := Units.at_m(repo, s, code)
	return {"kind": "end", "battle_id": 1, "why": "rout_attacker", "winner": "def", "rounds": 3, "att": theirs, "def": [code],
		"town": "", "place_x_m": at.x, "place_y_m": at.y, "left": theirs.map(func(c: String) -> Dictionary:
			return {"code": c, "side": "att", "why": "rout"})}


func _king_at(at: Vector2i) -> void:
	s.king_state.x_m = at.x
	s.king_state.y_m = at.y


func _far_from(at: Vector2i) -> Vector2i:
	return at + Vector2i(int(repo.bal("king_battle_reach_m")) * 4, 0)


## A unit of the crown's that Nora does not lead.
func _not_noras() -> String:
	for code: String in Play.land_regiments(repo):
		if UnitRoster.commander_of(s, code) != "char_princess":
			return code
	return ""


func _noras() -> String:
	for code: String in Play.land_regiments(repo):
		if UnitRoster.commander_of(s, code) == "char_princess":
			return code
	return ""


## Settles the day and gives the one beat it scheduled, "" for none.
func _beat(battles: Array = []) -> String:
	WarBeats.settle_day(repo, s, battles)
	var due := _due()
	assert_lte(due.size(), 1, "one beat")
	return "" if due.is_empty() else String(due[0])


## --- C0-28 --------------------------------------------------------------------

func test_the_spears_are_told_of_once_the_whole_wave_has_crossed() -> void:
	_at_day(_appear(main))
	EnemyAi.step_day(repo, s)
	assert_eq(_beat(), "", "the rear column is still to come")
	_at_day(_appear(reserve))
	EnemyAi.step_day(repo, s)
	assert_eq(_beat(), "war_03r")
	WarBeats.settle_day(repo, s)
	assert_eq(_due().size(), 1, "once")


func test_the_scene_knows_noras_place_and_the_column_that_stayed_home() -> void:
	for short: bool in [false, true]:
		for nora: String in ["nora_west", "nora_heir", "nora_ranks"]:
			before_each()
			EventState.edit_of(s).flags.append(nora)
			if short:
				EventState.edit_of(s).flags.append("c0_smuggling_cut")
			for host: String in [main, reserve]:
				_at_day(_appear(host))
				EnemyAi.step_day(repo, s)
			assert_eq(s.ai_hosts[reserve].holds("kept_home"), short)
			assert_eq(_beat(), "war_03" + nora.substr(5, 1) + ("s" if short else ""), "%s, short: %s" % [nora, short])


## The king's ride is a journey on the map: to the regiment of his nearest the enemy.
func test_the_king_rides_to_his_army() -> void:
	_crossed()
	var before := KingSystem.position(s)
	var done := EventEffects.apply("king_rides", s, repo)
	assert_eq(done.size(), 1)
	assert_eq(String(done[0]["kind"]), "king_rides")
	var code := String(done[0]["reason"]["params"]["regiment"])
	assert_true(HouseLevies.is_kings(repo, s, code), code + " takes his orders")
	assert_ne(s.king_state.travel_state, "stationary")
	KingSystem.step_day(repo, s)
	var there := Vector2(Units.at_m(repo, s, code))
	assert_lt(Vector2(KingSystem.position(s)).distance_to(there), Vector2(before).distance_to(there), "a day nearer")


func test_a_king_already_with_a_regiment_stays_with_it() -> void:
	var code := _not_noras()
	Play.place(repo, s, code, KingSystem.position(s), ArmySystem.ORDER_STANDBY)
	Regiment.edit_of(s, code).camp_town = ""
	assert_true(KingSystem.follow(repo, s, code).is_ok())
	EventEffects.apply("king_rides", s, repo)
	assert_eq(s.king_state.follow_code, code)


## --- when C0-29 comes -----------------------------------------------------------

func test_the_aftermath_waits_for_the_month_after_the_news() -> void:
	_crossed()
	_at_day(_appear(reserve))
	_all_home()
	assert_eq(_beat(), "", "the council has not heard that they came")
	_at_day(_appear(reserve) + Calendar.DAYS_PER_TICK)
	assert_eq(_beat(), "war_04q")
	WarBeats.settle_day(repo, s)
	assert_eq(_due().size(), 1, "once")


func test_a_war_that_goes_on_is_told_before_malvern_dies() -> void:
	_crossed()
	var last := _appear(reserve) + int(repo.bal("war_aftermath_days"))
	_at_day(last - 1)
	assert_eq(_beat(), "", "still on the crown's land, and there is time")
	_at_day(last)
	assert_eq(_beat(), "war_04s", "a host on the crown's land and no town held")
	assert_eq(s.tick, 22, "so that it opens in month 23")


## --- §4.1, a row each -------------------------------------------------------------

func test_a_town_still_held_is_the_border_lost() -> void:
	_crossed()
	var town := String(TownStores.realm_towns(repo, s)[0])
	s.town_losses.append(TownTake.Loss.lost(town, main, s.absolute_day()))
	s.occupations[town] = Occupation.from_dict({"town": town, "host": main, "occupier": repo.resolve_realm("raider_realm"), "cells": {}})
	_all_home()
	assert_eq(_beat(), "war_04l")


## A town the main host took, left to a garrison (EnemyGarrison), and the host gone home from
## its next one, `also` ("": it took none): the garrison's code.
func _left_to_a_garrison(town: String, also := "") -> String:
	repo.balance["ai_target_reach_km"] = 1000.0
	__taken(town, s.absolute_day() - repo.ai_doctrines[RaidHost.ROLE_MAIN].hold_days)
	s.ai_hosts[main].mode = HostMind.MODE_HOLD
	s.ai_hosts[main].aim(HostMind.KIND_TOWN, town)
	for c: String in HostMind.regiments_of(s, main):
		Play.place(repo, s, c, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	EnemyAi.think_day(repo, s)
	var garrison: String = s.occupations[town].host
	assert_ne(garrison, main, "the town is left to a garrison")
	if also != "":
		__taken(also, s.absolute_day())
	_all_home()
	return garrison


func __taken(town: String, day: int) -> void:
	s.town_losses.append(TownTake.Loss.lost(town, main, day))
	s.occupations[town] = Occupation.from_dict({"town": town, "host": main, "occupier": repo.resolve_realm("raider_realm"), "day": day,
		"cells": {}})


## The council does not hear that the war is over while a garrison sits in a town of the crown's.
func test_a_town_left_to_a_garrison_is_the_border_lost() -> void:
	_crossed()
	_left_to_a_garrison(String(TownStores.realm_towns(repo, s)[0]))
	assert_eq(_beat(), "", "the host is home, its garrison is not")
	_at_day(_appear(reserve) + int(repo.bal("war_aftermath_days")))
	assert_eq(_beat(), "war_04l")


func test_a_garrisons_town_won_back_is_the_border_burned_once_no_other_is_held() -> void:
	for held_still: bool in [true, false]:
		before_each()
		_crossed()
		var towns := TownStores.realm_towns(repo, s)
		var garrison := _left_to_a_garrison(String(towns[0]), String(towns[1]))
		s.occupations.erase(towns[0])
		s.ai_hosts[garrison].mode = HostMind.MODE_RETREAT
		for c: String in HostMind.regiments_of(s, garrison):
			Play.place(repo, s, c, HostMind.home_m(repo, s, garrison), ArmySystem.ORDER_STANDBY)
		if not held_still:
			s.occupations.erase(towns[1])
		assert_eq(_beat(), "war_04l" if held_still else "war_04b", "the second town held: %s" % held_still)


func test_a_town_that_fell_and_came_back_is_the_border_burned() -> void:
	_crossed()
	s.town_losses.append(TownTake.Loss.lost(String(TownStores.realm_towns(repo, s)[0]), main, s.absolute_day()))
	_all_home()
	assert_eq(_beat([_field_lost_to(_not_noras())]), "war_04b", "whoever held a field")


func test_plunder_past_the_line_is_the_border_burned() -> void:
	for gold: int in [149, 150]:
		before_each()
		_crossed()
		s.ai_hosts[main].plunder = 100
		s.ai_hosts[reserve].plunder = gold - 100
		s.ai_hosts[main].came_on_day = 610
		_all_home()
		assert_eq(_beat(), "war_04p" if gold == 150 else "war_04t", "%d gold, both hosts' together" % gold)


func test_the_field_is_whose_it_was() -> void:
	var codes := {"king": _not_noras(), "marshal": _not_noras(), "west": _not_noras()}
	var want := {"king": "war_04tk", "marshal": "war_04tm", "west": "war_04tn"}
	for who: String in codes:
		before_each()
		_crossed()
		var at := Units.at_m(repo, s, codes[who])
		_king_at(at if who == "king" else _far_from(at))
		if who == "west":
			EventState.edit_of(s).flags.append("nora_west")
		_all_home()
		assert_eq(_beat([_field_lost_to(codes[who])]), want[who], who)
	var hers := _noras()
	assert_ne(hers, "", "Nora leads a regiment")
	before_each()
	_crossed()
	_king_at(_far_from(Units.at_m(repo, s, hers)))
	_all_home()
	assert_eq(_beat([_field_lost_to(hers)]), "war_04tn", "her regiment held it")
	assert_has(s.ai_hosts[main].field_held_by, "char_princess")


## A field left by a small part of the host is no defeat of the host, but whoever kept it kept it.
func test_a_small_field_beats_no_host_and_is_still_whose_it_was() -> void:
	for king: bool in [true, false]:
		before_each()
		_crossed()
		var stayed := _not_noras()
		var at := Units.at_m(repo, s, stayed)
		_king_at(at if king else _far_from(at))
		var end := _field_lost_to(stayed, 1)
		_all_home()
		assert_eq(_beat([end]), "war_04tk" if king else "war_04t", "the king there: %s" % king)
		assert_false(EnemyAi.beaten(repo, s, RaidHost.ROLE_MAIN))


## A unit that left the field did not hold it, whoever leads it.
func test_only_who_stayed_held_the_field() -> void:
	_crossed()
	var hers := _noras()
	var stayed := _not_noras()
	_king_at(_far_from(Units.at_m(repo, s, stayed)))
	var end := _field_lost_to(stayed)
	(end["def"] as Array).append(hers)
	(end["left"] as Array).append({"code": hers, "side": "def", "why": "rout"})
	_all_home()
	assert_eq(_beat([end]), "war_04tm")


func test_hosts_that_did_nothing_never_came_on() -> void:
	for mode: String in ["", HostMind.MODE_SIEGE, HostMind.MODE_RAID]:
		before_each()
		_crossed()
		if mode != "":
			s.ai_hosts[main].mode = mode
			WarBeats.settle_day(repo, s)
		_all_home()
		assert_eq(_beat(), "war_04q" if mode == "" else "war_04t", "after " + mode)


func test_a_battle_that_was_never_fought_is_no_battle() -> void:
	_crossed()
	var end := _field_lost_to(_not_noras())
	end["rounds"] = 0
	end["winner"] = ""
	_all_home()
	assert_eq(_beat([end]), "war_04q")


## --- twist 1 ----------------------------------------------------------------------

func test_the_chest_is_found_by_a_king_who_beat_them_with_the_road_open() -> void:
	for beaten: bool in [true, false]:
		for closed: bool in [true, false]:
			before_each()
			if closed:
				EventState.edit_of(s).flags.append("c0_smuggling_cut")
			_crossed()
			if beaten:
				s.ai_hosts[main].field_lost_day = 610
			EventState.edit_of(s).scheduled = [EventState.Beat.new("war_04tm", s.tick)]
			var sys := EventSystem.new(repo)
			sys.roll(s)
			sys.apply_choice("feast", s)
			assert_eq(PendingEvent.id_of(s.pending_event), CHEST if beaten and not closed else "",
				"beaten: %s, the road closed: %s" % [beaten, closed])


func test_only_the_chest_left_whole_is_kept_as_evidence() -> void:
	for choice: String in ["keep", "spend", "show"]:
		var t := s.copy()
		var sys := EventSystem.new(repo)
		EventState.edit_of(t).scheduled = [EventState.Beat.new(CHEST, t.tick)]
		sys.roll(t)
		sys.apply_choice(choice, t)
		assert_has(t.event_state.flags, "war_silver_found", choice)
		assert_eq("war_chest_kept" in t.event_state.flags, choice == "keep", choice)


## --- every answer --------------------------------------------------------------------

## Every variant, under the laws as they start and turned the other way, opens,
## answers in every way with an outcome line and a moved council; every answer to
## C0-28 sets the king's posture and every one to C0-29 how arc 3 ended, once.
func test_every_variant_plays_to_every_answer() -> void:
	var answered := {}
	for laws: String in ["", "decree:obey_command:on; decree:plunder:allow"]:
		var start := s.copy()
		EventEffects.apply(laws, start, repo)
		for id: String in SPEARS + AFTER + [CHEST]:
			var opened := EventSystem.new(repo)
			EventState.edit_of(start).scheduled = [EventState.Beat.new(id, start.tick)]
			start.pending_event = null
			var offered := opened.roll(start).choices
			assert_between(offered.size(), 3, 4, id)
			for c in offered:
				var choice := c.choice_id
				var t := start.copy()
				var out := EventSystem.new(repo).apply_choice(choice, t)
				answered["%s/%s" % [id, choice]] = true
				assert_gt(out.drift.size(), 0, "%s %s moves the council" % [id, choice])
				assert_false(TemplateVoicer.line_for(repo, "event_%s_%s" % [id, choice], [], t.tick).contains("[missing"),
					"%s %s has its outcome line" % [id, choice])
				var one_of: Array = ["spears_rode", "spears_home", "spears_parley"] if id in SPEARS else OUTCOMES if id in AFTER else ["war_silver_found"]
				assert_eq(one_of.filter(func(f: String) -> bool: return f in t.event_state.flags).size(), 1, "%s %s" % [id, choice])
	for c in repo.chapter_event_choices:
		if c.event_id in SPEARS + AFTER + [CHEST]:
			assert_has(answered, "%s/%s" % [c.event_id, c.choice_id], "offered under some law")
