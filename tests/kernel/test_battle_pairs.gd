extends GutTest
## Who fights whom in a day and what it costs (BattlePairs).
const SuiteData := preload("res://tests/suite_data.gd")

const EVEN_ROLL := 500   # the dice pull neither way


func _codes(raw: Array) -> Array[String]:
	var out: Array[String] = []
	out.assign(raw)
	return out


## A battle whose fronts are given by file -1, 0, 1 ("" an empty cell), the second lines likewise.
func _battle(att: Array, def: Array, att_second: Array = ["", "", ""], def_second: Array = ["", "", ""]) -> Battle:
	var battle := Battle.from_dict({"att": [], "def": [], "cells": {}})
	for row: Array in [["att", BattleCells.FRONT, att], ["def", BattleCells.FRONT, def],
			["att", BattleCells.SECOND, att_second], ["def", BattleCells.SECOND, def_second]]:
		for i: int in 3:
			var code := String(row[2][i])
			if code != "":
				battle.side(row[0]).units.append(code)
				battle.ground.cells[code] = {"line": row[1], "file": i - 1}
	return battle


func _plan(battle: Battle, attacking: Array, shooting: Array = [], flanking := {}, unready: Array = [],
		held: Array = []) -> Array[LinePair]:
	var ready: Array = battle.att.units + battle.def.units
	ready = ready.filter(func(code: String) -> bool: return not code in unready)
	return BattlePairs.plan(battle, _codes(ready), _codes(attacking), _codes(shooting), flanking, _codes(held))


func _pair(more := {}) -> LinePair:
	var pair := {"kind": "line", "file": 0, "att": "a", "def": "d", "att_flank": _codes([]), "def_flank": _codes([]),
		"att_shots": _codes([]), "def_shots": _codes([])}
	pair.merge(more, true)
	return LinePair.from_dict(pair)


func test_each_front_unit_fights_the_one_opposite() -> void:
	var pairs := _plan(_battle(["a1", "a2", "a3"], ["d1", "d2", "d3"]), ["a1", "a2", "a3"])
	assert_eq(pairs.map(func(p: LinePair) -> Array: return [p.file, p.att, p.def]),
		[[-1, "a1", "d1"], [0, "a2", "d2"], [1, "a3", "d3"]])
	for pair: LinePair in pairs:
		assert_eq(pair.att_flank + pair.def_flank + pair.att_shots + pair.def_shots, [])


func test_an_unopposed_unit_joins_the_nearest_pair() -> void:
	var pairs := _plan(_battle(["a1", "a2", "a3"], ["", "d2", ""]), ["a1", "a2", "a3"])
	assert_eq(pairs.size(), 1)
	assert_eq(pairs[0].att_flank, _codes(["a1", "a3"]))
	pairs = _plan(_battle(["a1", "a2", "a3"], ["d1", "", "d3"]), ["a1", "a2", "a3"])
	assert_eq(pairs.map(func(p: LinePair) -> Array: return p.att_flank), [_codes(["a2"]), _codes([])], "of two as near, the lower file")


func test_two_lone_units_never_miss_each_other() -> void:
	var pairs := _plan(_battle(["a1", "", ""], ["", "", "d3"]), ["a1"])
	assert_eq(pairs.map(func(p: LinePair) -> Array: return [p.att, p.def]), [["a1", "d3"]])


func test_nobody_attacking_makes_no_pair() -> void:
	assert_true(_plan(_battle(["a1", "a2", ""], ["d1", "d2", ""]), []).is_empty())
	var pairs := _plan(_battle(["a1", "a2", ""], ["d1", "d2", ""]), ["d2"])
	assert_eq(pairs.map(func(p: LinePair) -> int: return p.file), [0], "only where somebody attacks")


func test_a_unit_held_in_reserve_fights_only_a_foe_before_it() -> void:
	var pairs := _plan(_battle(["a1", "a2", "a3"], ["", "d2", ""]), ["a2"], [], {}, [], ["a1", "a3"])
	assert_eq([pairs.size(), pairs[0].att, pairs[0].att_flank], [1, "a2", _codes([])], "it strikes no flank")
	pairs = _plan(_battle(["a1", "", "a3"], ["", "d2", ""]), ["a3"], [], {}, [], ["a1"])
	assert_eq([pairs.size(), pairs[0].att], [1, "a3"], "the one committed goes, though the other is as near")
	assert_eq(pairs[0].att_flank, _codes([]))
	pairs = _plan(_battle(["a1", "", ""], ["", "", "d3"]), ["d3"], [], {}, [], ["a1"])
	assert_eq([pairs.size(), pairs[0].att], [1, "a1"], "with nobody else it stands up to him who comes")


func test_a_unit_not_ready_is_in_no_pair() -> void:
	var battle := _battle(["a1", "a2", ""], ["d1", "d2", ""], ["", "bow", ""])
	var pairs := _plan(battle, ["a1", "a2", "bow"], ["bow"], {}, ["a1", "bow"])
	assert_eq(pairs.size(), 1)
	assert_eq([pairs[0].att, pairs[0].def, pairs[0].def_flank, pairs[0].att_shots], ["a2", "d2", _codes(["d1"]), _codes([])])


func test_a_flank_task_needs_an_open_side() -> void:
	var battle := _battle(["a1", "a2", "a3"], ["d1", "d2", "d3"], ["", "h", ""])
	var pairs := _plan(battle, ["a1", "a2", "a3", "h"], [], {"h": "d2"})
	assert_true(pairs.all(func(p: LinePair) -> bool: return p.att_flank.is_empty()), "the middle of a full line is covered")
	pairs = _plan(battle, ["a1", "a2", "a3", "h"], [], {"h": "d3"})
	assert_eq(pairs[2].att_flank, _codes(["h"]))


