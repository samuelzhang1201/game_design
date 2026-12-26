extends SessionTest
## MANORS on the 3D map: the ground wears each manor's house colour
## (ManorPalette) (a LUT the patched Terrain3D shader reads), the cell edges are ruled in, and a click on
## land picks the manor. The fixture world has no Terrain3D — the shader patch is skipped there — so these
## tests hold the LUT, the edges and the picking.

const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_manor_themes").path_join("test_map3d_themes_world.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func before_all() -> void:
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()


func before_each() -> void:
	session.run(&"start_campaign", [42])


func _view() -> Map3DView:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func _crown_cell() -> int:
	var mine := session.kernel.data.resolve_realm("player_realm")
	var ids: Array = session.kernel.data.cells.keys()
	ids.sort()
	for id: int in ids:
		if not MapTerrain.is_water(session.kernel.data.cells[id]) \
				and MapOwnership.owner_of(session.kernel.data, session.kernel.state, MapManors.province_of(session.kernel.data, id, session.kernel.state)) == mine:
			return id
	return -1


func _water_cell() -> int:
	for id: int in session.kernel.data.cells:
		if MapTerrain.is_water(session.kernel.data.cells[id]):
			return id
	return -1


func _texel(v: Map3DView, id: int) -> Color:
	return v._themes.lut_color(id)


func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) <= 1.5 / 255.0 and absf(a.g - b.g) <= 1.5 / 255.0 \
		and absf(a.b - b.b) <= 1.5 / 255.0 and absf(a.a - b.a) <= 1.5 / 255.0


# --- the LUT --------------------------------------------------------------------

func test_the_manors_lut_holds_each_houses_colour() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var id := _crown_cell()
	assert_true(_close(_texel(v, id), ManorPalette.colors_of(session.kernel.data, session.kernel.state)[id]))
	assert_eq(_texel(v, _water_cell()).a, 0.0, "water wears nothing")
	assert_not_null(v._themes.cell_lut(), "the texture the terrain shader reads")


func test_a_conquest_recolours_the_lut() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var id := _crown_cell()
	var before := _texel(v, id)
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st, MapManors.province_of(session.kernel.data, id, st),
		session.kernel.data.resolve_realm("raider_realm"), "test: a raid"))
	v.refresh_borders()
	assert_false(_close(_texel(v, id), before), "the raiders' colour now")


# --- the edges ------------------------------------------------------------------

func _edges_node(v: Map3DView) -> MeshInstance3D:
	return v._world.get_node_or_null("Lines/ManorEdges") as MeshInstance3D


func test_the_edges_are_ruled_only_under_a_theme() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var edges := _edges_node(v)
	assert_not_null(edges)
	assert_true(edges.visible)
	var mat := edges.mesh.surface_get_material(0) as ShaderMaterial
	assert_eq(mat.render_priority, Map3DPriority.MANOR_EDGES)
	assert_eq(mat.get_shader_parameter("colour_a"), Map3DLayerLines.MANOR_EDGE.get_shader_parameter("colour_a"))
	v.set_manor_theme("")
	assert_false(edges.visible)


# --- picking and hovering a manor -------------------------------------------------

