extends GutTest
## The mixed fight's pure geometry (Map3DScrum; spec 2026-11-21-infantry-melee-scrum-design.md):
## one fighting area between two fronts, hashed targets inside it, a bounded
## separation pass and greedy nearest pairing. Hand-computed values.


func _row(y: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for x in [0.0, 2.0, 4.0]:
		out.append(Vector2(x, y))
	return out


func _unit(side: String, code: String, xs: Array, y: float) -> Dictionary:
	var pts: Array[Vector2] = []
	var keys: Array = []
	for i in xs.size():
		pts.append(Vector2(xs[i], y))
		keys.append("%s:%d" % [code, i])
	return {"side": side, "pts": pts, "keys": keys}


func test_a_units_span_is_its_stands_and_margin() -> void:
	var sp := Map3DScrum.spans({"A1": _unit("a", "A1", [0.0, 4.0], -2.0), "A2": _unit("a", "A2", [10.0, 14.0], -2.0)}, Vector2(1, 0), 1.0)
	assert_eq(sp["A1"], Vector2(-1, 5))
	assert_eq(sp["A2"], Vector2(9, 15), "apart: neither clipped")


func test_overlapping_lanes_of_a_side_are_clipped_at_their_midpoint() -> void:
	# (-1, 5) and (4, 10) overlap over 4..5: each stops at 4.5
	var sp := Map3DScrum.spans({"A1": _unit("a", "A1", [0.0, 4.0], -2.0), "A2": _unit("a", "A2", [5.0, 9.0], -2.0),
		"B1": _unit("b", "B1", [0.0, 9.0], 2.0)}, Vector2(1, 0), 1.0)
	assert_eq(sp["A1"], Vector2(-1, 4.5))
	assert_eq(sp["A2"], Vector2(4.5, 10))
	assert_eq(sp["B1"], Vector2(-1, 10), "the other side's lane is not clipped by them")


func test_two_against_one_fight_in_two_zones_that_never_overlap() -> void:
	var units := {"A1": _unit("a", "A1", [0.0, 4.0], -2.0), "A2": _unit("a", "A2", [5.0, 9.0], -2.0),
		"B1": _unit("b", "B1", [0.0, 3.0, 6.0, 9.0], 4.0)}
	var lanes := Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A1": true, "A2": true, "B1": true})
	assert_eq(lanes.size(), 2)
	assert_eq([lanes[0]["a"], lanes[0]["b"], lanes[1]["a"], lanes[1]["b"]], ["A1", "B1", "A2", "B1"])
	var z0: Dictionary = lanes[0]["zone"]
	var z1: Dictionary = lanes[1]["zone"]
	# overlaps (-1, 4.5) and (4.5, 10); across: midway between the means -2 and 4 = 1
	assert_almost_eq((z0["centre"] as Vector2).distance_to(Vector2(1.75, 1)), 0.0, 1e-5)
	assert_almost_eq(float(z0["half_len"]), 2.75, 1e-5)
	assert_almost_eq((z1["centre"] as Vector2).distance_to(Vector2(7.25, 1)), 0.0, 1e-5)
	assert_almost_eq(float(z0["half_depth"]), 1.0, 1e-5, "depth 2")
	# B1's four men dealt by the zones' lengths 5.5 / 5.5: two each, in order along the front
	assert_eq(lanes[0]["keys"], ["A1:0", "A1:1", "B1:0", "B1:1"])
	assert_eq(lanes[1]["keys"], ["A2:0", "A2:1", "B1:2", "B1:3"])
	assert_false(lanes[0]["loose"])


func test_a_crowded_zone_deepens_into_the_ground_between_the_lines_and_never_widens() -> void:
	# owner 2026-12-05: 不要擅自把战场扩大！混战战场就是双方对峙的中间那一块
	# spans (-1, 5): 6 long. 4 figures 3 apart need 4 x 3² = 36, so 6 deep; the lines stand 4 apart,
	# 0.5 clear before each leaves 3: the zone is 3 deep and still 6 long
	var units := {"A": _unit("a", "A", [0.0, 4.0], -2.0), "B": _unit("b", "B", [0.0, 4.0], 2.0)}
	var lanes := Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 3.0, {"A": true, "B": true}, 0.5)
	assert_almost_eq(float(lanes[0]["zone"]["half_len"]), 3.0, 1e-5, "never longer than the units' front")
	assert_almost_eq(float(lanes[0]["zone"]["half_depth"]), 1.5, 1e-5, "as deep as the ground between the lines allows")
	# with the lines 12 apart there is room for all 6
	units = {"A": _unit("a", "A", [0.0, 4.0], -6.0), "B": _unit("b", "B", [0.0, 4.0], 6.0)}
	lanes = Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 3.0, {"A": true, "B": true}, 0.5)
	assert_almost_eq(float(lanes[0]["zone"]["half_depth"]), 3.0, 1e-5, "no deeper than its figures need")
	# never shallower than `depth`, however near the lines
	units = {"A": _unit("a", "A", [0.0, 4.0], -0.5), "B": _unit("b", "B", [0.0, 4.0], 0.5)}
	lanes = Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 3.0, {"A": true, "B": true}, 0.5)
	assert_almost_eq(float(lanes[0]["zone"]["half_depth"]), 1.0, 1e-5)
	# a neighbouring pairing at 8..12 keeps its own front (7, 13): nothing is pushed along
	units = {"A": _unit("a", "A", [0.0, 4.0], -2.0), "B": _unit("b", "B", [0.0, 4.0], 2.0),
		"C": _unit("a", "C", [8.0, 12.0], -2.0), "D": _unit("b", "D", [8.0, 12.0], 2.0)}
	lanes = Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 3.0, {"A": true, "B": true, "C": true, "D": true}, 0.5)
	assert_almost_eq((lanes[0]["zone"]["centre"] as Vector2).x, 2.0, 1e-5)
	assert_almost_eq((lanes[1]["zone"]["centre"] as Vector2).x, 10.0, 1e-5)
	assert_almost_eq(float(lanes[1]["zone"]["half_len"]), 3.0, 1e-5)


