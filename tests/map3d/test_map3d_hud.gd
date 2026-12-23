extends SessionTest
## Map3DHud: the 3D map's scale bar and compass. Hand-computed values.

const RunDir := preload("res://tests/run_dir.gd")


func test_the_bar_takes_the_largest_round_distance_that_fits() -> void:
	# 1.5 km per px, 220 px at most: 330 km fits, the 1-2-5 step under it is 200 km.
	var bar := Map3DHud.scale_bar_for(1.5, 220.0, "km")
	assert_eq(bar["distance"], 200.0)
	assert_eq(bar["text"], "200 km")
	assert_almost_eq(float(bar["width_px"]), 200.0 / 1.5, 0.001)


func test_the_bar_reads_in_the_packs_own_unit() -> void:
	# 0.03 units per px * 220 = 6.6 -> 5, in whatever unit the pack names.
	assert_eq(Map3DHud.scale_bar_for(0.03, 220.0, "mi")["text"], "5 mi")
	assert_eq(Map3DHud.scale_bar_for(0.0, 220.0, "km"), {}, "nothing sensible fits")


func test_the_needle_turns_with_the_view() -> void:
	# yaw 90: the camera's right is north (Map3DGeometry.pose), so north
	# lies a quarter turn clockwise from screen-up.
	var basis := Map3DGeometry.pose(Vector3.ZERO, 1000.0, 90.0, -45.0).basis
	assert_gt(basis.x.dot(Vector3(0, 0, -1)), 0.99)
	assert_almost_eq(Map3DHud.needle_angle(90.0), PI * 0.5, 0.0001)
	assert_eq(Map3DHud.needle_angle(0.0), 0.0)


var _hud_fixture := RunDir.dir("map3d_hud").path_join("test_map3d_hud_world.tscn")
const HUD_WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func _hud_view() -> Map3DView:
	session.run(&"start_campaign", [42])
	var root := Node3D.new()
	root.set_meta("map3d_world", HUD_WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _hud_fixture)
	root.free()
	var v := map_view(_hud_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func test_the_hud_is_one_child_per_job_in_paint_order() -> void:
	var v := _hud_view()
	var names: Array = []
	for c: Node in v.get_node("Hud").get_children():
		names.append(String(c.name))
	# the paint ORDER of the pieces there are today; a new piece may come in anywhere
	var order := ["Labels", "Landmarks", "HeatLegend", "ManorBars", "Badges", "Strength", "Armies",
		"Couriers", "Backdrop", "ScaleBar", "Ruler", "Compass", "Needle"]
	var at := -1
	for piece: String in order:
		assert_gt(names.find(piece), at, piece + " is painted after the pieces before it")
		at = names.find(piece)
	assert_true(v.get_node("Hud/Labels") is Map3DHudLabels)
	assert_true(v.get_node("Hud/Needle") is Map3DHudNeedle)


func test_the_huds_getters_are_its_pieces() -> void:
	var v := _hud_view()
	var hud := v.get_node("Hud") as Map3DHud
	assert_same(hud.labels(), hud.piece("Labels"))
	assert_same(hud.landmarks(), hud.piece("Landmarks"))
	assert_same(hud.heat_legend(), hud.piece("HeatLegend"))
	assert_same(hud.manor_bars(), hud.piece("ManorBars"))
	assert_same(hud.badges(), hud.piece("Badges"))
	assert_same(hud.strength(), hud.piece("Strength"))
	assert_same(hud.armies(), hud.piece("Armies"))


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()


## The map stands open under the pause menu while the language changes: the legend, its tab and
## its rows, follows.
func test_the_legend_follows_a_change_of_language() -> void:
	var was := TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var hud := _hud_view().get_node("Hud") as Map3DHud
	var tab := hud.get_node("LegendTab") as Button
	assert_eq(tab.text, "Legend")
	hud.apply_military_mode(true, true, true)
	tab.button_pressed = true
	await wait_process_frames(3)
	DrawText.heard.clear()
	DrawText.listening = true
	TranslationServer.set_locale("zh")
	await wait_process_frames(3)
	assert_eq(tab.text, "图例")
	assert_has(DrawText.heard, "我方部队")
	assert_does_not_have(DrawText.heard, "Own unit")
	DrawText.listening = false
	DrawText.heard.clear()
	TranslationServer.set_locale(was)
