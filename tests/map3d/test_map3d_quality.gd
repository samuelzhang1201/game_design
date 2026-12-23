extends SessionTest
## Graphics tiers for ordinary machines:
## data/screens/ui/graphics_quality.csv read by Map3DQuality — pure: the row, the GPU
## detection, the saved setting.

const RunDir := preload("res://tests/run_dir.gd")
## In this run's own directory (tests/run_dir.gd), which no other suite deletes.
var _cfg := RunDir.dir("map3d_quality").path_join("settings.cfg")


func before_all() -> void:
	session.run(&"start_campaign", [42])


func after_each() -> void:
	if FileAccess.file_exists(_cfg):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_cfg))
	# test_the_pause_menu_remembers_the_tier writes the REAL settings file
	# (GameSettings.path, not _cfg); restore it here so a failing assert
	# mid-test can't leave it pinned at a tier.
	Map3DQuality.save_setting(GameSettings.path, Map3DQuality.AUTO)


func test_every_tier_has_a_row() -> void:
	for tier: String in Map3DQuality.TIERS:
		assert_true(session.kernel.data.graphics_quality.has(tier), tier)
	assert_eq(Map3DQuality.row(session.kernel.data, "nonsense"), Map3DQuality.row(session.kernel.data, "high"))


## high is today's look: every multiplier 1 (balance.csv's own steps at the
## window's resolution), the clouds and shadows balance.csv's, the HUD unthrottled.
func test_high_is_todays_look() -> void:
	var r := Map3DQuality.row(session.kernel.data, "high")
	for col: String in ["render_scale", "line_step_mul", "road_step_mul", "river_step_mul"]:
		assert_eq(Map3DQuality.num(r, col), 1.0, col)
	var world := (load(Map3DEnvironment.WORLD_SCENE) as PackedScene).instantiate()
	assert_eq(Map3DQuality.num(r, "clouds"), float((world.get_node("Clouds") as Map3DLayerClouds).max_clouds))
	assert_eq(Map3DQuality.num(r, "shadow_max_m"), (world.get_node("Sun") as Map3DSun).shadow_max_m)
	world.free()
	assert_eq(Map3DQuality.num(r, "hud_hz"), 0.0)


## A cheaper tier never draws a line, road or river in FINER steps than a dearer one.
func test_the_cheaper_tiers_take_longer_steps() -> void:
	for col: String in ["line_step_mul", "road_step_mul", "river_step_mul"]:
		var low := Map3DQuality.num(Map3DQuality.row(session.kernel.data, "low"), col)
		var med := Map3DQuality.num(Map3DQuality.row(session.kernel.data, "medium"), col)
		var high := Map3DQuality.num(Map3DQuality.row(session.kernel.data, "high"), col)
		assert_gte(low, med, col + ": low over medium")
		assert_gte(med, high, col + ": medium over high")


func test_detection_by_adapter_name() -> void:
	var cases := {
		["Intel(R) Iris(R) Xe Graphics", "Intel"]: "low",
		["Intel(R) UHD Graphics 620", "Intel"]: "low",
		["Intel(R) HD Graphics 520", "Intel"]: "low",
		["AMD Radeon(TM) Graphics", "AMD"]: "low",
		["AMD Radeon Vega 8 Graphics", "AMD"]: "low",
		["llvmpipe (LLVM 15.0.7, 256 bits)", "Mesa"]: "low",
		["Apple M1", "Apple"]: "medium",
		["Apple M3", "Apple"]: "medium",
		["NVIDIA GeForce GTX 1060 6GB", "NVIDIA"]: "medium",
		["NVIDIA GeForce MX450", "NVIDIA"]: "medium",
		["Apple M2 Pro", "Apple"]: "high",
		["Apple M5 Pro", "Apple"]: "high",
		["NVIDIA GeForce RTX 3060", "NVIDIA"]: "high",
		["NVIDIA GeForce GTX 1660 SUPER", "NVIDIA"]: "high",
		["AMD Radeon RX 6600", "AMD"]: "high",
		["AMD Radeon Pro 5500M", "AMD"]: "high",
		["Intel(R) Arc(TM) A770 Graphics", "Intel"]: "high",
		["", ""]: "high",
	}
	for k: Array in cases:
		assert_eq(Map3DQuality.detect(k[0], k[1]), cases[k], "%s" % [k])


