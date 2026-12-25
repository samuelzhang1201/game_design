extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## A marching piece's loop (Map3DUnitSound): loudness by the
## camera's distance, the nearest few only, every arm with a model has a loop.


func _repo() -> DataRepository:
	var repo := SuiteData.repo()
	repo.balance["map3d_unit_sound_near_m"] = 1000.0
	repo.balance["map3d_unit_sound_far_m"] = 11000.0
	repo.balance["map3d_unit_sound_db"] = -4.0
	repo.balance["map3d_unit_sound_floor_db"] = -24.0
	repo.balance["map3d_unit_sound_voices"] = 2.0
	repo.balance["map3d_unit_sound_fade_db_s"] = 1000.0
	repo.balance["map3d_unit_tread_s"] = 1.0
	return repo


func test_loudness_falls_from_near_to_far_then_silence() -> void:
	var repo := _repo()
	assert_almost_eq(Map3DUnitSound.gain_db(repo, 400.0), -4.0, 0.001, "inside near: full")
	assert_almost_eq(Map3DUnitSound.gain_db(repo, 1000.0), -4.0, 0.001)
	# (6000 - 1000) / 10000 = 0.5 of the way from -4 to -24
	assert_almost_eq(Map3DUnitSound.gain_db(repo, 6000.0), -14.0, 0.001)
	assert_almost_eq(Map3DUnitSound.gain_db(repo, 11000.0), -24.0, 0.001)
	assert_eq(Map3DUnitSound.gain_db(repo, 11001.0), Map3DUnitSound.SILENT_DB, "past far: silent")


func test_only_the_nearest_within_far_sound_ties_by_code() -> void:
	var dists := {"c": 300.0, "a": 900.0, "b": 300.0, "far": 20000.0}
	assert_eq(Map3DUnitSound.voiced(dists, 2, 11000.0), ["b", "c"])
	assert_eq(Map3DUnitSound.voiced(dists, 9, 11000.0), ["b", "c", "a"], "the far one never")
	assert_eq(Map3DUnitSound.voiced(dists, 0, 11000.0), [])


func test_every_arm_with_a_model_marches_to_a_looping_sound() -> void:
	var repo := SuiteData.repo()
	for piece: String in repo.army_art:
		if GameArt.path(GameArt.ARMY_MODELS, piece) == "":
			continue  # a fleet: no piece, no march
		for tread: String in Map3DDustGround.TREADS:
			var stream := Map3DUnitSound.sound_of(Fixture.of_model(piece), tread) as AudioStreamWAV
			assert_not_null(stream, piece + " " + tread)
			if stream != null:
				assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD, piece)


func test_each_ground_has_its_own_footsteps_and_a_horse_gallops_on_all() -> void:
	var foot: Dictionary = {}
	var horse: Dictionary = {}
	for tread: String in Map3DDustGround.TREADS:
		foot[Map3DUnitSound.sound_of(Fixture.of_model("infantry"), tread)] = true
		horse[Map3DUnitSound.sound_of(Fixture.of_model("cavalry"), tread)] = true
	assert_eq(foot.size(), Map3DDustGround.TREADS.size())
	assert_eq(horse.size(), 1)


## A ground that says what the test tells it.
class SaidGround extends Map3DDustGround:
	var says := GRASS
	func tread_at(_xz: Vector2) -> String: return says


