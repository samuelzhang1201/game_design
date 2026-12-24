extends SessionTest
## Map3DLayerHouses: independent settlement/type batches, rebuilt only when the camera
## moves far enough.

const RunDir := preload("res://tests/run_dir.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
var _csv := RunDir.dir("map3d_layer_houses").path_join("test_map3d_layer_houses.csv")
## A distinctive, non-zero height so a refresh() that
## hardcoded or skipped the ctx.height_at() lookup could not pass by accident
## (0.0 or the fixture's own sea_y of 5.0 would both be too easy to fake).
const HEIGHT := 777.5
## Houses in each village of __villages_in_sight: more than a frame's work, within the tier's house_budget.
const HOUSES := 40

var _layer: Map3DLayerHouses
var _ctx: Map3DContext


func before_each() -> void:
	session.run(&"start_campaign", [42])
	var codes: Array = session.kernel.data.burgs.keys()
	codes.sort()
	var a := String(codes[0])
	var f := FileAccess.open(_csv, FileAccess.WRITE)
	f.store_line("burg_code,rank,x_m,z_m,yaw_deg,type,scale,height_scale")
	var b: Dictionary = session.kernel.data.burgs[a]
	var at := Map3DGeometry.pack_to_world(WORLD, Vector2(float(b["x"]), float(b["y"])))
	f.store_line("%s,0,%f,%f,0,chapel,1.0,1.0" % [a, at.x, at.y])
	# cottage_a's scale and height_scale are deliberately DIFFERENT (0.8 vs
	# 2.0) so a layer that scaled uniformly (ignoring the column, or reusing
	# `scale` for both axes) would fail test_height_scale_reaches_the_transform.
	f.store_line("%s,1,%f,%f,90,cottage_a,0.8,2.0" % [a, at.x + 20.0, at.y])
	f.close()
	_ctx = Map3DContext.new(session.kernel.data, WORLD)
	_ctx.height_fn = func(_xz: Vector2) -> float: return HEIGHT
	_layer = Map3DLayerHouses.new()
	_layer.houses_override = Map3DHouses.load_csv(_csv)
	add_child_autofree(_layer)
	_layer.bind(_ctx, _ctx.cam, _ctx.game)


func test_each_type_keeps_its_total_count() -> void:
	_layer.refresh(_home())
	var counts := _layer.counts()
	assert_eq(counts.get("chapel", 0), 1)
	assert_eq(counts.get("cottage_a", 0), 1)


func test_every_instance_sits_on_the_ground() -> void:
	_layer.refresh(_home())
	var clear: float = session.kernel.data.bal("map3d_house_seat_clear_m")
	# Under the headless dummy renderer GUT runs
	# under, MultiMeshInstance3D.get_instance_transform() never reflects what
	# set_instance_transform() wrote — not even for a
	# hand-built raw `buffer` assignment, so this is the renderer's storage
	# missing, not our code. transforms_of() records the Transform3D refresh()
	# ITSELF computed and handed to set_instance_transform, so this asserts on
	# what refresh() actually did — including its ctx.height_at() lookup — not
	# on a value the test supplies.
	var checked := 0
	for type: String in _layer.counts():
		for t: Transform3D in _layer.transforms_of(type):
			assert_almost_eq(t.origin.y, HEIGHT + clear, 0.001,
				"a house stands on the ground, never sunk into it")
			checked += 1
	assert_eq(checked, 2, "both chapel and cottage_a were checked")


func test_a_small_camera_move_does_not_rebuild() -> void:
	assert_true(_layer.refresh(_home()), "the first call builds")
	var step: float = session.kernel.data.bal("map3d_house_rebuild_move_m")
	assert_false(_layer.refresh(_home() + Vector2(step * 0.4, 0.0)),
		"cut once per camera pose, never per frame")
	assert_true(_layer.refresh(_home() + Vector2(step * 1.5, 0.0)),
		"a real move rebuilds")


func test_nothing_is_built_far_from_every_settlement() -> void:
	_layer.refresh(Vector2(500000.0, 500000.0))
	for type: String in _layer.counts():
		assert_eq(int(_layer.counts()[type]), 0, type + " has no instances out at sea")


func test_instances_carry_their_yaw_and_scale() -> void:
	_layer.refresh(_home())
	# The layer names its nodes after the raw _csv type, not its capitalize()
	# ("cottage_a".capitalize() is "Cottage A", an underscore turned into a
	# space), so the lookup here follows suit.
	var mmi := (_drawn_batches("cottage_a", true) + _drawn_batches("cottage_a", false))[0] as MultiMeshInstance3D
	assert_not_null(mmi)
	# Read the Transform3D refresh() itself
	# computed and handed to set_instance_transform (transforms_of()) rather
	# than reading it back from the MultiMesh, which the headless dummy
	# renderer never backs with real data (see
	# test_every_instance_sits_on_the_ground). A refresh() that
	# dropped the yaw or the scale fails this directly, since transforms_of()
	# is filled from inside refresh()'s own loop.
	var xforms := _layer.transforms_of("cottage_a")
	assert_eq(xforms.size(), 1)
	if xforms.size() > 0:
		var basis: Basis = (xforms[0] as Transform3D).basis
		assert_almost_eq(basis.get_euler().y, deg_to_rad(90.0), 0.01)


## height_scale is a SEPARATE
## vertical multiplier, not folded into `scale`. cottage_a's fixture row
## carries scale 0.8 and height_scale 2.0, so a correct transform stands
## 0.8 wide/deep and 1.6 tall — three distinct values that could not agree
## by accident if the layer ignored the column or scaled uniformly.
func test_height_scale_reaches_the_transform() -> void:
	_layer.refresh(_home())
	var xforms := _layer.transforms_of("cottage_a")
	assert_eq(xforms.size(), 1)
	if xforms.size() > 0:
		var s := (xforms[0] as Transform3D).basis.get_scale()
		assert_almost_eq(s.x, 0.8, 0.01, "horizontal scale is the row's own scale")
		assert_almost_eq(s.z, 0.8, 0.01, "horizontal scale is the row's own scale")
		assert_almost_eq(s.y, 0.8 * 2.0, 0.01, "vertical scale is scale * height_scale")


## On a slope a house stands with its door one step over the ground before it; the hill covers
## the foot of its back wall, and its mesh's own footing fills the downhill side.
func test_a_house_on_a_slope_has_its_door_at_the_street() -> void:
	var at := _home()
	_ctx.height_fn = func(xz: Vector2) -> float: return HEIGHT - 0.04 * (xz.y - at.y)
	_layer.refresh(at)
	var box: AABB = _layer._aabbs["chapel"]
	var door := Map3DHouses.door_xz(Map3DHouse.new("chapel", at), box)
	assert_gt(door.y, at.y + box.end.z, "the door is in the front, the mesh's +z")
	var xforms := _layer.transforms_of("chapel")
	assert_eq(xforms.size(), 1)
	for t: Transform3D in xforms:
		assert_almost_eq(t.origin.y, HEIGHT - 0.04 * (door.y - at.y) + session.kernel.data.bal("map3d_house_door_step_m"), 0.001)
		assert_lt(t.origin.y + t.basis.get_scale().y * box.position.y, HEIGHT - 0.04 * box.end.z, "its footing reaches below its lowest ground")


## A ridge BETWEEN the corners counts too: a house that sampled only its corners would
## stand far below the crest, and the crest come up through its floor.
func test_a_crest_between_the_corners_lifts_the_house() -> void:
	var at := _home()
	_ctx.height_fn = func(xz: Vector2) -> float: return HEIGHT + maxf(0.0, 4.0 - absf(xz.x - at.x)) * float(xz.y < at.y + 5.0)
	_layer.refresh(at)
	var xforms := _layer.transforms_of("chapel")
	assert_eq(xforms.size(), 1)
	for t: Transform3D in xforms:
		assert_gte(t.origin.y, HEIGHT + 4.0 - session.kernel.data.bal("map3d_house_bury_m"))


## Upright, never tilted with the slope: a building is plumb.
func test_a_house_on_a_slope_stays_upright() -> void:
	var at := _home()
	_ctx.height_fn = func(xz: Vector2) -> float: return HEIGHT + 0.3 * (xz.x - at.x) + 0.2 * (xz.y - at.y)
	_layer.refresh(at)
	for t: Transform3D in _layer.transforms_of("chapel"):
		assert_almost_eq(t.basis.y.normalized().dot(Vector3.UP), 1.0, 0.0001, "the house stands plumb")


## On a steep site the hill never covers more of the back wall than map3d_house_bury_m; what the
## door then stands too high, the footing shows. (The bake keeps houses off the steepest sites:
## map3d_bake.csv house_max_drop_m.)
func test_a_steep_site_buries_no_more_than_the_foot_of_the_wall() -> void:
	var at := _home()
	_ctx.height_fn = func(xz: Vector2) -> float: return HEIGHT - 1.5 * (xz.y - at.y)
	_layer.refresh(at)
	var data := session.kernel.data
	var ground := Map3DHouses.ground_under(Map3DHouse.new("chapel", at), _layer._aabbs["chapel"],
		data.bal("map3d_house_ground_inset"), int(data.bal("map3d_house_ground_samples")), _ctx.height_at)
	for t: Transform3D in _layer.transforms_of("chapel"):
		assert_almost_eq(t.origin.y, ground.y + data.bal("map3d_house_seat_clear_m") - data.bal("map3d_house_bury_m"), 0.01)


## No box is laid under a house:
## the layer's only children are the house types' MultiMeshes.
func test_no_foundation_box_is_laid() -> void:
	_layer.refresh(_home())
	for c in _layer.get_children():
		assert_true(c.has_meta("house_type"),
			"%s is not a house type's MultiMesh" % c.name)


## A settlement within map3d_house_shadow_m of the camera's target casts its
## houses' shadows; past it they throw none (a
## house a few px tall, its shadow a pixel, drawn into every cascade would be
## half the geometry drawn).
func test_only_a_near_settlement_casts_shadows() -> void:
	var at := _home()
	_layer.refresh(at)
	var near: MultiMeshInstance3D = _drawn_batches("chapel", true)[0]
	assert_true(_drawn_batches("chapel", false).is_empty())
	assert_eq(near.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_eq(near.multimesh.instance_count, 1, "at the camera: it casts")
	var off := session.kernel.data.bal("map3d_house_shadow_m") + 500.0
	_layer.refresh(at + Vector2(off, 0.0))
	assert_true(_drawn_batches("chapel", true).is_empty())
	assert_eq(_drawn_batches("chapel", false).size(), 1, "beyond the shadow reach: drawn, no shadow")
	assert_eq(_layer.counts().get("chapel", 0), 1, "counted as one type either way")
	assert_eq(_layer.transforms_of("chapel").size(), 1)


## ... and with the camera far out (a house a few px, its shadow one) none does.
func test_far_out_no_house_casts() -> void:
	_ctx.cam.distance = session.kernel.data.bal("map3d_house_shadow_view_m") + 1000.0
	_layer.refresh(_home())
	assert_true(_drawn_batches("chapel", true).is_empty())
	assert_eq((_drawn_batches("chapel", false)[0] as MultiMeshInstance3D).multimesh.instance_count, 1, "drawn, unshadowed")


## Every house wears one of
## the Houses node's wall and roof variants, kept across rebuilds, and a settlement's
## houses do not all wear the same one.
func test_houses_wear_their_own_colour_variants() -> void:
	var node: Map3DLayerHouses = (load("res://scenes/map3d/map3d_world.tscn") as PackedScene) \
		.instantiate().get_node("Houses")
	var walls := Map3DHouses.tints_of(node.wall_tints).size()
	var roofs := Map3DHouses.tints_of(node.roof_tints).size()
	node.get_parent().free()
	assert_gt(walls, 1, "the table offers wall variants")
	assert_gt(roofs, 1, "and roof variants")
	var seen := {}
	for i in 40:
		var h := Map3DHouse.new("", Vector2(1000.0 + 37.0 * i, 2000.0 - 23.0 * i))
		var w := Map3DHouses.variant_of(h, walls, 0)
		var r := Map3DHouses.variant_of(h, roofs, 1)
		assert_true(w >= 0 and w < walls and r >= 0 and r < roofs)
		assert_eq(w, Map3DHouses.variant_of(h, walls, 0), "a house keeps its variant")
		seen[Vector2i(w, r)] = true
	assert_gt(seen.size(), 6, "neighbours vary")


## The Houses node's tints are exactly the palettes the bake indexes
## (map3d_bake.csv house_wall_palettes x house_wall_palette_size, and the
## roofs'), none above 1 in any channel, and the shader's arrays hold them.
func test_the_tint_arrays_are_the_bakes_palettes() -> void:
	var node: Map3DLayerHouses = (load("res://scenes/map3d/map3d_world.tscn") as PackedScene) \
		.instantiate().get_node("Houses")
	var t := session.kernel.data.map3d_bake
	var walls: PackedColorArray = node.wall_tints
	var roofs: PackedColorArray = node.roof_tints
	var trims: PackedColorArray = node.trim_tints
	node.get_parent().free()
	assert_eq(walls.size(), int(t["house_wall_palettes"]) * int(t["house_wall_palette_size"]))
	assert_eq(roofs.size(), int(t["house_roof_palettes"]) * int(t["house_roof_palette_size"]))
	assert_lte(walls.size(), 24, "the shader's wall_tints[24]")
	assert_lte(roofs.size(), 24)
	assert_lte(trims.size(), 8)
	for c: Color in walls + roofs + trims:
		assert_true(c.r <= 1.0 and c.g <= 1.0 and c.b <= 1.0, "never lighter than the mesh")


func _home() -> Vector2:
	var codes: Array = session.kernel.data.burgs.keys()
	codes.sort()
	var b: Dictionary = session.kernel.data.burgs[String(codes[0])]
	return Map3DGeometry.pack_to_world(WORLD, Vector2(float(b["x"]), float(b["y"])))


## A pier's deck lies map3d_pier_deck_m over
## the SEA and a moored ship's origin — its waterline — on it, whatever the
## ground under them says (the fixture's ground stands at HEIGHT).
func test_a_pier_and_a_ship_are_seated_on_the_sea_not_the_ground() -> void:
	var codes: Array = session.kernel.data.burgs.keys()
	codes.sort()
	var a := String(codes[0])
	var b: Dictionary = session.kernel.data.burgs[a]
	var at := Map3DGeometry.pack_to_world(WORLD, Vector2(float(b["x"]), float(b["y"])))
	var f := FileAccess.open(_csv, FileAccess.WRITE)
	f.store_line("burg_code,rank,x_m,z_m,yaw_deg,type,scale,height_scale")
	f.store_line("%s,0,%f,%f,0,chapel,1.0,1.0" % [a, at.x, at.y])
	f.store_line("%s,1,%f,%f,0,pier,1.0,1.0" % [a, at.x + 200.0, at.y])
	f.store_line("%s,2,%f,%f,0,cog,1.0,1.0" % [a, at.x + 200.0, at.y + 30.0])
	f.close()
	_layer.houses_override = Map3DHouses.load_csv(_csv)
	_layer.build()
	_layer.refresh(_home())
	var sea := float(WORLD["sea_y"])
	assert_almost_eq((_layer.transforms_of("pier")[0] as Transform3D).origin.y,
		sea + session.kernel.data.bal("map3d_pier_deck_m"), 0.001, "the pier's deck stands over the sea")
	assert_almost_eq((_layer.transforms_of("cog")[0] as Transform3D).origin.y, sea, 0.001,
		"the ship's waterline is the sea's level")


func test_separate_settlements_keep_independent_native_culling_bounds() -> void:
	var first: String = _layer.houses_override.keys()[0]
	var at := _home()
	var second := ""
	var farthest := 0.0
	var limit := session.kernel.data.bal("map3d_house_shadow_m") - session.kernel.data.bal("map3d_house_rebuild_move_m") * 2.0
	for code: String in session.kernel.data.burgs:
		var b: Dictionary = session.kernel.data.burgs[code]
		var point := _ctx.to_world(Vector2(float(b["x"]), float(b["y"])))
		var distance := point.distance_to(at)
		if code != first and distance < limit and distance > farthest:
			second = code
			farthest = distance
	assert_ne(second, "", "the pack has another settlement inside the unchanged range")
	if second == "": return
	var burg: Dictionary = session.kernel.data.burgs[second]
	_layer.houses_override[second] = [Map3DHouse.new(_layer.houses_override[first][0].type, _ctx.to_world(Vector2(float(burg["x"]), float(burg["y"]))))]
	_layer.refresh(at)
	_layer.finish()
	var batches: Array = _layer.get_children().filter(func(n: Node) -> bool: return n.get_meta("house_type", "") == "chapel")
	assert_eq(batches.size(), 2, "two that may cast do not share one giant culling box")
	assert_eq(_layer.counts()["chapel"], 2, "no house is dropped")
	for node: MultiMeshInstance3D in batches:
		assert_eq(node.multimesh.instance_count, 1)
		var enclosed := 0
		for t: Transform3D in _layer.transforms_of("chapel"):
			if node.custom_aabb.has_point(t * (_layer._aabbs["chapel"] as AABB).get_center()): enclosed += 1
		assert_eq(enclosed, 1, "each native bound contains its own house, without spanning the other settlement")
		assert_lt(node.custom_aabb.size.x, farthest)
	var identities := batches.duplicate()
	_layer.refresh(at + Vector2(session.kernel.data.bal("map3d_house_rebuild_move_m") * 1.5, 0))
	for node: MultiMeshInstance3D in identities: assert_true(_layer.get_children().has(node), "a camera rebuild reuses immutable chunks")
	var transforms := _layer.transforms_of("chapel").duplicate()
	var variants := _layer.variants_of("chapel").duplicate()
	_ctx.cam.target = at
	_ctx.cam.distance = session.kernel.data.bal("map3d_house_shadow_view_m") + 1.0
	_layer._on_camera_moved()
	assert_eq(_drawn_batches("chapel", false).size(), 1, "far zoom retains batching when the clusters share the screen")
	assert_eq((_drawn_batches("chapel", false)[0] as MultiMeshInstance3D).custom_aabb, AABB(), "ordinary far batches retain native buffer bounds")
	assert_eq(_layer.transforms_of("chapel"), transforms)
	assert_eq(_layer.variants_of("chapel"), variants)
	assert_eq(_layer.counts()["chapel"], 2)
	_ctx.cam.distance = 0.0
	_layer._on_camera_moved()
	assert_eq((_drawn_batches("chapel", true) + _drawn_batches("chapel", false)).size(), 2, "near zoom restores independently culled chunks")


## Far out all settlements share one batch a type: wherever the camera goes, it holds the houses of
## those in sight and no other, also when the camera comes back.
func test_the_far_batch_follows_the_settlements_in_sight() -> void:
	var at := _home()
	var view_m := session.kernel.data.bal("map3d_house_view_m")
	var places: Dictionary = {}
	for code: String in session.kernel.data.burgs:
		var burg: Dictionary = session.kernel.data.burgs[code]
		var stands := _ctx.to_world(Vector2(float(burg["x"]), float(burg["y"])))
		if stands.distance_to(at) < view_m * 2.0:
			places[code] = stands
			_layer.houses_override[code] = [Map3DHouse.new("chapel", stands)]
	assert_gt(places.size(), 3, "a country with several settlements")
	_ctx.cam.distance = session.kernel.data.bal("map3d_house_shadow_view_m") + 1.0
	var seen: Dictionary = {}
	for step: float in [0.0, 0.05, 0.6, 1.2, 0.6, 0.0]:
		_ctx.cam.target = at + Vector2(view_m * step, 0.0)
		_layer._on_camera_moved()
		_layer.finish()
		var due := places.values().filter(func(stands: Vector2) -> bool: return stands.distance_to(_ctx.cam.target) <= view_m).size()
		seen[due] = true
		var drawn := 0
		for node: MultiMeshInstance3D in _drawn_batches("chapel", false):
			drawn += node.multimesh.instance_count
		assert_eq(drawn, due, "%.2f of the view's reach away" % step)
		assert_eq(int(_layer.counts()["chapel"]), due)
	assert_gt(seen.size(), 1, "settlements came and went")


## Crossing map3d_house_shadow_view_m on the way in, every settlement's own batches are there already.
func test_the_near_batches_are_made_before_the_camera_is_near() -> void:
	_layer.set_process(false)
	var stands := __villages_in_sight(1)
	var line := session.kernel.data.bal("map3d_house_shadow_view_m")
	_ctx.cam.target = _home()
	_ctx.cam.distance = line * Map3DLayerHouses.BATCH_AHEAD * 1.1
	_layer._on_camera_moved()
	_layer.finish()
	var far_out := _layer.get_child_count()
	_layer.batch_ahead(1000000)
	assert_eq(_layer.get_child_count(), far_out, "too far out to need them yet")
	_ctx.cam.distance = line * 1.1
	_layer.batch_ahead(1000000)
	var made := _layer.get_child_count()
	assert_gt(made, far_out)
	assert_true(_drawn_batches("chapel", true).is_empty(), "made, not shown")
	_ctx.cam.distance = line * 0.9
	_layer._on_camera_moved()
	assert_eq(_layer.get_child_count(), made, "nothing is left to make")
	assert_eq(_drawn_batches("chapel", true).size(), __near_home(stands))
	assert_eq(_drawn_batches("chapel", false).size(), 1)


## The camera carried to a place not seen before: the settlement it looks at stands there in the same
## frame, the others are made in the frames after, the nearest first, each drawn once it is.
func test_a_new_place_is_made_the_nearest_first() -> void:
	_layer.set_process(false)
	var stands := __villages_in_sight(HOUSES)
	_ctx.cam.target = _home()
	_layer._on_camera_moved()
	var drawn: Array[int] = [_layer.transforms_of("chapel").size()]
	for i in 10000:
		if drawn[-1] == HOUSES * stands.size():
			break
		_layer._process(0.0)
		drawn.append(_layer.transforms_of("chapel").size())
		assert_gte(drawn[-1], drawn[-2], "what stands stays")
	assert_eq(drawn[-1], HOUSES * stands.size(), "all of them in the end")
	var order: Array = _layer.transforms_of("chapel").map(func(t: Transform3D) -> float:
		return Vector2(t.origin.x, t.origin.z).distance_to(_ctx.cam.target))
	var sorted := order.duplicate()
	sorted.sort()
	assert_eq(order, sorted)


## The settlement the camera looks at stands in the frame of the jump, even on a machine so slow that
## the frame has no time for it.
func test_the_place_looked_at_stands_at_once() -> void:
	_layer.set_process(false)
	_layer.ready_usec = 0
	__villages_in_sight(HOUSES)
	_ctx.cam.target = _home()
	_layer._on_camera_moved()
	assert_eq(_layer.transforms_of("chapel").size(), HOUSES)


## Coming in over map3d_house_shadow_view_m before every near settlement has its own batches, the ones
## all shared stay until the last has: no house is missing in between.
func test_no_house_goes_missing_while_the_near_batches_are_made() -> void:
	_layer.set_process(false)
	var stands := __villages_in_sight(HOUSES)
	_ctx.cam.target = _home()
	_ctx.cam.distance = session.kernel.data.bal("map3d_house_shadow_view_m") + 1.0
	_layer._on_camera_moved()
	_layer.finish()
	assert_eq(_drawn_batches("chapel", false).size(), 1)
	_ctx.cam.distance = 1000.0
	_layer._on_camera_moved()
	for i in 10000:
		assert_eq(_layer.transforms_of("chapel").size(), HOUSES * stands.size())
		if not _layer.is_busy():
			break
		_layer._process(0.0)
	assert_eq(_drawn_batches("chapel", true).size(), __near_home(stands), "each near one its own in the end")
	assert_eq(_drawn_batches("chapel", false).size(), 1)


## A settlement near enough to cast has its own batches; all the others share one a type.
func test_settlements_too_far_off_to_cast_share_batches() -> void:
	_layer.set_process(false)
	var stands := __villages_in_sight(1)
	_ctx.cam.target = _home()
	_layer._on_camera_moved()
	_layer.finish()
	assert_eq(_drawn_batches("chapel", true).size(), __near_home(stands))
	assert_eq(_drawn_batches("chapel", false).size(), 1, "one for all that are far off")
	assert_eq(_layer.transforms_of("chapel").size(), stands.size())
	_ctx.cam.distance = session.kernel.data.bal("map3d_house_shadow_view_m") + 1.0
	_layer._on_camera_moved()
	assert_eq(_drawn_batches("chapel", true).size(), 0)
	assert_eq(_drawn_batches("chapel", false).size(), 1, "all of them far out")
	assert_eq(_layer.transforms_of("chapel").size(), stands.size())


## Every settlement in sight of home with `houses` chapels; where they stand.
func __villages_in_sight(houses: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for code: String in session.kernel.data.burgs:
		var burg: Dictionary = session.kernel.data.burgs[code]
		var at := _ctx.to_world(Vector2(float(burg["x"]), float(burg["y"])))
		if at.distance_to(_home()) < session.kernel.data.bal("map3d_house_view_m"):
			out.append(at)
			var rows: Array = []
			for i in houses:
				rows.append(Map3DHouse.new("chapel", at))
			_layer.houses_override[code] = rows
	return out


## How many of `stands` are near enough to home to cast.
func __near_home(stands: Array[Vector2]) -> int:
	var reach := session.kernel.data.bal("map3d_house_shadow_m")
	return stands.filter(func(at: Vector2) -> bool: return at.distance_to(_home()) <= reach).size()


func _drawn_batches(type: String, shadowed: bool) -> Array:
	return _layer.get_children().filter(func(n: MultiMeshInstance3D) -> bool:
		return n.visible and n.get_meta("house_type", "") == type \
			and (n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON) == shadowed)


func test_ship_culling_bounds_include_authored_rotation_and_heave() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2, 4, 6)
	var mat := ShaderMaterial.new()
	mat.shader = Map3DHouseMaterials.HOUSE_SHADER
	mesh.material = mat
	assert_eq(_layer._animated_bounds(mesh), mesh.get_aabb(), "an ordinary house keeps its exact mesh bounds")
	mat.set_shader_parameter("bob_on", 1.0)
	mat.set_shader_parameter("bob_heave_m", 2.0)
	var bounds := _layer._animated_bounds(mesh)
	for x: float in [-1.0, 1.0]:
		for y: float in [-2.0, 2.0]:
			for z: float in [-3.0, 3.0]:
				for angle: float in [0.0, PI * 0.5, PI, PI * 1.5]:
					for heave: float in [-2.0, 2.0]:
						var point := Basis.from_euler(Vector3(angle, 0, angle)) * Vector3(x, y, z) + Vector3.UP * heave
						assert_true(bounds.has_point(point), "shader motion cannot leave a batch's native bound")


func test_ship_rotation_bounds_include_asymmetric_mesh_corners() -> void:
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-200, -1, 200), Vector3(0, 1, 0), Vector3.ZERO])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = Map3DHouseMaterials.HOUSE_SHADER
	mat.set_shader_parameter("bob_on", 1.0)
	mat.set_shader_parameter("bob_heave_m", 0.0)
	mesh.surface_set_material(0, mat)
	var bounds := _layer._animated_bounds(mesh)
	var corner := Vector3(-200, -1, 200)
	var rotated := Basis(Vector3.UP, PI * 0.25) * corner
	assert_true(bounds.has_point(rotated), "a mixed-sign far corner must fit after shader rotation")