func _click(v: Map3DView, at: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = at
	v._gui_input(down)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	v._gui_input(up)


## A manor's pixel (a land cell in a province) with no settlement within
## 60 px, and the manor it lies in.
func _open_land() -> Dictionary:
	var img := (load(session.kernel.data.cell_texture_path) as Texture2D).get_image()
	for y in range(40, img.get_height() - 40, 25):
		for x in range(40, img.get_width() - 40, 25):
			var id := MapIndex.id_at(img, Vector2i(x, y))
			if not session.kernel.data.manors.has(id) or MapManors.province_of(session.kernel.data, id) == "":
				continue
			var clear := true
			for b: Burg in session.kernel.data.burgs.values():
				if b.at.distance_to(Vector2(x, y)) < 60.0:
					clear = false
					break
			if clear:
				return {"px": Vector2(x + 0.5, y + 0.5), "cell": id}
	return {}


func test_under_a_theme_a_click_on_land_opens_the_manor() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var spot := _open_land()
	v.look_at_pack(spot["px"], session.kernel.data.bal("map3d_zoom_min_m"))
	watch_signals(v)
	_click(v, v.size * 0.5)
	var cell := int(spot["cell"])
	assert_eq(str(get_signal_parameters(v, "object_selected")[0]), str(MapTarget.manor(cell)))
	assert_not_null(v._lines.line_mesh("Selection"), "the manor is outlined in gold")


func test_without_a_theme_the_same_click_names_the_province() -> void:
	var v := _view()
	var spot := _open_land()
	v.look_at_pack(spot["px"], session.kernel.data.bal("map3d_zoom_min_m"))
	watch_signals(v)
	_click(v, v.size * 0.5)
	assert_eq(str(get_signal_parameters(v, "object_selected")[0]), str(MapTarget.province(MapManors.province_of(session.kernel.data, int(spot["cell"]), session.kernel.state))))


func test_hovering_a_manor_names_it_and_its_holder() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var cell := _crown_cell()
	v._picker.hover_pick(MapTarget.manor(cell), Vector2(100, 100))
	assert_eq(v._picker.hover_tooltip(), MapManors.label_of(session.kernel.data, cell))
	assert_eq(v._picker.hovered_kingdom(), session.kernel.data.resolve_realm("player_realm"))
	assert_eq(MapTargets.realm_in(session.kernel.data, MapTarget.manor(cell), session.kernel.state),
		session.kernel.data.resolve_realm("player_realm"))


# --- the output badges -------

## The busiest manor whose badge the fog still allows to show (Intel: a badge is a true output figure, so only a manor of a
## province the crown controls wears one) — every test below needs a manor
## whose badge actually draws.
## Found once: every test starts the same campaign (seed 42), whose answer
## is the same, and Intel.level over every manor is the costly part.
var _busiest := -2


func _busiest_manor() -> int:
	if _busiest == -2:
		_busiest = _find_busiest_manor()
	return _busiest


func _find_busiest_manor() -> int:
	var all: Dictionary = MapEconomy.manors(session.kernel.data)
	var best := -1
	for id: int in all:
		if Intel.level(session.kernel.data, session.kernel.state, MapTarget.manor(id)) != "full":
			continue
		if best < 0 or float(all[id]["units"]) > float(all[best]["units"]):
			best = id
	return best


func _look_at_manor(v: Map3DView, cell: int, at_m: float) -> void:
	v.look_at_pack(MapTerrain.cell_center(session.kernel.data, session.kernel.data.cells[cell]), at_m)


func test_output_badges_stand_over_the_working_manors() -> void:
	var v := _view()
	var cell := _busiest_manor()
	_look_at_manor(v, cell, 12000.0)
	assert_eq(v._hud.badges().badges().size(), 0, "no badges without the MANORS theme")
	v.set_manor_theme("manors")
	var badges := v._hud.badges().badges()
	assert_gt(badges.size(), 0)
	var mine: ManorBadge = null
	for b: ManorBadge in badges:
		if b.cell == cell:
			mine = b
	assert_not_null(mine, "the busiest manor in view wears its badge")
	assert_almost_eq(mine.center.x, v.size.x * 0.5, 2.0, "over its cell's centre")
	assert_eq(mine.good, String(MapEconomy.manors(session.kernel.data)[cell]["good"]))


func test_badges_never_overlap() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	# Under the fog (Intel) only the
	# crown's own manors show badges, so a wider or narrower view holds a
	# different count depending on exactly how the culled ones overlap and
	# get dropped (ManorBadges.place) — widen out until there are at least
	# two to actually check against each other.
	var cell := _busiest_manor()
	var dist := 15000.0
	_look_at_manor(v, cell, dist)
	while v._hud.badges().badges().size() < 2 and dist < 300000.0:
		dist *= 1.6
		_look_at_manor(v, cell, dist)
	# So this can never pass without actually checking anything.
	assert_gte(v._hud.badges().badges().size(), 2, "need at least two badges in view to test overlap")
	var rects: Array = []
	for b: ManorBadge in v._hud.badges().badges():
		for r: Rect2 in rects:
			assert_false(r.intersects(b.rect), "badges overlap")
		rects.append(b.rect)


func test_a_click_on_a_badge_opens_its_town() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var cell := _busiest_manor()
	_look_at_manor(v, cell, 12000.0)
	var mine: ManorBadge = null
	for b: ManorBadge in v._hud.badges().badges():
		if b.cell == cell:
			mine = b
	watch_signals(v)
	_click(v, mine.badge.get_center() + Vector2(3, 0))
	var code := mine.burg
	assert_eq(str(get_signal_parameters(v, "object_selected")[0]), str(MapTarget.burg(code)))


func test_the_hud_draws_the_badges() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	_look_at_manor(v, _busiest_manor(), 12000.0)
	await wait_process_frames(2)
	assert_gt(v._hud.badges().drawn_count(), 0)


## The badges are cut once per camera pose: the HUD's
## draw and Map3DPicker.pick_at both ask for them every frame the pointer moves,
## so a second call at the same pose is the SAME array, and a moved camera a new
## one — Map3DHudLandmarks.marks()' rule.
func test_badges_are_cut_once_per_pose() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var cell := _busiest_manor()
	_look_at_manor(v, cell, 12000.0)
	var a := v._hud.badges().badges()
	assert_gt(a.size(), 0)
	assert_true(is_same(a, v._hud.badges().badges()), "the same pose, the same cut")
	_look_at_manor(v, cell, 24000.0)
	assert_false(is_same(a, v._hud.badges().badges()), "a new pose, a new cut")


## A drag asks nothing of the realm: every pose of it chooses its badges from the one list of manors
## the crown sees in full, which only a change of the realm makes anew.
func test_a_drag_chooses_the_badges_from_one_list() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var cell := _busiest_manor()
	_look_at_manor(v, cell, 12000.0)
	var badges := v._hud.badges()
	assert_gt(badges.badges().size(), 0)
	var open := badges._open_manors()
	for i in 5:
		var before := badges.badges()
		v._rig.pan_by(Vector2(40, 16))
		assert_false(is_same(badges.badges(), before), "the drag cut the badges anew")
		assert_true(is_same(badges._open_manors(), open), "from the list it had")
	session.fixture(func(st: GameState) -> void: st.metrics = st.metrics.duplicate())
	assert_false(is_same(badges._open_manors(), open), "a change of the realm makes another")


## Which land the crown sees in full is asked once a kernel revision, not once a
## pose; so a province that changes hands must still put its badges on and off.
func test_badges_come_and_go_with_the_land() -> void:
	var v := _view()
	v.set_manor_theme("manors")
	var data := session.kernel.data
	var cell := _busiest_manor()
	var province := MapManors.province_of(data, cell, session.kernel.state)
	var worn := func(at_m: float) -> bool:
		_look_at_manor(v, cell, at_m)
		return v._hud.badges().badges().any(func(b: ManorBadge) -> bool: return b.cell == cell)
	assert_true(worn.call(12000.0), "the crown's own manor wears its badge")
	session.fixture(func(st: GameState) -> void:
		MapOwnership.set_owner(data, st, province, data.resolve_realm("raider_realm"), "test: lost"))
	assert_false(worn.call(12500.0), "lost land shows no true figure")
	session.fixture(func(st: GameState) -> void:
		MapOwnership.set_owner(data, st, province, data.resolve_realm("player_realm"), "test: won back"))
	assert_true(worn.call(12000.0), "and wears it again when it is won back")


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()
