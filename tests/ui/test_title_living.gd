extends SessionTest
## THE LIVING REALM:
## on the war table the title's words stand over the live map (the bare table
## when, as here headless, no world can be shown) — the name and the ways in
## bottom left, the SAME rows as the pause menu top right, the music as a
## speaker, and a caption naming the place — after the black of launch.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")

func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func test_the_title_is_the_living_realm_layout() -> void:
	var r := _root()
	await wait_process_frames(2)
	var menu: MainMenu = r.current_screen
	assert_not_null(menu.find_child("Hero", true, false), "the words stand bottom left")
	assert_not_null(menu.find_child("Title_Line1", true, false))
	assert_not_null(menu.find_child("TitleArms", true, false), "the crown's arms top left")
	for row in ["StartGame", "LoadGame", "MusicToggle", "EffectsLoudness", "Graphics", "DevMode", "Language", "Quit"]:
		assert_not_null(menu.row(row), "the menu keeps the row " + row)
	assert_ne(menu.row("StartGame").text, "", "the first row is worded")
	assert_false(menu.row("MusicToggle").visible, "the music is the speaker")
	assert_true(menu.row("EffectsLoudness").visible, "the effects' loudness is a word of the menu")
	var place: Label = menu.find_child("Place", true, false)
	assert_not_null(place, "a caption names the place")
	assert_string_contains(place.text, "seat of House")
	assert_null(menu.find_child("LivingRealm", true, false), "no live map headless: the painted page")

## Continue the Chronicle (the same as Take the Throne):
## with no save the title says so and stays; with one, the reign resumes and
## the title's frame is laid on the court's table like a new reign's.
func test_continue_without_a_save_stays_on_the_title() -> void:
	var r := _root()
	await wait_process_frames(2)
	var path := session.save_path
	session.save_path = "user://no_such_realm.json"
	r.current_screen.row("LoadGame").pressed.emit()
	await wait_process_frames(2)
	session.save_path = path
	assert_true(r.current_screen is MainMenu, "nothing to continue: the title stays")

func test_continue_the_chronicle_lays_the_map_on_the_table() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	session.menu_requested.emit()
	r.pause_menu().find_child("Restart", true, false).pressed.emit()
	await wait_process_frames(2)
	var img := Image.create(32, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.3, 0.5, 0.2))
	session.landing_frame = ImageTexture.create_from_image(img)  # as the sweep would leave it
	r.current_screen.row("LoadGame").pressed.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.COURT, "the chronicle resumes at court")
	assert_null(session.landing_frame, "the frame is taken once")
	assert_not_null(r.find_child("TableLanding", false, false), "and laid on the table")

## The launch: black until the title can show itself, then
## the black lifts and every word comes in; without a world (headless) the
## title enters over the bare table at once.
func test_the_title_enters_out_of_the_black() -> void:
	var r := _root()
	await wait_process_frames(1)
	var menu: MainMenu = r.current_screen
	var curtain := menu.get_node("Curtain") as CanvasItem
	assert_true(curtain.visible, "the window starts black")
	assert_eq(menu.find_child("Title_Line1", true, false).modulate.a, 0.0, "the words wait")
	await wait_until(func() -> bool: return not menu.realm_pending(), 10.0)
	assert_false(curtain.visible, "the black has lifted")
	assert_eq(menu.find_child("Title_Line1", true, false).modulate.a, 1.0, "the name is in")
	assert_eq(menu.row("StartGame").modulate.a, 1.0)

## The speaker is the Music row's switch: a press turns the music and the
## speaker's face, and the pause menu's row reads the same.
func test_the_speaker_turns_the_music() -> void:
	var r := _root()
	await wait_process_frames(2)
	var menu: MainMenu = r.current_screen
	var sound := menu.find_child("Sound", true, false) as Button
	var was := menu.row("MusicToggle").text
	sound.pressed.emit()
	assert_ne(menu.row("MusicToggle").text, was, "the music turned")
	assert_eq(sound.icon, menu.speaker_off if menu.row("MusicToggle").text.ends_with("Off") else menu.speaker_on)
	sound.pressed.emit()
	assert_eq(menu.row("MusicToggle").text, was, "and back")

## The title's map once it is being made, or (`whole`) once it is open; the title makes it
## behind the black, a step a frame.
func _realm_of(r: GameRoot, whole: bool) -> TitleRealm:
	for i in 600:
		var realm := r.current_screen.find_child("LivingRealm", true, false) as TitleRealm
		if realm != null and (realm.is_open() or not whole):
			assert_eq(realm.is_open(), whole)
			return realm
		await get_tree().process_frame
	fail_test("the title makes no map")
	return null

func _live_title(world: String) -> GameRoot:
	Map3DView.world_override = world
	session.kernel.data.balance["map3d_default"] = 1.0
	session.run(&"start_campaign", [42])
	return _root()

func after_each() -> void:
	session.kernel.data.balance["map3d_default"] = 0.0
	FixtureWorld.close_in_views()

## However the title is left, the reign's first screen takes its map: opened whole, or
## finished on the way when it was still being made. Never a second world beside it.
func test_the_first_screen_takes_the_titles_map_made_or_half_made() -> void:
	for whole: bool in [false, true]:
		var r := _live_title(FixtureWorld.save("title_living"))
		var realm: TitleRealm = await _realm_of(r, whole)
		var view := realm.view
		r._switch_to(GameShell.State.COURT)
		var taken := (r.current_screen as CourtScreen).map3d_view()
		assert_true(is_same(taken, view), "the court shows the title's map")
		assert_true(taken.is_loaded(), "all of it made")
		var world := taken.get_node("Viewport/World/WorldSlot").get_child(0)
		taken.release_world()
		assert_true(is_instance_valid(world), "its world is the kept one: a second beside it is dropped by its view")
		r.free()

## A save of another pack swaps the pack under the title: that map is no use to the reign,
## and its world is given back before the new one is loaded.
func test_the_map_of_another_pack_is_given_back() -> void:
	for whole: bool in [false, true]:
		var r := _live_title(FixtureWorld.save("title_living"))
		var realm: TitleRealm = await _realm_of(r, whole)
		if not whole:
			realm._open_step()   # its world is out, nothing else is made
		assert_true(Map3DWorldCache.lent())
		realm._map_id = "elsewhere"
		(r.current_screen as MainMenu).hand_over()
		assert_null(session.handed_map, "not handed to the reign")
		assert_false(Map3DWorldCache.lent(), "its world is free again")
		r.free()

func test_a_world_that_would_not_open_hands_over_nothing() -> void:
	var r := _live_title("res://no_such_world.tscn")
	await _realm_of(r, true)
	(r.current_screen as MainMenu).hand_over()
	assert_null(session.handed_map)
