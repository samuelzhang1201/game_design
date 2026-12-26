extends GutTest
## Map3DDuelShow: the champions' duel before a field battle (docs/design/BATTLE_PARLEY.md §5.2, §6),
## played from the battle snapshot's copied `duel_shows` rows over the Units layer's live pieces:
## two riders ride out between the lines, make their passes and show the loser's fate, on real
## seconds, a click ending it. It reads no battle state.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Rows := preload("res://tests/view_rows.gd")
const FLAGS := "res://assets/2D/flags/realms/national_flags.tres"
const STEP := 0.1


func _ctx(repo: DataRepository, state: GameState) -> Map3DContext:
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 500, 500)
	ctx.cam.camera.look_at(Vector3.ZERO)
	return ctx


func _layer(ctx: Map3DContext) -> Map3DLayerUnits:
	var layer := Map3DLayerUnits.new()
	layer.realm_flags = load(FLAGS)
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.shown = true
	layer.refresh()
	return layer


## The fixture's field battle the day after its contact, both units in their cells on the stand-off's
## lines, `gap_m` of open ground between them, the camera on it: {repo, state, ctx, layer, own, foe}.
func _field(gap_m := 3000) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.open_country(Play.open_on_invasion(SuiteData.repo())))
	repo.balance["battle_standoff_gap_m"] = gap_m
	repo.balance["battle_deploy_step_m"] = gap_m + 1000  # both reach their lines within the day
	var state := Scenario.contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	var own := ""
	for code: String in state.regiments:
		if Vector2(state.regiments[code].x_m, state.regiments[code].y_m).distance_to(
				Vector2(state.foes[foe].x_m, state.foes[foe].y_m)) < 2000:
			own = code
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
	state.day += 1
	BattleDeployment.deploy_day(repo, state, state.battles[0])
	assert_eq((state.battles[0].ground.formed_day as Dictionary).size(), 2, "both are drawn up")
	var ctx := _ctx(repo, state)
	var at := ctx.to_world(Units.position_of(repo, state, Units.row(repo, own, state)))
	ctx.cam.camera.position = Vector3(at.x, 500.0, at.y + 500.0)
	ctx.cam.camera.look_at(Vector3(at.x, 0.0, at.y))
	return {"repo": repo, "state": state, "ctx": ctx, "layer": _layer(ctx), "own": own, "foe": foe}


## A `duel_shows` row (BattlePresentation.map_snapshot) of the fixture's battle, where the crown is "def":
## `winner` is a side.
func _row(f: Dictionary, fate: String, passes := 3, winner := "def", key := "duel:1") -> BattleMapView.DuelShow:
	return Rows.fill(BattleMapView.DuelShow.new(), {"key": key, "crown_code": f["own"], "enemy_code": f["foe"],
		"crown_side": "def", "winner": winner, "fate": fate, "passes": passes})


## A snapshot that holds these duels and nothing else.
static func _duels(shows: Array = []) -> BattleMapView:
	return Rows.fill(BattleMapView.new(), {"duel_shows": shows})


func _show(layer: Map3DLayerUnits) -> Map3DDuelShow:
	return layer.get_node(Map3DDuelShow.NAME) as Map3DDuelShow


## A block's first-rank front (its middle) and its half width, where its figures stand.
func _block(ctx: Map3DContext, piece: Map3DPiece) -> Dictionary:
	var face := MapCoords.facing_vector(piece.battle.facing_deg)
	var across := Vector2(-face.y, face.x)
	var points := PackedVector2Array()
	var reaches := PackedFloat32Array()
	var lo := INF
	var hi := -INF
	for group: Map3DPiece.Group in piece.battle.groups:
		var p := Map3DBattleGroups.stand_xz(ctx, piece, group)
		var reach: Vector2 = group.figure.build.extent * group.figure.build.node.global_basis.get_scale().x
		points.append(p)
		reaches.append(reach.y)
		lo = minf(lo, p.dot(across) - reach.x)
		hi = maxf(hi, p.dot(across) + reach.x)
	return {"front": Map3DCommanderRider.front_of(points, reaches, face), "half": (hi - lo) / 2.0}


## A champion's half extents at his drawn scale `k`, world metres (his model measured unplaced).
func _half(k: float) -> Vector2:
	var knight := (load(GameArt.path(GameArt.ARMY_MODELS, Map3DDuelShow.ARM)) as PackedScene).instantiate() as Node3D
	autofree(knight)
	return Map3DUnits.stand_extent(knight) * k