func test_a_column_sounds_the_ground_it_mostly_treads_and_crosses_over() -> void:
	var repo := _repo()
	repo.balance["map3d_unit_sound_fade_db_s"] = 40.0
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var node := Node3D.new()
	root.add_child(node)
	node.position = Vector3(0, 0, -500)
	var pieces := {"r": _marching(node)}
	var said := SaidGround.new()
	var sound := Map3DUnitSound.new()
	sound.ground = said
	for i in 30:
		sound.sync(repo, cam, pieces, 0.1)
	var grass: AudioStreamPlayer3D = node.get_node("MarchSound")
	assert_eq(grass.stream, Map3DUnitSound.sound_of(pieces["r"], "GRASS"))
	assert_almost_eq(grass.volume_db, -4.0, 0.001)
	for i in 20:  # a patch of rock every other step: no flicker
		said.says = "ROCK" if i % 2 == 0 else "GRASS"
		sound.sync(repo, cam, pieces, 0.1)
	assert_eq(node.get_node("MarchSound"), grass)
	said.says = "ROAD"
	var frames := 0
	while node.get_node("MarchSound") == grass and frames < 30:
		sound.sync(repo, cam, pieces, 0.1)
		frames += 1
	assert_between(frames, 3, 12, "the road takes over within about a second")
	var road: AudioStreamPlayer3D = node.get_node("MarchSound")
	assert_eq(road.stream, Map3DUnitSound.sound_of(pieces["r"], "ROAD"))
	assert_true(grass.playing, "the grass still rings under it")
	assert_almost_eq(road.volume_db, -20.0, 0.001, "from 20 dB under the old, a tenth of a second up")
	for i in 20:
		sound.sync(repo, cam, pieces, 0.1)
	await wait_process_frames(1)
	assert_false(is_instance_valid(grass), "faded out and freed")
	assert_almost_eq(road.volume_db, -4.0, 0.001)
	sound.silence()


## Every effect plays on the effects' own bus, which the settings turn (EffectsLoudness).
func _assert_effects_bus(root: Node, label: String) -> void:
	var players := root.find_children(label, "AudioStreamPlayer3D", true, false)
	assert_gt(players.size(), 0, label + " sounds")
	for player: AudioStreamPlayer3D in players:
		assert_eq(player.bus, EffectsLoudness.BUS, label + " plays on the effects' bus")


func test_marching_pieces_sound_and_fall_silent_when_they_halt() -> void:
	var repo := _repo()
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var pieces: Dictionary = {}
	for i in 3:  # three marching infantry, 500 / 2000 / 4000 m out; two voices
		var node := Node3D.new()
		root.add_child(node)
		node.position = Vector3(0, 0, -[500.0, 2000.0, 4000.0][i])
		pieces["r%d" % i] = _marching(node)
	var sound := Map3DUnitSound.new()
	sound.sync(repo, cam, pieces, 1.0)
	assert_eq(sound.playing_count(), 2, "the two nearest")
	_assert_effects_bus(root, "MarchSound")
	var p0: AudioStreamPlayer3D = (pieces["r0"].build.node as Node3D).get_node("MarchSound")
	assert_almost_eq(p0.volume_db, -4.0, 0.001, "inside near: full")
	# 2000 m: (2000 - 1000) / 10000 = 0.1 → -4 - 2 = -6
	var p1: AudioStreamPlayer3D = (pieces["r1"].build.node as Node3D).get_node("MarchSound")
	assert_almost_eq(p1.volume_db, -6.0, 0.001)
	assert_false((pieces["r2"].build.node as Node3D).has_node("MarchSound"), "the third waits")
	pieces["r0"].clip.action = Map3DLayerUnits.STANDBY  # it halts: the third takes its voice
	sound.sync(repo, cam, pieces, 1.0)
	await wait_process_frames(1)
	assert_false((pieces["r0"].build.node as Node3D).has_node("MarchSound"), "faded out and freed")
	assert_true((pieces["r2"].build.node as Node3D).has_node("MarchSound"))
	sound.silence()
	await wait_process_frames(1)
	assert_eq(sound.playing_count(), 0)


