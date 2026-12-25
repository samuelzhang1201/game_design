extends SessionTest


func test_root_shot_frames_wait_for_overlay_startup() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	var root := GameRoot.new()
	autofree(shot)
	autofree(root)
	shot._root = root
	shot._process(0.016)
	assert_eq(shot._frames, 0, "startup must not consume scheduled input or capture frames")
	root._report_popup = MissiveReportPopup.new()
	root._report_popup.visible = false
	root.add_child(root._report_popup)
	root._overlays_made = true
	shot._process(0.016)
	assert_eq(shot._frames, 1, "the capture sequence begins once overlays exist")


func test_bare_screen_shot_frames_start_without_a_game_root() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	shot._process(0.016)
	assert_eq(shot._frames, 1)


## A talk's answers surface one by one: a shot taken on its frame would show a page that lacks some.
func test_the_shot_of_a_talk_waits_for_every_answer() -> void:
	session.run(&"start_campaign", [42])
	var levy := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"), "pitch_key": "raise_levies", "tradeoff": ""}
	var stage: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(stage)
	stage.start([ConversationBeats.OfMinister.of("char_marshal", "Levies?", [levy, levy])], TickReport.new())
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	shot._talk = stage
	shot._shot_frame = 1
	shot._process(0.016)
	assert_eq(shot._shot_frame, 2, "put off by a frame while an answer is to come")
	await wait_until(func() -> bool: return not shot._answers_to_come(), 2.0)
	assert_true(stage.reply_buttons().all(func(b: Button) -> bool: return b.visible))


func test_frozen_save_flags_reject_writers_and_missing_values() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	assert_true(shot.has_method("battle_save_options"), "named-save capture has a callable validation boundary")
	if not shot.has_method("battle_save_options"):
		return
	var valid := PackedStringArray(["--screen", "root", "--resolution", "1920x1080", "--still", "--battle-save", "/tmp/input.json"])
	assert_eq(shot.battle_save_options(valid).get("error", ""), "")
	for writer: String in ["--dev", "--quiet", "--battle-case", "--play-days", "--speed", "--bal", "--seed"]:
		var args := valid.duplicate()
		args.append(writer)
		args.append("1")
		assert_ne(shot.battle_save_options(args).get("error", ""), "", writer)
	for missing: String in ["--battle-save", "--group-evidence", "--out", "--at3d", "--zoom3d", "--set"]:
		var args := valid.duplicate()
		args.append(missing)
		assert_ne(shot.battle_save_options(args).get("error", ""), "", missing)
	assert_ne(shot.battle_save_options(PackedStringArray(["--group-evidence", "/tmp/out.json"])).get("error", ""), "")
	assert_ne(shot.battle_save_options(valid + PackedStringArray(["--out", "/tmp/input.json"])).get("error", ""), "")
	assert_ne(shot.battle_save_options(valid + PackedStringArray(["--group-evidence", "/tmp/input.json"])).get("error", ""), "")
	assert_ne(shot.battle_save_options(valid + PackedStringArray(["--set", "Game:state=0"])).get("error", ""), "")
	assert_ne(shot.battle_save_options(valid + PackedStringArray(["--set", "Units:ctx=0"])).get("error", ""), "")
	var default_collision := valid.duplicate()
	default_collision[default_collision.size() - 1] = "user://screen_snapshot.png"
	assert_ne(shot.battle_save_options(default_collision).get("error", ""), "", "default PNG must not overwrite the input")
	assert_ne(shot.battle_save_options(valid + PackedStringArray([
		"--out", "user://screen_snapshot.png", "--group-evidence",
		ProjectSettings.globalize_path("user://screen_snapshot.png")])).get("error", ""), "", "output aliases must not overwrite each other")

## A field battle of the one unit `code`, which holds the middle of its front and faces 90 degrees.
func _battle_of(code: String) -> Battle:
	return Battle.from_dict({"town": "", "place_x_m": 200, "place_y_m": 300, "att": [], "def": [code], "deployment_axis_deg": 90,
		"cells": {code: {"line": BattleCells.FRONT, "file": 0}}, "cells_version": 1})


