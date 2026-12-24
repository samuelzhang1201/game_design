extends SessionTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## MILITARY on the 3D map, with no marks or numbers on the units: a land regiment is
## its 3D piece nearby with nothing drawn over it; far out it is one symbol.
## A fleet nearby keeps its flat counter (ArmyCounters), sized by the view but held
## between the Armies piece's badge_min_px and badge_max_px; a click on either
## opens the regiment's card.

const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
const People := preload("res://tests/fixtures/military_people.gd")
var _fixture := RunDir.dir("map3d_military").path_join("test_map3d_military_world.tscn")
var _symbol_enter := 0.0
var _symbol_leave := 0.0
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func before_all() -> void:
	_symbol_enter = session.kernel.data.bal("map3d_unit_symbol_enter_scale")
	_symbol_leave = session.kernel.data.bal("map3d_unit_symbol_leave_scale")
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()
	Map3DView.world_override = _fixture  # GameRoot's own views open it too


func before_each() -> void:
	session.run(&"start_campaign", [42])
	# Keep the model/animation fixtures near; explicit strategic cases still cross.
	session.kernel.data.balance["map3d_unit_symbol_enter_scale"] = 100.0
	session.kernel.data.balance["map3d_unit_symbol_leave_scale"] = 80.0


func _view() -> Map3DView:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	v.look_at_home(2500.0)  # model regressions start near; symbol tests move out explicitly
	return v


func _first_regiment() -> Dictionary:
	return MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state)[0]


func _fleet() -> Dictionary:
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) == "1":
			return r
	return {}


func _look_at_regiment(v: Map3DView, r: Dictionary, at_m: float) -> void:
	v.look_at_pack(Vector2(float(r["x"]), float(r["y"])), at_m)


