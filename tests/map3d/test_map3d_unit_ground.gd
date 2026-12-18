extends GutTest
## Map3DUnitGround: the ground a drawn piece stands on is cleared of trees and shaded at its feet.

const SuiteData := preload("res://tests/suite_data.gd")


@warning_ignore("missing_tool")
class FakeUnits extends Map3DLayerUnits:
	var pos: Dictionary = {}
	var pieces: Dictionary = {}

	func shown_positions() -> Dictionary:
		return pos

	func built_piece(code: String) -> Dictionary:
		return pieces.get(code, {})


func _piece(at: Vector2, k := 10.0) -> Dictionary:
	var piece := Map3DFormation.of_regiment(SuiteData.repo(), {"regiment_code": "r", "type": "infantry"},
		{"figures": 2, "slots": [Vector2(-0.5, 0), Vector2(0.5, 0)]}, 1.0)
	add_child_autofree(piece["node"])
	(piece["node"] as Node3D).transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * k), Vector3(at.x, 0, at.y))
	return piece


func test_every_figure_gets_one_shade_that_shows_round_him() -> void:
	var piece := _piece(Vector2.ZERO)
	Map3DUnitGround.shade(SuiteData.repo(), piece)
	Map3DUnitGround.shade(SuiteData.repo(), piece)
	for fig: Node3D in piece["figs"]:
		var patches := fig.find_children("*", "Sprite3D", true, false)
		assert_eq(patches.size(), 1, "one shade a figure, however often the piece is dressed")
		var patch := patches[0] as Sprite3D
		assert_almost_eq(patch.pixel_size * patch.texture.get_width(), 1.0, 0.0001, "a metre wide before it is scaled")
		assert_gt(patch.scale.x, Map3DUnits.stand_extent(fig).x * 2.0, "it shows round the body")


func test_a_box_grows_at_once_and_shrinks_slowly() -> void:
	var was := Rect2(0, 0, 10, 10)
	assert_eq(Map3DUnitGround.eased(was, Rect2(-5, 0, 20, 10), 1.0), Rect2(-5, 0, 20, 10))
	assert_eq(Map3DUnitGround.eased(was, Rect2(4, 4, 2, 2), 1.0), Rect2(1, 1, 8, 8))


func test_the_span_lies_along_its_frame() -> void:
	var box := Map3DUnitGround.span([Vector2(0, 0), Vector2(10, 10)], PI / 4)
	assert_almost_eq(box.size.x, sqrt(200.0), 0.001)
	assert_almost_eq(box.size.y, 0.0, 0.001)


func test_the_boxes_follow_the_drawn_pieces() -> void:
	var units := FakeUnits.new()
	autofree(units)
	units.shown = true
	units.pos = {"near": Vector2(100, 0), "far": Vector2(9000, 0)}
	units.pieces = {"near": _piece(Vector2(100, 0)), "far": _piece(Vector2(9000, 0))}
	var ground := Map3DUnitGround.new()
	var got := ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 5000.0, 0.1)
	assert_eq(got.size(), 1, "none past the farthest crown drawn")
	assert_almost_eq((got[0]["at"] as Vector2).x, 100.0, 0.01)
	assert_gt(float(got[0]["pad"]), 0.0)
	assert_eq(ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 50000.0, 0.1).size(), 2)
	var camera := Camera3D.new()
	add_child_autofree(camera)
	camera.far = 50000.0
	camera.look_at_from_position(Vector3(5000, 10, 0), Vector3(9000, 0, 0))
	var seen := ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 50000.0, 0.1, camera.get_frustum())
	assert_eq(seen.map(func(b: Dictionary) -> float: return roundf(b["at"].x)), [9000.0], "none behind the camera")
	units.shown = false
	assert_eq(ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 50000.0, 0.1), [], "hidden pieces clear nothing")


func test_the_shader_holds_as_many_boxes_as_are_handed_over() -> void:
	var code := FileAccess.get_file_as_string("res://scripts/map3d/tree_card.gdshaderinc")
	assert_string_contains(code, "CLEAR_MAX = %d;" % Map3DUnitGround.MAX_BOXES)