func test_frozen_capture_checks_actual_nodes_and_unchanged_state() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	assert_true(shot.has_method("battle_capture_check"))
	if not shot.has_method("battle_capture_check"):
		return
	var repo := preload("res://tests/suite_data.gd").repo()
	var state := preload("res://tests/suite_data.gd").campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	preload("res://tests/kernel/personnel_helpers.gd").replace(repo, state, code, 1)
	Regiment.edit_of(state, code).x_m = 200
	Regiment.edit_of(state, code).y_m = 300
	state.battles.assign([_battle_of(code)])
	var ctx := Map3DContext.new(repo, {"pack_origin": [-100, 50], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var piece := Map3DBattleGroups.build(repo, Units.row(repo, code, state), Map3DBattleGroups.sample(ctx, ctx.game, code))
	add_child_autofree(piece.build.node)
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	var measured := {code: Map3DBattleGroups.evidence(piece)}
	assert_eq(shot.battle_capture_check(ctx, measured, "same", "same", {code: piece}).get("error", ""), "")
	assert_ne(shot.battle_capture_check(ctx, measured, "before", "after", {code: piece}).get("error", ""), "")
	assert_ne(shot.battle_capture_check(ctx, {}, "same", "same", {code: piece}).get("error", ""), "")
	measured[code][0]["xz_world"][0] += 1.0
	assert_ne(shot.battle_capture_check(ctx, measured, "same", "same", {code: piece}).get("error", ""), "")
	measured = {code: Map3DBattleGroups.evidence(piece)}
	measured[code][0]["yaw_rad"] += 0.1
	assert_ne(shot.battle_capture_check(ctx, measured, "same", "same", {code: piece}).get("error", ""), "")
	measured = {code: Map3DBattleGroups.evidence(piece)}
	Regiment.edit_of(state, code).x_m = 230
	assert_ne(shot.battle_capture_check(ctx, measured, "same", "same", {code: piece}).get("error", ""), "", "the figures stand where the unit no longer is")
	state.battles.assign([])
	assert_ne(shot.battle_capture_check(ctx, {}, "same", "same", {code: piece}).get("error", ""), "")

func test_a_save_with_no_battle_figure_is_rejected_before_world_startup() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	assert_true(shot.has_method("battle_capture_source"))
	if not shot.has_method("battle_capture_source"):
		return
	var repo := preload("res://tests/suite_data.gd").repo()
	var state := preload("res://tests/suite_data.gd").campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	preload("res://tests/kernel/personnel_helpers.gd").replace(repo, state, code, 1)
	var ctx := Map3DContext.new(repo, {})
	ctx.game.state_fn = func() -> GameState: return state
	assert_ne(shot.battle_capture_source(ctx).get("error", ""), "")
	state.battles.assign([_battle_of(code)])
	assert_eq(shot.battle_capture_source(ctx).get("error", ""), "")
	preload("res://tests/kernel/personnel_helpers.gd").replace(repo, state, code, 0)
	assert_ne(shot.battle_capture_source(ctx).get("error", ""), "", "a battle whose only unit has no fit man draws no figure")

func test_frozen_assets_are_loaded_or_fail_before_root_threads() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	assert_true(shot.has_method("battle_capture_warm"))
	if not shot.has_method("battle_capture_warm"):
		return
	assert_ne(shot.battle_capture_warm(["res://missing_frozen_capture_fixture.tres"]), "")
	assert_eq(shot.battle_capture_warm(["res://scenes/map3d/materials/unit_select_glow.tres"]), "")
	assert_gt(shot._held.size(), 0, "retain the loaded dependency until capture teardown")


func test_frozen_yaw_options() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	autofree(shot)
	var frozen := PackedStringArray(["--screen", "root", "--resolution", "1920x1080", "--still", "--battle-save", "/tmp/input.json"])
	for prefix: PackedStringArray in [PackedStringArray(), frozen]:
		assert_eq(shot.battle_save_options(prefix).get("error", ""), "")
		for yaw: String in ["0", "90", "180", "270"]:
			assert_eq(shot.battle_save_options(prefix + PackedStringArray(["--zoom3d", "400", "--yaw3d", yaw])).get("error", ""), "", yaw)
		for yaw: String in ["-1", "360", "nan", "inf", "", "north"]:
			assert_ne(shot.battle_save_options(prefix + PackedStringArray(["--zoom3d", "400", "--yaw3d", yaw])).get("error", ""), "", yaw)
		assert_ne(shot.battle_save_options(prefix + PackedStringArray(["--zoom3d", "400", "--yaw3d"])).get("error", ""), "")
		assert_ne(shot.battle_save_options(prefix + PackedStringArray(["--yaw3d", "90"])).get("error", ""), "")
		for zoom: String in ["0", "-1", "nan", "inf", "", "close"]:
			assert_ne(shot.battle_save_options(prefix + PackedStringArray(["--zoom3d", zoom])).get("error", ""), "", zoom)
		assert_ne(shot.battle_save_options(prefix + PackedStringArray(["--zoom3d"])).get("error", ""), "")


class CaptureRig extends Map3DCameraRig:
	var placed: Array = []
	func place(target_xz: Vector2, distance_m: float, yaw_deg: float) -> void:
		placed = [target_xz, distance_m, yaw_deg]


class CaptureView extends Map3DView:
	var capture_rig := CaptureRig.new()
	func _init() -> void:
		_rig = capture_rig
	func look_at_pack(pack_px: Vector2, at_distance: float = -1.0, _aside_px := Vector2.ZERO) -> void:
		_ctx.cam.target = pack_px
		_ctx.cam.distance = at_distance
	func look_at_home(at_distance: float) -> void:
		_ctx.cam.target = Vector2(10, 20)
		_ctx.cam.distance = at_distance


func test_frame_camera_applies_default_and_requested_yaw_without_state_writes() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	var view := CaptureView.new()
	autofree(shot)
	autofree(view)
	autofree(view.capture_rig)
	assert_true(shot.has_method("frame_camera"))
	if not shot.has_method("frame_camera"):
		return
	var repo := preload("res://tests/suite_data.gd").repo()
	var state := preload("res://tests/suite_data.gd").campaign(repo, 7)
	view._ctx = Map3DContext.new(repo, {})
	view._ctx.game.state_fn = func() -> GameState: return state
	var before := SaveLoad.state_hash(state)
	shot._zoom3d = 400.0
	shot.frame_camera(view)
	assert_eq(view.capture_rig.placed, [Vector2(10, 20), 400.0, 0.0])
	shot._yaw3d = 90.0
	shot._at3d = Vector2(30, 40)
	shot.frame_camera(view)
	assert_eq(view.capture_rig.placed, [Vector2(30, 40), 400.0, 90.0])
	assert_eq(SaveLoad.state_hash(state), before)


func test_frame_camera_preserves_missing_world_notice_path() -> void:
	var shot := load("res://tools/screens/snapshot_screen.gd").new() as Node
	var view := Map3DView.new()
	autofree(shot)
	autofree(view)
	shot._zoom3d = 400.0
	shot.frame_camera(view)
	assert_null(view._ctx, "a missing world has no bound camera context")
