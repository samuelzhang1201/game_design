class_name Map3DUnitRig
extends RefCounted
## What a 3D piece's own rig and its day's march say about how it MOVES —
## the gait's playback rate, its figures' trail and their seat on the ground — and
## where its head stands. Handed all it reads, like Map3DUnits, whose sibling it
## is; never reaches for the session.


## A looped gait's playback rate so its feet keep pace with the ground: world
## speed over the piece's scale is the model's speed; a loop of `clip_s`
## seconds covers `stride_m` model metres. Held within [lo, hi] — a miniature
## crossing kilometres a day outruns any leg. 1.0 when the stride is unknown.
static func gait_rate(world_speed: float, k: float, clip_s: float, stride_m: float,
		lo: float, hi: float) -> float:
	if world_speed <= 0.0 or k <= 0.0 or stride_m <= 0.0:
		return 1.0
	return clampf(world_speed / k * clip_s / stride_m, lo, hi)


## The MARCH clip's playback rate: the ground the piece covers per second in its MODEL'S
## metres (world speed / its scale k) over what one loop of the clip walks (`stride_m`,
## data/screens/map3d/army_art.csv, the model metres a loop carries it) in the clip's
## `clip_s` — so the feet keep pace with the ground — held within map3d_unit_anim_min..max:
## a miniature crossing kilometres a second outruns any leg, and past the ceiling it slides
## rather than blurs.
static func march_rate(repo: DataRepository, world_speed: float, k: float, clip_s: float,
		stride_m: float) -> float:
	return gait_rate(world_speed, k, clip_s, stride_m,
		repo.bal("map3d_unit_anim_min"), repo.bal("map3d_unit_anim_max"))


## How high a figure's HEAD stands in its own metres (where a click stops picking the
## commander, and the WAR ROOM's figure's height): the rest height of its `head` bone, raised
## `map3d_unit_head_top` of itself for the helmet over it. Not model_size's
## top: that is the upright spear's or lance's tip, a third of a man over his
## head. `fallback` when the model has no head bone.
static func head_m(repo: DataRepository, node: Node3D, fallback: float) -> float:
	var skel := _skeleton(node)
	if skel == null:
		return fallback
	var bone := -1
	for i in skel.get_bone_count():
		if skel.get_bone_name(i).to_lower() == "head":
			bone = i
			break
	if bone < 0:
		return fallback
	var y := (local_to(node, skel) * skel.get_bone_global_rest(bone)).origin.y
	return clampf(y * (1.0 + repo.bal("map3d_unit_head_top")), 0.0001, fallback)


## The world speed a piece walks its day's march at (world metres per real
## second): the `day` from `from` to `to` over the part of the day left after
## `s0`, at `clock` times the day's `day_s` seconds. The gait is timed from
## this PLAN, never from a frame's own step, which would read a frame that happened not to
## move as a standstill. The
## distance is the ROUTE's, by its `via` corners, as along_day walks it. 0 on a
## stopped clock.
static func walk_speed(day: Dictionary, day_s: float, clock: int) -> float:
	if clock <= 0 or day_s <= 0.0:
		return 0.0
	var span := (1.0 - float(day["s0"])) * day_s / float(clock)
	var pts := PackedVector2Array([day["from"]]) + (day.get("via", PackedVector2Array()) as PackedVector2Array) \
		+ PackedVector2Array([day["to"]])
	var dist := 0.0
	for i in range(1, pts.size()):
		dist += pts[i - 1].distance_to(pts[i])
	return dist / maxf(span, 0.001)


static func _skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var s := _skeleton(c)
		if s != null:
			return s
	return null


## `child`'s transform in `root`'s space off the tree (the local chain).
static func local_to(root: Node3D, child: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = child
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Put a piece's figures into `action` (each group's in a battle block); a figure without
## that clip keeps its own. An action its model chains (army_art.csv `chains`) plays its clips by turns.
static func play_piece(repo: DataRepository, piece: Map3DPiece, code: String, action: String, blend_s: float) -> void:
	var clips: Array = piece.build.chains.get(action, [])
	var chain := {} if clips.is_empty() else {"clips": clips,
		"lo": repo.bal("map3d_unit_chain_rest_min_s"), "hi": repo.bal("map3d_unit_chain_rest_max_s"),
		"guard": Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.CHAIN_GUARD)}
	if piece.in_battle():
		for group: Map3DPiece.Group in piece.battle.groups:
			Map3DAnimator.act(group.figure.build.anims, action, blend_s, code + ":" + str(group.slot), chain)
	else:
		Map3DAnimator.act(piece.build.anims, action, blend_s, code, chain)