func test_two_units_half_facing_each_other_fight_on_the_narrower_units_front() -> void:
	# A's lane (-1, 5) and B's (4, 14) overlap over 4..5, a sliver; the narrower front is A's 6:
	# 2.5 more each side of 4.5 gives 2..7, inside the two lanes (-1..14)
	var units := {"A": _unit("a", "A", [0.0, 4.0], -2.0), "B": _unit("b", "B", [5.0, 13.0], 2.0)}
	var lanes := Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A": true, "B": true})
	assert_almost_eq((lanes[0]["zone"]["centre"] as Vector2).x, 4.5, 1e-5)
	assert_almost_eq(float(lanes[0]["zone"]["half_len"]), 3.0, 1e-5)
	# the narrower front is B's now: B at 5..7 (lane 4..8, 4 wide), so 1.5 more each side of 4.5: 3..6
	units["B"] = _unit("b", "B", [5.0, 7.0], 2.0)
	lanes = Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A": true, "B": true})
	assert_almost_eq(float(lanes[0]["zone"]["half_len"]), 2.0, 1e-5, "B's 4")
	assert_almost_eq((lanes[0]["zone"]["centre"] as Vector2).x, 4.5, 1e-5)
	# a neighbour's zone is never grown into: A1 (-1, 4.5) and A2 (4.5, 10) against B (3, 6) share
	# 3..4.5 and 4.5..6; each would widen to B's 3 but stops at the other, and at its own outer room
	units = {"A1": _unit("a", "A1", [0.0, 4.0], -2.0), "A2": _unit("a", "A2", [5.0, 9.0], -2.0), "B": _unit("b", "B", [4.0, 5.0], 2.0)}
	lanes = Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A1": true, "A2": true, "B": true})
	var z0: Dictionary = lanes[0]["zone"]
	var z1: Dictionary = lanes[1]["zone"]
	assert_almost_eq((z0["centre"] as Vector2).x + float(z0["half_len"]), 4.5, 1e-5, "stops at its neighbour")
	assert_almost_eq((z0["centre"] as Vector2).x - float(z0["half_len"]), 2.25, 1e-5, "3 - 0.75")
	assert_almost_eq((z1["centre"] as Vector2).x - float(z1["half_len"]), 4.5, 1e-5)
	assert_almost_eq((z1["centre"] as Vector2).x + float(z1["half_len"]), 6.75, 1e-5)


