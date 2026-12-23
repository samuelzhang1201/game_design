extends GutTest
## A unit in a battle is a compact block of twelve figures (Map3DBlock): how it is laid out, and how
## six a side look on the map from the stand-off to the first rout: no figure in a block of the other
## side, every commander close behind his own rear rank, a blow only while the kernel has its unit in
## a fight.

const SuiteData := preload("res://tests/suite_data.gd")
const DrawnUp := preload("res://tests/fixtures/battle_drawn_up.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const FLAGS := "res://assets/2D/flags/realms/national_flags.tres"
const DT := 0.1
const FOOT := ["infantry", "heavy_infantry", "axemen", "archers", "archers", "infantry"]
const HORSE := ["cavalry", "cavalry", "infantry", "archers", "cavalry", "infantry"]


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
	var shape := Map3DBlock.Shape.new()
	shape.pitch = Vector2(10, 20)
	shape.side = 3.0
	shape.front = 5.0
	assert_eq(Map3DBlock.spot(shape, 0, 4), Vector2(-2, 5), "half a file left of the middle, on the front")
	assert_eq(Map3DBlock.spot(shape, 11, 4), Vector2(18, -35), "the rightmost file, two ranks behind")


## The drawn field of `f`'s battle: its layer, the clock running, and the codes of every unit.
func _view(f: Dictionary) -> Map3DLayerUnits:
	var state: GameState = f.state
	var ctx := Map3DContext.new(f.repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.game.clock_fn = func() -> int: return 1
	ctx.game.dev = true
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	var here := ctx.to_world(ArmyRoute.metres_to_pack(f.repo, DrawnUp.PLACE))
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


## Plays `seconds` of the drawn field.
func _play(f: Dictionary, layer: Map3DLayerUnits, seconds: float) -> Seen:
	var seen := Seen.new()
	var fights := DrawnUp.pairs(f)
	for i in roundi(seconds / DT):
		layer.step(DT)
		for side: String in BattleSystem.SIDES:
			for code: String in f.battle[side]:
				var piece := layer.built_piece(code)
				if piece == null or not piece.in_battle() or piece.battle.groups.is_empty():
					continue
				__commander(piece, seen, code)
				__blows(f, piece, fights, seen, code)
				if (f.battle["cells"] as Dictionary).has(code):
					__ground(f, layer, piece, seen, side, code)
	return seen


func __commander(piece: Map3DPiece, seen: Seen, code: String) -> void:
	var rider := Map3DCommanderRider.of_piece(piece)
	if rider == null:
		seen.leaderless[code] = true
		return
	rider.stand(DT)
	var face := WarFront.facing_vector(piece.battle.lay_deg)
	var back := INF
	for p in __stood(piece):
		back = minf(back, p.dot(face))
	var figure := piece.battle.groups[0].figure.build
	back -= figure.bounds_model.end.z * figure.node.scale.x
	var length := 2.0 * rider._half.y * rider.global_basis.get_scale().x
	var clear := (back - Vector2(rider.global_position.x, rider.global_position.z).dot(face)) / length - 0.5
	seen.clear = Vector2(minf(seen.clear.x, clear), maxf(seen.clear.y, clear))


func __blows(f: Dictionary, piece: Map3DPiece, fights: Array[Dictionary], seen: Seen, code: String) -> void:
	var strikes: Array = Map3DClipChain.of_column(f.repo.army_art[piece.build.model], "duel").get("STRIKE", [])
	for group in piece.battle.groups:
		if String(group.figure.build.anims[0].current_animation).get_file() in strikes:
			seen.blows[code] = int(seen.blows.get(code, 0)) + 1
			if BattleEngagement.pair_of(fights, code).is_empty():
				seen.idle.append(code)


func __ground(f: Dictionary, layer: Map3DLayerUnits, piece: Map3DPiece, seen: Seen, side: String, code: String) -> void:
	var face := WarFront.facing_vector(piece.battle.lay_deg)
	var across := Vector2(-face.y, face.x)
	for other_side: String in BattleSystem.SIDES:
		for other: String in f.battle[other_side]:
			var foe := layer.built_piece(other)
			if other == code or not (f.battle["cells"] as Dictionary).has(other) or foe.battle.groups.is_empty():
				continue
			if other_side != side:
				var hull := Geometry2D.convex_hull(__stood(foe))
				for p in __stood(piece):
					seen.inside += int(hull.size() > 3 and Geometry2D.is_point_in_polygon(p, hull))
			elif BattleDeployment.formed(f.battle, code) and BattleDeployment.formed(f.battle, other) and f.battle["cells"][other]["line"] == f.battle["cells"][code]["line"]:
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
	assert_false(f.battle.has("joined_day"), "they stand off")
	var layer := _view(f)
	for code: String in f.battle["cells"]:
		assert_eq(layer.built_piece(code).build.figures, 12, code)
	var seen := _play(f, layer, 3.0)
	_check(seen, "stand-off")
	assert_eq(seen.blows, {}, "no blow in the stand-off")
	repo.balance["battle_standoff_days"] = 1
	DrawnUp.next_day(f)
	assert_true(f.battle.has("joined_day"), "the lines close")
	_check(_play(f, layer, 12.0), "closing")
	assert_false(DrawnUp.fight(f).is_empty(), "a round is fought")
	DrawnUp.next_day(f)
	__lead(f)
	seen = _play(f, layer, 6.0)
	_check(seen, "fight")
	for fight in DrawnUp.pairs(f):
		assert_true(seen.blows.has(fight["att"]) or seen.blows.has(fight["def"]), "%s against %s trade blows" % [fight["att"], fight["def"]])
	var fight: Dictionary = DrawnUp.pairs(f)[0]
	Units.record(f.state, fight["def"])["morale"] = 1
	DrawnUp.fight(f)
	assert_true((f.battle["broken"] as Dictionary).has(fight["def"]), "one breaks")
	DrawnUp.next_day(f)
	__lead(f)
	_check(_play(f, layer, 12.0), "rout")
	# it runs on, and loses men on the road: nobody stays behind with them
	var fleeing := Units.record(f.state, fight["def"])
	fleeing["x_m"] = int(fleeing["x_m"]) - 6000
	layer.refresh()
	_check(_play(f, layer, 2.0), "flight")
	Personnel.move(repo, f.state, fight["def"], "fit", "dead", 80)
	__lead(f)
	layer.refresh()
	_check(_play(f, layer, 12.0), "flight with losses")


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