func _xz(node: Node3D) -> Vector2:
	return Vector2(node.global_position.x, node.global_position.z)


## Steps `show` STEP real seconds a frame until it ends, calling `look` with the riders each frame;
## the frames it played.
func _play_out(show: Map3DDuelShow, look: Callable) -> int:
	var frames := 0
	while show.playing() and frames < 1000:
		look.call(show.riders())
		show._process(STEP)
		frames += 1
	return frames


func test_the_champion_rides_with_a_salute_and_a_walk() -> void:
	var root := (load(GameArt.path(GameArt.ARMY_MODELS, Map3DDuelShow.ARM)) as PackedScene).instantiate() as Node3D
	add_child_autofree(root)
	var anim := Map3DUnits.find_anim(root)
	assert_true(anim.has_animation("SALUTE"), "the salute before the first pass")
	assert_eq(anim.get_animation("SALUTE").loop_mode, Animation.LOOP_NONE, "played once")
	assert_true(anim.has_animation("MARCH_WALK"), "the walk a prisoner is led at")
	assert_eq(anim.get_animation("MARCH_WALK").loop_mode, Animation.LOOP_LINEAR, "a loop")


## A champion wears his crest in his realm's colour (BATTLE_PARLEY.md §6): the cavalry's crest is hidden on
## every figure of the arm and shown on the two champions, each painted by the dress's overlay and tint.
func test_the_champion_wears_a_crest_in_his_realms_colour() -> void:
	var root := (load(GameArt.path(GameArt.ARMY_MODELS, Map3DDuelShow.ARM)) as PackedScene).instantiate() as Node3D
	add_child_autofree(root)
	var hidden := root.find_child(Map3DDuelShow.CREST, true, false) as MeshInstance3D
	assert_not_null(hidden, "the cavalry carries the crest")
	if hidden != null:
		assert_false(hidden.visible, "hidden on a cavalryman")
	var f := _field()
	var layer: Map3DLayerUnits = f["layer"]
	var show := _show(layer)
	layer.apply_battle_snapshot(_duels([_row(f, "killed")]))
	var overlay := GameArt.table(GameArt.UNIT_REALM_TINT).of(Map3DDuelShow.ARM) as Material
	for rider: Node3D in show.riders():
		var crest := rider.find_child(Map3DDuelShow.CREST, true, false) as MeshInstance3D
		assert_not_null(crest, "a champion's crest")
		if crest == null:
			continue
		var body := rider.find_child(Map3DDuelShow.ARM, true, false) as MeshInstance3D
		assert_true(crest.is_visible_in_tree(), "shown on the champion")
		var worn := crest.material_overlay as ShaderMaterial
		assert_not_null(worn, "the dress paints it")
		assert_same(crest.material_overlay, body.material_overlay, "in the colour of his surcoat")
		if worn != null:
			assert_same(worn, Map3DUnitDress.dyed(overlay, worn.get_shader_parameter("realm_tint")))
	show.finish()
	layer.apply_battle_snapshot(_duels())


## Every foot arm's line can raise its weapons for its champion (BATTLE_PARLEY.md §6): its row names a
## CHEER (army_art.csv `duel`) that its model has, played once.
func test_every_foot_arm_has_its_cheer() -> void:
	var repo := SuiteData.repo()
	for arm: String in ["infantry", "archers", "axemen", "heavy_infantry", "militia"]:
		var clips: Array = repo.army_art[arm].duel.get("CHEER", [])
		assert_false(clips.is_empty(), arm + " names a CHEER")
		var root := (load(GameArt.path(GameArt.ARMY_MODELS, arm)) as PackedScene).instantiate() as Node3D
		add_child_autofree(root)
		var anim := Map3DUnits.find_anim(root)
		for clip: String in clips:
			assert_true(anim.has_animation(clip), "%s %s is in the model" % [arm, clip])
			if anim.has_animation(clip):
				assert_eq(anim.get_animation(clip).loop_mode, Animation.LOOP_NONE, "%s %s plays once" % [arm, clip])


func test_the_phases_fit_the_show() -> void:
	var repo := SuiteData.repo()
	assert_lte(repo.bal("map3d_duel_ride_s") + 3.0 * repo.bal("map3d_duel_pass_s") + repo.bal("map3d_duel_fate_s")
		+ repo.bal("map3d_duel_return_s"), repo.bal("map3d_duel_show_s"), "three passes and the fate fit in the show")