func test_the_battlefield_is_the_ground_between_the_stand_off_lines() -> void:
	# the units have stepped up to y -1 / +1, but their LINES stand at -9 (two ranks, -9 and -11) and
	# +5: the zone is centred in the open ground between the nearer ranks, (-9 + 5) / 2 = -2, and may
	# use 14 - 2 x 0.5 = 13 of depth; 4 figures 3 apart over 6 need 6
	var a := _unit("a", "A", [0.0, 4.0], -1.0)
	a["line"] = [Vector2(0, -9), Vector2(4, -9), Vector2(0, -11), Vector2(4, -11)]
	var b := _unit("b", "B", [0.0, 4.0], 1.0)
	b["line"] = [Vector2(0, 5), Vector2(4, 5)]
	var lanes := Map3DScrum.lanes({"A": a, "B": b}, Vector2(1, 0), 1.0, 2.0, 3.0, {"A": true, "B": true}, 0.5)
	var z: Dictionary = lanes[0]["zone"]
	assert_almost_eq((z["centre"] as Vector2).distance_to(Vector2(2, -2)), 0.0, 1e-5)
	assert_almost_eq(float(z["half_depth"]), 3.0, 1e-5)
	# side b below side a: the same ground
	lanes = Map3DScrum.lanes({"A": b.merged({"side": "a"}, true), "B": a.merged({"side": "b"}, true)}, Vector2(1, 0), 1.0, 2.0, 3.0,
		{"A": true, "B": true}, 0.5)
	assert_almost_eq(((lanes[0]["zone"]["centre"]) as Vector2).distance_to(Vector2(2, -2)), 0.0, 1e-5)


func test_a_unit_facing_no_foe_turns_to_the_nearest() -> void:
	# A2's lane (29, 35) meets no foe; B1's (-1, 5) is nearest: the zone runs 5..29
	var units := {"A1": _unit("a", "A1", [0.0, 4.0], -2.0), "A2": _unit("a", "A2", [30.0, 34.0], -2.0),
		"B1": _unit("b", "B1", [0.0, 4.0], 2.0)}
	var lanes := Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A1": true, "A2": true, "B1": true})
	assert_eq(lanes.size(), 2)
	assert_true(lanes[1]["loose"])
	assert_eq([lanes[1]["a"], lanes[1]["b"]], ["A2", "B1"])
	assert_almost_eq((lanes[1]["zone"]["centre"] as Vector2).x, 17.0, 1e-5)
	assert_almost_eq(float(lanes[1]["zone"]["half_len"]), 12.0, 1e-5)
	# B1's two men: lengths 6 and 24 of 30 cut at round(2 x 0.2) = 0, but every zone keeps a man
	assert_eq(lanes[0]["keys"], ["A1:0", "A1:1", "B1:0"])
	assert_eq(lanes[1]["keys"], ["A2:0", "A2:1", "B1:1"])
	# a near foe: the zone is at least its own width (6), from the foe's edge
	units["A2"] = _unit("a", "A2", [7.0, 11.0], -2.0)
	lanes = Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A1": true, "A2": true, "B1": true})
	assert_almost_eq(float(lanes[1]["zone"]["half_len"]), 3.0, 1e-5, "5..11")


func test_archers_own_no_lane() -> void:
	var units := {"A": _unit("a", "A", [0.0, 4.0], -2.0), "B": _unit("b", "B", [20.0, 24.0], 2.0),
		"C": _unit("b", "C", [0.0, 4.0], 2.0)}
	assert_eq(Map3DScrum.lanes({"A": units["A"], "C": units["C"]}, Vector2(1, 0), 1.0, 2.0, 0.0, {}), [], "archers against archers")
	var lanes := Map3DScrum.lanes(units, Vector2(1, 0), 1.0, 2.0, 0.0, {"A": false, "B": true, "C": false})
	assert_eq(lanes.size(), 1, "the striker B turns to A; the archers C never seek a fight")
	assert_eq([lanes[0]["a"], lanes[0]["b"]], ["A", "B"])


func test_deal_cuts_runs_by_share() -> void:
	assert_eq(Map3DScrum.deal(["k1", "k2", "k3", "k4", "k5", "k6"], [1.0, 2.0]), [["k1", "k2"], ["k3", "k4", "k5", "k6"]])
	assert_eq(Map3DScrum.deal(["k1"], []), [])
	assert_eq(Map3DScrum.deal(["k1", "k2", "k3"], [1.0, 100.0]), [["k1"], ["k2", "k3"]], "a short zone still gets a man")
	assert_eq(Map3DScrum.deal(["k1"], [1.0, 1.0]), [["k1"], []], "too few to share")


func _inside(p: Vector2, area: Dictionary) -> bool:
	var d: Vector2 = p - area["centre"]
	return absf(d.dot(area["along"])) <= float(area["half_len"]) + 1e-4 \
		and absf(d.dot(area["across"])) <= float(area["half_depth"]) + 1e-4


func test_targets_stay_inside() -> void:
	var area := Map3DScrum.zone(Vector2(2, 0), Vector2(1, 0), 2.0, 2.0)
	for i in 100:
		assert_true(_inside(Map3DScrum.target("A:%d" % i, area, Vector2.ZERO, 1.0, Vector2(2, 0), INF), area), "A:%d inside the area" % i)