func test_hidden_chunks_do_not_reappear_on_a_camera_signal_and_source_change_releases_them() -> void:
	_layer.refresh(_home())
	var old := _layer.get_children().duplicate()
	_ctx.cam.target = Vector2(500000, 500000)
	_layer.refresh(_ctx.cam.target)
	_layer._on_camera_moved()
	for node: MultiMeshInstance3D in old: assert_false(node.visible)
	_layer.houses_override = _layer.houses_override.duplicate(true)
	_layer.refresh(_home())
	for node: MultiMeshInstance3D in old: assert_true(node.is_queued_for_deletion(), "a new source cannot retain stale buffers")
	var rebuilt := _layer.get_children().filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())
	var references: Array = rebuilt.map(func(n: Node) -> WeakRef: return weakref(n))
	_layer.build()
	for reference: WeakRef in references:
		var node := reference.get_ref() as Node
		assert_true(node == null or node.is_queued_for_deletion(), "preview rebuild clears generated batches")


func test_lod_transitions_restore_only_the_selected_cached_batches() -> void:
	_ctx.cam.target = _home()
	_layer.refresh(_ctx.cam.target)
	_ctx.cam.distance = session.kernel.data.bal("map3d_lod_houses_m") + 1.0
	_layer._on_camera_moved()
	for node: MultiMeshInstance3D in _layer.get_children(): assert_false(node.visible)
	_ctx.cam.distance = session.kernel.data.bal("map3d_lod_houses_m") - session.kernel.data.bal("map3d_lod_margin_m") - 1.0
	_layer._on_camera_moved()
	assert_eq(_layer.counts()["chapel"], 1)
	for i: int in 3:
		_layer._on_camera_moved()
		assert_eq((_drawn_batches("chapel", true) + _drawn_batches("chapel", false)).size(), 1)