## Each figure trails its slot by a lag spring in the piece's own frame: the
## piece moved `world_v` (world metres/s) this frame; the figure's offset follows
## Map3DMarchLag.step with its hashed tau, held to the piece's `lag_cap` and
## relaxing to its slot once the piece stands; with `height_at` each moved figure is
## planted again on its ground (`plant`). View-only; nothing is stored in state.
static func lag(repo: DataRepository, piece: Map3DPiece, code: String, world_v: Vector2,
		dt: float, height_at: Callable = Callable()) -> void:
	var node := piece.build.node
	var trail := piece.lag
	if world_v == Vector2.ZERO and not trail.lagging:
		return
	var figs: Array = piece.build.figs  # taken at build, before any glow quad is a child
	if trail.lags.is_empty():
		trail.lags = figs.map(func(_f: Node) -> Vector3: return Vector3.ZERO)
		trail.taus = range(figs.size()).map(func(i: int) -> float: return Map3DMarchLag.tau(
			code, i, repo.bal("map3d_march_lag_min_s"), repo.bal("map3d_march_lag_max_s")))
		trail.vmax = piece.build.lag_cap / maxf(repo.bal("map3d_march_lag_max_s"), 0.0001)
	# a velocity past cap / max_s would pin every figure to the cap alike; limited,
	# the steady lag is (tau / max_s) x cap: its own per figure, never past the cap
	var v: Vector3 = node.transform.basis.inverse() * Vector3(world_v.x, 0.0, world_v.y)
	v.y = 0.0  # on a slope the walk has a part along the piece's up; the trail is IN its plane
	v = v.limit_length(trail.vmax)
	var slots: Array = piece.build.slots
	var taus: Array = trail.taus
	var lags: Array = trail.lags
	var cap := piece.build.lag_cap
	var live := false
	for i in mini(figs.size(), slots.size()):
		var o := Map3DMarchLag.step(lags[i], v, taus[i], dt, cap)
		if world_v == Vector2.ZERO and o.length() < 0.002 * cap:
			o = Vector3.ZERO
		lags[i] = o
		live = live or o != Vector3.ZERO
		(figs[i] as Node3D).position = slots[i] + o
	trail.lagging = live or world_v != Vector2.ZERO
	if height_at.is_valid():
		plant(repo, height_at, piece)


## Stands every figure of `piece` on the ground UNDER IT. The piece is one plane, raised until no
## ground under its footprint stands above it, so on a slope the low figures hover
## by the slope's fall across the piece; each figure's local y is solved so its
## foot is at the heightmap under its own (x, z) plus the seat's clearance. The lift
## moves a foot sideways on a tilted piece, so it is solved three times. Call after
## `seat` (which calls it) and `lag` (it reads the figures' own x, z, the slot and its trail).
static func plant(repo: DataRepository, height_at: Callable, piece: Map3DPiece) -> void:
	plant_figs(repo, height_at, piece.build.node, piece.build.height_m, piece.build.figs)


## `plant` for `figs` under `node`, a model `height_m` high.
static func plant_figs(repo: DataRepository, height_at: Callable, node: Node3D, height_m: float, figs: Array) -> void:
	var t := node.transform
	var up := t.basis.y.y  # world metres per local metre of height
	if up <= 0.0001:
		return
	var clear := height_m * t.basis.get_scale().x * repo.bal("map3d_unit_seat_clear") \
		- repo.bal("map3d_unit_sink_m")
	for fig: Node3D in figs:
		var p := Vector3(fig.position.x, 0.0, fig.position.z)
		var flat := (t * p).y
		var w := t * p
		for _pass in 3:
			p.y = (float(height_at.call(Vector2(w.x, w.z))) + clear - flat) / up
			w = t * p
		fig.position = p


## Keeps where `piece` stands (`ground`, its node's position) and how far over its seat
## (`lift`): a marching piece's from `seat`, a battle block's and its figures' from
## Map3DBattleGroups.place.
static func planted(piece: Map3DPiece, ground: Vector3, lift: float) -> void:
	piece.seat.ground = ground
	piece.seat.lift = lift


## Seats `piece` at world `xz` facing `yaw` at scale `k` (Map3DUnits.seat, so no
## part of a figure sinks into a slope): tilted with its footprint's ground,
## raised by a clearance that grows with it — far out the ground is DRAWN by a
## coarser Terrain3D mesh than the heightmap sampled here. Keeps where it stands
## (`ground`) and how far over its seat (`lift`) on the piece.
static func seat(repo: DataRepository, height_at: Callable, piece: Map3DPiece, xz: Vector2,
		yaw: float, k: float) -> void:
	var sit := Map3DUnits.seat_at(repo, height_at, xz, piece.build.extent, yaw, k)
	var high := piece.build.height_m * k
	var ground := Vector3(xz.x, float(sit["y"]) + high * repo.bal("map3d_unit_seat_clear")
		- repo.bal("map3d_unit_sink_m"), xz.y)
	var up: Vector3 = sit["normal"]
	piece.build.node.transform = Transform3D((Basis(Quaternion(Vector3.UP, up))
		* Basis(Vector3.UP, yaw)).scaled(Vector3(k, k, k)), ground)
	planted(piece, ground, ground.y - float(sit["y"]))
	if not piece.build.figs.is_empty():
		plant(repo, height_at, piece)  # the plane moved: every figure back on its own ground


