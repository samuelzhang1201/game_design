extends SessionTest
## Map3DPicker and Map3DSelection: the pick and the hover
## are one script, the selection another; the view re-emits their signals
## under its own names, so the screens change nothing.

const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_picker").path_join("test_map3d_picker_world.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


## The HUD's counters, counting how often the picker reads their geometry.
class CountedArmies extends Map3DHudArmies:
	var marker_calls := 0
	var marks: Array = []
	func markers() -> Array:
		marker_calls += 1
		return marks
	func unit_rects() -> Dictionary:
		var out: Dictionary = {}
		for marker: ArmyMark in markers(): out[marker.code] = marker.rect
		return out


## A regiment's mark on screen (a counted counter's).
static func _mark(code: String, rect: Rect2) -> ArmyMark:
	var m := ArmyMark.new()
	m.code = code
	m.rect = rect
	m.pos = rect.get_center()
	return m


## A HUD whose counters are the counted ones; its other pieces are the real view's.
class CountedHud extends Map3DHud:
	var counted := CountedArmies.new()
	var real: Map3DHud
	func armies() -> Map3DHudArmies: return counted
	func badges() -> Map3DHudBadges: return real.badges()
	func landmarks() -> Map3DHudLandmarks: return real.landmarks()
	func battles() -> Map3DHudBattles: return real.battles()


## The picker reading the counted HUD with the regiments far out (symbols).
func _counted_picker(real_view: Map3DView) -> CountedArmies:
	var hud := CountedHud.new()
	hud.real = real_view._hud
	autofree(hud)
	autofree(hud.counted)
	var mode := Map3DDisplayMode.new()
	mode.symbols = true
	real_view._picker.hud = hud
	real_view._picker.mode = mode
	hud.counted.marks = [_mark("sample", Rect2(20, 20, 10, 10))]
	return hud.counted


## The camera of a view over the sky: no ray meets the ground.
class NoGroundCamera extends Map3DCameraView:
	var ground_calls := 0
	func ground_at(_pos: Vector2) -> Variant:
		ground_calls += 1
		return null


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()


func _view() -> Map3DView:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func _capital() -> String:
	return session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")].capital_burg


func test_the_picker_picks_what_the_view_picks() -> void:
	var v := _view()
	var picker := v._picker
	assert_not_null(picker)
	# the units' pieces stand round their towns and one may cover
	# the view's middle: this asks about the town, so the layer is off
	v.set_military(false)
	var at := v.size * 0.5
	assert_eq(str(picker.pick_at(at)), str(v.pick_at(at)))
	assert_eq(str(picker.pick_at(at)), str(MapTarget.burg(_capital())), "the capital sits mid-view")


func test_the_selection_speaks_through_the_views_signals() -> void:
	var v := _view()
	var sel := v._selection
	assert_not_null(sel)
	watch_signals(v)
	var province := session.kernel.data.burgs[_capital()].province_code
	sel.select(MapTarget.province(province))
	assert_eq(str(get_signal_parameters(v, "object_selected")[0]), str(MapTarget.province(province)))
	assert_eq(v._selection.target.code, province)
	assert_not_null(v._lines.line_mesh("Selection"))
	v.clear_selection()
	assert_signal_emitted_with_parameters(v, "object_selected", [null])
	assert_null(v._lines.line_mesh("Selection"))


func test_the_hover_signals_through_the_view() -> void:
	var v := _view()
	watch_signals(v)
	v._picker.hover_pick(MapTarget.burg(_capital()), v.size * 0.5)
	assert_signal_emitted(v, "country_hovered")
	assert_ne(v._picker.hover_tooltip(), "")
	assert_eq(v._picker.hovered_kingdom(), v._picker.hovered_kingdom())


