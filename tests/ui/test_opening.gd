extends SessionTest
## THE OPENING: after Take the Throne and before the prologue's narration the game plays its
## shots (data/screens/opening) over the title, each a still cut into layers. One key skips
## them; the narration follows either way, and at once where the title has no living map.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")
const PLAYER := preload("res://scenes/screens/opening_player.tscn")

var _black := 0.0


func before_each() -> void:
	_black = session.kernel.data.bal("opening_black_s")


func after_each() -> void:
	session.kernel.data.balance["opening_black_s"] = _black
	session.kernel.data.balance["map3d_default"] = 0.0
	FixtureWorld.close_in_views()


func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r


## A title whose living map is open, as on a machine with a built world.
func _live_title() -> GameRoot:
	Map3DView.world_override = FixtureWorld.save("opening")
	session.kernel.data.balance["map3d_default"] = 1.0
	var r := _root()
	assert_true(await _until(func() -> bool: return r.current_screen is MainMenu and (r.current_screen as MainMenu).is_living()), "the title's map opens")
	return r


func _player(r: GameRoot) -> OpeningPlayer:
	for child in r.get_children():
		if child is OpeningPlayer:
			return child
	return null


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


## The film with every shot cut to a moment, so a test sees it whole.
func _short_film() -> OpeningFilm:
	session.kernel.data.balance["opening_black_s"] = 0.05
	var film := OpeningFilm.of()
	for shot in film.shots:
		shot.seconds = 0.3
		shot.fade_in_s = 0.05
		shot.fade_out_s = 0.05
	return film


func _pictures(shot: OpeningShot) -> Array[OpeningLayer]:
	return shot.layers.filter(func(l: OpeningLayer) -> bool: return l.kind == OpeningLayer.PICTURE)


func test_the_film_is_the_tables_rows() -> void:
	var film := OpeningFilm.of()
	assert_eq(film.shots.map(func(s: OpeningShot) -> String: return s.code), ["throne", "first_light"], "in the rows' order")
	for shot in film.shots:
		assert_eq(shot.black_at(0.0), 1.0, shot.code + " opens out of black")
		assert_eq(shot.black_at(shot.seconds * 0.5), 0.0, "clear in the middle")
		assert_almost_eq(shot.black_at(shot.seconds), 1.0, 0.0001, "and ends in black")
		assert_gt(shot.pushes.size(), 1, "its camera moves")
		for i in shot.pushes.size() - 1:
			assert_lt(shot.pushes[i].at_s, shot.pushes[i + 1].at_s, "its keys in the order of their time")


func test_a_wrong_line_is_told_and_shows_no_film() -> void:
	var line := CsvLine.new("opening/opening_layers.csv", PackedStringArray(["layer", "kind", "colour"]))
	line.take(2, PackedStringArray(["wall", "picure", "ffffff"]))
	OpeningLayer.of(line)
	assert_string_contains(line.error, "row 2, column kind: \"picure\"")
	line = CsvLine.new("opening/opening_layers.csv", PackedStringArray(["colour"]))
	line.take(3, PackedStringArray(["blue-ish"]))
	OpeningLayer.colour_of(line, "colour")
	assert_string_contains(line.error, "row 3, column colour")


func test_every_picture_is_there_and_cut_at_one_size() -> void:
	for shot in OpeningFilm.of().shots:
		var art := load(GameArt.opening_layers(shot.code)) as ArtTable
		assert_not_null(art, shot.code + " has its art table")
		var pictures := _pictures(shot)
		assert_gt(pictures.size(), 1, "and is made of layers")
		var size := (art.of(pictures[0].art) as Texture2D).get_size()
		for i in pictures.size():
			assert_eq((art.of(pictures[i].art) as Texture2D).get_size(), size, pictures[i].code + " is cut at the size of the others")
			if i > 0:
				assert_gt(pictures[i].depth, pictures[i - 1].depth, "a nearer layer takes more of the move")


## Whatever the camera does, no edge of a picture comes into the frame.
func test_the_pictures_cover_the_screen_through_the_whole_shot() -> void:
	for shot in OpeningFilm.of().shots:
		var back := _pictures(shot)[0]
		for screen: Vector2 in [Vector2(1280, 720), Vector2(1680, 720), Vector2(1280, 800)]:
			for step in 21:
				var push := shot.push_at(shot.seconds * step / 20.0)
				var whole := OpeningLayerShot.rect_of(screen, Vector2(1664, 928), push, back.depth)
				assert_true(whole.grow(0.5).encloses(Rect2(Vector2.ZERO, screen)), "%s at %s, step %d" % [shot.code, screen, step])


