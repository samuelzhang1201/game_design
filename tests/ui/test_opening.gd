extends SessionTest
## THE OPENING: after Take the Throne and before the prologue's narration the game plays
## its shots (data/screens/opening) over the title: a shot on the title's living map, a
## still cut into layers on the player's own stage. One key skips them; the narration
## follows either way, and at once where the title has no living map.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")

const PLAYER := preload("res://scenes/screens/opening_player.tscn")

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


## The row of the first shot of `kind` in the opening's list.
func _row_of(kind: String) -> Dictionary:
	for row: Dictionary in _shots:
		if String(row["kind"]) == kind:
			return row
	return {}


## The film's first shot of `kind`.
func _shot_of(film: OpeningFilm, kind: String) -> OpeningFilm.Shot:
	for shot: OpeningFilm.Shot in film.shots:
		if shot.kind == kind:
			return shot
	return null


## The opening as its first map shot alone, so a test of the map meets it first.
func _the_map_shot_alone() -> void:
	var only: Array[Dictionary] = [_row_of(OpeningFilm.KIND_MAP)]
	session.kernel.data.opening_shots = only


## The opening as two short shots of the first map shot's field, so a test sees it advance.
func _two_short_shots() -> void:
	var data := session.kernel.data
	var first := _row_of(OpeningFilm.KIND_MAP)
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
	assert_eq(film.shots.map(func(s: OpeningFilm.Shot) -> String: return s.code), ["throne", "first_light"])
	var shot := _shot_of(film, OpeningFilm.KIND_MAP)
	assert_eq(shot.code, "first_light")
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


func test_a_layered_shot_is_its_layers_and_its_push() -> void:
	var shot := _shot_of(OpeningFilm.of(session.kernel.data), OpeningFilm.KIND_LAYERS)
	assert_eq(shot.code, "throne")
	assert_true(OpeningLayerShot.complete(shot), "every picture it is made of is in the art table")
	var pictures := shot.layers.filter(func(l: OpeningFilm.Layer) -> bool: return l.kind == OpeningFilm.LAYER_PICTURE)
	assert_eq(pictures.map(func(l: OpeningFilm.Layer) -> String: return l.code), ["wall", "chair", "king"], "the farthest first")
	for i: int in pictures.size() - 1:
		assert_lt(pictures[i].depth, pictures[i + 1].depth, "a nearer layer takes more of the push")
		assert_eq(OpeningLayerShot.art_of(pictures[i]).get_size(), OpeningLayerShot.art_of(pictures[-1]).get_size(), "cut at one size")
	var from := shot.pushes[0]
	var to := shot.pushes[-1]
	assert_almost_eq(shot.push_at((from.at_s + to.at_s) * 0.5).zoom, (from.zoom + to.zoom) * 0.5, 0.0001, "between two keys it moves evenly")
	assert_eq(shot.push_at(-1.0).zoom, from.zoom, "before the first key it stands")
	assert_eq(shot.push_at(99.0).zoom, to.zoom, "after the last it stands")


func test_a_layer_fills_the_screen_and_grows_about_the_focus() -> void:
	var screen := Vector2(1280, 720)
	var picture := Vector2(1280, 714)
	var push := OpeningFilm.Push.new()
	push.focus = Vector2(0.6, 0.25)
	var rest := OpeningLayerShot.rect_of(screen, picture, push, 1.0)
	assert_true(rest.encloses(Rect2(Vector2.ZERO, screen)), "at rest the picture fills the screen")
	assert_almost_eq(rest.size.y, 720.0, 0.01, "and no more than fills it")
	push.zoom = 1.1
	var near := OpeningLayerShot.rect_of(screen, picture, push, 1.0)
	var far := OpeningLayerShot.rect_of(screen, picture, push, 0.5)
	assert_almost_eq(near.size.x, rest.size.x * 1.1, 0.01, "the nearest layer takes the whole push")
	assert_almost_eq(far.size.x, rest.size.x * 1.05, 0.01, "a farther one its share")
	for grown: Rect2 in [near, far]:
		var focus := grown.position + grown.size * push.focus
		assert_almost_eq(focus.x, rest.position.x + rest.size.x * 0.6, 0.01, "the focus stays where it was")
		assert_almost_eq(focus.y, rest.position.y + rest.size.y * 0.25, 0.01)


func test_a_light_flickers_and_the_dust_drifts_the_same_each_time() -> void:
	var low := 1.0
	var high := 0.0
	for i: int in 240:
		var now := OpeningLayerShot.flicker(i / 60.0, 1)
		low = minf(low, now)
		high = maxf(high, now)
	assert_between(low, 0.0, 0.6, "it dims")
	assert_between(high, 0.8, 1.0, "and comes back")
	assert_ne(OpeningLayerShot.flicker(1.0, 1), OpeningLayerShot.flicker(1.0, 2), "two candles do not flicker as one")
	var dust := OpeningDust.new()
	autofree(dust)
	dust.size = Vector2(400, 300)
	dust.drift = 6.0
	assert_eq(dust.place_of(7, 2.0), dust.place_of(7, 2.0), "a mote is where its number and the moment put it")
	assert_ne(dust.place_of(7, 2.0), dust.place_of(7, 3.0), "it drifts")
	for i: int in 40:
		assert_true(Rect2(Vector2.ZERO, dust.size).has_point(dust.place_of(i, 50.0)), "and stays in its shaft")


func test_a_layered_shot_plays_on_the_players_stage() -> void:
	var data := session.kernel.data
	var row := _row_of(OpeningFilm.KIND_LAYERS).duplicate()
	row.merge({"seconds": 0.6, "fade_in_s": 0.05, "fade_out_s": 0.05}, true)
	var only: Array[Dictionary] = [row]
	data.opening_shots = only
	data.balance["opening_black_s"] = 0.05
	var film := OpeningFilm.of(data)
	var player := PLAYER.instantiate() as OpeningPlayer
	add_child_autofree(player)
	var stage := player.get_node("Stage") as Control
	var over := [false]
	player.finished.connect(func() -> void: over[0] = true)
	player.play(film, null)
	assert_true(await _until(func() -> bool: return player.shot_index() == 0), "the shot begins, with no map to draw on")
	assert_eq(stage.get_child_count(), film.shots[0].layers.size(), "a node for each layer")
	var king := stage.get_child(stage.get_child_count() - 1) as TextureRect
	var wall := stage.get_child(0) as TextureRect
	assert_true(Rect2(wall.position, wall.size).encloses(Rect2(Vector2.ZERO, stage.size)), "the wall fills the stage")
	var before := king.size.x
	assert_true(await _until(func() -> bool: return king.size.x > before), "the camera goes in, once the shot is out of the black")
	assert_gt(king.size.x, wall.size.x, "and the king comes on faster than the wall")
	assert_true(await _until(func() -> bool: return over[0]), "it ends in black")
	await wait_process_frames(2)
	assert_eq(stage.get_child_count(), 0, "and its layers are gone")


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
	_the_map_shot_alone()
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
	_the_map_shot_alone()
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