## A town is still clickable inside the no-dot gap:
## between map3d_house_view_m (9 km, houses stop) and the dot's
## near threshold (Map3DGeometry.settlement_dot_min_view_m — a SHARE of the
## reachable range), a settlement
## is marked by nothing but its ground patch — picking must not depend on a
## dot that is not drawn there. The probe point is the gap's own midpoint,
## not a hardcoded distance, since the threshold moves with the view.
func test_a_town_is_still_clickable_with_no_dot_shown_in_the_no_dot_gap() -> void:
	var v := _view()
	var code := ""
	for c: String in session.kernel.data.burgs:
		if session.kernel.data.burgs[c].group == "town":
			code = c
			break
	assert_ne(code, "", "the pack has a town")
	var burg := session.kernel.data.burgs[code]
	var house_m: float = session.kernel.data.bal("map3d_house_view_m")
	var ctx := v.context()
	var min_m := Map3DGeometry.settlement_dot_min_view_m(session.kernel.data, ctx.meta, ctx.cam.view_size.y)
	assert_gt(min_m, house_m, "the fixture's no-dot gap must be non-empty")
	var ring_m := session.kernel.data.map3d_settlements[burg.group].max_view_m * Map3DLayerSettlements.fade_start()
	var far_m := minf(min_m, ring_m)
	assert_gt(far_m, house_m, "the invisible-dot probe remains inside the town's pickable range")
	var probe := (house_m + far_m) * 0.5
	assert_lt(probe, min_m)
	v.look_at_pack(burg.at, probe)
	assert_eq(str(v.pick_at(v.size * 0.5)), str(MapTarget.burg(code)))


## He has no box on screen then; it is not a change to draw, frame after frame.
func test_a_courier_behind_the_camera_asks_for_no_redraw() -> void:
	var v := _view()
	var code: String = MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state) \
		.filter(func(r: Unit) -> bool: return CourierSystem.carries_orders(r))[0]["regiment_code"]
	session.fixture(func(st: GameState) -> void: CourierSystem.dispatch(session.kernel.data, st, CourierKind.ORDINARY, code,
		CourierOrder.new("ARMY_GARRISON")))
	var layer := v.get_node("Viewport/World/Couriers") as Map3DLayerCouriers
	assert_true(layer.step(0.0), "a new courier")
	var at: Vector2 = layer.shown_positions().values()[0]
	var camera := v.context().cam.camera
	camera.look_at_from_position(Vector3(at.x, 2000.0, at.y + 3000.0), Vector3(at.x, 1000.0, at.y + 9000.0))
	layer.refresh()
	assert_eq(layer.screen_rects().size(), 0, "behind the camera")
	assert_false(layer.step(0.0))
	session.fixture(func(st: GameState) -> void: st.couriers.clear())
	assert_true(layer.step(0.0), "he is gone")
	assert_false(layer.step(0.0))


## A loaded map is handed to its new screen outside the tree, and sized before it is back in: the
## camera has no place to measure from then, and he is placed as the map is shown again.
func test_couriers_are_not_placed_while_the_map_is_out_of_the_tree() -> void:
	var v := _view()
	var code: String = MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state) \
		.filter(func(r: Unit) -> bool: return CourierSystem.carries_orders(r))[0]["regiment_code"]
	session.fixture(func(st: GameState) -> void: CourierSystem.dispatch(session.kernel.data, st, CourierKind.ORDINARY, code,
		CourierOrder.new("ARMY_GARRISON")))
	var layer := v.get_node("Viewport/World/Couriers") as Map3DLayerCouriers
	layer.refresh()
	var boxes := layer.screen_rects()
	assert_eq(boxes.size(), 1)
	var parent := v.get_parent()
	parent.remove_child(v)
	layer.refresh()
	assert_same(layer.screen_rects(), boxes, "no place is asked of a camera out of the tree")
	parent.add_child(v)
	layer.refresh()
	assert_eq(layer.shown_positions().size(), 1, "and he is on the road again with the map")
	session.fixture(func(st: GameState) -> void: st.couriers.clear())


