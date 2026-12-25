extends GutTest
## Map3DUnitGround: the ground a drawn piece stands on is cleared of trees and shaded at its feet.

const SourceCode := preload("res://tests/source_code.gd")
const SuiteData := preload("res://tests/suite_data.gd")


@warning_ignore("missing_tool")
class FakeUnits extends Map3DLayerUnits:
	var pos: Dictionary = {}
	var pieces: Dictionary = {}

	func shown_positions() -> Dictionary:
		return pos

	func built_piece(code: String) -> Map3DPiece:
		return pieces.get(code)


func _piece(at: Vector2, figures := 2, k := 10.0) -> Map3DPiece:
	var piece := Map3DFormation.of_regiment(SuiteData.repo(), Unit.from_row({"regiment_code": "r", "type": "infantry"}),
		figures, 1.0)
	add_child_autofree(piece.build.node)
	piece.build.node.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * k), Vector3(at.x, 0, at.y))
	return piece


func test_every_figure_gets_one_shade_that_shows_round_him() -> void:
	var piece := _piece(Vector2.ZERO)
	Map3DUnitGround.shade(SuiteData.repo(), piece)
	Map3DUnitGround.shade(SuiteData.repo(), piece)
	for fig: Node3D in piece.build.figs:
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
	units.pieces = {"near": _piece(Vector2(100, 0), 1), "far": _piece(Vector2(9000, 0), 1)}
	var ground := Map3DUnitGround.new()
	var got := ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 5000.0, 0.1)
	assert_eq(got.size(), 1, "none past the farthest crown drawn")
	assert_almost_eq(got[0].at.x, 100.0, 0.01)
	assert_gt(got[0].pad, 0.0)
	assert_eq(ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 50000.0, 0.1).size(), 2)
	var camera := Camera3D.new()
	add_child_autofree(camera)
	camera.far = 50000.0
	camera.look_at_from_position(Vector3(5000, 10, 0), Vector3(9000, 0, 0))
	var seen := ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 50000.0, 0.1, camera.get_frustum())
	assert_eq(seen.map(func(b: Map3DUnitGround.Box) -> float: return roundf(b.at.x)), [9000.0], "none behind the camera")
	units.shown = false
	assert_eq(ground.boxes(units, SuiteData.repo(), Vector2.ZERO, 50000.0, 0.1), [] as Array[Map3DUnitGround.Box], "hidden pieces clear nothing")


func test_the_shader_holds_as_many_boxes_as_are_handed_over() -> void:
	var code := SourceCode.of("res://scripts/map3d/tree_card.gdshaderinc")
	assert_string_contains(code, "CLEAR_MAX = %d;" % Map3DUnitGround.MAX_BOXES)


## The trees read where every commander stands this frame: their layer steps after the Units
## layer (later in the world scene) and every rider in it, or on a frame a battle block's root
## moves the crown under its commander shows for one frame.
func test_the_woods_clear_after_every_piece_and_commander_has_stepped() -> void:
	var world := (load("res://scenes/map3d/map3d_world.tscn") as PackedScene).instantiate()
	var trees := world.get_node("Trees") as Map3DLayerTrees
	var units := world.get_node("Units") as Node
	assert_lt(trees.get_index(), units.get_index(), "the world scene still puts the trees first")
	var rider := Map3DCommanderRider.new()
	assert_gt(trees.process_priority, units.process_priority, "after the Units layer")
	assert_gt(trees.process_priority, rider.process_priority, "after each commander")
	for n: Node in units.find_children("*", "", true, false):
		assert_gt(trees.process_priority, n.process_priority, "after %s" % n.name)
	rider.free()
	world.free()


## A piece rebuilt (it formed a line, or crossed a strength tier) seats its new commander only on
## the next frame: on that frame his ground is the one his old rider stood on, so no crown blinks.
func test_a_commander_not_yet_seated_keeps_the_ground_his_old_rider_stood_on() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var rider := Map3DCommanderRider.new()
	root.add_child(rider)
	rider.global_position = Vector3(40, 0, 70)
	assert_eq(rider.clear_at(), [Vector2(40, 70)] as Array[Vector2], "seen: where he stands")
	rider.visible = false
	assert_eq(rider.clear_at(), [] as Array[Vector2], "hidden, handed nothing: no ground")
	rider._from = Map3DCommanderRider.Stand.new(Vector2(-5, 12), 0.0)
	assert_eq(rider.clear_at(), [Vector2(-5, 12)] as Array[Vector2], "not yet seated: where the rider he replaces stood")
	root.visible = false
	assert_eq(rider.clear_at(), [] as Array[Vector2], "his piece hidden: no ground")