## The way a piece faces: a front it holds wins; else the way it last
## advanced (`track`, Map3DUnits.track); a piece never moved, its order's
## way (else at rest).
static func heading_for(repo: DataRepository, state: GameState, code: String, track: Dictionary) -> Vector2:
	var heading := ArmyRoute.facing_of(state, code)
	if heading == Vector2.ZERO:
		heading = track.get("heading", Vector2.ZERO)
	return heading if heading != Vector2.ZERO else ArmyRoute.heading_of(repo, state, code)


## The feet keep pace with the ground, timed from the day's PLAN (walk_speed,
## march_rate); at rest each figure plays its own hashed rate near 1
## (Map3DMarchLag.rest_rate, map3d_unit_rest_desync_pace). A marching figure's
## speed_scale gets its own hashed jitter, clamped after it. Set only on a change.
## A piece with a `phase_map` (army_art.csv, Map3DMarchPhase) instead sets every
## marching figure each frame to the map's secant over the next `dt`: never held,
## never jittered, so its planted hooves keep the ground at any clock.
static func keep_pace(repo: DataRepository, piece: Map3DPiece, day: Dictionary, share: float, clock: int,
		code: String = "", dt: float = 0.0) -> void:
	if piece.clip.settling:
		return  # a halt held to its next footfall walks on at its pace (Map3DUnitSettle)
	var walking := Map3DUnits.walking(day, share)
	var knots: PackedFloat64Array = piece.build.phase_map
	if not knots.is_empty():
		_keep_phase(piece, knots, walking, walk_speed(day, repo.bal("time_day_seconds"), clock) if walking else 0.0,
			code, dt)
		return
	# an exact-pace arm (army_art.csv exact_pace: the steps match the movement)
	# plays the true rate at any speed, every figure alike: no bounds, no jitter
	var exact := piece.build.exact_pace
	var lo := 0.0 if exact else repo.bal("map3d_unit_anim_min")
	var hi := INF if exact else repo.bal("map3d_unit_anim_max")
	var pace := gait_rate(walk_speed(day, repo.bal("time_day_seconds"), clock),
		piece.build.node.transform.basis.get_scale().x, piece.build.clip_s,
		piece.build.stride_m, lo, hi) if walking else 1.0
	var key := [pace, walking]
	if piece.lag.pace_key != key:
		piece.lag.pace_key = key
		var anims: Array = piece.build.anims
		var spread := 0.0 if exact else repo.bal("map3d_march_desync_pace")
		var statures: Array = piece.build.statures
		var rest_spread := repo.bal("map3d_unit_rest_desync_pace")
		for i in anims.size():
			# a figure at stature s strides s times as far: s times slower keeps its feet
			var own := pace / float(statures[i]) if exact and i < statures.size() else pace
			var anim: AnimationPlayer = anims[i]
			if walking:
				anim.speed_scale = Map3DMarchLag.pace(code, i, own, spread, lo, hi)
			else:
				anim.speed_scale = 1.0 if anim.has_meta("duel") else Map3DMarchLag.rest_rate(code, i, rest_spread)


## Forgets the pace `keep_pace` last set on `piece`'s players, so the next call sets it again
## (a rallied man back in his place takes the piece's pace, Map3DRally).
static func drop_pace(piece: Map3DPiece) -> void:
	piece.lag.pace_key = []


## Runs or stops `piece`'s players (`lag.running`; Map3DUnits.show_piece asks it).
static func run(piece: Map3DPiece, active: bool) -> void:
	if piece.lag.running == active:
		return
	piece.lag.running = active
	for anim: AnimationPlayer in piece.build.anims:
		Map3DAnimator.run(anim, active)


## keep_pace for a phase-mapped piece: each figure from its own clip phase (its hashed
## MARCH start before the clip has switched), at the model speed of its stature.
static func _keep_phase(piece: Map3DPiece, knots: PackedFloat64Array, walking: bool, world_speed: float,
		code: String, dt: float) -> void:
	var anims: Array = piece.build.anims
	var clip_s := piece.build.clip_s
	var k := piece.build.node.transform.basis.get_scale().x
	var statures: Array = piece.build.statures
	drop_pace(piece)  # a later constant-rate piece re-sets its rate
	for i in anims.size():
		var anim: AnimationPlayer = anims[i]
		if not walking or world_speed <= 0.0 or k <= 0.0 or clip_s <= 0.0:
			anim.speed_scale = 1.0  # as gait_rate at rest or with no clock
			continue
		var stature := float(statures[i]) if i < statures.size() else 1.0
		anim.speed_scale = mapped_rate(anim, knots, clip_s, world_speed / k / stature, dt,
			Map3DMarchLag.phase(code, i))


## A phase-mapped figure's MARCH rate (Map3DMarchPhase.rate) from its own clip phase, or
## from `start_p` (the phase Map3DAnimator.act starts MARCH at) before the clip switched.
static func mapped_rate(anim: AnimationPlayer, knots: PackedFloat64Array, clip_s: float,
		model_speed: float, dt: float, start_p: float) -> float:
	var marching := anim.current_animation == Map3DAnimator.clip_named(anim, "MARCH")
	var p := fposmod(anim.current_animation_position / clip_s, 1.0) if marching else start_p
	return Map3DMarchPhase.rate(knots, p, model_speed, dt, clip_s)