func test_a_piece_rebuilt_under_its_code_gets_a_fresh_loop() -> void:
	# The piece's node is freed (its model swapped, the layer rebuilt) while the
	# march goes on: the old player went with it, the next sync must not trip on it.
	var repo := _repo()
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var old := Node3D.new()
	root.add_child(old)
	old.position = Vector3(0, 0, -500.0)
	var gone := Node3D.new()  # a second piece, disbanded the same frame
	root.add_child(gone)
	var pieces := {"r0": _marching(old),
		"r1": _marching(gone)}
	var sound := Map3DUnitSound.new()
	sound.sync(repo, cam, pieces, 1.0)
	assert_eq(sound.playing_count(), 2)
	old.free()
	gone.free()
	var fresh := Node3D.new()
	root.add_child(fresh)
	fresh.position = Vector3(0, 0, -500.0)
	pieces = {"r0": _marching(fresh)}
	sound.sync(repo, cam, pieces, 1.0)
	assert_true(fresh.has_node("MarchSound"), "a new loop on the new node")
	assert_eq(sound.playing_count(), 1)
	sound.silence()


## A duel's blow: one contact told by Map3DDuelDriver.take_impacts, `count` of them,
## struck figures `dist` m out.
func _blows(root: Node3D, kind: String, count: int, dist: float) -> Array[Map3DDuelBout.Blow]:
	var out: Array[Map3DDuelBout.Blow] = []
	for i in count:
		var node := Node3D.new()
		root.add_child(node)
		node.position = Vector3(0, 0, -dist)
		var struck := Map3DDuellist.new()
		struck.child = Fixture.figure(node)
		out.append(Map3DDuelBout.Blow.new(kind, null, struck, node.position))
	return out


func _impact_repo() -> DataRepository:
	var repo := _repo()
	repo.balance["map3d_impact_db"] = -3.0
	repo.balance["map3d_impact_voices"] = 6.0
	return repo


func test_an_impact_plays_its_kind() -> void:
	var repo := _impact_repo()
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var blows := _blows(root, "HIT", 1, 2000.0) + _blows(root, "BLOCK", 1, 500.0)
	var sound := Map3DUnitSound.new()
	sound.play_impacts(repo, cam, blows)
	var hit: AudioStreamPlayer3D = blows[0].struck.child.build.node.get_node("ImpactSound")
	assert_not_null(Map3DUnitSound.impact_sound_of("HIT"), "the table has a HIT")
	assert_eq(hit.stream, Map3DUnitSound.impact_sound_of("HIT"), "on the struck figure's node")
	# 2000 m: gain -6 (as the march), + map3d_impact_db -3
	assert_almost_eq(hit.volume_db, -9.0, 0.001)
	var block: AudioStreamPlayer3D = blows[1].struck.child.build.node.get_node("ImpactSound")
	assert_eq(block.stream, Map3DUnitSound.impact_sound_of("BLOCK"))
	assert_ne(block.stream, hit.stream, "a clash is not a thud")
	_assert_effects_bus(root, "ImpactSound")


func test_impacts_are_capped() -> void:
	var repo := _impact_repo()
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var stream := AudioStreamWAV.new()
	var node := Node3D.new()
	root.add_child(node)
	assert_not_null(Map3DUnitSound.impact(repo, cam, node, stream, 5), "the 6th voice plays")
	assert_null(Map3DUnitSound.impact(repo, cam, node, stream, 6), "the 7th live is refused")
	var sound := Map3DUnitSound.new()
	sound.play_impacts(repo, cam, _blows(root, "HIT", 4, 500.0))
	sound.play_impacts(repo, cam, _blows(root, "BLOCK", 4, 500.0))  # the first four still sound
	assert_eq(root.find_children("ImpactSound", "AudioStreamPlayer3D", true, false).size(), 6 + 1)


