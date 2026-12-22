extends GutTest
## Map3DTownWall and its layer: one wall a settlement along the bake's rows, from gate to gate,
## on the ground, whole and facing the right way.

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
const MODULE_M := 24.0
const SIDES := 24


## A round town of SIDES steps with gates at `gates`, each step's front to the field.
func __ring(gates: Array) -> Array:
	var rows := []
	var r := MODULE_M * 0.5 / tan(PI / SIDES)
	for i in SIDES:
		var a := TAU * i / SIDES
		rows.append({"type": "wall_gate" if gates.has(i) else "wall", "at": Vector2(cos(a), sin(a)) * r,
			"yaw_deg": rad_to_deg(PI / 2.0 - a), "scale": 1.0, "height_scale": 1.0})
	return rows


func __hill(p: Vector2) -> float: return 100.0 + p.x * 0.1


func test_the_wall_runs_from_gate_to_gate() -> void:
	assert_eq(Map3DTownWall.plan(__ring([0]), MODULE_M, __hill).size(), 1)
	var two := Map3DTownWall.plan(__ring([0, 12]), MODULE_M, __hill)
	assert_eq(two.size(), 2)
	for run in two:
		assert_false(run.closed)
		assert_almost_eq(run.length(), 11.0 * MODULE_M + 2.0 * Map3DTownWall.INTO_GATE_M, 4.0)
	assert_eq(Map3DTownWall.plan(__ring([4, 5]), MODULE_M, __hill).size(), 1, "nothing between two gates side by side")
	assert_eq(Map3DTownWall.plan([], MODULE_M, __hill).size(), 0, "an open village has no wall")


func test_the_wall_stops_at_the_water() -> void:
	var ring := __ring([0])
	ring.remove_at(12)
	ring.remove_at(12)
	var runs := Map3DTownWall.plan(ring, MODULE_M, __hill)
	assert_eq(runs.size(), 2, "no wall across the gap the bake left")
	var bank: Vector3 = runs[0].at[runs[0].at.size() - 1]
	assert_almost_eq(Vector2(bank.x, bank.z).distance_to(ring[11]["at"]), MODULE_M * 0.5, 0.1, "it ends with its last step")


func test_a_ring_without_a_gate_closes() -> void:
	var runs := Map3DTownWall.plan(__ring([]), MODULE_M, __hill)
	assert_eq(runs.size(), 1)
	assert_true(runs[0].closed)
	assert_almost_eq(runs[0].at[0], runs[0].at[runs[0].at.size() - 1], Vector3.ONE * 0.01)


func test_it_follows_the_ground_and_faces_the_field() -> void:
	for run in Map3DTownWall.plan(__ring([0, 9]), MODULE_M, __hill):
		for i in run.at.size():
			var p := run.at[i]
			assert_almost_eq(p.y, __hill(Vector2(p.x, p.z)), 0.3)
			assert_gt(run.out[i].dot(Vector2(p.x, p.z).normalized()), 0.9)


func test_every_triangle_is_drawn_from_the_side_its_normal_faces() -> void:
	var arrays := Map3DTownWall.arrays(Map3DTownWall.plan(__ring([0]), MODULE_M, __hill))
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	assert_lt(ids.size() / 3, 12000, "a whole ring stays light")
	var wrong := 0
	for i in range(0, ids.size(), 3):
		var front := (v[ids[i + 2]] - v[ids[i]]).cross(v[ids[i + 1]] - v[ids[i]])
		if front.dot(n[ids[i]]) <= 0.0:
			wrong += 1
	assert_eq(wrong, 0)


func test_the_layer_shows_a_settlements_wall_with_its_houses() -> void:
	var repo := SuiteData.repo()
	var ctx := Map3DContext.new(repo, WORLD)
	ctx.height_fn = __hill
	var layer := Map3DLayerWalls.new()
	layer.material = load("res://scenes/map3d/materials/town_wall.tres")
	add_child_autofree(layer)
	layer.bind(ctx, null)
	var houses := {"A": __ring([0]), "B": []}
	layer.show_burgs(["A", "B"], ["A"], houses)
	layer.finish()
	var wall := layer.node_of("A")
	assert_not_null(wall)
	assert_null(layer.node_of("B"), "no rows, no wall")
	assert_true(wall.visible)
	assert_eq(wall.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	layer.set_lod_shown(false)
	assert_false(wall.visible, "gone with the houses' zoom")
	layer.set_lod_shown(true)
	layer.show_burgs(["B"], [], houses)
	assert_false(wall.visible, "gone with its settlement")
	layer.show_burgs(["A"], [], houses)
	assert_same(layer.node_of("A"), wall, "made once")
	assert_eq(wall.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
