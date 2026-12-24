extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## A march stays its blue crayon arrow after Confirm: columns on one drawn
## path are one arrow — the lead with its head, the others feeders — else
## each its own; drafts and sealed marches never share an arrow.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


func _march(code: String, kind: String, end: Vector2, bends: Array) -> WarOrderArrows.March:
	return WarOrderArrows.March.new(code, kind, Vector2.ZERO, bends, end)


func test_columns_on_one_drawn_path_are_one_arrow_led_by_the_most_bends() -> void:
	var end := Vector2(300, 100)
	var path := [Vector2(100, 100), Vector2(200, 150)]
	var arrows := WarOrderArrows.group([
		_march("b", WarOrderArrows.DRAFT, end, [Vector2(200, 150)]),   # joined at the second bend
		_march("a", WarOrderArrows.DRAFT, end, path),                   # the whole path
		_march("c", WarOrderArrows.DRAFT, end, []),                     # straight to the end
	])
	assert_eq(arrows.size(), 1, "one arrow")
	assert_eq(arrows[0].lead().code, "a", "the most bends lead (the head is its)")
	assert_eq(arrows[0].codes(), ["a", "b", "c"], "the others feed it, fewer bends after")
	assert_eq(arrows[0].end(), end)


func test_another_path_or_another_end_or_kind_is_its_own_arrow() -> void:
	var end := Vector2(300, 100)
	var arrows := WarOrderArrows.group([
		_march("a", WarOrderArrows.DRAFT, end, [Vector2(100, 100), Vector2(200, 150)]),
		_march("b", WarOrderArrows.DRAFT, end, [Vector2(150, 40)]),            # a bend not on a's path
		_march("c", WarOrderArrows.DRAFT, Vector2(300, 101), []),              # another end
		_march("d", WarOrderArrows.SEALED, end, [Vector2(200, 150)]),          # sealed: never with a draft
	])
	var leads: Array = arrows.map(func(arrow: WarOrderArrows.Arrow) -> String: return arrow.lead().code)
	leads.sort()
	assert_eq(leads, ["a", "b", "c", "d"], "four arrows, each with its own head")


func test_units_side_by_side_at_the_end_are_one_arrow_to_their_middle() -> void:
	var marches: Array[WarOrderArrows.March] = []
	for at: Vector2 in [Vector2(300, 94), Vector2(300, 100), Vector2(300, 97), Vector2(320, 97)]:
		marches.append(_march("u%d" % at.y if at.x < 310.0 else "far", WarOrderArrows.DRAFT, at, []))
	var arrows := WarOrderArrows.group(marches, 4.0)
	arrows.sort_custom(func(a: WarOrderArrows.Arrow, b: WarOrderArrows.Arrow) -> bool: return a.members.size() > b.members.size())
	assert_eq(arrows.map(func(arrow: WarOrderArrows.Arrow) -> int: return arrow.members.size()), [3, 1])
	assert_almost_eq(arrows[0].end().distance_to(Vector2(300, 97)), 0.0, 0.01)


func test_a_tie_in_bends_leads_by_code_and_the_order_is_stable() -> void:
	var end := Vector2(50, 50)
	var marches: Array[WarOrderArrows.March] = [_march("z", WarOrderArrows.SEALED, end, []), _march("m", WarOrderArrows.SEALED, end, [])]
	assert_eq(WarOrderArrows.group(marches)[0].codes(), ["m", "z"])
	marches.reverse()
	assert_eq(WarOrderArrows.group(marches)[0].codes(), ["m", "z"], "the marches' order does not matter")


func test_the_lead_is_an_arrow_with_a_head_and_a_feeder_a_band() -> void:
	var ink := WarPlanInk.new(repo, 2.0)
	var lead := PackedVector2Array([Vector2(0, 0), Vector2(200, 0)])
	ink.add_march([lead], "blue", 0.0)
	var alone := ink.crayon.size()
	assert_eq(alone, 2, "a band and its barbed head")
	ink.add_march([PackedVector2Array(), PackedVector2Array([Vector2(0, 40), Vector2(150, 0)])], "blue_draft", 0.0)
	assert_eq(ink.crayon.size(), alone + 1, "a lead off the screen draws nothing; the feeder one band, no head")
	assert_eq(ink.crayon[alone].colour, "blue_draft")
	var cut := WarPlanInk.new(repo, 2.0)
	cut.add_march([PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])], "blue", 12.0)
	assert_true(cut.is_empty(), "a line shorter than the plinth's edge leaves no crayon")


func test_the_arrow_is_one_outline_overlaps_merged_apart_kept() -> void:
	var a := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	var b := PackedVector2Array([Vector2(5, 5), Vector2(15, 5), Vector2(15, 15), Vector2(5, 15)])
	var far := PackedVector2Array([Vector2(50, 50), Vector2(60, 50), Vector2(60, 60), Vector2(50, 60)])
	var u := WarOrderArrows.union([a, far, b], 0.0)
	assert_eq(u.size(), 2, "the two overlapping squares are one, the far one its own")
	var area := 0.0
	for poly: PackedVector2Array in u:
		for i in poly.size():
			area += poly[i].cross(poly[(i + 1) % poly.size()]) * 0.5
	assert_almost_eq(absf(area), 100.0 + 100.0 + 100.0 - 25.0, 0.01, "175 merged + 100 apart")
	var ink := WarPlanInk.new(repo, 2.0)
	ink.add_march([PackedVector2Array([Vector2(0, 0), Vector2(200, 0)]),
		PackedVector2Array([Vector2(60, 40), Vector2(120, 0)])], "blue", 0.0)
	assert_eq(ink.crayon.size(), 2, "a feeder joining the lead's band is the band's own outline")
	assert_eq(WarOrderArrows.union([a, PackedVector2Array([Vector2(10, 0), Vector2(20, 0), Vector2(20, 10), Vector2(10, 10)])]).size(),
		1, "squares touching at an edge close up at the half-px seam")