func test_a_flank_task_waits_while_a_foe_stands_opposite() -> void:
	var battle := _battle(["a1", "a2", ""], ["d1", "d2", ""])
	var pairs := _plan(battle, ["a1", "a2"], [], {"a2": "d1"})
	assert_eq(pairs.map(func(p: LinePair) -> String: return p.att), ["a1", "a2"])
	assert_eq(pairs[0].att_flank, _codes([]))


func test_a_shooter_supports_the_pair_before_it() -> void:
	var battle := _battle(["a1", "a2", "a3"], ["d1", "d2", "d3"], ["", "", "bow"], ["gun", "", ""])
	var pairs := _plan(battle, ["a1", "a2", "a3", "bow"], ["bow", "gun"])
	assert_eq(pairs[2].att_shots, _codes(["bow"]))
	assert_eq(pairs[0].def_shots, _codes(["gun"]))
	battle = _battle(["", "a2", ""], ["", "d2", ""], ["", "", "bow"])
	assert_eq(_plan(battle, ["a2"], ["bow"])[0].att_shots, _codes(["bow"]), "else the nearest")


func test_a_shooter_in_front_fights_its_own_pair_once() -> void:
	var pairs := _plan(_battle(["", "bow", ""], ["", "d2", ""]), ["d2"], ["bow"])
	assert_eq([pairs[0].att, pairs[0].att_shots], ["bow", _codes([])])


func test_even_pair() -> void:
	var out := BattlePairs.resolve(SuiteData.repo(), _pair(), {"a": 1000, "d": 1000}, EVEN_ROLL).outcome
	assert_eq([out.odds, out.eff, out.tier], [500, 500, "stalemate"])
	assert_eq(out.loss_permille, {"a": 50, "d": 50})
	assert_eq(out.morale, {"a": -15, "d": -15})
	assert_eq(out.wounded_share_permille, 600)


func test_the_dice_pull_the_odds() -> void:
	var repo := SuiteData.repo()
	assert_eq(BattlePairs.resolve(repo, _pair(), {"a": 1000, "d": 1000}, 0).outcome.eff, 350)
	var won := BattlePairs.resolve(repo, _pair(), {"a": 9000, "d": 1000}, EVEN_ROLL).outcome
	assert_eq([won.tier, won.loss_permille, won.morale], ["defender_routed", {"a": 30, "d": 150}, {"a": 5, "d": -20}])


func test_a_flanked_unit_fights_at_800() -> void:
	var repo := SuiteData.repo()
	var out := BattlePairs.resolve(repo, _pair({"att_flank": _codes(["b"])}), {"a": 1000, "b": 1000, "d": 1000}, EVEN_ROLL).outcome
	assert_eq([out.att_power, out.def_power], [2000, 800])
	assert_eq(out.loss_permille.keys(), ["a", "b", "d"], "the flanker pays too")
	out = BattlePairs.resolve(repo, _pair({"def_flank": _codes(["b"])}), {"a": 1000, "b": 1000, "d": 1000}, EVEN_ROLL).outcome
	assert_eq([out.att_power, out.def_power], [800, 2000])
	out = BattlePairs.resolve(repo, _pair({"kind": "storm", "att_flank": _codes(["b"])}), {"a": 1000, "b": 1000, "d": 1000}, EVEN_ROLL).outcome
	assert_eq([out.att_power, out.def_power], [2000, 1000], "only a line has a flank")


func test_those_who_strike_one_foe_stand_in_one_fight() -> void:
	var strikes: Array[Dictionary] = [{"by": "bow", "on": "d1"}, {"by": "a1", "on": "d1"}, {"by": "a2", "on": "d1"}, {"by": "a3", "on": "d2"}]
	var pairs := BattlePairs.struck("storm", "def", strikes, _codes(["bow"]))
	assert_eq(pairs.map(func(p: LinePair) -> Array: return [p.kind, p.att, p.def, p.att_flank, p.att_shots]),
		[["storm", "a1", "d1", _codes(["a2"]), _codes(["bow"])], ["storm", "a3", "d2", _codes([]), _codes([])]],
		"the nearest who is no shooter is the main foe")
	strikes = [{"by": "bow", "on": "a1"}]
	assert_eq(BattlePairs.struck("pursuit", "att", strikes, _codes(["bow"]))[0].def, "bow", "a shooter alone is the main foe")


func test_shots_count_half_and_cost_the_shooter_nothing() -> void:
	var out := BattlePairs.resolve(SuiteData.repo(), _pair({"att_shots": _codes(["bow"])}), {"a": 1000, "bow": 1000, "d": 1000}, EVEN_ROLL).outcome
	assert_eq([out.att_power, out.def_power], [1500, 1000])
	assert_false(out.loss_permille.has("bow"))
	assert_false(out.morale.has("bow"))


func test_verdict_weighs_by_men() -> void:
	var resolved: Array[LinePair] = [
		_pair({"eff": 200, "odds": 300}), _pair({"att": "b", "def": "e", "eff": 800, "odds": 700})]
	var day := BattlePairs.verdict(SuiteData.repo(), resolved, {"a": 400, "d": 600, "b": 1000, "e": 2000})
	assert_eq(day, {"eff": 650, "odds": 600, "tier": "defender_checked"})