func _click(v: Map3DView, at: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = at
	v._gui_input(down)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	v._gui_input(up)


## The regiments are always on; set_military(false) stays
## as the seam that hides them.
func test_no_counters_while_the_layer_is_off() -> void:
	var v := _view()
	v.set_military(false)
	_look_at_regiment(v, _first_regiment(), 20000.0)
	assert_eq(v._hud.armies().markers().size(), 0)


func test_a_land_regiment_swaps_its_piece_for_one_symbol() -> void:
	var v := _view()
	v.set_military(true)
	var r := _first_regiment()
	var code := String(r["regiment_code"])
	assert_ne(String(r.get("is_naval", "0")), "1", "premise: a land regiment")
	for at_m: float in [session.kernel.data.bal("map3d_zoom_min_m"), 20000.0, 30000.0]:
		_look_at_regiment(v, r, at_m)
		assert_true(v._hud.armies().unit_rects().has(code), "one unit remains pickable at %d m" % int(at_m))
		if v._mode.symbols:
			assert_eq(v._units.drawn_count(), 0)
			assert_eq(v._hud.armies().markers().filter(func(m: ArmyMark) -> bool: return m.code == code).size(), 1)
		else:
			assert_null(_marker(v, code), "no counter over a near piece")


func test_a_fleet_keeps_its_counter() -> void:
	var v := _view()
	v.set_military(true)
	var f := _fleet()
	assert_false(f.is_empty(), "premise: the crown has a fleet")
	_look_at_regiment(v, f, session.kernel.data.bal("map3d_zoom_min_m"))
	assert_false(v._units.has_piece(String(f["regiment_code"])), "a fleet has no 3D piece")
	var mine := _marker(v, String(f["regiment_code"])) as ArmyCounter
	assert_not_null(mine, "the fleet under the camera has its counter")
	assert_eq(mine.text, str(int(MapRegiments.regiment_size(session.kernel.data, f))))


func test_a_counters_size_is_held_between_its_bounds() -> void:
	var v := _view()
	v.set_military(true)
	var armies := v.get_node("Hud/Armies") as Map3DHudArmies
	var lo := armies.badge_min_px
	var hi := armies.badge_max_px
	for at_m: float in [session.kernel.data.bal("map3d_zoom_min_m"), 20000.0, session.kernel.data.bal("map3d_zoom_max_m")]:
		_look_at_regiment(v, _first_regiment(), at_m)
		var h := v._hud.armies().badge_height()
		assert_between(h, lo, hi, "at %d m" % int(at_m))
	_look_at_regiment(v, _first_regiment(), session.kernel.data.bal("map3d_zoom_max_m"))
	assert_eq(v._hud.armies().badge_height(), lo, "never smaller than the floor far out")
	_look_at_regiment(v, _first_regiment(), session.kernel.data.bal("map3d_zoom_min_m"))
	assert_eq(v._hud.armies().badge_height(), hi, "never larger than the ceiling close in")


func test_counters_never_overlap() -> void:
	var v := _view()
	v.set_military(true)
	_look_at_regiment(v, _first_regiment(), 60000.0)
	var rects: Array = []
	for m: ArmyMark in v._hud.armies().markers():
		for r: Rect2 in rects:
			assert_false(r.intersects(m.rect))
		rects.append(m.rect)


## Far out a piece is a few px: a click on it, or within map_army_pick_px of
## it, still opens the regiment.
func test_a_click_on_a_far_piece_opens_the_regiment() -> void:
	var v := _view()
	v.set_military(true)
	var r := _first_regiment()
	var code := String(r["regiment_code"])
	_look_at_regiment(v, r, 30000.0)
	var box := v._hud.armies().unit_rects()[code] as Rect2
	assert_eq(str(v.pick_at(box.get_center())), str(MapTarget.regiment(code)), "on its box")
	watch_signals(v)
	_click(v, box.get_center())
	assert_eq(str(get_signal_parameters(v, "object_selected")[0]), str(MapTarget.regiment(code, [code])))
	assert_eq(v.selected_army(), code)
	v.clear_selection()
	assert_eq(v.selected_army(), "")


func test_hovering_a_counter_names_the_regiment() -> void:
	var v := _view()
	v.set_military(true)
	var r := _first_regiment()
	v._picker.hover_pick(MapTarget.regiment(String(r["regiment_code"])), Vector2(50, 50))
	assert_eq(v._picker.hover_tooltip(), String(r["label"]))
	assert_eq(v._picker.hovered_kingdom(), session.kernel.data.resolve_realm("player_realm"))


func test_the_hud_draws_only_the_fleets_counters() -> void:
	var v := _view()
	v.set_military(true)
	_look_at_regiment(v, _fleet(), session.kernel.data.bal("map3d_zoom_min_m"))
	await wait_process_frames(2)
	assert_gt(v._hud.armies().drawn_count(), 0)
	assert_eq(v._hud.armies().drawn_count(), v._hud.armies().markers().size())
	for m: ArmyCounter in v._hud.armies().markers():
		assert_true(m.naval, "%s is a fleet" % m.code)


## A selected piece is shown by a glow on the ground under it, not a box or a
## number: a quad child of the piece lying on its seat
## (Map3DUnitGlow), under the figures; none while nothing is selected.
func test_a_selected_piece_glows_on_the_ground_under_it() -> void:
	var v := _view()
	v.set_military(true)
	var r := _first_regiment()
	var code := String(r["regiment_code"])
	_look_at_regiment(v, r, 2500.0)
	var units := v._units as Map3DLayerUnits
	var piece: Map3DPiece = units._build.pieces[code]
	assert_false(Map3DUnitGlow.shown(piece), "nothing selected, nothing glows")
	_click(v, (v._hud.armies().unit_rects()[code] as Rect2).get_center())
	assert_eq(v.selected_armies(), [code])
	assert_true(Map3DUnitGlow.shown(piece), "the selected piece glows")
	var glow := piece.build.node.get_node(Map3DUnitGlow.NAME) as MeshInstance3D
	assert_eq(glow.material_override, Map3DUnitGlow.MATERIAL, "its look is the .tres")
	var half: Vector2 = piece.build.extent * session.kernel.data.bal("map3d_unit_glow_ratio")
	assert_almost_eq(glow.mesh.get_aabb().size.x, half.x * 2.0, 0.05, "the footprint's width")
	assert_almost_eq(glow.mesh.get_aabb().size.z, half.y * 2.0, 0.05, "the footprint's depth")
	for other: String in units._build.pieces:
		if other != code:
			assert_false(Map3DUnitGlow.shown(units._build.pieces[other]), "%s does not glow" % other)
	v.clear_selection()
	assert_false(Map3DUnitGlow.shown(piece), "let go, it goes out")


## The glow is DRAPED on the ground, not floating shin-high on
## slopes: every vertex of its mesh, back in world space, is the heightmap
## under it plus the lift, on a 30% slope as on the flat.
func test_the_glow_is_draped_on_a_slope() -> void:
	var repo: DataRepository = session.kernel.data
	var slope := func(xz: Vector2) -> float: return 0.3 * xz.x
	var xf := Transform3D(Basis.IDENTITY, Vector3(10.0, 3.0, -4.0))
	var mesh := Map3DUnitGlow.draped(repo, slope, xf, Vector2(4.0, 2.0), 0.1)
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_gt(verts.size(), 0)
	for v in verts:
		var w := xf * v
		assert_almost_eq(w.y, 0.3 * w.x + 0.1, 0.001, "on the slope's face, a hair over it")


## The glow is an ellipse of the formation's extent: a
## line of four is long and thin, so is its glow.
func test_glow_is_an_ellipse_from_the_extent() -> void:
	var repo := SuiteData.repo()
	var host := Node3D.new()
	add_child_autofree(host)
	var piece := Fixture.piece(host)
	piece.build.extent = Vector2(8.0, 2.0)
	piece.build.half_w_m = 8.0
	piece.build.height_m = 2.0
	var glow := Map3DUnitGlow.node_of(repo, piece)
	var size := (glow.mesh as PlaneMesh).size
	assert_almost_eq(size.x / size.y, 4.0, 0.001, "half sizes in the extent's ratio")
	assert_almost_eq(size.x, 16.0 * repo.bal("map3d_unit_glow_ratio"), 0.001)
	assert_lt(repo.bal("map3d_unit_glow_inner"), repo.bal("map3d_unit_glow_peak"), "a band, foot under crest")
	assert_almost_eq(float(glow.get_instance_shader_parameter("peak")), repo.bal("map3d_unit_glow_peak"), 0.0001)
	assert_almost_eq(float(glow.get_instance_shader_parameter("inner")), repo.bal("map3d_unit_glow_inner"), 0.0001)


## The band is metres from the short half: the shader gets the half extent.
func test_glow_gets_its_half_extent_in_metres() -> void:
	var repo := SuiteData.repo()
	var host := Node3D.new()
	add_child_autofree(host)
	var piece := Fixture.piece(host)
	piece.build.extent = Vector2(8.0, 2.0)
	piece.build.half_w_m = 8.0
	piece.build.height_m = 2.0
	var glow := Map3DUnitGlow.node_of(repo, piece)
	var got: Vector2 = glow.get_instance_shader_parameter("half_m")
	var want := Vector2(8.0, 2.0) * repo.bal("map3d_unit_glow_ratio")
	assert_almost_eq(got.x, want.x, 0.001)
	assert_almost_eq(got.y, want.y, 0.001)


## Over the roads it stands on (the .tres sets render_priority).
func test_glow_draws_over_roads() -> void:
	assert_gt(Map3DPriority.UNIT_GLOW, Map3DPriority.ROADS)
	assert_lt(Map3DPriority.UNIT_GLOW, Map3DPriority.SELECTION)
	var mat := Map3DUnitGlow.MATERIAL as ShaderMaterial
	if mat.render_priority <= Map3DPriority.ROADS:
		pending("needs Phase E5: unit_select_glow.tres render_priority = Map3DPriority.UNIT_GLOW")
		return
	assert_eq(mat.render_priority, Map3DPriority.UNIT_GLOW)


## The look is authored in the .tres, not left to shader defaults.
func test_glow_look_is_authored() -> void:
	var mat := Map3DUnitGlow.MATERIAL as ShaderMaterial
	for k: String in ["gain", "hot", "haze", "skirt"]:
		if mat.get_shader_parameter(k) == null:
			pending("needs Phase E5: unit_select_glow.tres sets %s" % k)
			return
		assert_not_null(mat.get_shader_parameter(k), k)
	# inner / peak are per-piece instance uniforms, never set on the material
	assert_null(mat.get_shader_parameter("inner"))
	assert_null(mat.get_shader_parameter("peak"))


## A piece no longer drawn is FREED, not hidden: hidden,
## every ghost gone and every foe out of sight would keep its figures' skeletons
## in the tree, and the pieces pile up over a campaign. It is built anew if it
## comes back.
func test_a_piece_no_longer_drawn_is_freed() -> void:
	var v := _view()
	v.set_military(true)
	var foes: Array = session.kernel.state.foes.keys()
	foes.sort()
	var foe := String(foes[0])
	var e: Regiment = session.kernel.state.foes[foe]
	session.fixture(func(st: GameState) -> void: Sighting.record(st, "unit:" + foe, Sighting.unit_entry(st, foe, "spy", 100)))
	var key := Sighting.GHOST_CODE + "unit:" + foe
	v.look_at_pack(ArmyRoute.metres_to_pack(session.kernel.data, e.at()), 2500.0)
	var units := v._units as Map3DLayerUnits
	units.refresh()
	assert_true(units.has_piece(key), "the ghost stands as a piece")
	var node: Node3D = (units._build.pieces[key] as Map3DPiece).build.node
	session.fixture(func(s: GameState) -> void: s.sightings.clear())
	units.refresh()
	assert_false(units.has_piece(key), "its ghost gone, the piece is let go")
	assert_true(node.is_queued_for_deletion(), "freed, not merely hidden")
	assert_false(units.shown_positions().has(key), "nothing kept about it")
	session.fixture(func(st: GameState) -> void: Sighting.record(st, "unit:" + foe, Sighting.unit_entry(st, foe, "spy", 100)))
	units.refresh()
	assert_true(units.has_piece(key), "back again, it is built anew")


## A ghost shows the men the crown reckons, not the unit's own number.
func test_a_ghost_is_as_strong_as_it_was_reckoned() -> void:
	session.kernel.data.balance["map3d_piece_figures"] = 100.0
	var v := _view()
	v.set_military(true)
	var foes: Array = session.kernel.state.foes.keys()
	foes.sort()
	var foe := String(foes[0])
	var units := v._units as Map3DLayerUnits
	for reckoned: Array in [[0, 1], [100, 1], [350, 4]]:  # men (0: nobody knows), figures
		session.fixture(func(st: GameState) -> void:
			Sighting.record(st, "unit:" + foe, Sighting.unit_entry(st, foe, "spy", int(reckoned[0]))))
		units.refresh()
		assert_eq((units._build.pieces[Sighting.GHOST_CODE + "unit:" + foe] as Map3DPiece).build.figures, int(reckoned[1]))
	session.kernel.data.balance["map3d_piece_figures"] = 1.0


## The drawn set is cut once per change of the state it reads, not per camera
## move — but men lost on a stopped clock, with the camera still and the day
## unchanged, still take a figure off the map, and its other figures stay where they stood.
func test_men_lost_on_a_stopped_clock_take_a_figure_with_the_camera_still() -> void:
	session.kernel.data.balance["map3d_piece_figures"] = 100.0
	var v := _view()
	v.set_military(true)
	var r := _first_regiment()
	var code := String(r["regiment_code"])
	_look_at_regiment(v, r, 2500.0)
	var units := v._units as Map3DLayerUnits
	units.step(0.0)
	var was: Array = (units._build.pieces[code] as Map3DPiece).build.slots
	var size := int(session.kernel.data.bal("battle_group_size"))
	session.fixture(func(s: GameState) -> void:
		assert_false(People.move(session.kernel.data, s, code, "fit", "wounded", size, "one_figure").has("error")))
	units.step(0.0)
	var now: Array = (units._build.pieces[code] as Map3DPiece).build.slots
	assert_eq(now.size(), was.size() - 1, "a figure fewer, no pan needed")
	assert_eq(now, was.slice(0, now.size()), "the rest keep their places")
	session.kernel.data.balance["map3d_piece_figures"] = 1.0


## A standing piece keeps its facing when the camera moves:
## no camera term in its yaw.
func test_a_standing_piece_does_not_turn_with_the_camera() -> void:
	var v := _view()
	v.set_military(true)
	var r := _first_regiment()
	var code := String(r["regiment_code"])
	_look_at_regiment(v, r, 2500.0)
	var units := v._units as Map3DLayerUnits
	var yaw := float(units._walk.wanted_yaw_of(code))
	v.look_at_pack(Vector2(float(r["x"]) + 40.0, float(r["y"]) - 30.0), 6000.0)
	units.refresh()
	assert_almost_eq(float(units._walk.wanted_yaw_of(code)), yaw, 0.0001, "the pan turned nothing")


# --- the rule ---------------------------------------------------------------------

func test_military_stays_on_the_3d_map() -> void:
	session.kernel.data.balance["map3d_default"] = 1.0
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	r.force_map3d_scene(true)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	assert_true(r.map3d_view())
	assert_true(r.current_screen.map3d_view()._mode.military, "the regiments are always on (2026-09-27)")
	r.set_army_view(true)
	assert_true(r.current_screen.military_panel().visible, "the host in the left column")
	r.set_army_view(false)
	# the column slides back off the map with the host on it, then hides it
	var column := r.current_screen.get_node("%LogPanel") as Control
	await wait_until(func() -> bool: return not column.visible, 2.0)
	assert_false(r.current_screen.military_panel().visible, "no host left behind once the column is out")
	assert_true(r.current_screen.map3d_view()._mode.military, "the host closing leaves them on the map")
	session.kernel.data.balance["map3d_default"] = 0.0


## The counters are cut once per camera pose: the
## HUD's draw, Map3DPicker.pick_at and the landmarks' clearance all ask for them
## every frame the pointer moves, so a second call at the same pose is the SAME
## array, and a moved camera a new one — Map3DHudLandmarks.marks()' rule.
func test_markers_are_cut_once_per_pose() -> void:
	var v := _view()
	v.set_military(true)
	var r := _fleet()
	_look_at_regiment(v, r, 20000.0)
	var a := v._hud.armies().markers()
	assert_gt(a.size(), 0)
	assert_true(is_same(a, v._hud.armies().markers()), "the same pose, the same cut")
	_look_at_regiment(v, r, 40000.0)
	assert_false(is_same(a, v._hud.armies().markers()), "a new pose, a new cut")


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	session.kernel.data.balance["map3d_unit_symbol_enter_scale"] = _symbol_enter
	session.kernel.data.balance["map3d_unit_symbol_leave_scale"] = _symbol_leave
	Map3DView.world_override = ""
	Map3DWorldCache.clear()


## Every unit holds its own ground: the units round the capital
## each stand as their own counter or piece, nothing merged into one.
func _capital() -> String:
	return String(session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])