## A courier not yet ridden waits in the capital, and a click
## there opens the capital, not him; once he is on the road he ranks before
## the settlements again. His real rect, laid over the capital's own point.
func test_a_waiting_courier_yields_the_click_to_the_town_under_him() -> void:
	var v := _view()
	v.set_military(false)  # this comparison is courier versus town; symbol picking has its own test
	var code := ""
	for r: Unit in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if CourierSystem.carries_orders(r):
			code = r.regiment_code
			break
	var c: Courier = session.fixture(func(st: GameState) -> Variant: return CourierSystem.dispatch(session.kernel.data, st, CourierKind.ORDINARY, code,
		CourierOrder.new("ARMY_GARRISON")))
	var layer := v.get_node("Viewport/World/Couriers") as Map3DLayerCouriers
	var at := Vector2.ZERO
	for mark: Map3DCameraView.SettlementMark in v.context().cam.shown_settlements():
		if mark.code == _capital():
			at = mark.screen
	for days in [0, 1]:
		session.fixture(func(st: GameState) -> void: Courier.edit_of(st, c.id).days = days)
		layer.refresh()
		var entry: Map3DCourierBox = v._couriers.screen_rects()[c.id]
		assert_eq(entry.waiting, days == 0)
		entry.rect = Rect2(at - entry.rect.size * 0.5, entry.rect.size)
		assert_eq(str(v.pick_at(at)), str(MapTarget.burg(_capital()) if days == 0 \
			else MapTarget.courier(c.id)))
	session.fixture(func(s: GameState) -> void: s.couriers.clear())


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()


func test_one_symbol_pick_reads_marker_geometry_once() -> void:
	var real_view := _view()
	var counted := _counted_picker(real_view)
	var picker := real_view._picker
	var result := picker.pick_at(real_view.size * 0.5)
	assert_eq(counted.marker_calls, 1, "one hover reuses the same admitted marker geometry")
	assert_eq(result.kind, MapTarget.Kind.BURG)


func test_overlapping_symbols_pick_the_top_painted_unit_on_land_and_off_terrain() -> void:
	var real_view := _view()
	var at := real_view.size * 0.5
	assert_not_null(real_view.context().cam.ground_at(at), "first probe is over terrain")
	var counted := _counted_picker(real_view)
	counted.marks = [_mark("covered", Rect2(at - Vector2(10, 10), Vector2(20, 20))),
		_mark("top", Rect2(at - Vector2(5, 5), Vector2(20, 20)))]
	var picker := real_view._picker
	assert_eq(str(picker.pick_at(at)), str(MapTarget.regiment("top")), "later ink covers earlier ink")
	assert_eq(counted.marker_calls, 1, "overlap resolution reads geometry only once")
	var real_cam := real_view.context().cam
	var sky := NoGroundCamera.new(real_view.context(), real_view._qual)
	sky.camera = real_cam.camera
	sky.view_size = real_cam.view_size
	assert_null(sky.ground_at(at))
	sky.ground_calls = 0
	picker.cam = sky
	counted.marker_calls = 0
	assert_eq(str(picker.pick_at(at)), str(MapTarget.regiment("top")), "visible ink remains pickable off terrain")
	assert_eq(counted.marker_calls, 1)
	assert_eq(sky.ground_calls, 0, "symbol hit precedes terrain lookup")
	assert_eq((counted.marks[0] as ArmyMark).code, "covered", "picking must not reorder the paint list")
	picker.cam = real_cam
	picker.hud = real_view._hud
	picker.mode = real_view._mode


## Round a town the camps' pieces
## overlap on screen — the near piece's box covers the far one's figures — so
## picking the box whose CENTRE is nearest would often leave a camped regiment
## beside its town unclickable.
## A click on one of its figures picks it whenever no other regiment's
## figure stands nearer the camera on that ray, never the town under it.
func test_a_figure_clicked_picks_its_own_regiment_round_a_town() -> void:
	var v := map_view(_fixture)
	v.size = Vector2(1600, 900)
	add_child_autofree(v)
	v.activate()
	var cam := v.context().cam.camera
	var sc := v.context().cam.viewport_px_scale()
	var units := v.get("_units") as Map3DLayerUnits
	var me := session.kernel.data.resolve_realm("player_realm")
	var towns: Array = session.kernel.state.town_seat.keys().filter(func(t: String) -> bool:
		return Units.realm_of(session.kernel.data, String(session.kernel.state.town_seat[t]), session.kernel.state) == me)
	towns.sort()
	var camped := 0
	var clicked := 0
	for dist: float in [3000.0, 8000.0]:
		for town: String in towns:
			var b := session.kernel.data.burgs[town]
			v.look_at_pack(b.at, dist)
			await wait_process_frames(3)
			var tally := _click_figures(v, me, cam, sc, units)
			camped += tally[0]
			clicked += tally[1]
	assert_gt(camped, towns.size(), "the realm's towns have regiments camped round them")
	assert_gt(clicked * 3, camped, "their figures were clicked")