func test_the_setting_overrides_the_detection() -> void:
	assert_eq(Map3DQuality.setting(_cfg), Map3DQuality.AUTO, "no file: auto")
	Map3DQuality.save_setting(_cfg, "low")
	assert_eq(Map3DQuality.setting(_cfg), "low")
	var was := Map3DQuality.forced
	Map3DQuality.forced = ""
	assert_eq(Map3DQuality.resolve(_cfg, "Apple M5 Pro", "Apple"), "low")
	Map3DQuality.save_setting(_cfg, Map3DQuality.AUTO)
	assert_eq(Map3DQuality.resolve(_cfg, "Apple M1", "Apple"), "medium")
	Map3DQuality.forced = was


func test_the_menu_cycles_auto_then_each_tier() -> void:
	assert_eq(Map3DQuality.next_setting("auto"), "low")
	assert_eq(Map3DQuality.next_setting("ultra"), "auto")


var _q_fixture := RunDir.dir("map3d_quality").path_join("test_map3d_quality_world.tscn")


func _q_view() -> Map3DView:
	var root := Node3D.new()
	root.set_meta("map3d_world", {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
		"pack_px": [2560, 929], "sea_y": 5.0})
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _q_fixture)
	root.free()
	var v := map_view(_q_fixture)
	# the authored scene fills its parent; pin the size these pixel counts assume
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	v.refresh_borders()
	return v


func test_a_lower_render_scale_renders_fewer_pixels() -> void:
	var v := _q_view()
	assert_eq(v.quality_tier(), "high")
	assert_eq(v._viewport.size, Vector2i(800, 450))
	v.set_quality("low")
	assert_eq(v._viewport.size, Vector2i(int(800 * 0.67), int(450 * 0.67)))
	assert_almost_eq(v.context().cam.viewport_px_scale(), 0.67, 0.0001)
	var ink := v._lines.line_mesh("Kingdoms").surface_get_material(0) as ShaderMaterial
	assert_almost_eq(float(ink.get_shader_parameter("width_px")),
		float(Map3DLayerLines.KINGDOM_INK.get_shader_parameter("width_px")) * 0.67, 0.0001,
		"screen widths follow the pixels")


func test_picks_round_trip_at_any_render_scale() -> void:
	var v := _q_view()
	for tier: String in ["high", "low"]:
		v.set_quality(tier)
		var c := v.context()
		var checked := 0
		for e: Dictionary in c.cam.projected_settlements():
			var p: Vector2 = e["screen"]
			if not bool(e["shown"]) or not Rect2(Vector2.ZERO, v.size).has_point(p):
				continue
			var hit: Variant = c.cam.ground_at(p)
			assert_not_null(hit)
			var w: Vector3 = e["world"]
			assert_almost_eq((hit as Vector3).x, w.x, 1.0, "%s at %s" % [e["code"], tier])
			assert_almost_eq((hit as Vector3).z, w.z, 1.0)
			checked += 1
			if checked >= 8:
				break
		assert_gt(checked, 0)
		var capital := String(session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])
		var burg: Dictionary = session.kernel.data.burgs[capital]
		v.set_military(false)  # the fleet lies at the capital; this is the town's pick
		v.look_at_pack(Vector2(float(burg["x"]), float(burg["y"])))
		assert_eq(v.pick_at(v.size * 0.5), {"kind": "burg", "code": capital}, tier)