## On wide ground, after three passes, a prisoner and his captor are still led all the way to
## the winner's line and stand there before the show ends: the walk takes what the show leaves.
func test_a_prisoner_reaches_the_line_on_wide_ground() -> void:
	var f := _field(5500)
	var repo: DataRepository = f["repo"]
	var layer: Map3DLayerUnits = f["layer"]
	var pieces := {f["own"]: layer.built_piece(f["own"]), f["foe"]: layer.built_piece(f["foe"])}
	var line: Vector2 = _block(f["ctx"], pieces[f["foe"]])["front"]
	var show := _show(layer)
	show.apply(_duels([_row(f, "captured", 3, "att", "duel:wide")]).duel_shows, pieces)
	assert_true(show.playing())
	var riders := show.riders()
	var reach := 3.0 * 2.0 * _half((riders[0] as Node3D).global_basis.get_scale().x).y  # three horse lengths
	var anim := Map3DUnits.find_anim(riders[0])
	var walk := repo.bal("map3d_duel_walk_stride_m") / anim.get_animation(Map3DAnimator.clip_named(anim, "MARCH_WALK")).length \
		* (riders[0] as Node3D).global_basis.get_scale().x
	# from the middle to the line at a natural walk takes longer than all the show leaves after the passes
	assert_gt(_xz(riders[0]).distance_to(line) / 2.0 / walk, repo.bal("map3d_duel_show_s") - repo.bal("map3d_duel_ride_s")
		- 2.0 * repo.bal("map3d_duel_pass_s") - repo.bal("map3d_duel_return_s"), "the ground is wider than a natural walk fits")
	var t := [0.0]
	var arrived := [INF]
	var frames := _play_out(show, func(now: Array) -> void:
		if arrived[0] == INF and maxf(_xz(now[0]).distance_to(line), _xz(now[1]).distance_to(line)) < reach:
			arrived[0] = t[0]
		t[0] += STEP)
	assert_lte(frames, roundi(repo.bal("map3d_duel_show_s") / STEP) + 1, "within the show's seconds (and the frame that ends it)")
	assert_lte(arrived[0], repo.bal("map3d_duel_show_s") - repo.bal("map3d_duel_return_s") + STEP,
		"both reach the winner's line, and stand there before the show ends")


func test_a_new_duel_plays_once() -> void:
	var f := _field()
	var layer: Map3DLayerUnits = f["layer"]
	var show := _show(layer)
	assert_not_null(show, "the layer makes the show")
	assert_false(show.playing())
	layer.apply_battle_snapshot(_duels([_row(f, "unhorsed")]))
	assert_true(show.playing(), "a duel the snapshot carries plays")
	assert_eq(show.riders().size(), 2, "two champions")
	show.finish()
	assert_false(show.playing())
	layer.apply_battle_snapshot(_duels([_row(f, "unhorsed")]))
	assert_false(show.playing(), "the same duel is shown once")
	layer.apply_battle_snapshot(_duels([_row(f, "unhorsed"), _row(f, "killed", 1, "", "duel:99")]))
	assert_true(show.playing(), "a new duel plays")
	show.finish()
	layer.apply_battle_snapshot(_duels())
	assert_false(show.playing(), "no row, no show")