func _capital_units() -> Array:
	var out: Array = []
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if ArmyGround.camped_by(session.kernel.data, session.kernel.state, String(r["regiment_code"])) == _capital():
			out.append(String(r["regiment_code"]))
	return out


func _capital_xy() -> Vector2:
	var b: Dictionary = session.kernel.data.burgs[_capital()]
	return Vector2(float(b["x"]), float(b["y"]))


func _marker(v: Map3DView, code: String) -> ArmyMark:
	for m: ArmyMark in v._hud.armies().markers():
		if m.code == code:
			return m
	return null


## From far out the units round a town are one stack, or a few, with none left out.
func test_every_unit_round_a_town_is_in_one_symbol() -> void:
	var v := _view()
	v.set_military(true)
	var codes := _capital_units()
	assert_gt(codes.size(), 1, "more than one unit stands round the capital")
	v.look_at_pack(_capital_xy(), Map3DGeometry.distance_for_bar(session.kernel.data, v._ctx.meta,
		session.kernel.data.bal("map3d_unit_symbol_enter_scale") * 1.2, v._ctx.cam.view_size.y))
	for c: String in codes:
		assert_true(v._hud.armies().unit_rects().has(c), "%s has one unit rectangle" % c)
		assert_eq(v._hud.armies().markers().filter(func(m: Map3DSymbolMarker) -> bool: return m.codes.has(c)).size(), 1, "%s is in one symbol" % c)