func test_the_tier_reaches_clouds_steps_and_shadows() -> void:
	var v := _q_view()
	v.set_quality("low")
	var c := v.context()
	var low := Map3DQuality.row(session.kernel.data, "low")
	assert_almost_eq(v._qual.line_step(), session.kernel.data.bal("map3d_line_step_m") * Map3DQuality.num(low, "line_step_mul"), 0.01)
	session.clock.set_speed(1)
	v._process(0.1)
	assert_eq(v._clouds.count(), int(Map3DQuality.num(low, "clouds")), "the low tier's clouds over the whole map (2026-09-30)")
	session.clock.set_speed(0)
	assert_false((v.get_node("Viewport/World/Clouds/Shadows") as Node3D).visible)
	assert_false((v.get_node("Viewport/World/Sun") as DirectionalLight3D).shadow_enabled)
	v.set_quality("ultra")
	assert_eq(v._viewport.screen_space_aa, Viewport.SCREEN_SPACE_AA_SMAA)
	assert_true((v.get_node("Viewport/World/Sun") as DirectionalLight3D).shadow_enabled)


func test_a_throttled_hud_redraws_at_most_at_its_rate() -> void:
	var v := _q_view()
	var hud := v.get_node("Hud") as Map3DHud
	hud.hz = 30.0
	hud.refresh()
	hud._process(1.0)
	var n := hud.redraws
	hud.refresh()
	hud.refresh()
	hud._process(0.01)
	assert_eq(hud.redraws, n, "inside the interval the redraw waits")
	hud._process(0.05)
	assert_eq(hud.redraws, n + 1, "two moves, one redraw, once 1/30 s is past")


## A drag moves the camera before the frame, a marching or fighting piece asks again inside it:
## the HUD is drawn once for both.
func test_the_hud_is_drawn_once_a_frame_however_often_it_is_asked() -> void:
	var v := _q_view()
	var hud := v.get_node("Hud") as Map3DHud
	hud.hz = 0.0
	hud._process(0.0)
	var n := hud.redraws
	v.context().cam.camera_moved.emit()
	hud.refresh()
	assert_eq(hud.redraws, n, "asked, not yet drawn")
	hud._process(0.0)
	assert_eq(hud.redraws, n + 1)
	hud._process(0.0)
	assert_eq(hud.redraws, n + 1, "and not again while nothing asks")


func test_the_graphics_page_remembers_the_tier() -> void:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r.open_graphics_page()
	var button := r.graphics_page().find_child("GraphicsQuality", true, false) as Button
	assert_not_null(button)
	var before := r.settings().quality()
	button.pressed.emit()
	assert_eq(r.settings().quality(), Map3DQuality.next_setting(before))
	assert_eq(Map3DQuality.setting(GameSettings.path), r.settings().quality())
	assert_string_contains(button.text, "Quality")


## Forward+'s screen effects are per tier: low has no SSAO,
## only ultra has SSIL, and a tier can only take an effect away — with the
## sky's own switch off, no tier turns it on.
func test_a_tier_only_takes_effects_away() -> void:
	var sky := _sky(true)
	Map3DEnvironment.apply_effects_quality(sky, Map3DQuality.row(session.kernel.data, "low"))
	assert_false(sky.environment.ssao_enabled, "low: no SSAO")
	assert_false(sky.environment.ssil_enabled)
	assert_true(sky.environment.fog_enabled, "the haze stays on every tier")
	Map3DEnvironment.apply_effects_quality(sky, Map3DQuality.row(session.kernel.data, "high"))
	assert_true(sky.environment.ssao_enabled)
	var off := _sky(false)
	Map3DEnvironment.apply_effects_quality(off, Map3DQuality.row(session.kernel.data, "ultra"))
	assert_false(off.environment.ssao_enabled, "the sky's own switch off wins over every tier")
	sky.free()
	off.free()


func _sky(ssao: bool) -> Map3DSky:
	var sky := Map3DSky.new()
	sky.environment = Environment.new()
	sky.environment.ssao_enabled = ssao
	sky.remember()
	return sky


