extends SessionTest
## What throws a shadow on the 3D map by its height on the screen (map3d_shadow_min_px): the things
## of a town, the farms, the flags and the woods.

const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
const ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
const OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

var _ctx: Map3DContext


func before_each() -> void:
	session.run(&"start_campaign", [42])
	_ctx = Map3DContext.new(session.kernel.data, WORLD)
	var port := SubViewport.new()
	port.size = Vector2i(1600, 900)
	add_child_autofree(port)
	_ctx.cam.viewport = port
	_ctx.cam.camera = Camera3D.new()
	port.add_child(_ctx.cam.camera)


func _box(at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.position = at
	add_child_autofree(node)
	return node


## A thing so high that it is just map3d_shadow_min_px at `away` metres.
func _tall_at(away: float) -> float:
	return away * _ctx.cam.px_per_dist() * session.kernel.data.bal("map3d_shadow_min_px")


func test_a_thing_casts_while_it_is_high_enough_on_the_screen() -> void:
	var casters := Map3DShadowCasters.new()
	var low := _box(Vector3.ZERO)
	var high := _box(Vector3.ZERO)
	casters.add(low, AABB(), _tall_at(1000.0))
	casters.add(high, AABB(), _tall_at(5000.0))
	_ctx.cam.camera.position = Vector3(0.0, 900.0, 0.0)
	casters.step(_ctx.cam)
	assert_eq([low.cast_shadow, high.cast_shadow], [ON, ON])
	_ctx.cam.camera.position = Vector3(0.0, 2000.0, 0.0)
	casters.step(_ctx.cam)
	assert_eq([low.cast_shadow, high.cast_shadow], [OFF, ON], "the low one's shadow is about a pixel")
	_ctx.cam.camera.position = Vector3(0.0, 900.0, 0.0)
	casters.step(_ctx.cam)
	assert_eq(low.cast_shadow, ON, "and back")


## The same thing on a view twice as high is twice as many pixels, so it casts from twice as far.
func test_the_limit_follows_the_views_size() -> void:
	var near := _ctx.cam.shadow_reach_m(10.0)
	(_ctx.cam.viewport as SubViewport).size = Vector2i(3200, 1800)
	assert_almost_eq(_ctx.cam.shadow_reach_m(10.0), near * 2.0, 0.01)


## A town far across has things at its near side: it is judged by that side.
func test_a_batch_is_judged_by_its_nearest_side() -> void:
	var casters := Map3DShadowCasters.new()
	var node := _box(Vector3.ZERO)
	casters.add(node, AABB(Vector3(-2000, 0, -10), Vector3(4000, 10, 20)), _tall_at(500.0))
	_ctx.cam.camera.position = Vector3(2100.0, 0.0, 0.0)
	casters.step(_ctx.cam)
	assert_eq(node.cast_shadow, ON)


func test_a_market_stall_stops_casting_before_its_town_does() -> void:
	var houses := Map3DLayerHouses.new()
	add_child_autofree(houses)
	var code: String = session.kernel.data.burgs.keys()[0]
	var burg: Dictionary = session.kernel.data.burgs[code]
	var at := _ctx.to_world(Vector2(float(burg["x"]), float(burg["y"])))
	houses.houses_override = {code: ["stall_red", "church"].map(func(type: String) -> Dictionary:
		return {"at": at, "yaw_deg": 0.0, "type": type, "scale": 1.0, "height_scale": 1.0})}
	houses.bind(_ctx, _ctx.cam, _ctx.game)
	_ctx.cam.target = at
	_ctx.cam.distance = 100.0
	var ground := _ctx.height_at(at)
	_ctx.cam.camera.position = Vector3(at.x, ground + 100.0, at.y)
	_ctx.cam.camera_moved.emit()
	assert_eq(_cast_of(houses), {"stall_red": ON, "church": ON})
	_ctx.cam.distance = session.kernel.data.bal("map3d_house_shadow_view_m") - 1.0
	_ctx.cam.camera.position.y = ground + _ctx.cam.distance
	_ctx.cam.camera_moved.emit()
	assert_eq(_cast_of(houses), {"stall_red": OFF, "church": ON})


func _cast_of(houses: Map3DLayerHouses) -> Dictionary:
	var out: Dictionary = {}
	for node: Node in houses.get_children():
		if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).visible:
			out[node.get_meta("house_type")] = (node as MultiMeshInstance3D).cast_shadow
	return out