func test_targets_are_stable() -> void:
	var area := Map3DScrum.zone(Vector2(2, 0), Vector2(1, 0), 2.0, 2.0)
	assert_eq(Map3DScrum.target("A:3", area, Vector2.ZERO, 1.0, Vector2(2, 0), INF), Map3DScrum.target("A:3", area, Vector2.ZERO, 1.0, Vector2(2, 0), INF))
	assert_ne(Map3DScrum.target("A:3", area, Vector2.ZERO, 1.0, Vector2(2, 0), INF), Map3DScrum.target("A:4", area, Vector2.ZERO, 1.0, Vector2(2, 0), INF), "neighbours spread")


func test_separate_pushes_overlaps_apart() -> void:
	var out := Map3DScrum.separate({"p": Vector2(0, 0), "q": Vector2(0.5, 0)}, 0.8, 0.2)
	assert_almost_eq((out["p"] as Vector2).distance_to(Vector2(-0.15, 0)), 0.0, 1e-5, "each half the overlap 0.3")
	assert_almost_eq((out["q"] as Vector2).distance_to(Vector2(0.65, 0)), 0.0, 1e-5)


func test_separate_moves_at_most_push() -> void:
	var pts := {"p": Vector2(0, 0), "q": Vector2(0.1, 0), "r": Vector2(0.05, 0.05), "far": Vector2(5, 5)}
	var out := Map3DScrum.separate(pts, 0.8, 0.2)
	for key: String in pts:
		assert_lte((out[key] as Vector2).distance_to(pts[key]), 0.2 + 1e-5, "%s moves at most push" % key)
	assert_eq(out["far"], pts["far"], "a figure with room stays")
	var same := Map3DScrum.separate({"p": Vector2(1, 1), "q": Vector2(1, 1)}, 0.8, 0.2)
	assert_almost_eq((same["p"] as Vector2).distance_to(same["q"]), 0.4, 1e-5, "two on one spot part along a fixed line")


func test_pairs_nearest_is_greedy_and_stable() -> void:
	var a := [{"key": "A:0", "xz": Vector2(0, 0)}, {"key": "A:1", "xz": Vector2(3, 0)}, {"key": "A:2", "xz": Vector2(10, 0)}]
	var b := [{"key": "B:0", "xz": Vector2(2, 0)}, {"key": "B:1", "xz": Vector2(0, 1.5)}]
	# distances: A:1-B:0 1, A:0-B:1 1.5, A:0-B:0 2, … A:2 is 8 from B:0, past the reach
	var pairs := Map3DScrum.pairs_nearest(a, b, 5.0)
	assert_eq(pairs, [{"a": "A:1", "b": "B:0"}, {"a": "A:0", "b": "B:1"}], "nearest first, each once, none past reach")
	var tie := Map3DScrum.pairs_nearest([{"key": "A:1", "xz": Vector2(1, 0)}, {"key": "A:0", "xz": Vector2(-1, 0)}],
		[{"key": "B:0", "xz": Vector2(0, 0)}], 5.0)
	assert_eq(tie, [{"a": "A:0", "b": "B:0"}], "a tie goes to the smaller key")


func test_inside_holds_a_point_in_the_area() -> void:
	var area := Map3DScrum.zone(Vector2(2, 0), Vector2(1, 0), 2.0, 2.0)
	assert_almost_eq(Map3DScrum.inside(Vector2(7, 5), area).distance_to(Vector2(4, 2)), 0.0, 1e-5, "clamped to the corner")
	assert_eq(Map3DScrum.inside(Vector2(1, 1), area), Vector2(1, 1), "a point inside stays")


func test_targets_lean_to_their_side() -> void:
	# critic 2026-11-22: points anywhere in the area put foes under the other side's standard and crossed
	# every walk; a side's point lies in its own half and past the centre line by at most `cross` of the other
	var area := Map3DScrum.zone(Vector2(2, 0), Vector2(1, 0), 2.0, 2.0)
	for i in 100:
		var a := Map3DScrum.target("A:%d" % i, area, Vector2(2, -2), 0.5, Vector2(2, -2), INF)
		var b := Map3DScrum.target("B:%d" % i, area, Vector2(2, 2), 0.5, Vector2(2, 2), INF)
		assert_true(_inside(a, area) and _inside(b, area))
		assert_lte(a.y, 1.0 + 1e-4, "A:%d: its half, at most half of B's" % i)
		assert_gte(b.y, -1.0 - 1e-4, "B:%d" % i)
	assert_eq(Map3DScrum.target("A:3", area, Vector2(2, -2), 0.5, Vector2(2, -2), INF), Map3DScrum.target("A:3", area, Vector2(2, -2), 0.5, Vector2(2, -2), INF))