func test_a_layer_fills_the_screen_and_takes_its_share_of_the_move() -> void:
	var screen := Vector2(1280, 720)
	var picture := Vector2(1280, 714)
	var push := OpeningPush.new()
	push.focus = Vector2(0.6, 0.25)
	var rest := OpeningLayerShot.rect_of(screen, picture, push, 1.0)
	assert_true(rest.encloses(Rect2(Vector2.ZERO, screen)), "at rest the picture fills the screen")
	assert_almost_eq(rest.size.y, 720.0, 0.01, "and no more than fills it")
	push.zoom = 1.1
	assert_almost_eq(OpeningLayerShot.rect_of(screen, picture, push, 1.0).size.x, rest.size.x * 1.1, 0.01, "the nearest takes it whole")
	var far := OpeningLayerShot.rect_of(screen, picture, push, 0.5)
	assert_almost_eq(far.size.x, rest.size.x * 1.05, 0.01, "a farther one its share")
	assert_almost_eq((far.position + far.size * push.focus).x, (rest.position + rest.size * push.focus).x, 0.01, "the focus stays where it was")
	push.zoom = 1.0
	push.shift = Vector2(0.0, 0.1)
	assert_almost_eq(OpeningLayerShot.rect_of(screen, picture, push, 0.5).position.y - rest.position.y, rest.size.y * 0.05, 0.01, "it slides by its share")


func test_the_camera_and_the_light_move_evenly_between_the_keys() -> void:
	var shot := OpeningFilm.of().shot_named("throne")
	var from := shot.pushes[-2]
	var to := shot.pushes[-1]
	var mid := shot.push_at((from.at_s + to.at_s) * 0.5)
	assert_almost_eq(mid.zoom, (from.zoom + to.zoom) * 0.5, 0.0001)
	assert_almost_eq(mid.light.r, (from.light.r + to.light.r) * 0.5, 0.0001)
	assert_lt(to.light.r, to.light.b, "the light turns colder")
	assert_eq(shot.push_at(-1.0).zoom, shot.pushes[0].zoom, "before the first key it stands")
	assert_eq(shot.push_at(99.0).zoom, to.zoom, "after the last it stands")


func test_a_light_flickers_and_the_dust_drifts_the_same_each_time() -> void:
	var low := 1.0
	var high := 0.0
	for i in 240:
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
	for i in 40:
		assert_true(Rect2(Vector2.ZERO, dust.size).has_point(dust.place_of(i, 50.0)), "and stays in its shaft")


func test_the_shots_play_in_order_on_the_players_stage() -> void:
	var film := _short_film()
	var player := PLAYER.instantiate() as OpeningPlayer
	add_child_autofree(player)
	var stage := player.get_node("Stage") as Control
	player.play(film)
	for i in film.shots.size():
		assert_true(await _until(func() -> bool: return player.shot_index() == i), "shot %d begins" % i)
		assert_eq(stage.get_children().filter(func(n: Node) -> bool: return not n.is_queued_for_deletion()).size(), film.shots[i].layers.size(), "a node for each layer")
	var near := stage.get_child(stage.get_child_count() - 1) as TextureRect
	var before := near.position
	assert_true(await _until(func() -> bool: return is_instance_valid(near) and near.position != before), "the camera moves")
	assert_true(await _until(func() -> bool: return not player.playing()), "it ends")
	assert_eq((player.get_node("Black") as ColorRect).modulate.a, 1.0, "in black")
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


func test_one_key_skips_it_from_the_first_moment() -> void:
	var r: GameRoot = await _live_title()
	r.current_screen.start_requested.emit()
	assert_true(await _until(func() -> bool: return _player(r) != null and _player(r).playing()))
	var player := _player(r)
	assert_eq(player.shot_index(), -1, "still going to black: no shot yet")
	assert_true(r.current_screen is MainMenu, "the reign is not laid yet")
	_press(KEY_ESCAPE)
	assert_false(player.playing(), "over at the key")
	await wait_process_frames(3)
	assert_eq(r.state, GameShell.State.CONVERSATION, "and the narration follows")
	assert_true(await _until(func() -> bool: return not is_instance_valid(player)), "the black lifts and the player is gone")
	r.free()


func test_a_key_skips_a_shot_that_plays() -> void:
	session.kernel.data.balance["opening_black_s"] = 0.05
	var r: GameRoot = await _live_title()
	r.current_screen.start_requested.emit()
	assert_true(await _until(func() -> bool: return _player(r) != null and _player(r).shot_index() == 0), "the first shot begins")
	_press(KEY_SPACE)
	await wait_process_frames(3)
	assert_eq(r.state, GameShell.State.CONVERSATION, "the narration follows")
	r.free()