## [camped pieces, figures clicked] of kingdom `me`'s in the current frame.
func _click_figures(v: Map3DView, me: String, cam: Camera3D, sc: float, units: Map3DLayerUnits) -> Array:
	var rects := v._hud.armies().unit_rects()
	var camped := 0
	var clicked := 0
	for code: String in rects:
		var town := ArmyGround.camped_by(session.kernel.data, session.kernel.state, code)
		if town == "" or Units.realm_of(session.kernel.data, code, session.kernel.state) != me:
			continue
		camped += 1
		for mi: MeshInstance3D in Map3DUnits.meshes(units.built_piece(code).build.node):
			if not mi.is_visible_in_tree() or mi.skin == null or "_" in String(mi.name):
				continue  # a figure's body, not its gear
			var centre := (mi.global_transform * mi.get_aabb()).get_center()
			var px := cam.unproject_position(centre)
			if cam.is_position_behind(centre) or not Rect2(Vector2.ZERO, v.size * sc).has_point(px):
				continue  # off the screen: nothing to click
			var from := cam.project_ray_origin(px)
			var dir := cam.project_ray_normal(px)
			var own := _first_on_ray(units.built_piece(code), from, dir)
			var hidden := false
			for other: String in rects:
				hidden = hidden or (other != code and _first_on_ray(units.built_piece(other), from, dir) < own)
			if hidden:
				continue  # another regiment's figure is drawn over this one here
			clicked += 1
			assert_eq(str(v.pick_at(px / sc)), str(MapTarget.regiment(code)), "%s's figure is clicked" % code)
	return [camped, clicked]


func _first_on_ray(piece: Map3DPiece, from: Vector3, dir: Vector3) -> float:
	var best := INF
	for mi: MeshInstance3D in Map3DUnits.meshes(piece.build.node) if piece != null else []:
		var box := mi.get_aabb()
		if mi.has_meta(Map3DCommanderRider.PICK_TOP):  # the air round a commander's banner is not him
			box.size.y = minf(box.size.y, float(mi.get_meta(Map3DCommanderRider.PICK_TOP)) - box.position.y)
		var hit: Variant = (mi.global_transform * box).intersects_ray(from, dir) if mi.is_visible_in_tree() else null
		if hit != null:
			best = minf(best, from.distance_to(hit as Vector3))
	return best


func test_a_click_on_a_fighting_figure_picks_its_unit() -> void:
	# two units in their fight, their boxes overlapping on screen; the soldier under the click names his
	var figures := {"A": [Rect2(0, 0, 10, 20), Rect2(40, 0, 10, 20)], "B": [Rect2(20, 0, 10, 20)]}
	assert_eq(Map3DPicker.figure_at(figures, Vector2(25, 10)), "B", "inside only B's soldier")
	assert_eq(Map3DPicker.figure_at(figures, Vector2(45, 10)), "A")
	assert_eq(Map3DPicker.figure_at(figures, Vector2(35, 10)), "", "between soldiers: none (the unit boxes decide)")


func test_the_nearer_figure_wins() -> void:
	var figures := {"A": [Rect2(0, 0, 10, 20)], "B": [Rect2(4, 6, 10, 20)]}
	assert_eq(Map3DPicker.figure_at(figures, Vector2(6, 10)), "B", "the lower bottom edge stands nearer the camera")
	var tie := {"B": [Rect2(0, 0, 10, 20)], "A": [Rect2(2, 0, 10, 20)]}
	assert_eq(Map3DPicker.figure_at(tie, Vector2(5, 10)), "A", "a tie goes to the smaller code")


func test_a_piece_far_from_the_pointer_is_not_asked_figure_by_figure() -> void:
	var box := Rect2(100, 100, 40, 20)
	assert_true(Map3DPicker.may_meet(box, Vector2(120, 110), false), "over its box")
	assert_true(Map3DPicker.may_meet(box, Vector2(120, 65), false), "over its standard, above the box")
	assert_false(Map3DPicker.may_meet(box, Vector2(300, 110), false), "far beside it")
	assert_true(Map3DPicker.may_meet(box, Vector2(300, 110), true), "a battle's figures may stand anywhere")
