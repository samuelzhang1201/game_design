extends SessionTest
## No foot slides on the march (Map3DMarchMen): frame by frame, from the order to the halt, every man
## and the commander cover ground only the way they face, and as much of it as their legs walk.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")
const DT := 1.0 / 60.0

var _view: Map3DView


func before_all() -> void:
	FixtureWorld.open_in_views("map3d_march_men")


func after_all() -> void:
	FixtureWorld.close_in_views()


## The crown's first land regiment drawn with each figure of `arms`, {figure: code}, on a new reign's map.
func _regiments(arms: Array) -> Dictionary:
	session.run(&"start_campaign", [42])
	_view = map_view()
	_view.size = Vector2(1600, 900)
	add_child_autofree(_view)
	_view.activate()
	_view.set_military(true)
	_view.set_process(false)
	var repo := session.kernel.data
	var out := {}
	for reg: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), session.kernel.state):
		var figure := Map3DFormation.figure_of(repo, reg)
		if figure in arms and not out.has(figure) and not reg.is_naval and ArmySystem.headcount(repo, reg) > 0:
			out[figure] = reg.regiment_code
	return out


## `code` sent `way` metres off at clock `speed`, with the camera over it.
func _send(code: String, way: Vector2i, speed: int) -> void:
	var repo := session.kernel.data
	var row := Units.row(repo, code, session.kernel.state)
	_view.look_at_pack(Vector2(float(row.x), float(row.y)), Map3DGeometry.distance_for_bar(repo, _view._ctx.meta,
		repo.bal("map3d_unit_symbol_leave_scale") * 0.5, _view._ctx.cam.view_size.y))
	var to := Units.at_m(repo, session.kernel.state, code) + way
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march_m(repo, st, code, to))
	session.clock.set_speed(speed)


## `seconds` of play. Each frame what each man of `code` covered is held against what his legs walked:
## {"slid": the share of all the ground that no step of his covers, "worst": the longest slide of one frame in
## strides, "covered": the strides covered, "farthest": how far a man was from his place, in strides}.
func _watch(code: String, seconds: float) -> Dictionary:
	var units := _view._units as Map3DLayerUnits
	var was := {}
	var out := {"slid": 0.0, "worst": 0.0, "covered": 0.0, "farthest": 0.0}
	for f in roundi(seconds / DT):
		session.clock.step(DT, func() -> bool: return true, func(_o: Variant) -> void: pass)
		units.step(DT)
		var piece := units.built_piece(code)
		if piece == null or piece.in_battle():
			break
		var node := piece.build.node
		for i in piece.build.figs.size():
			var fig: Node3D = piece.build.figs[i]
			var stride := piece.build.stride_m * fig.global_basis.get_scale().x
			var at := Vector2(fig.global_position.x, fig.global_position.z)
			if was.has(i):
				var went: Vector2 = (at - was[i]) / stride
				var ahead := -fig.global_basis.z
				var anim: AnimationPlayer = piece.build.anims[i]
				var walked := anim.speed_scale * DT / piece.build.clip_s if anim.current_animation == Map3DAnimator.clip_named(anim, "MARCH") else 0.0
				var slid := (went - Vector2(ahead.x, ahead.z).normalized() * walked).length()
				if went.length() < 0.0001:
					slid = 0.0  # he stands, or steps round where he stands
				out.slid += slid
				out.worst = maxf(out.worst, slid)
				out.covered += went.length()
			var place := node.transform * (piece.build.slots[piece.lag.slot_of[i] if not piece.lag.slot_of.is_empty() else i] as Vector3)
			out.farthest = maxf(out.farthest, at.distance_to(Vector2(place.x, place.z)) / stride)
			was[i] = at
	out.slid /= maxf(out.covered, 0.0001)
	return out


func test_no_foot_slides_from_the_order_to_the_day_after() -> void:
	var day_s := session.kernel.data.bal("time_day_seconds")
	var codes := _regiments(["infantry", "archers", "cavalry"])
	assert_eq(codes.size(), 3)
	for speed: int in [1, 4]:
		for figure: String in codes:
			_send(codes[figure], Vector2i(60000, 0) if speed == 1 else Vector2i(-60000, 20000), speed)
			var seen := _watch(codes[figure], day_s * 1.3 / speed)
			var told := "%s at %dx: %s" % [figure, speed, seen]
			assert_gt(seen.covered, 20.0, told)
			assert_lt(seen.slid, 0.02, told)
			assert_lt(seen.farthest, 6.0, told + ": nobody falls out of the crowd")
			session.clock.set_speed(0)


func test_halted_they_stand_in_their_places_and_face_as_one() -> void:
	var code: String = _regiments(["infantry"])["infantry"]
	var units := _view._units as Map3DLayerUnits
	_send(code, Vector2i(3000, 3000), 1)
	_watch(code, 1.0)
	var piece := units.built_piece(code)
	assert_eq(piece.lag.men.size(), piece.build.figs.size(), "each on his own feet")
	for day in 6:
		_watch(code, session.kernel.data.bal("time_day_seconds"))
		if Units.record(session.kernel.state, code).order != ArmySystem.ORDER_MARCH:
			break
	_watch(code, 3.0)
	assert_true(piece.lag.men.is_empty(), "the crowd stands")
	var stands: Array = piece.build.figs.map(func(fig: Node3D) -> Vector2: return Vector2(fig.position.x, fig.position.z).snappedf(0.01))
	var places: Array = piece.build.slots.map(func(slot: Vector3) -> Vector2: return Vector2(slot.x, slot.z).snappedf(0.01))
	stands.sort()
	places.sort()
	assert_eq(stands, places, "one man on every place")
	for fig: Node3D in piece.build.figs:
		assert_almost_eq(fig.rotation.y, 0.0, 0.001)
	assert_eq(piece.clip.action, Map3DLayerUnits.GARRISON, "and takes its guard")


func test_a_man_goes_only_the_way_he_faces_and_keeps_his_place() -> void:
	var repo := session.kernel.data
	var man := Map3DPiece.Walker.new(Vector2.ZERO, 0.0, 0.3)  # he faces -z
	var place := Vector2.ZERO
	var v := Vector2(10.0, 0.0)
	for i in 120:
		place += v * DT
		var was := man.xz
		Map3DMarchMen.follow(repo, man, place, v, 0.0, 8.0, true, DT)
		var ahead := Vector2(-sin(man.yaw), -cos(man.yaw))
		assert_almost_eq((man.xz - was).normalized().dot(ahead) if man.xz != was else 1.0, 1.0, 0.0001)
	assert_lt(man.xz.distance_to(place), 0.05, "in his place again two seconds after a turn of a quarter")
	var stood := man.xz
	for i in 60:
		Map3DMarchMen.follow(repo, man, place, Vector2.ZERO, 0.0, 8.0, false, DT)
	assert_true(man.there)
	assert_almost_eq(man.yaw, 0.0, 0.001, "halted, he turns to face with the rest")
	assert_lt(man.xz.distance_to(stood), 0.05, "and does not run past his place and back")