func test_riders_meet_between_the_lines_and_never_leave_that_ground() -> void:
	var f := _field()
	var ctx: Map3DContext = f["ctx"]
	var layer: Map3DLayerUnits = f["layer"]
	# the fronts come from the same front_of / stand_xz path the show takes, over the real drawn pieces
	var own := _block(ctx, layer.built_piece(f["own"]))
	var foe := _block(ctx, layer.built_piece(f["foe"]))
	var from: Vector2 = own["front"]
	var to: Vector2 = foe["front"]
	var u := (to - from).normalized()
	var span := from.distance_to(to)
	var half := minf(float(own["half"]), float(foe["half"]))
	assert_gt(span, 0.0)
	var show := _show(layer)
	for fate: String in ["killed", "unhorsed", "wounded", "captured"]:
		show.apply(_duels([_row(f, fate, 3, "", "duel:" + fate)]).duel_shows, {f["own"]: layer.built_piece(f["own"]), f["foe"]: layer.built_piece(f["foe"])})
		assert_true(show.playing(), fate)
		var flank := 2.0 * _half((show.riders()[0] as Node3D).global_basis.get_scale().x).x
		var nearest := [INF]
		var frames := _play_out(show, func(riders: Array) -> void:
			for rider: Node3D in riders:
				var p := _xz(rider) - from
				assert_between(p.dot(u), -0.01, span + 0.01, fate + ": between the two fronts")
				assert_lte(absf(p.dot(u.orthogonal())), half + 0.01, fate + ": within the lines' width")
			nearest[0] = minf(nearest[0], _xz(riders[0]).distance_to(_xz(riders[1]))))
		assert_lt(nearest[0], span / 3.0, fate + ": the riders meet in the middle")
		assert_gte(nearest[0], flank - 0.01, fate + ": flank to flank at the closest, never through each other")
		assert_lte(frames, roundi(f["repo"].bal("map3d_duel_show_s") / STEP) + 1, fate + ": within the show's seconds (and the frame that ends it)")
		assert_gt(frames * STEP, f["repo"].bal("map3d_duel_ride_s") + 2.0 * f["repo"].bal("map3d_duel_pass_s"), fate + ": all three passes")


func test_the_fate_is_shown() -> void:
	var f := _field()
	var ctx: Map3DContext = f["ctx"]
	var layer: Map3DLayerUnits = f["layer"]
	var pieces := {f["own"]: layer.built_piece(f["own"]), f["foe"]: layer.built_piece(f["foe"])}
	var fronts := {f["own"]: _block(ctx, pieces[f["own"]])["front"], f["foe"]: _block(ctx, pieces[f["foe"]])["front"]}
	var show := _show(layer)
	for fate: String in ["killed", "unhorsed", "wounded", "captured"]:
		var foe_wins := fate in ["killed", "captured"]  # the crown's champion loses two of the four
		var winner := String(f["foe"]) if foe_wins else String(f["own"])
		var loser := String(f["own"]) if foe_wins else String(f["foe"])
		show.apply(_duels([_row(f, fate, 2, "att" if foe_wins else "def", "duel:fate:" + fate)]).duel_shows, pieces)
		assert_true(show.playing(), fate)
		var lost: Node3D = show.riders()[0 if foe_wins else 1]
		var won: Node3D = show.riders()[1 if foe_wins else 0]
		var anim := Map3DUnits.find_anim(lost)
		var skeleton := Map3DLocomotionPolicy.skeleton(anim)
		var bones := Map3DRiderFall.rider(f["repo"], skeleton)
		assert_not_null(bones, "the champion's rider and horse are separate bones")
		# the rider's seat and the horse's saddle, high over the figure's feet
		var heights := func() -> Vector2: return Vector2(skeleton.get_bone_global_pose(bones.roots[0]).origin.y,
			skeleton.get_bone_global_pose(bones.saddle).origin.y)
		var first: Vector2 = heights.call()
		var reach := 3.0 * 2.0 * _half(won.global_basis.get_scale().x).y  # three horse lengths
		var seen: Array = []
		var last := {}
		var home := String(winner if fate == "captured" else loser)
		var near := [INF]
		_play_out(show, func(riders: Array) -> void:
			var clip := String(anim.assigned_animation).get_file()
			if seen.is_empty() or seen[-1] != clip:
				seen.append(clip)
			near[0] = minf(near[0], maxf(_xz(lost).distance_to(fronts[home]), _xz(won).distance_to(fronts[home])))
			last["alpha"] = 1.0 - (Map3DUnits.meshes(lost)[0] as MeshInstance3D).transparency
			last["heights"] = heights.call()
			last["clip"] = clip)
		assert_has(seen, "HIT", fate + ": the last blow lands")
		var acted := seen.filter(func(clip: String) -> bool: return not clip in ["STANDBY", "MARCH"])
		assert_eq(acted[0], "SALUTE", fate + ": the champions salute before the first pass")
		assert_eq(seen.has("MARCH_WALK"), fate == "captured", fate + ": only a prisoner is led away at a walk")
		match fate:
			"killed":
				assert_eq(last["clip"], "DEATH", "the dead man lies")
				assert_lt(float(last["alpha"]), 1.0, "and fades")
			"unhorsed":  # unlike a plain halt, the man is down and his horse is not
				assert_lt(last["heights"].x, 0.25 * first.x, "thrown from the saddle to the ground")
				assert_gt(last["heights"].y, 0.8 * first.y, "his horse still stands")
				assert_eq(float(last["alpha"]), 1.0, "and he does not fade")
			_:
				assert_false("DEATH" in seen, fate)
				assert_lt(float(near[0]), reach,
					fate + ": both ride to the " + ("winner's" if fate == "captured" else "loser's") + " line")
		assert_false(is_instance_valid(won) and not won.is_queued_for_deletion(), fate + ": freed at the end")