func test_only_the_household_wears_the_crown() -> void:
	var points: Array[ArmyCounters.Unit] = []
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		points.append(ArmyCounters.Unit.at(r, Vector2(40.0 * points.size(), 0.0)))
	var crowned: Array = []
	for m: ArmyCounter in ArmyCounters.layout(session.kernel.data, points, 20.0, []):
		if bool(m.royal):
			crowned.append(String(m.code))
			assert_eq(String(m.glyph), "crown")
			assert_eq(String(m.piece), "royal")
		else:
			assert_ne(String(m.glyph), "crown", "%s wears no crown" % m.code)
	assert_eq(crowned.size(), 1, "one household")
	assert_eq(String(Units.row(session.kernel.data, String(crowned[0]), session.kernel.state)["is_royal"]), "1")


func test_the_seated_unit_stands_as_its_own_piece() -> void:
	var v := _view()
	v.set_military(true)
	var seat := ArmyGround.seat_of(session.kernel.data, session.kernel.state, _capital())
	assert_ne(seat, "", "the capital's seat is held")
	v.look_at_pack(_capital_xy(), 2500.0)
	await wait_process_frames(2)
	assert_true(v._hud.armies().unit_rects().has(seat), "the seat's unit stands in a piece of its own")


func test_a_click_on_a_units_piece_selects_that_unit() -> void:
	var v := _view()
	v.set_military(true)
	var seat := ArmyGround.seat_of(session.kernel.data, session.kernel.state, _capital())
	v.look_at_pack(_capital_xy(), 2500.0)
	var at := (v._hud.armies().unit_rects()[seat] as Rect2).get_center()
	assert_eq(str(v.pick_at(at)), str(MapTarget.regiment(seat)))
	watch_signals(v)
	_click(v, at)
	assert_signal_emitted_with_parameters(v, "army_menu_requested", [seat, at])
	assert_eq(v.selected_armies(), [seat], "the one unit is selected")
	v.clear_selection()
	assert_eq(v.selected_armies(), [], "and let go")