func test_targets_stay_near_their_stand_along_the_front() -> void:
	var wide: Array[Vector2] = [Vector2(0, -2), Vector2(40, -2)]
	var far: Array[Vector2] = [Vector2(0, 2), Vector2(40, 2)]
	var area := Map3DScrum.zone(Vector2(20, 0), Vector2(1, 0), 20.0, 2.0)
	for i in 100:
		var p := Map3DScrum.target("A:%d" % i, area, Vector2(20, -2), 1.0, Vector2(2, -2), 3.0)
		assert_lte(absf(p.x - 2.0), 3.0 + 1e-4, "A:%d within the spread of its stand along the front" % i)
		assert_true(_inside(p, area))


## Map3DScrum.separate as first written: every two points compared.
func _separate_reference(points: Dictionary, space: float, push_max: float, partner := {}) -> Dictionary:
	var keys := points.keys()
	keys.sort()
	var move: Dictionary = {}
	for key: String in keys:
		move[key] = Vector2.ZERO
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			if partner.get(keys[i], "") == keys[j]:
				continue
			var d: Vector2 = points[keys[j]] - points[keys[i]]
			var gap := d.length()
			if gap >= space:
				continue
			var dir := d / gap if gap > 0.0 else Vector2.RIGHT
			var half := (space - gap) / 2.0
			move[keys[i]] -= dir * half
			move[keys[j]] += dir * half
	var out: Dictionary = {}
	for key: String in keys:
		out[key] = (points[key] as Vector2) + (move[key] as Vector2).limit_length(push_max)
	return out


## `count` points hashed over a `wide` x `deep` field (Map3DMarchLag.unit: the same every run),
## every seventh on the spot of the one before it, every fifth the partner of the next.
func _crowd(count: int, wide: float, deep: float) -> Dictionary:
	var points: Dictionary = {}
	var partner: Dictionary = {}
	for i: int in count:
		var key := "u%d:%d" % [i % 9, i]
		points[key] = Vector2(Map3DMarchLag.unit(key + "|x") * wide - 400.0, Map3DMarchLag.unit(key + "|y") * deep + 1000.0)
		if i % 7 == 6:
			points[key] = points["u%d:%d" % [(i - 1) % 9, i - 1]]
		if i % 5 == 4:
			partner[key] = "u%d:%d" % [(i - 1) % 9, i - 1]
			partner["u%d:%d" % [(i - 1) % 9, i - 1]] = key
	return {"points": points, "partner": partner}


## One pass a frame over every figure of a battle: only neighbours are compared (a grid of
## cells a little over `space`), and the answer is the all-pairs one to the last bit.
func test_separate_by_cells_answers_as_every_pair_does() -> void:
	for layout: Array in [[60, 40.0, 12.0, 2.0, 0.5], [240, 300.0, 6.0, 2.0, 0.4], [240, 30.0, 30.0, 3.0, 10.0],
			[5, 1.0, 1.0, 2.0, 0.3], [120, 5000.0, 5000.0, 2.0, 0.5], [90, 60.0, 4.0, 0.0, 0.5]]:
		var crowd := _crowd(int(layout[0]), float(layout[1]), float(layout[2]))
		for partner: Dictionary in [{}, crowd.partner]:
			var got := Map3DScrum.separate(crowd.points, float(layout[3]), float(layout[4]), partner)
			var want := _separate_reference(crowd.points, float(layout[3]), float(layout[4]), partner)
			assert_eq(got.keys(), want.keys(), "the same keys in the same order, %s" % [layout])
			assert_true(got == want, "the same points to the last bit, %s (partners %d)" % [layout, partner.size()])
	var again := _crowd(240, 300.0, 6.0)
	var moved := 0
	var after := Map3DScrum.separate(again.points, 2.0, 0.4, again.partner)
	for key: String in again.points:
		moved += 1 if after[key] != again.points[key] else 0
	assert_gt(moved, 60, "the fixture crowds: points are pushed")


func test_separate_of_a_large_battle_costs_a_fraction_of_every_pair() -> void:
	var crowd := _crowd(400, 500.0, 8.0)
	var t0 := Time.get_ticks_usec()
	for i: int in 5:
		_separate_reference(crowd.points, 2.0, 0.4, crowd.partner)
	var every := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	for i: int in 5:
		Map3DScrum.separate(crowd.points, 2.0, 0.4, crowd.partner)
	var now := Time.get_ticks_usec() - t0
	assert_lt(now * 3, every, "5 passes over 400 figures %d us, every pair %d us" % [now, every])