func test_the_kernels_winner_wins_on_the_field() -> void:
	var f := _field()
	var repo: DataRepository = f["repo"]
	var state: GameState = f["state"]
	var battle: Battle = state.battles[0]
	repo.balance["battle_standoff_days"] = 1
	repo.balance["parley_min_fit_men"] = 300  # the fixture's foe is 306 men
	var formed := {}
	for side: String in Battle.SIDES:
		for code: String in battle.side(side).units:
			formed[code] = state.absolute_day()
	battle.ground.formed_day = formed
	var at := Units.at_m(repo, state, String(f["own"]))
	state.king_state.x_m = at.x
	state.king_state.y_m = at.y
	repo.balance["duel_odds_min_permille"] = 1000  # the crown's champion wins
	repo.balance["duel_odds_max_permille"] = 1000
	repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "killed", "weight": 1})] as Array[DuelFate]
	var offer := BattleParley.offer(repo, state, battle.id)
	assert_eq(offer.status, "blocked", "the king is asked")
	var crown := BattleParley.champions(repo, state, battle, BattleParley.crown_side(state, battle))
	var duel := BattleParley.choose(repo, state, String(offer.decision.token), "champion:" + crown[0]).duel
	assert_eq(duel.fate, "killed")
	var layer: Map3DLayerUnits = f["layer"]
	layer.apply_battle_snapshot(BattlePresentation.map_snapshot(repo, state, repo.resolve_realm("player_realm")))
	var show := _show(layer)
	assert_true(show.playing(), "the kernel's duel plays on the field")
	var crown_anim := Map3DUnits.find_anim(show.riders()[0])
	var foe_anim := Map3DUnits.find_anim(show.riders()[1])
	var seen := {"crown": [], "foe": []}
	_play_out(show, func(_riders: Array) -> void:
		seen["crown"].append(String(crown_anim.assigned_animation).get_file())
		seen["foe"].append(String(foe_anim.assigned_animation).get_file()))
	assert_has(seen["foe"], "DEATH", "the foe's champion falls: the crown's won")
	assert_does_not_have(seen["crown"], "DEATH")


func test_runs_on_a_stopped_clock_and_ends_on_a_click() -> void:
	var f := _field()
	var ctx: Map3DContext = f["ctx"]
	ctx.game.clock_fn = func() -> int: return 0
	var layer: Map3DLayerUnits = f["layer"]
	var show := _show(layer)
	layer.apply_battle_snapshot(_duels([_row(f, "killed")]))
	var riders := show.riders()
	var was := _xz(riders[0])
	show._process(0.5)
	assert_ne(_xz(riders[0]), was, "real seconds ride him on with the clock stopped")
	var motion := InputEventMouseMotion.new()
	assert_false(show.take_click(motion), "a mouse move is no click")
	assert_true(show.playing())
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	assert_true(show.take_click(click), "the click is the show's")
	assert_false(show.playing(), "a click ends it")
	for rider: Node3D in riders:
		assert_true(not is_instance_valid(rider) or rider.is_queued_for_deletion(), "both riders freed")
	assert_false(show.take_click(click), "with no show a click is the map's")


func test_no_battle_state_is_read() -> void:
	var f := _field()
	var layer: Map3DLayerUnits = f["layer"]
	var ctx: Map3DContext = f["ctx"]
	var blind := Map3DContext.new(f["repo"], ctx.meta)
	blind.game.state_fn = func() -> GameState:
		fail_test("the duel show read the battle state")
		return null
	blind.cam.view_size = ctx.cam.view_size
	blind.cam.camera = ctx.cam.camera
	var show := Map3DDuelShow.new()
	add_child_autofree(show)
	show.bind(blind, blind.cam, null)
	show.apply(_duels([_row(f, "killed")]).duel_shows, {f["own"]: layer.built_piece(f["own"]), f["foe"]: layer.built_piece(f["foe"])})
	assert_true(show.playing())
	assert_gt(_play_out(show, func(_riders: Array) -> void: pass), 10)