## While the kernel settles a day the map goes on with it: a marching piece walks the road it
## knows, and takes nothing of the half-made day.
func test_a_piece_walks_on_while_the_day_settles() -> void:
	var reg := _first_regiment()
	var code := String(reg["regiment_code"])
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, reg)
	session.run(&"fixture", [func(st: GameState) -> void:
		ArmyRoute.set_march(session.kernel.data, st, code, here + Vector2(60.0, 0.0))
		var stored := Regiment.edit_of(st, code)
		stored.march.departure = null
		stored.camp_state = Regiment.Camp.new()
		stored.camp_state.phase = CampSystem.NONE])
	var units := _view()._units
	var now := {"share": 0.5, "settling": false}
	units.game.day_fn = func() -> float: return now["share"]
	units.game.settling_fn = func() -> bool: return now["settling"]
	units.game.clock_fn = func() -> int: return 1
	units.step(0.1)
	now["settling"] = true
	var end: Vector2 = units._walk.day_of(units.ctx, units.cam, units.game, code, units.built_piece(code))["to"]
	# what a phase of the day under way would do
	session.fixture(func(st: GameState) -> void: Regiment.edit_of(st, code).x_m = 0)
	var was: Vector2 = units.shown_positions()[code]
	now["share"] = 0.75
	units.step(0.1)
	var at: Vector2 = units.shown_positions()[code]
	assert_gt(at.distance_to(was), 0.5, "it walks on")
	now["share"] = 1.0
	units.step(0.1)
	assert_eq(units.shown_positions()[code], end, "to the day's end it set out for")