func test_replacing_house_source_refreshes_even_without_camera_movement() -> void:
	var at := _home()
	_layer.refresh(at)
	var old := _layer.get_children().duplicate()
	var source := _layer.houses_override.duplicate(true)
	for code: String in source:
		source[code] = (source[code] as Array).filter(func(h: Map3DHouse) -> bool: return h.type != "cottage_a")
	_layer.houses_override = source
	assert_true(_layer.refresh(at), "source identity invalidates the movement-only guard")
	assert_eq(_layer.counts()["cottage_a"], 0)
	assert_eq(_layer.counts()["chapel"], 1)
	for node: MultiMeshInstance3D in old: assert_true(node.is_queued_for_deletion())


## Houses no view has shown yet are seated ahead of the camera, the nearest settlement first,
## and stand where a view's own asking would have put them.
func test_houses_out_of_sight_are_seated_ahead_the_nearest_first() -> void:
	_layer.set_process(false)
	var codes: Array = session.kernel.data.burgs.keys()
	codes.sort()
	var houses := {}
	for code: String in codes.slice(0, 5):
		var b: Dictionary = session.kernel.data.burgs[code]
		houses[code] = [Map3DHouse.new("chapel", _ctx.to_world(Vector2(float(b["x"]), float(b["y"]))))]
	_layer.houses_override = houses
	_layer.refresh(Vector2.ONE * 1e7)  # nothing in sight
	assert_false(houses.values().any(func(l: Array) -> bool: return l[0].seat.is_finite()))
	var near := func(p: String, q: String) -> bool:
		return _ctx.cam.target.distance_to(houses[p][0].at) < _ctx.cam.target.distance_to(houses[q][0].at)
	var order: Array = houses.keys()
	order.sort_custom(near)
	var seated: Array = []
	for i in 10000:
		_layer.seat_ahead(1)
		for code: String in houses:
			if houses[code][0].seat.is_finite() and not code in seated:
				seated.append(code)
		if seated.size() == houses.size():
			break
	assert_eq(seated, order)
	assert_almost_eq(houses[order[0]][0].seat.y,
		HEIGHT + session.kernel.data.bal("map3d_house_seat_clear_m"), 0.001)