## BATTLE_PARLEY.md §6: the parley's horn, cheer and groan are installed, each a short one-shot.
func test_the_parley_sounds_load() -> void:
	for kind: String in ["HORN", "CHEER", "GROAN"]:
		var stream := GameArt.table(GameArt.PARLEY_SOUNDS).of(kind) as AudioStream
		assert_not_null(stream, kind)
		if stream != null:
			assert_between(stream.get_length(), 1.0, 8.0, kind + ": a one-shot of a few seconds")


## The horn sounds from the crown's line as the champions ride out; at the fate that line cheers if
## its man won and groans if he lost, and nothing else sounds from it.
func test_the_horn_opens_and_the_crowns_line_cheers_or_groans() -> void:
	var f := _field()
	var repo: DataRepository = f["repo"]
	var layer: Map3DLayerUnits = f["layer"]
	var pieces := {f["own"]: layer.built_piece(f["own"]), f["foe"]: layer.built_piece(f["foe"])}
	var crown: Node3D = (pieces[f["own"]] as Map3DPiece).node()
	var table := GameArt.table(GameArt.PARLEY_SOUNDS)
	var show := _show(layer)
	for winner: String in ["def", "att"]:  # the crown is "def"
		var cry := "CHEER" if winner == "def" else "GROAN"
		show.apply(_duels([_row(f, "wounded", 2, winner, "duel:cry:" + winner)]).duel_shows, pieces)
		var at := {}  # stream -> the second it was first heard from the crown's line
		var frames := [0]
		var look := func(_riders: Array) -> void:
			for player: AudioStreamPlayer3D in crown.find_children("*", "AudioStreamPlayer3D", false, false):
				if not at.has(player.stream):  # a call's player is renamed when an earlier one still rings
					at[player.stream] = frames[0] * STEP
			frames[0] += 1
		_play_out(show, look)
		assert_eq(at.keys().size(), 2, winner + ": the horn and one cry")
		assert_eq(float(at.get(table.of("HORN"), -1.0)), 0.0, winner + ": the horn as the champions ride out")
		assert_gt(float(at.get(table.of(cry), -1.0)), repo.bal("map3d_duel_ride_s") + repo.bal("map3d_duel_pass_s"),
			winner + ": the " + cry + " at the fate, after the passes")
		for player: Node in crown.find_children("*", "AudioStreamPlayer3D", false, false):
			player.free()


## At the fate the winner's line raises its weapons (BATTLE_PARLEY.md §6): every figure of it plays
## its arm's CHEER, each in its own time after the passes; the loser's line never does.
func test_the_winners_line_cheers_at_the_fate() -> void:
	var f := _field()
	var repo: DataRepository = f["repo"]
	var layer: Map3DLayerUnits = f["layer"]
	var pieces := {f["own"]: layer.built_piece(f["own"]), f["foe"]: layer.built_piece(f["foe"])}
	var show := _show(layer)
	for winner: String in ["def", "att"]:  # the crown is "def"
		var won: Map3DPiece = pieces[f["own"] if winner == "def" else f["foe"]]
		var lost: Map3DPiece = pieces[f["foe"] if winner == "def" else f["own"]]
		var cheers := not (repo.army_art[won.build.model].duel.get("CHEER", []) as Array).is_empty()
		show.apply(_duels([_row(f, "wounded", 2, winner, "duel:cheer:" + winner)]).duel_shows, pieces)
		var began := {}  # figure index -> the second its CHEER began
		var lost_cheered := [false]
		var frames := [0]
		var look := func(_riders: Array) -> void:
			for i in won.build.anims.size():
				if String((won.build.anims[i] as AnimationPlayer).current_animation).get_file() == "CHEER" and not began.has(i):
					began[i] = frames[0] * STEP
			for anim: AnimationPlayer in lost.build.anims:
				lost_cheered[0] = lost_cheered[0] or String(anim.current_animation).get_file() == "CHEER"
			frames[0] += 1
		_play_out(show, look)
		assert_false(lost_cheered[0], winner + ": the loser's line never cheers")
		if not cheers:
			assert_true(began.is_empty(), winner + ": an arm with no CHEER stands its guard")
			continue
		assert_eq(began.size(), won.build.anims.size(), winner + ": every figure of the winner's line cheers")
		var times: Array = began.values()
		assert_gt(float(times.min()), repo.bal("map3d_duel_ride_s") + repo.bal("map3d_duel_pass_s"), winner + ": at the fate, after the passes")
		assert_lte(float(times.max()) - float(times.min()), repo.bal("map3d_duel_cheer_spread_s") + STEP, winner + ": within the spread")
		assert_gt(float(times.max()), float(times.min()), winner + ": never all in step")