## High wears MSAA 4x and SSAO up close and
## SMAA without SSAO past map3d_close_effects_m; ultra as high (measured:
## keeping them far out costs ultra ~11 ms at 24 km).
func test_the_finishing_effects_are_spent_up_close() -> void:
	var vp := SubViewport.new()
	var sky := _sky(true)
	var env := sky.environment
	var high := Map3DQuality.row(session.kernel.data, "high")
	var edge := 4500.0
	var balance := session.kernel.data.balance
	var was: Variant = balance["map3d_close_effects_m"]
	balance["map3d_close_effects_m"] = edge
	Map3DCloseEffects.apply(session.kernel.data, vp, sky, high, edge * 0.5)
	assert_eq(vp.msaa_3d, Viewport.MSAA_4X, "up close: MSAA 4x")
	assert_eq(vp.screen_space_aa, Viewport.SCREEN_SPACE_AA_DISABLED)
	assert_true(env.ssao_enabled)
	Map3DCloseEffects.apply(session.kernel.data, vp, sky, high, edge * 2.0)
	assert_eq(vp.msaa_3d, Viewport.MSAA_DISABLED, "far out: no MSAA")
	assert_eq(vp.screen_space_aa, Viewport.SCREEN_SPACE_AA_SMAA, "but SMAA")
	assert_false(env.ssao_enabled, "and no SSAO")
	Map3DCloseEffects.apply(session.kernel.data, vp, sky, Map3DQuality.row(session.kernel.data, "ultra"), edge * 2.0)
	assert_eq(vp.msaa_3d, Viewport.MSAA_DISABLED, "ultra spends its MSAA up close too")
	assert_eq(vp.screen_space_aa, Viewport.SCREEN_SPACE_AA_SMAA, "with SMAA far out")
	assert_false(env.ssao_enabled, "and no SSAO")
	balance["map3d_close_effects_m"] = was
	vp.free()
	sky.free()


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()


## The 3D view's px per design px is the tier's render_scale of the window's,
## held under its max_px_scale: a Retina 3024x1964 window
## (min(3024/1280, 1964/720) = 2.3625 per design px) renders high at 1.8, a
## 1080p one (1.5) is untouched; ultra is capped too, never under high (measured:
## every Retina pixel reads ~13 ms near against a budget of 12.5).
func test_the_view_holds_its_pixels_under_the_tiers_cap() -> void:
	var high := {"render_scale": "1.0", "max_px_scale": "1.8"}
	assert_almost_eq(Map3DQuality.px_scale(high, 2.3625), 1.8, 0.0001, "Retina: capped")
	assert_almost_eq(Map3DQuality.px_scale(high, 1.5), 1.5, 0.0001, "1080p: under the cap")
	var low := {"render_scale": "0.67", "max_px_scale": "1.2"}
	assert_almost_eq(Map3DQuality.px_scale(low, 1.5), 1.005, 0.0001, "1080p low: 1.5 x 0.67")
	assert_almost_eq(Map3DQuality.px_scale(low, 2.3625), 1.2, 0.0001, "Retina low: capped")
	assert_almost_eq(Map3DQuality.px_scale({"render_scale": "1.0", "max_px_scale": ""}, 2.3625), 2.3625,
		0.0001, "no cap: the whole window")
	for tier: String in ["low", "medium", "high", "ultra"]:
		assert_gt(Map3DQuality.num(Map3DQuality.row(session.kernel.data, tier), "max_px_scale", 0.0), 0.0, tier + " is capped")
	assert_gte(Map3DQuality.num(Map3DQuality.row(session.kernel.data, "ultra"), "max_px_scale", 0.0),
		Map3DQuality.num(Map3DQuality.row(session.kernel.data, "high"), "max_px_scale", 0.0), "ultra draws no fewer pixels than high")


## The view asks as its pieces walk, before the HUD's own turn in the frame.
func test_the_hud_is_drawn_every_frame_something_moves() -> void:
	var v := _q_view()
	var hud := v.get_node("Hud") as Map3DHud
	hud.hz = 0.0
	hud.refresh()
	for i: int in 3:
		hud._process(0.016)
		assert_true(hud.is_processing(), "it waits for the next frame's asking")
		hud.refresh()
	hud._process(0.016)
	hud._process(0.016)
	assert_false(hud.is_processing(), "nothing asked: it stops")