## A small thing (map3d_houses.csv seat `ground`) follows the ground: it stands at the height of
## the ground at its own middle, whatever the ground does under its corners or before its front,
## with no step and no clearance, and whatever its role.
func test_a_small_thing_stands_at_the_ground_at_its_middle() -> void:
	var at := _home()
	var height := func(xz: Vector2) -> float: return HEIGHT + 0.05 * (xz.x - at.x) - 0.03 * (xz.y - at.y)
	var data := session.kernel.data
	var box := AABB(Vector3(-3.0, -0.3, -2.0), Vector3(6.0, 5.0, 4.0))
	for role: String in ["house", "barn"]:
		var seat := Map3DHouses.seat_of(Map3DHouse.new("", at, 1.0, 30.0), {"seat": "ground", "role": role}, box,
			0.0, data.bal("map3d_pier_deck_m"), data.bal("map3d_house_ground_inset"), int(data.bal("map3d_house_ground_samples")),
			data.bal("map3d_house_seat_clear_m"), height, data.bal("map3d_house_door_step_m"), data.bal("map3d_house_bury_m"))
		assert_almost_eq(seat.y, HEIGHT, 0.0001, "a " + role + " row that follows the ground stands at its middle's height")
		assert_almost_eq(seat.x, HEIGHT, 0.0001, "and has no lower ground to reach: it has no footing")