## The king who rides with a regiment stands behind its line in a battle, as small as its men, and not
## between the lines, where he would hide the envoys and the champions.
func test_the_king_stands_behind_the_line_he_rides_with() -> void:
	var f := _field()
	var ctx: Map3DContext = f["ctx"]
	var layer: Map3DLayerUnits = f["layer"]
	var block := layer.built_piece(f["own"])
	var at := Units.at_m(f["repo"], f["state"], f["own"])
	var king := Map3DKing.new()
	king.model = load("res://scenes/models/characters/king.tscn")
	add_child_autofree(king)
	king.bind(ctx, ctx.cam, ctx.game, layer)
	var alone := King.from_dict({"x_m": at.x, "y_m": at.y, "travel_state": "stationary"})
	king.apply_snapshot(Map3DSnapshot.new(alone))
	king.step(STEP)
	var tall := king.scale.y
	var with_it := alone.clone()
	with_it.follow_code = f["own"]
	with_it.travel_state = King.FOLLOWING
	king.apply_snapshot(Map3DSnapshot.new(with_it))
	king.step(STEP)
	var face := MapCoords.facing_vector(block.battle.facing_deg)
	for group: Map3DPiece.Group in block.battle.groups:
		assert_lt(_xz(king).dot(face), _xz(group.figure.build.node).dot(face), "behind every man of it")
	assert_almost_eq(king.scale.y * ctx.repo.bal("map3d_piece_size"), tall, 0.01, "and a man among them")


## The envoys (BATTLE_PARLEY.md §5.1): while the king has the choice two riders come out and halt
## facing each other in the middle; when it is made each rides back to his own line and is gone.
func test_the_envoys_meet_in_the_middle_and_ride_home() -> void:
	var f := _field()
	var ctx: Map3DContext = f["ctx"]
	var layer: Map3DLayerUnits = f["layer"]
	var fronts: Array = [_block(ctx, layer.built_piece(f["own"]))["front"], _block(ctx, layer.built_piece(f["foe"]))["front"]]
	var middle: Vector2 = (fronts[0] + fronts[1]) / 2.0
	var row := {"key": "parley:1:1:envoys", "crown_code": f["own"], "enemy_code": f["foe"],
		"crown_realm": ctx.repo.resolve_realm("player_realm"), "enemy_realm": ctx.repo.resolve_realm("raider_realm")}
	layer.apply_battle_snapshot(Rows.fill(BattleMapView.new(),
		{"envoy_shows": [Rows.fill(BattleMapView.EnvoyShow.new(), row)]}))
	var show := layer.envoy_show
	assert_eq(show.riders().size(), 2)
	assert_almost_eq(_xz(show.riders()[0]), fronts[0], Vector2.ONE * 0.01, "the crown's rides from its own front")
	for i: int in 100:
		show._process(STEP)
	var apart := _xz(show.riders()[1]) - _xz(show.riders()[0])
	assert_almost_eq((_xz(show.riders()[0]) + _xz(show.riders()[1])) / 2.0, middle, Vector2.ONE * 0.01, "they meet in the middle")
	assert_gt(apart.length(), 0.0)
	assert_lt(apart.length(), (fronts[1] as Vector2).distance_to(fronts[0]) / 2.0)
	var way: Vector2 = ((fronts[1] as Vector2) - fronts[0]).normalized()
	assert_gt(apart.dot(way), 0.0, "each on his own side")
	assert_gt(absf(apart.dot(way.orthogonal())), apart.length() / 4.0, "and beside the other, not hidden behind him, seen from a line")
	layer.apply_battle_snapshot(BattleMapView.new())
	show._process(STEP)
	assert_lt(_xz(show.riders()[0]).distance_to(fronts[0]), middle.distance_to(fronts[0]), "he turns for his own line")
	for i: int in 100:
		show._process(STEP)
	assert_eq(show.riders(), [], "and is gone")
