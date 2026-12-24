extends SessionTest
## THE OPENING: after Take the Throne and before the prologue's narration the game plays
## its shots (data/screens/opening) on the title's living map; one key skips them; the
## narration follows either way, and at once where there is no living map to show them on.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")

var _shots: Array[Dictionary] = []
var _camera: Array[Dictionary] = []
var _black := 0.0


func before_each() -> void:
	var data := session.kernel.data
	_shots = data.opening_shots
	_camera = data.opening_camera
	_black = data.bal("opening_black_s")


func after_each() -> void:
	var data := session.kernel.data
	data.opening_shots = _shots
	data.opening_camera = _camera
	data.balance["opening_black_s"] = _black
	data.balance["map3d_default"] = 0.0
	FixtureWorld.close_in_views()


func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r


## A title whose living map is open, as on a machine with a built world.
func _live_title() -> GameRoot:
	Map3DView.world_override = FixtureWorld.save("opening")
	session.kernel.data.balance["map3d_default"] = 1.0
	session.run(&"start_campaign", [42])
	var r := _root()
	for i in 600:
		var menu := r.current_screen as MainMenu
		if menu != null and menu.living_realm() != null:
			return r
		await get_tree().process_frame
	fail_test("the title makes no map")
	return r


func _player(r: GameRoot) -> OpeningPlayer:
	for child: Node in r.get_children():
		if child is OpeningPlayer:
			return child
	return null


func _layer(view: Map3DView, layer: String) -> Node3D:
	return view.get_node("Viewport/World").get_node(layer) as Node3D


## Waits until `done` says so, a frame at a time; false when it never does.
func _until(done: Callable, frames := 900) -> bool:
	for i in frames:
		if done.call():
			return true
		await get_tree().process_frame
	return false


func _press(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = true
	get_viewport().push_input(key)


## The opening as two short shots of the first one's field, so a test sees it advance.
func _two_short_shots() -> void:
	var data := session.kernel.data
	var first := _shots[0]
	var shots: Array[Dictionary] = []
	var camera: Array[Dictionary] = []
	for code: String in ["one", "two"]:
		var shot := first.duplicate()
		shot.merge({"shot": code, "seconds": 0.2, "fade_in_s": 0.05, "fade_out_s": 0.05}, true)
		shots.append(shot)
		for key_row: Dictionary in _camera:
			if String(key_row["shot"]) == String(first["shot"]):
				var key := key_row.duplicate()
				key.merge({"shot": code, "at_s": minf(float(key_row["at_s"]), 0.2)}, true)
				camera.append(key)
	data.opening_shots = shots
	data.opening_camera = camera
	data.balance["opening_black_s"] = 0.05


func test_the_film_is_the_tables_rows() -> void:
	var film := OpeningFilm.of(session.kernel.data)
	assert_eq(film.shots.size(), _shots.size(), "a shot a row, in the rows' order")
	var shot := film.shots[0]
	assert_eq(shot.code, "first_light")
	assert_eq(shot.kind, OpeningFilm.KIND_MAP)
	assert_gt(shot.keys.size(), 1, "its camera has a path")
	var from := shot.keys[0]
	var to := shot.keys[1]
	var mid := shot.pose_at((from.at_s + to.at_s) * 0.5)
	assert_almost_eq(mid.along_m, (from.along_m + to.along_m) * 0.5, 0.001, "between two keys it moves evenly")
	assert_almost_eq(mid.tilt_deg, (from.tilt_deg + to.tilt_deg) * 0.5, 0.001)
	assert_eq(shot.pose_at(-1.0).along_m, from.along_m, "before the first key it stands")
	assert_eq(shot.pose_at(shot.seconds + 9.0).along_m, shot.keys[-1].along_m, "after the last it stands")
	assert_eq(shot.black_at(0.0), 1.0, "it opens out of black")
	assert_eq(shot.black_at(shot.seconds * 0.5), 0.0, "clear in the middle")
	assert_eq(shot.black_at(shot.seconds), 1.0, "and ends in black")


func test_without_a_living_map_the_prologue_follows_at_once() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.CONVERSATION, "the narration, two frames on as ever")
	await wait_process_frames(2)
	assert_null(_player(r), "nothing was shown, and nothing is left over it")


func test_the_shots_play_in_order_and_the_prologue_follows() -> void:
	_two_short_shots()
	var r: GameRoot = await _live_title()
	var realm := (r.current_screen as MainMenu).living_realm()
	var view := realm.view
	r.current_screen.start_requested.emit()
	assert_true(await _until(func() -> bool: return _player(r) != null), "the opening is put over the title")
	var player := _player(r)
	var seen: Array[int] = []
	var played := func() -> bool:
		if player.shot_index() >= 0 and not player.shot_index() in seen:
			seen.append(player.shot_index())
			assert_true(r.current_screen is MainMenu, "the reign is not laid while a shot plays")
		return r.state == GameShell.State.CONVERSATION
	assert_true(await _until(played), "the narration follows the last shot")
	assert_eq(seen, [0, 1] as Array[int], "each shot in its turn")
	assert_true(is_same((r.current_screen as ConversationScene).map3d_view(), view), "the first screen takes the title's map")
	assert_true(view.context().game.state() == session.kernel.state, "which draws the reign again, not the staged field")
	assert_true(await _until(func() -> bool: return not is_instance_valid(player)), "the black lifts and the player is gone")
	r.free()


func test_one_key_skips_it_from_the_first_moment() -> void:
	var r: GameRoot = await _live_title()
	r.current_screen.start_requested.emit()
	assert_true(await _until(func() -> bool: return _player(r) != null and _player(r).playing()))
	var player := _player(r)
	assert_eq(player.shot_index(), -1, "still going to black: no shot yet")
	_press(KEY_ESCAPE)
	assert_false(player.playing(), "over at the key")
	await wait_process_frames(3)
	assert_eq(r.state, GameShell.State.CONVERSATION, "and the narration follows")
	r.free()


func test_a_key_skips_a_shot_that_plays() -> void:
	var r: GameRoot = await _live_title()
	var view := (r.current_screen as MainMenu).living_realm().view
	r.current_screen.start_requested.emit()
	assert_true(await _until(func() -> bool: return _player(r) != null and _player(r).shot_index() == 0), "the first shot begins")
	assert_false(view.context().game.state() == session.kernel.state, "the map draws the staged field")
	assert_eq(view._weather.override, "clear", "under the shot's own weather")
	for layer: String in OpeningMapShot.HIDDEN:
		assert_false(_layer(view, layer).visible, "a picture shows no " + layer)
	_press(KEY_SPACE)
	await wait_process_frames(3)
	assert_eq(r.state, GameShell.State.CONVERSATION, "the narration follows")
	assert_true(view.context().game.state() == session.kernel.state, "the map draws the reign")
	assert_eq(view._weather.override, "", "under the reign's weather again")
	for layer: String in OpeningMapShot.HIDDEN:
		assert_true(_layer(view, layer).visible, "the map shows its " + layer + " again")
	r.free()


func test_staging_a_field_leaves_the_reign_alone() -> void:
	session.run(&"start_campaign", [42])
	var before := JSON.stringify(session.kernel.state.to_dict())
	var field := session.kernel.staged_field("two_lines")
	assert_not_null(field)
	assert_false(field == session.kernel.state, "a campaign of its own")
	assert_eq(JSON.stringify(session.kernel.state.to_dict()), before, "the reign and its dice are untouched")
