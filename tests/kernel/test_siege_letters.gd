extends GutTest
const CrownSiege := preload("res://tests/crown_siege.gd")
## What the commander writes from the king's own siege (SiegeLetters): the days that make a letter, what
## it tells, how it reaches a king who is away, and the order it offers.

var siege: CrownSiege


func before_each() -> void:
	siege = CrownSiege.new("walls")
	siege.state.king_state.x_m -= 36000   # by the town, where the letters reach him at once
	siege.besiege([siege.near, siege.far])
	siege.until_open()


func _letters() -> Array:
	return siege.state.missives.filter(func(m: Missive) -> bool: return m.kind == SiegeLetters.KIND)


func _lines(m: Missive) -> Array:
	return m.facts.map(func(f: Missive.Fact) -> String: return Msg.key_of(f.told()))


func _event(kind: String, more := {}) -> Dictionary:
	return {"kind": "siege_ours_" + kind, "town": siege.town, "day": siege.state.absolute_day()}.merged(more)


func test_the_first_letter_says_how_it_stands_before_the_town() -> void:
	var letters := _letters()
	assert_eq(letters.size(), 1, "one letter, the king being there")
	assert_eq(letters[0].title, Msg.make("letter.title.siege_camp", {"town": siege.town}))
	assert_eq(_lines(letters[0]), ["letter.siege.begun", "letter.siege.strength", "letter.siege.ways", "siege.walls.whole",
		"letter.siege.odds"])


func test_quiet_days_make_a_letter_a_week() -> void:
	var before := _letters().size()
	var first: int = siege.record().days
	for _i: int in 14:
		siege.day()
	var weeks := siege.record().days / 7 - first / 7
	assert_eq(_letters().size() - before, weeks)
	assert_false("letter.siege.begun" in _lines(_letters()[-1]))


func test_the_letter_offers_the_storm_while_there_is_a_way_in() -> void:
	var letter: Missive = _letters()[0]
	assert_eq(MissiveBoard.orders_of(siege.repo, siege.state, letter).size(), 0, "no ladders and no breach")
	Siege.edit_of(siege.state, Siege.of_town(siege.state, siege.town)).breach = true
	var offers := MissiveBoard.orders_of(siege.repo, siege.state, letter)
	assert_eq(offers.size(), 1)
	assert_eq(offers[0].request.action_code, "SIEGE_ASSAULT")
	assert_eq(offers[0].error, Msg.ok())
	SiegeLetters.route(siege.repo, siege.state, [_event("breached")])
	assert_eq(_lines(_letters()[-1]), ["letter.siege.breached", "letter.siege.strength", "letter.siege.ways",
		"siege.walls.breached", "letter.siege.odds", "letter.siege.awaits_order"])


func test_a_hosts_change_of_mode_is_no_letter_of_ours() -> void:
	var before := _letters().size()
	SiegeLetters.route(siege.repo, siege.state, [{"type": "host_mode", "host": "main", "mode": HostMind.MODE_WITHDRAW, "why": "", "day": 1}])
	assert_eq(_letters().size(), before)


func test_it_says_how_many_days_the_ladders_want() -> void:
	var id := Siege.of_town(siege.state, siege.town)
	var need := TownMilitia.works_rule(siege.repo, siege.state, siege.town).ladder_man_days
	var rec := Siege.edit_of(siege.state, id)
	rec.alloc = {"ladders": 100}
	rec.set_ladders(need - 250)
	SiegeLetters.route(siege.repo, siege.state, [_event("begin")])
	var told: Array = _letters()[-1].facts.map(func(f: Missive.Fact) -> Variant: return f.told())
	assert_true(told.any(func(line: Variant) -> bool:
		return Msg.key_of(line) == "letter.siege.ladders_days" and line["params"]["days"] == 3), str(told))


func test_each_end_has_its_own_words() -> void:
	siege.state.sieges.clear()
	for case: Array in [
			[_event("taken", {"days": 12, "sack": 0}), "siege_taken", ["letter.siege.taken"]],
			[_event("taken", {"days": 12, "sack": 40}), "siege_taken", ["letter.siege.taken", "letter.siege.sacked"]],
			[_event("taken", {"days": 12, "sack": 0, "yielded": 1}), "siege_taken", ["letter.siege.yielded"]],
			[_event("lifted", {"why": "recalled"}), "siege_lifted", ["letter.siege.lifted_recalled"]],
			[_event("lifted", {"why": "lost"}), "siege_lifted", ["letter.siege.lifted_over"]],
			[_event("lifted", {"why": "no unit left"}), "siege_lifted", ["letter.siege.lifted_no_one"]],
			[_event("liberated", {"why": "no unit left in the town"}), "siege_lost_again", ["letter.siege.lost_again"]]]:
		SiegeLetters.route(siege.repo, siege.state, [case[0]])
		var letter: Missive = _letters()[-1]
		assert_eq(letter.title["key"], "letter.title." + case[1])
		assert_eq(_lines(letter), case[2])


func test_it_rides_to_a_king_who_is_away() -> void:
	siege.state.king_state.x_m += 60000
	siege.repo.balance["courier_base_km_per_day"] = 20.0
	var before := _letters().size()
	SiegeLetters.route(siege.repo, siege.state, [_event("repulsed", {"ladders": true})])
	assert_eq(_letters().size(), before, "not yet with him")
	var rider: Courier = siege.state.couriers.back()
	assert_eq(CourierCard.carrying_words(siege.repo, siege.state, rider),
		Msg.make("courier.carrying", {"orders": [Msg.make("courier.order.siege_letter", {"town": siege.town})]}))
	var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(siege.state.to_dict())))
	assert_eq(saved.to_dict(), siege.state.to_dict(), "a save keeps the letter on the road")
	for _i: int in 8:
		if not siege.state.couriers.any(func(c: Courier) -> bool: return c.id == rider.id):
			break
		siege.day()
	var told := _letters().filter(func(m: Missive) -> bool: return "letter.siege.repulsed_ladders" in _lines(m))
	assert_eq(told.size(), 1)
	assert_gt(told[0].day, rider.issued, "dated the day it came; its first line says the day it was written")