## The strike's whoosh: told by Map3DDuelMelee.swing,
## sounded on the STRIKER under its own cap, so it never takes a blow's voice.
func test_a_swing_whooshes_on_its_striker_under_its_own_cap() -> void:
	var repo := _impact_repo()
	repo.balance["map3d_swing_db"] = -5.0
	repo.balance["map3d_swing_voices"] = 2.0
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var sound := Map3DUnitSound.new()
	for b in _blows(root, "SWING", 3, 2000.0):
		sound.swings.append(Map3DDuelBout.Blow.new("SWING", b.struck))
	var swings := sound.swings.duplicate()
	sound.play_impacts(repo, cam, _blows(root, "HIT", 6, 500.0))  # the blows' cap is full
	sound.play_swings(repo, cam)
	assert_eq(sound.swings, [], "drained")
	var first: AudioStreamPlayer3D = (swings[0] as Map3DDuelBout.Blow).striker.child.build.node.get_node("SwingSound")
	assert_not_null(Map3DUnitSound.impact_sound_of("SWING"), "the table has a SWING")
	assert_eq(first.stream, Map3DUnitSound.impact_sound_of("SWING"))
	# 2000 m: gain -6 (as the march), + map3d_swing_db -5
	assert_almost_eq(first.volume_db, -11.0, 0.001)
	assert_eq(root.find_children("SwingSound", "AudioStreamPlayer3D", true, false).size(), 2, "map3d_swing_voices")


## The arrow rain: a bow shot and an arrow's landing, each
## at its own world point under the arrows' node, capped together.
func test_volley_sounds_play_at_their_points() -> void:
	var repo := _repo()
	repo.balance["map3d_volley_shot_db"] = -2.0
	repo.balance["map3d_volley_arrow_db"] = 1.0
	repo.balance["map3d_volley_sound_voices"] = 3.0
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var sound := Map3DUnitSound.new()
	var told: Array[Map3DUnitSound.PointSound] = []
	for one: Array in [["SHOT", Vector3(0, 0, -500)], ["ARROW", Vector3(0, 0, -2000)], ["ARROW", Vector3(0, 0, -11001)],
			["SHOT", Vector3(1, 0, 0)], ["SHOT", Vector3(2, 0, 0)]]:
		told.append(Map3DUnitSound.PointSound.new(one[0], one[1]))
	sound.play_points(repo, cam, root, told)
	# siblings under one parent: the kernel renames all but the first, so take them by class
	var got := root.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer3D)
	assert_eq(got.size(), 3, "the far one is silent, the 4th voice refused")
	var table := GameArt.table(GameArt.VOLLEY_SOUNDS)
	assert_not_null(table.of("SHOT"), "the table has a SHOT")
	assert_ne(table.of("SHOT"), table.of("ARROW"))
	var shot: AudioStreamPlayer3D = got[0]
	var arrow: AudioStreamPlayer3D = got[1]
	assert_eq(shot.stream, table.of("SHOT"))
	assert_eq(shot.global_position, Vector3(0, 0, -500))
	assert_almost_eq(shot.volume_db, -4.0 - 2.0, 0.001, "inside near: map3d_unit_sound_db + shot_db")
	assert_eq(arrow.stream, table.of("ARROW"))
	# 2000 m: gain -6 (as the march), + map3d_volley_arrow_db 1
	assert_almost_eq(arrow.volume_db, -5.0, 0.001)


func test_far_impacts_are_silent() -> void:
	var repo := _impact_repo()
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var sound := Map3DUnitSound.new()
	sound.play_impacts(repo, cam, _blows(root, "HIT", 1, 11001.0))  # past map3d_unit_sound_far_m
	assert_eq(root.find_children("ImpactSound", "AudioStreamPlayer3D", true, false).size(), 0)


func test_a_detached_figure_is_silent() -> void:
	# a node out of the tree reports is_visible_in_tree() true: it must still be refused
	var repo := _impact_repo()
	var root := Node3D.new()
	add_child_autofree(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	var loose: Node3D = autofree(Node3D.new())
	assert_null(Map3DUnitSound.impact(repo, cam, loose, AudioStreamWAV.new(), 0))
	assert_eq(loose.get_child_count(), 0)


## A foot piece of `node` marching.
static func _marching(node: Node3D) -> Map3DPiece:
	var piece := Fixture.of_model("infantry", node)
	piece.clip.action = Map3DLayerUnits.MARCH
	return piece
