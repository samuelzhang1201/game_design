extends GutTest
## A unit in a battle is a compact block of twelve figures (Map3DBlock): how it is laid out, and how
## six a side look on the map from the stand-off to the first rout: no figure in a block of the other
## side, every commander close behind his own rear rank, a blow only while the kernel has its unit in
## a fight.

const SuiteData := preload("res://tests/suite_data.gd")
const DrawnUp := preload("res://tests/fixtures/battle_drawn_up.gd")
const Play := preload("res://tests/invasion_play.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const FLAGS := "res://assets/2D/flags/realms/national_flags.tres"
const DT := 0.1
const FOOT := ["infantry", "heavy_infantry", "axemen", "archers", "archers", "infantry"]
const HORSE := ["cavalry", "cavalry", "infantry", "archers", "cavalry", "infantry"]
var _revision := 0  ## the last one _hold_state fed


func test_a_block_is_full_at_the_start_whatever_the_headcount_and_loses_a_figure_a_twelfth() -> void:
	var repo := SuiteData.repo()
	assert_eq(Map3DBlock.full(repo), 12, "four files by three ranks")
	for men: int in [1, 50, 400, 1000]:
		assert_eq(Map3DBlock.figures(repo, men, men), 12, "%d men" % men)
	assert_eq(Map3DBlock.figures(repo, 0, 1000), 0)
	assert_eq(Map3DBlock.figures(repo, 917, 1000), 12, "83 of 1000 lost: not a twelfth yet")
	assert_eq(Map3DBlock.figures(repo, 916, 1000), 11)
	assert_eq(Map3DBlock.figures(repo, 500, 1000), 6)
	assert_eq(Map3DBlock.figures(repo, 1, 1000), 1, "the last man is drawn")
	assert_eq(Map3DBlock.figures(repo, 1200, 1000), 12, "men who joined it make no block larger")


func test_a_block_fills_from_its_front_and_each_rank_from_its_middle() -> void:
	assert_eq(range(12).map(func(slot: int) -> int: return Map3DBlock.rank_of(slot, 4)), [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2])
	assert_eq(range(4).map(func(slot: int) -> int: return Map3DBlock.file_of(slot, 4)), [1, 2, 0, 3], "the two middle files first")
	var repo := SuiteData.repo()
	var shape := Map3DBlock.Shape.new()
	shape.pitch = Vector2(10, 20)
	shape.side = 3.0
	shape.front = 5.0
	assert_eq(Map3DBlock.spot(shape, Map3DBlock.place_of(repo, "", 0)), Vector2(-2, 5), "half a file left of the middle, on the front")
	assert_eq(Map3DBlock.spot(shape, Map3DBlock.place_of(repo, "", 11)), Vector2(18, -35), "the rightmost file, two ranks behind")


## A unit has the same men in a battle as before it: each walks from where he stood to his own
## place in the block, and nobody comes or goes.
func test_a_unit_s_own_men_walk_into_its_block() -> void:
	var repo := SuiteData.open_country(Play.open_on_invasion(SuiteData.repo()))
	var state := Scenario.contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	var layer := _layer(repo, state, Units.at_m(repo, state, foe))
	var piece := layer.built_piece(foe)
	assert_false(piece.in_battle())
	var stood := PackedVector2Array(piece.build.figs.map(func(fig: Node3D) -> Vector2:
		return Vector2(fig.global_position.x, fig.global_position.z)))
	var tall: float = piece.build.height_m * piece.build.node.scale.y
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
	layer.refresh()
	piece = layer.built_piece(foe)
	assert_true(piece.in_battle())
	assert_eq(__stood(piece).size(), stood.size(), "as many men as before")
	var figure := piece.battle.groups[0].figure.build
	assert_almost_eq(figure.height_m * figure.node.scale.y, tall, tall * repo.bal("map3d_march_stature_spread"), "and as tall, each his own height")
	var from := Array(stood)
	for at in __stood(piece):
		var own := from.filter(func(spot: Vector2) -> bool: return spot.distance_to(at) < 0.1)
		assert_eq(own.size(), 1, "each starts where one of them stood")
		from.erase(own[0] if not own.is_empty() else Vector2.INF)
	var laid := piece.battle.groups.map(func(group: Map3DPiece.Group) -> Vector2:
		return Map3DBattleGroups.stand_xz(layer.ctx, piece, group))
	var frames := 0
	while piece.battle.easing and frames < 2000:
		frames += 1
		layer.step(DT)
	assert_between(frames, 2, 1999, "they walked there")
	for i: int in laid.size():
		assert_lt(__stood(piece)[i].distance_to(laid[i]), 0.1, "man %d is in his place" % i)


## No arm is still on its way days after the kernel has its unit in the line: guns, whose crew shove them
## at a quarter of the foot's pace, stand in their places about when the archers in the next cell do.
func test_no_arm_walks_into_its_block_much_slower_than_the_foot() -> void:
	var took := {}
	for arm: String in ["infantry", "archers", "artillery"]:
		var f := DrawnUp.field(SuiteData.with_standoff(SuiteData.repo()), 7, ["infantry", arm], ["infantry"], 400)
		var battle: Battle = f.battle
		f.state.battles.clear()
		var layer := _view(f)  # a crowd, as it marches
		f.state.battles.assign([battle])
		DrawnUp.draw_up(f)
		layer.refresh()
		_hold_state(layer, true)
		var piece := layer.built_piece(String(f.att[1]))
		var seconds := 0.0
		while piece.battle.easing and seconds < 100.0:
			layer.step(DT)
			seconds += DT
		took[arm] = seconds
		gut.p("%s: %.1f s" % [arm, seconds])
		assert_between(seconds, 1.0, float(took["infantry"]) * 3.0, arm)


## The day's steps take both units one way, so one falls back to its line and turns about first while
## the other marches the same way behind it: they step off together, and neither walks into the
## other's back. Two units met as near as 2,500 m stood with the edges of their crowds in each other;
## those men part, and nobody goes back in.
func test_two_blocks_forming_up_never_pass_through_each_other() -> void:
	var repo := SuiteData.with_standoff(SuiteData.open_country(Play.open_on_invasion(SuiteData.repo())))
	for apart_m: int in [2500, 3500, 4900]:  # a day's march brings two units this near when their battle begins
		for aside_m: int in [-4000, 0, 4000]:
			var state := Scenario.contact(repo, 10)
			var foe := String(state.foes.keys()[0])
			Regiment.edit_of(state, foe).x_m = state.foes[foe].x_m + apart_m - 1000
			var layer := _layer(repo, state, Units.at_m(repo, state, foe))
			assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
			for code: String in state.battles[0].att.units + state.battles[0].def.units:  # the day's steps to their lines
				Regiment.edit_of(state, code).x_m += aside_m
			layer.refresh()
			var blocks: Array[Map3DPiece] = []
			for code: String in state.battles[0].att.units + state.battles[0].def.units:
				blocks.append(layer.built_piece(code))
			var what := "%d m apart, %d m to their lines" % [apart_m, aside_m]
			var frames := 0
			var apart := not __mixed(blocks[0], blocks[1])
			assert_true(apart or apart_m == 2500, "%s: their men stand apart as they meet" % what)
			_hold_state(layer, true)
			while blocks.any(func(piece: Map3DPiece) -> bool: return piece.battle.easing) and frames < 2000:
				frames += 1
				var mixed := __mixed(blocks[0], blocks[1])
				apart = apart or not mixed
				if apart and mixed:
					fail_test("%s: a man of one block is in the other in frame %d" % [what, frames])
					break
				layer.step(DT)
			assert_between(frames, 2, 1999, "%s: they walked" % what)
			assert_true(apart, "%s: their blocks stand apart" % what)


## A tactic weighed in the stand-off is seen on the field at once: the men walk into its places, no two
## tactics of an arm look the same, and no man stands in another.
func test_the_men_walk_into_the_places_of_the_tactic_that_is_weighed() -> void:
	var repo := SuiteData.with_standoff(SuiteData.repo())
	repo.balance["battle_standoff_days"] = 9
	var arms := ["infantry", "cavalry", "archers"]
	var f := DrawnUp.field(repo, 7, arms, arms, 400)
	__lead(f)
	DrawnUp.draw_up(f)
	var layer := _view(f)
	for i: int in arms.size():
		var own: String = {"infantry": "foot", "cavalry": "horse", "archers": "archers"}[arms[i]]
		var code: String = f.att[i]
		var piece := layer.built_piece(code)
		var seen := {}
		for tactic: String in BattleTactics.of_arm(repo, own):
			layer.weigh({code: tactic}, {})
			_play(f, layer, 12.0)
			var middle := __middle(__stood(piece))
			var places: Array = Array(__stood(piece)).map(func(at: Vector2) -> Vector2i: return Vector2i((at - middle).round()))
			for other: String in seen:
				assert_ne(places, seen[other], "%s: %s stands as %s does" % [arms[i], tactic, other])
			seen[tactic] = places
			var width := piece.battle.groups[0].figure.build.bounds_model.size.x * piece.battle.groups[0].figure.build.node.scale.x
			var nearest := INF
			var stood := __stood(piece)
			for a: int in stood.size():
				for b: int in a:
					nearest = minf(nearest, stood[a].distance_to(stood[b]))
			gut.p("%s %s: nearest %.1f, a man %.1f wide" % [arms[i], tactic, nearest, width])
			assert_gt(nearest, width * 0.5, "%s %s: no man in another" % [arms[i], tactic])
		assert_gt(seen.size(), 1, arms[i])


static func __mixed(a: Map3DPiece, b: Map3DPiece) -> bool:
	for pair: Array in [[a, b], [b, a]]:
		var hull := Geometry2D.convex_hull(__stood(pair[1]))
		for man in __stood(pair[0]):
			if Geometry2D.is_point_in_polygon(man, hull):
				return true
	return false


static func __middle(points: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in points:
		sum += p
	return sum / points.size()


## The drawn field of `f`'s battle.
func _view(f: Dictionary) -> Map3DLayerUnits:
	return _layer(f.repo, f.state, DrawnUp.PLACE)


## The units of `state` as the map draws them, the camera over `at_m`, the clock running.
func _layer(repo: DataRepository, state: GameState, at_m: Vector2i) -> Map3DLayerUnits:
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.game.clock_fn = func() -> int: return 1
	ctx.game.dev = true
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	var here := ctx.to_world(MapCoords.metres_to_pack(repo, at_m))
	ctx.cam.camera.position = Vector3(here.x, 500, here.y + 500)
	ctx.cam.camera.look_at(Vector3(here.x, 0, here.y))
	var layer := Map3DLayerUnits.new()
	layer.realm_flags = load(FLAGS)
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.shown = true
	layer.refresh()
	return layer


## What a stretch of the battle showed: the most figures inside a block of the other side, the blows
## struck by units in no fight, those struck in all, and the least and most clear ground, in his own
## lengths, between a rear rank's backs and its commander's horse; the least ground between
## neighbours who stand in one line, in files.
class Seen:
	var inside := 0
	var idle := PackedStringArray()
	var blows := {}  ## code -> frames a figure of it was striking
	var clear := Vector2(INF, -INF)
	var leaderless := {}
	var apart := INF


## Feeds `layer` a kernel's revision while nothing writes the state, as the game does between two
## writes, so that what the map derives from the state is worked out once (Map3DGameView.per_revision)
## and not every frame. `still` false takes it away: a test edits the state with no kernel to say so.
func _hold_state(layer: Map3DLayerUnits, still: bool) -> void:
	_revision += 1
	var held := _revision
	layer.ctx.game.revision_fn = (func() -> int: return held) if still else Callable()


## Plays `seconds` of the drawn field. The state stands still meanwhile.
func _play(f: Dictionary, layer: Map3DLayerUnits, seconds: float) -> Seen:
	var seen := Seen.new()
	var fights := DrawnUp.pairs(f)
	_hold_state(layer, true)
	for i in roundi(seconds / DT):
		layer.step(DT)
		for side: String in Battle.SIDES:
			for code: String in f.battle.side(side).units:
				var piece := layer.built_piece(code)
				if piece == null or not piece.in_battle() or piece.battle.groups.is_empty():
					continue
				__commander(piece, seen, code)
				__blows(f, piece, fights, seen, code)
				if (f.battle.ground.cells as Dictionary).has(code):
					__ground(f, layer, piece, seen, side, code)
	_hold_state(layer, false)
	return seen


func __commander(piece: Map3DPiece, seen: Seen, code: String) -> void:
	var rider := Map3DCommanderRider.of_piece(piece)
	if rider == null:
		seen.leaderless[code] = true
		return
	rider.stand(DT)
	var face := MapCoords.facing_vector(piece.battle.lay_deg)
	var back := INF
	for p in __stood(piece):
		back = minf(back, p.dot(face))
	var figure := piece.battle.groups[0].figure.build
	back -= figure.bounds_model.end.z * figure.node.scale.x
	var length := 2.0 * rider._half.y * rider.global_basis.get_scale().x
	var clear := (back - Vector2(rider.global_position.x, rider.global_position.z).dot(face)) / length - 0.5
	seen.clear = Vector2(minf(seen.clear.x, clear), maxf(seen.clear.y, clear))


func __blows(f: Dictionary, piece: Map3DPiece, fights: Array[LinePair], seen: Seen, code: String) -> void:
	var strikes: Array = f.repo.army_art[piece.build.model].duel.get("STRIKE", [])
	for group in piece.battle.groups:
		if String(group.figure.build.anims[0].current_animation).get_file() in strikes:
			seen.blows[code] = int(seen.blows.get(code, 0)) + 1
			if BattleEngagement.pair_of(fights, code) == null:
				seen.idle.append(code)


func __ground(f: Dictionary, layer: Map3DLayerUnits, piece: Map3DPiece, seen: Seen, side: String, code: String) -> void:
	var face := MapCoords.facing_vector(piece.battle.lay_deg)
	var across := Vector2(-face.y, face.x)
	for other_side: String in Battle.SIDES:
		for other: String in f.battle.side(other_side).units:
			var foe := layer.built_piece(other)
			if other == code or not (f.battle.ground.cells as Dictionary).has(other) or foe.battle.groups.is_empty():
				continue
			if other_side != side:
				var hull := Geometry2D.convex_hull(__stood(foe))
				for p in __stood(piece):
					seen.inside += int(hull.size() > 3 and Geometry2D.is_point_in_polygon(p, hull))
			elif BattleDeployment.formed(f.battle, code) and BattleDeployment.formed(f.battle, other) and f.battle.ground.cells[other]["line"] == f.battle.ground.cells[code]["line"]:
				var mine := __span(__stood(piece), across)
				var theirs := __span(__stood(foe), across)
				var gap := maxf(theirs.x - mine.y, mine.x - theirs.y)
				seen.apart = minf(seen.apart, gap / maxf(piece.battle.shape.pitch.x, foe.battle.shape.pitch.x))


static func __stood(piece: Map3DPiece) -> PackedVector2Array:
	return PackedVector2Array(piece.battle.groups.map(func(group: Map3DPiece.Group) -> Vector2:
		var at := group.figure.build.node.global_position
		return Vector2(at.x, at.z)))


static func __span(points: PackedVector2Array, across: Vector2) -> Vector2:
	var out := Vector2(INF, -INF)
	for p in points:
		out = Vector2(minf(out.x, p.dot(across)), maxf(out.y, p.dot(across)))
	return out


func _check(seen: Seen, what: String) -> void:
	gut.p("%s: inside %d, idle %d, blows by %d units, commanders %.2f to %.2f lengths clear, neighbours %.2f files apart" % [
		what, seen.inside, seen.idle.size(), seen.blows.size(), seen.clear.x, seen.clear.y, seen.apart])
	assert_eq(seen.inside, 0, what + ": no figure inside a block of the other side")
	assert_eq(seen.idle, PackedStringArray(), what + ": nobody strikes with no fight")
	assert_eq(seen.leaderless, {}, what + ": every block has its commander")
	assert_between(seen.clear.x, 0.0, 1.0, what + ": a commander is behind his men")
	assert_between(seen.clear.y, 0.0, 1.0, what + ": and within a length of them")
	assert_gt(seen.apart, 1.0, what + ": open ground between neighbours")


## Six a side: they form and stand off, the lines close, they fight, and one breaks.
func _battle(att: Array, def: Array) -> void:
	var repo := SuiteData.with_standoff(SuiteData.repo())
	var f := DrawnUp.field(repo, 7, att, def, 400)
	DrawnUp.fixed_losses(repo, 60)
	__lead(f)
	repo.balance["battle_standoff_days"] = 9  # until the test has seen them stand off
	DrawnUp.draw_up(f)
	assert_false(f.battle.ground.joined_day >= 0, "they stand off")
	var layer := _view(f)
	for code: String in f.battle.ground.cells:
		assert_eq(layer.built_piece(code).build.figures, 12, code)
	var seen := _play(f, layer, 3.0)
	_check(seen, "stand-off")
	assert_eq(seen.blows, {}, "no blow in the stand-off")
	repo.balance["battle_standoff_days"] = 1
	DrawnUp.next_day(f)
	assert_true(f.battle.ground.joined_day >= 0, "the lines close")
	_check(_play(f, layer, 12.0), "closing")
	assert_false(DrawnUp.fight(f).is_empty(), "a round is fought")
	DrawnUp.next_day(f)
	__lead(f)
	seen = _play(f, layer, 6.0)
	_check(seen, "fight")
	for fight in DrawnUp.pairs(f):
		assert_true(seen.blows.has(fight.att) or seen.blows.has(fight.def), "%s against %s trade blows" % [fight.att, fight.def])
	var fight: LinePair = DrawnUp.pairs(f)[0]
	Regiment.edit_of(f.state, fight.def).morale = 1
	DrawnUp.fight(f)
	assert_true((f.battle.flight.broken as Dictionary).has(fight.def), "one breaks")
	DrawnUp.next_day(f)
	__lead(f)
	_check(_play(f, layer, 12.0), "rout")
	# out of reach of every foe it is a unit on its road, though the battle lists it still
	Regiment.edit_of(f.state, fight.def).x_m -= 6000
	layer.refresh()
	assert_true(fight.def in f.battle.def.units, "the battle lists it")
	var piece := layer.built_piece(fight.def)
	assert_false(piece.in_battle(), "no block")
	assert_eq(piece.build.figures, 12, "its twelve men")
	_check(_play(f, layer, 2.0), "flight")


func test_a_block_that_loses_men_as_it_closes_keeps_its_commander_clear() -> void:
	var repo := SuiteData.with_standoff(SuiteData.repo())
	var f := DrawnUp.field(repo, 7, FOOT, FOOT, 400)
	__lead(f)
	repo.balance["battle_standoff_days"] = 9
	DrawnUp.draw_up(f)
	BattleReport.enroll(f.state, f.battle, f.def[0], "def")  # the men it brought
	var layer := _view(f)
	_play(f, layer, 3.0)
	repo.balance["battle_standoff_days"] = 1
	DrawnUp.next_day(f)
	_play(f, layer, 0.5)
	assert_true(layer.built_piece(f.def[0]).battle.marching, "the lines close")
	Personnel.move(repo, f.state, f.def[0], "fit", "dead", 300)
	__lead(f)
	layer.refresh()
	assert_lt(layer.built_piece(f.def[0]).build.figures, 12, "men fall as it goes")
	_check(_play(f, layer, 12.0), "closing with losses")


## A unit that has given up its cell stays in its battle's lists until it is apart. It is drawn as a
## block while a pursuer strikes it, and as its men on their road once nobody does.
func test_a_unit_on_its_way_out_is_drawn_on_its_road() -> void:
	var repo := SuiteData.with_standoff(SuiteData.repo())
	var f := DrawnUp.draw_up(DrawnUp.field(repo, 7, ["infantry", "infantry"], ["infantry", "infantry"], 400))
	repo.balance["battle_standoff_days"] = 1
	DrawnUp.next_day(f)
	assert_true(f.battle.ground.joined_day >= 0, "the lines close")
	var layer := _view(f)
	var code := String(f.att[0])
	f.battle.att.order = Battle.Order.new("retreat")
	f.battle.def.order = Battle.Order.new("attack")
	layer.refresh()
	assert_true(layer.built_piece(code).in_battle(), "a block while it holds its cell")
	(f.battle.ground.cells as Dictionary).erase(code)
	layer.refresh()
	assert_not_null(DrawnUp.pair_of(f, code), "a pursuer strikes it")
	assert_true(layer.built_piece(code).in_battle(), "a block while it is struck")
	var at := Units.at_m(repo, f.state, code)
	var entry := Regiment.edit_of(f.state, code)
	entry.y_m = at.y + 9000
	entry.order = ArmySystem.ORDER_MARCH
	entry.dest_x_m = at.x
	entry.dest_y_m = at.y + 40000
	layer.refresh()
	assert_null(DrawnUp.pair_of(f, code), "nobody strikes it")
	assert_true(code in f.battle.att.units, "the battle lists it")
	var piece := layer.built_piece(code)
	assert_false(piece.in_battle(), "no block")
	assert_eq(piece.build.figures, 12, "its twelve men")
	assert_not_null(piece.rally, "its men walk into it")
	var road := Vector2(0, 1)
	for i in 20:
		layer.step(DT)
	assert_almost_eq(wrapf(layer._walk.wanted_yaw_of(code) - Map3DUnits.facing_yaw(road, piece.build.stand_deg), -PI, PI), 0.0, 0.05,
		"it faces along its road")


## A commander for every unit: the fixture's rosters name none, and a round clears a name nobody bears.
static func __lead(f: Dictionary) -> void:
	for code: String in f.att + f.def:
		(f.state as GameState).military_rosters[code].commander_id = "commander:" + code


func test_six_foot_a_side_from_the_stand_off_to_a_rout() -> void:
	_battle(FOOT, FOOT)


func test_six_a_side_with_horse_from_the_stand_off_to_a_rout() -> void:
	_battle(HORSE, HORSE)


func test_horse_against_foot_from_the_stand_off_to_a_rout() -> void:
	_battle(HORSE, FOOT)


## A unit kept in reserve is in no fight (BattleEngagement.pairs): its block stands ready behind the
## line while the line before it fights. The same bows, sent in, shoot.
func test_a_block_in_reserve_stands_and_does_not_strike() -> void:
	for held: bool in [true, false]:
		var f := DrawnUp.field(SuiteData.with_standoff(SuiteData.repo()), 7, ["infantry", "infantry", "archers"], ["infantry", "infantry"], 400)
		__lead(f)
		var bows := String(f.att[2])
		if held:
			f.battle.ground.reserves = {bows: {"since_day": f.state.absolute_day(), "reason": Msg.make("battle.reason.task_holds")}}
		DrawnUp.draw_up(f)
		for day in 3:
			if not f.battle.ground.joined_day >= 0:
				DrawnUp.next_day(f)
		assert_true(f.battle.ground.joined_day >= 0, "the lines close")
		var layer := _view(f)
		var seen := _play(f, layer, 8.0)
		assert_gt(seen.blows.size(), 0, "the line fights")
		assert_eq(BattleEngagement.pair_of(DrawnUp.pairs(f), bows) == null, held)
		assert_eq(String(layer.built_piece(bows).clip.action), "GARRISON" if held else "ATTACK")
		assert_eq(seen.blows.has(bows), not held, "nobody of it strikes or shoots in reserve")
		assert_eq(seen.idle, PackedStringArray())
