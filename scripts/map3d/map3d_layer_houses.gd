@tool
class_name Map3DLayerHouses
extends Node3D
## The settlements' house clusters (node World/Houses): a MultiMesh per house
## type and settlement (one per type for all the settlements too far off to cast a shadow), every
## instance standing on the terrain under
## it, chosen again only when the camera has moved map3d_house_rebuild_move_m — cut
## once per camera pose, never per frame.
##
## A settlement not shown before is made ready first: its houses seated and packed, its batches,
## its aprons and its flag. That takes READY_USEC of a frame. The settlement nearest to the camera
## comes first and is made whole however long it takes, so a camera carried far off finds the place
## it looks at at once and the others a few frames later, those that share batches all together.
##
## The bake placed every house (tools/map3d/bake_houses.py); this only
## instances them, from Map3DContext alone — never the session.
##
## Each type is a SCENE, scenes/models/buildings/<type>.tscn (GameArt's
## HOUSE_MODELS), which
## inherits its .glb and gives every surface (a recess, walls, a roof, timber)
## its own house_surface.gdshader material in the editor — texture, roughness,
## role. Opened there it is the house as the map draws it. This layer draws
## the scene's mesh and a copy of those materials as MultiMeshes,
## multiplying a wall or a roof by one of this node's `wall_tints` /
## `roof_tints`, picked per house
## (Map3DHouses.variant_of) and handed over as instance custom data.
##
## There is no foundation here: every house mesh carries its own stone
## footing under its walls.

## Editor preview: the clusters from the pack and its build alone.
@export var preview := false: set = set_preview

@export_group("Colour variants")
## The WALL tints, each
## multiplied into a wall's own texture: `house_wall_palettes` palettes of
## `house_wall_palette_size` colours (map3d_bake.csv), a settlement wearing one
## (the bake's `wall` column). Every channel at most 1: never lighter than the
## mesh (limewash reads too bright).
@export var wall_tints: PackedColorArray = [Color("FFFFFF"), Color("F7E9D2"), Color("E6E3DC"),
	Color("DCD0BE"), Color("F4E0C0"), Color("EDE6E0")]
## The ROOF tints (tile only: slate takes none), palettes as the walls' (`roof`
## column). Never lighter than the mesh: a lighter tile reads PINK.
@export var roof_tints: PackedColorArray = [Color("FFFFFF"), Color("FFE6D8"), Color("ECE6DE"),
	Color("FFEFD2"), Color("F4E2D4")]
## The TRIM tints: timber, slate and every untinted surface, hashed per house.
@export var trim_tints: PackedColorArray = [Color("FFFFFF"), Color("EADFD0"), Color("D2BEA4"),
	Color("BCA68C"), Color("F4EADB"), Color("DCCDB8")]
@export_group("")
## The aprons at the houses' feet (World/Aprons), fed every settlement shown; none, no aprons.
@export var aprons: Map3DLayerAprons
## The settlements' own streets (World/Streets), fed every settlement shown; none, no streets.
@export var streets: Map3DLayerStreets
## The towns' stone quays (World/Quays), fed every settlement shown; none, no quays.
@export var quays: Map3DLayerQuays
## The walled settlements' curtain walls (World/Walls), likewise; none, no walls.
@export var walls: Map3DLayerWalls
## The settlements' fires by night (World/Fires), likewise.
@export var fires: Map3DLayerFires
@export var national_flags: Map3DCityFlags
## The farmsteads of the manors with no settlement (World/Farms), drawn in these meshes; none, no farms.
@export var farms: Map3DLayerFarms

## Test seam: the baked houses, in place of the build's own houses.csv.
var houses_override: Dictionary = {}
## Every house surface's material, and the weather's uniforms laid on each
## one made (Map3DLayerWeather sets both: snow on the roofs, rain's dark).
var surface_mats: Array = []
var weather: Dictionary = {}

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
## The game the national flags follow (Map3DGameView), given at bind.
var game: Map3DGameView
var _built := false
var _built_at := Vector2.INF
var __own: Dictionary[String, Array] = {}  ## settlement -> its own batches, one a type, once made
var __joint: Dictionary[String, MultiMeshInstance3D] = {}  ## type -> the one batch of it for all settlements that share
var _casters := Map3DShadowCasters.new()  # the batches of the settlements near enough to cast
var _meshes: Dictionary = {}          # type -> shared tinted mesh
var _cull_aabbs: Dictionary = {}      # type -> mesh bounds including shader motion
var _aabbs: Dictionary = {}           # type -> its mesh's AABB, for the footprint
var __shown: Array[String] = []  ## the settlements to draw, the nearest first
var __near: Dictionary[String, bool] = {}  ## those of them close enough to cast shadows
var __unready: Array[String] = []  ## those of them still to make ready, the nearest last
var __standing: Dictionary[String, bool] = {}  ## the settlements drawn in their own batches; true: they may cast
var __sharing: Array[String] = []  ## the settlements drawn in the joint batches
var _wall_tints := PackedVector3Array()
var _roof_tints := PackedVector3Array()
var _trim_tints := PackedVector3Array()


func _ready() -> void:
	set_process(not Engine.is_editor_hint())


func _process(_delta: float) -> void:
	if ctx == null:
		return
	if is_busy():
		__make_ready(ready_usec)
		_casters.step(cam)
	else:
		seat_ahead(SEAT_AHEAD_USEC)
	may_go_near = cam.target == __target_was or cam.distance < __distance_was
	if may_go_near:
		batch_ahead(BATCH_AHEAD_USEC)
	__target_was = cam.target
	__distance_was = cam.distance


## The layer self-connects to the rig's
## camera_moved, the same idiom Map3DHud.bind() uses — Map3DView stays a
## coordinator and never dispatches this itself. Guarded exactly like
## Map3DHud's: bind() can run again (a preview toggle, preview_build()
## calling bind() too) and must not double-connect.
func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	if not cam.camera_moved.is_connected(_on_camera_moved):
		cam.camera_moved.connect(_on_camera_moved)
	if aprons: aprons.bind(ctx, cam, self)
	if streets: streets.bind(ctx, cam, self)
	if quays: quays.bind(ctx, self)
	if walls: walls.bind(ctx, self)
	if fires: fires.bind(ctx, cam, qual, self, walls)
	if farms: farms.bind(ctx, cam, self)
	if national_flags: national_flags.bind(ctx, cam, game, self)


## Cut once per camera pose, never per frame — the rig's own ground target,
## not the camera's eye, which swings with the pitch.
func _on_camera_moved() -> void:
	var shown := Map3DGeometry.lod_shown(_lod_shown, cam.distance, ctx.repo.bal("map3d_lod_houses_m"), ctx.repo.bal("map3d_lod_margin_m"))
	if shown != _lod_shown:
		_lod_shown = shown
		for node in __batches_drawn():
			node.visible = _lod_shown
		if walls: walls.set_lod_shown(_lod_shown)
		if quays: quays.set_lod_shown(_lod_shown)
		if fires: fires.visible = _lod_shown
	if not _lod_shown:
		return
	var shadows := cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m")
	if shadows != _shadows:  # zoomed across the shadows' reach: rebuild at once
		_shadows = shadows
		_built_at = Vector2.INF
	refresh(cam.target)
	_casters.step(cam)


## Whether the camera is near enough for houses to cast (map3d_house_shadow_view_m).
var _shadows := true
var _lod_shown := true


func set_preview(on: bool) -> void:
	preview = on
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if on:
		preview_build(Map3DPreview.context_for(self))
	else:
		__forget()
		_meshes.clear()
		_cull_aabbs.clear()
		_built = false
		_built_at = Vector2.INF
		Map3DPreview.clear_generated(self)
		if aprons: aprons.clear()
		if streets: streets.clear()
		if quays: quays.clear()
		if walls: walls.clear()
		if fires: fires.clear()
		if national_flags: national_flags.clear()
		if farms: farms.clear()
	Map3DPreview.sync_viewport(self)


## The clusters as the game builds them, from `p_ctx` alone; a pack with no
## 3D build gets nothing (there is no house look asset worth a placeholder
## for).
func preview_build(p_ctx: Map3DContext) -> void:
	bind(p_ctx, p_ctx.cam, p_ctx.game)
	Map3DPreview.prepare(self, p_ctx)
	if p_ctx.meta.is_empty():
		return
	build()


## Make each type's tinted mesh; refresh() makes and fills the MultiMeshes.
##
## It also WARMS the house data: ctx.houses() parses the
## real houses.csv in ~91 ms, paid at map load, not on a camera move mid-play.
func build() -> void:
	Map3DPreview.clear_generated(self)
	__forget()
	_meshes.clear()
	_cull_aabbs.clear()
	_aabbs.clear()
	_built_at = Vector2.INF
	_built = true
	if aprons: aprons.clear()
	if streets: streets.clear()
	if quays: quays.clear()
	if walls: walls.clear()
	if fires: fires.clear()
	if national_flags: national_flags.clear()
	if farms: farms.clear()
	ctx.houses()
	_wall_tints = Map3DHouses.tints_of(wall_tints)
	_roof_tints = Map3DHouses.tints_of(roof_tints)
	_trim_tints = Map3DHouses.tints_of(trim_tints)
	for type: String in ctx.repo.map3d_houses:
		if not Map3DHouses.has_model(ctx.repo.map3d_houses[type]):
			continue
		var model := _model_of(type)
		if model == null:
			continue
		var drawn := Map3DHouseMaterials.tinted(model, _wall_tints, _roof_tints,
			weather, surface_mats, _trim_tints)
		_meshes[type] = drawn
		_aabbs[type] = model.mesh.get_aabb()
		_cull_aabbs[type] = _animated_bounds(drawn)



## Choose the settlements for this camera position; true when it did. A move
## under map3d_house_rebuild_move_m is ignored.
func refresh(camera_xz: Vector2) -> bool:
	if ctx == null:
		return false
	if not _built:
		build()  # a caller that never called build() itself still gets one, ONCE
	var houses := houses_override if not houses_override.is_empty() else ctx.houses()
	var source_changed := not is_same(_pos_of, houses)
	var step := ctx.repo.bal("map3d_house_rebuild_move_m")
	if not source_changed and _built_at.is_finite() and _built_at.distance_to(camera_xz) < step:
		return false
	_built_at = camera_xz
	if source_changed:
		_burg_pos = {}
		for code: String in houses:
			if ctx.repo.burgs.has(code):
				var b: Dictionary = ctx.repo.burgs[code]
				_burg_pos[code] = ctx.to_world(Vector2(float(b["x"]), float(b["y"])))
		_pos_of = houses
		_unseated = _burg_pos.keys()
		_seating = []
		for batches: Array in __own.values() + [__joint.values()]:
			for node: MultiMeshInstance3D in batches:
				node.hide()
				node.queue_free()
		__forget()
	__shown.assign(Map3DHouses.visible_burgs(houses, _burg_pos, camera_xz,
		ctx.repo.bal("map3d_house_view_m"), _budget()))
	# Only the settlements within map3d_house_shadow_m cast their shadows
	# (every house drawn into every cascade would be half the
	# geometry drawn), and of those only what is high enough on the screen
	# (Map3DShadowCasters).
	var casts := cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m")
	var reach := ctx.repo.bal("map3d_house_shadow_m")
	__near.clear()
	__unbatched.clear()
	for code in __shown:
		if (_burg_pos[code] as Vector2).distance_to(camera_xz) > reach:
			continue
		if casts:
			__near[code] = true
		else:
			__unbatched.append(code)
	__unbatched.reverse()
	__unready.assign(__shown.filter(func(code: String) -> bool: return not __is_ready(code)))
	__unready.reverse()
	__draw()
	__make_ready(READY_USEC * 1000000 if Engine.is_editor_hint() else ready_usec)  # the preview has no frames to wait for
	var near := __near.keys()
	if streets: streets.show_burgs(__shown)
	if quays: quays.show_burgs(__shown, near, camera_xz)
	if walls: walls.show_burgs(__shown, near, houses, camera_xz)
	if fires: fires.show_burgs(__shown, houses)
	return true


## Whether settlement `code` is to be drawn in the shared batches: a settlement too far off to cast a
## shadow is, wherever the camera looks. One batch for all of them is drawn even where a part of it
## is out of view, and that costs less than a batch for each settlement in view, or little more.
func __shares(code: String) -> bool:
	return not __near.has(code)


## Every settlement chosen made ready and drawn at once: for the map's load, which nobody sees, and
## for tests.
func finish() -> void:
	__make_ready(READY_USEC * 1000000)


## Whether settlements to be drawn are still being made ready. The layers fed with them, and the farms,
## put their own making off until they are: one frame does not carry the work of all.
func is_busy() -> bool:
	return not __unready.is_empty()


## Whether settlement `code` can be drawn as the camera asks.
func __is_ready(code: String) -> bool:
	return __packs.has(code) and (__shares(code) or __own.has(code))


## Makes the settlements chosen ready for `usec` microseconds, the nearest first and that one
## to its end; of another a house at least. A near one is drawn as soon as it is; those that are to
## share batches, or that still do, together with the last.
func __make_ready(usec: int) -> void:
	var until := Time.get_ticks_usec() + usec
	while not __unready.is_empty():
		var code: String = __unready.back()
		for h: Map3DHouse in _pos_of[code]:
			if not h.seat.is_finite() and _aabbs.has(h.type):
				_seat(h)
				if Time.get_ticks_usec() >= until and code != __shown[0]:
					return
		__unready.pop_back()
		if not __packs.has(code):
			__packs[code] = packs_of(_pos_of[code])
			if aprons: aprons.make_ready(code, _pos_of, _aabbs)
			if national_flags: national_flags.make_ready(code, _pos_of)
		if not __shares(code):
			__make_own(code)
			if not __sharing.has(code):
				__add(code)
		if __unready.is_empty() and (not __sharing.is_empty() or __shown.any(__shares)):
			__draw()
		if Time.get_ticks_usec() >= until:
			return


## Draws the settlements chosen that are ready. Joint batches that hold any of them stay as they are
## until the last is ready: they are not filled twice, and no house goes missing while settlements
## that shared get their own.
func __draw() -> void:
	var ready: Array[String] = __shown.filter(__is_ready)
	if is_busy() and __shown.any(func(code: String) -> bool: return __sharing.has(code)):
		for code in ready:
			if not __shares(code) and not __sharing.has(code) and not __standing.has(code):
				__add(code)
		return
	var own: Array[String] = ready.filter(func(code: String) -> bool: return not __shares(code))
	for code: String in __standing.keys():
		if not own.has(code):
			for node: MultiMeshInstance3D in __own[code]:
				node.hide()
			__standing.erase(code)
	for type in __joint:
		__joint[type].hide()
	__sharing.clear()
	_casters.clear()
	if aprons: aprons.show_burgs(ready, _pos_of, _aabbs)
	if national_flags: national_flags.sync(ready, _pos_of)
	for code in own:
		__stand(code)
	__join(ready.filter(__shares))


## Settlement `code` drawn beside the others in its own batches, with its apron and its flag.
func __add(code: String) -> void:
	if aprons: aprons.show_burg(code, _pos_of, _aabbs)
	if national_flags: national_flags.show_burg(code, _pos_of)
	__stand(code)


## Settlement `code`'s own batches shown, casting shadows if it is near.
func __stand(code: String) -> void:
	var near := __near.has(code)
	if not __standing.has(code) or __standing[code] != near:
		__standing[code] = near
		for node: MultiMeshInstance3D in __own[code]:
			node.visible = _lod_shown
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if near:
		for node: MultiMeshInstance3D in __own[code]:
			_casters.add(node, node.custom_aabb, node.get_meta("tall_m"))


## The settlements `codes` drawn in one batch a type.
func __join(codes: Array[String]) -> void:
	__sharing.assign(codes)
	var by_type: Dictionary[String, Array] = {}  # type -> the settlements that have it
	for code in codes:
		for type: String in __packs[code]:
			by_type.get_or_add(type, []).append(code)
	for type in by_type:
		__joint_batch(type, by_type[type]).visible = _lod_shown


## Settlement `code`'s own batches, hidden: filled once, they never change, and each is culled by itself.
func __make_own(code: String) -> void:
	if __own.has(code):
		return
	var batches: Array[MultiMeshInstance3D] = []
	var packs: Dictionary[String, Map3DHousePack] = __packs[code]
	for type in packs:
		var pack := packs[type]
		var node := __new_batch(type, code)
		node.set_meta("tall_m", pack.tall(_aabbs[type]))
		node.multimesh.instance_count = pack.size()
		node.multimesh.buffer = pack.buffer
		node.custom_aabb = pack.box(_cull_aabbs[type])
		batches.append(node)
	__own[code] = batches


## The one batch of a type for all of `codes`, filled again only when they are other settlements.
func __joint_batch(type: String, codes: Array) -> MultiMeshInstance3D:
	if not __joint.has(type):
		__joint[type] = __new_batch(type, "")
	var node := __joint[type]
	codes.sort()
	if codes == node.get_meta("codes", []):
		return node
	node.set_meta("codes", codes)
	var all := Map3DHousePack.new(type)
	for code: String in codes:
		all.append(__packs[code][type])
	node.multimesh.instance_count = all.size()
	node.multimesh.buffer = all.buffer
	if _cull_aabbs[type] != _aabbs[type]:  # the engine's own bounds know no motion
		node.custom_aabb = all.box(_cull_aabbs[type])
	return node


## A hidden batch, still empty, that casts no shadow.
func __new_batch(type: String, code: String) -> MultiMeshInstance3D:
	var node := Map3DHouseMaterials.multimesh_instance(type + "__" + code, _meshes[type], false)
	node.set_meta("house_type", type)
	node.visible = false
	add_child(node)
	return node


func __batches_drawn() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	for code in __standing:
		out.append_array(__own[code])
	for type in __joint:
		if __sharing.any(func(code: String) -> bool: return __packs[code].has(type)):
			out.append(__joint[type])
	return out


## Drops all that was made of the settlements; their nodes are the caller's to free.
func __forget() -> void:
	__own.clear()
	__joint.clear()
	__packs.clear()
	__shown.clear()
	__near.clear()
	__unready.clear()
	__unbatched.clear()
	__standing.clear()
	__sharing.clear()
	_casters.clear()


## Any rotation stays inside this sphere; the authored heave expands it vertically too.
func _animated_bounds(mesh: Mesh) -> AABB:
	var bounds := mesh.get_aabb()
	var moving := false
	var heave := 0.0
	for i: int in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as ShaderMaterial
		if mat == null or mat.shader != Map3DHouseMaterials.HOUSE_SHADER: continue
		var raw_on: Variant = mat.get_shader_parameter("bob_on")
		if raw_on == null or float(raw_on) <= 0.0: continue
		moving = true
		var raw_heave: Variant = mat.get_shader_parameter("bob_heave_m")
		if raw_heave == null: raw_heave = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), "bob_heave_m")
		heave = maxf(heave, absf((float(raw_heave) if raw_heave != null else 0.0) * float(raw_on)))
	if moving:
		var radius := bounds.position.abs().max(bounds.end.abs()).length() + heave
		bounds = AABB(Vector3.ONE * -radius, Vector3.ONE * radius * 2.0)
	return bounds


## Each settlement's world XZ, kept for the houses dictionary `_pos_of`.
var _burg_pos: Dictionary = {}
var _pos_of: Variant = null


## Each settlement's packs, by the type of house (packs_of): they never change for a houses
## dictionary (refresh() forgets them when it is another, as does build()).
var __packs: Dictionary[String, Dictionary] = {}


## The houses of `rows`, of each type that has a mesh (mesh_of), seated on the ground and packed.
func packs_of(rows: Array) -> Dictionary[String, Map3DHousePack]:
	var of_type: Dictionary[String, Array] = {}
	for h: Map3DHouse in rows:
		if _meshes.has(h.type):
			of_type.get_or_add(h.type, []).append(h)
	var out: Dictionary[String, Map3DHousePack] = {}
	for type in of_type:
		out[type] = Map3DHouses.pack(type, of_type[type], _seat,
			_wall_tints.size(), _roof_tints.size(), _trim_tints.size())
	return out


## The mesh `type` is drawn in, with the tints and the weather on it; null when it has none.
func mesh_of(type: String) -> Mesh:
	return _meshes.get(type)


## Each type's box: {type: AABB}.
func boxes() -> Dictionary:
	return _aabbs


## Where a house stands, (lowest, seat) — sampled ONCE and kept on it (Map3DHouse.seat):
## re-sampling a 5x5 grid under every house each rebuild cost ~40 ms a pan.
## How it stands is its table's `seat` (Map3DHouses.seat_of).
func _seat(h: Map3DHouse) -> Vector2:
	if not h.seat.is_finite():
		var r := ctx.repo
		h.seat = Map3DHouses.seat_of(h, r.map3d_houses.get(h.type, {}), _aabbs[h.type],
			float(ctx.meta.get("sea_y", 0.0)), r.bal("map3d_pier_deck_m"), r.bal("map3d_house_ground_inset"),
			int(r.bal("map3d_house_ground_samples")), r.bal("map3d_house_seat_clear_m"), ctx.height_at,
			r.bal("map3d_house_door_step_m"), r.bal("map3d_house_bury_m"))
	return h.seat


const SEAT_AHEAD_USEC := 800  ## how long of each frame seats houses not seen yet
var _unseated: Array = []  ## the settlements whose houses seat_ahead has still to take up, by code
var _seating: Array = []  ## the houses left of the one it is at


## Seats houses no view has asked for yet, for `usec` microseconds, the settlement nearest to the
## camera first: the first look at a place then costs what a later one does.
func seat_ahead(usec: int) -> void:
	var until := Time.get_ticks_usec() + usec
	while Time.get_ticks_usec() < until:
		if _seating.is_empty():
			if _unseated.is_empty():
				return
			var next: String = _unseated[0]
			for code: String in _unseated:
				if cam.target.distance_squared_to(_burg_pos[code]) < cam.target.distance_squared_to(_burg_pos[next]):
					next = code
			_unseated.erase(next)
			_seating = (_pos_of[next] as Array).duplicate()
			continue
		var h: Map3DHouse = _seating.pop_back()
		if _aabbs.has(h.type):
			_seat(h)


const READY_USEC := 1500  ## how long of each frame makes ready the settlements that are to be drawn
var ready_usec := READY_USEC  ## a test sets its own: what it finds must not hang on the machine's speed
const BATCH_AHEAD_USEC := 2000  ## how long of each frame makes the settlements' own batches
## They are made with the camera nearer than this many times map3d_house_shadow_view_m.
const BATCH_AHEAD := 4.0
var __unbatched: Array[String] = []  ## the settlements batch_ahead has still to take up, the nearest last
## The camera rests or is on its way in: only then is what stands nearer made ahead (the farms' too),
## and not while the map is dragged past.
var may_go_near := false
var __target_was := Vector2.INF  ## the camera's target and distance a frame ago
var __distance_was := 0.0


## Farther out than map3d_house_shadow_view_m all settlements share a batch a type; nearer, those that
## cast have their own. Makes those ahead, hidden, for `usec` microseconds, so that the frame which crosses the
## line has only to show them.
func batch_ahead(usec: int) -> void:
	if __unbatched.is_empty() or not __unready.is_empty() \
			or cam.distance > ctx.repo.bal("map3d_house_shadow_view_m") * BATCH_AHEAD:
		return
	var until := Time.get_ticks_usec() + usec
	while not __unbatched.is_empty() and Time.get_ticks_usec() < until:
		__make_own(__unbatched.pop_back())


## Instances per type, for the tests and the bench.
func counts() -> Dictionary:
	var out: Dictionary = {}
	for type: String in _meshes:
		out[type] = transforms_of(type).size()
	return out


## Test seam: the Transform3D of each instance of `type` that is drawn, the nearest
## settlement's first. Under GUT's headless dummy renderer a MultiMesh gives back no transform (its
## storage is missing), so a test reads here what was packed for it: refresh()'s own height lookup
## and yaw/scale maths, not a value the test supplied itself.
func transforms_of(type: String) -> Array:
	var out: Array = []
	for pack in __packs_drawn(type):
		out.append_array(pack.transforms)
	return out


## Test seam: the (wall, roof) variant of each instance of `type`, in transforms_of()'s order.
func variants_of(type: String) -> Array:
	var out: Array = []
	for pack in __packs_drawn(type):
		out.append_array(pack.variants())
	return out


func __packs_drawn(type: String) -> Array[Map3DHousePack]:
	var out: Array[Map3DHousePack] = []
	for code in __shown:
		if (__standing.has(code) or __sharing.has(code)) and __packs[code].has(type):
			out.append(__packs[code][type])
	return out


func _budget() -> int:
	return int(Map3DQuality.num(qual.q(), "house_budget"))


## `type`'s model; null when it has none.
func _model_of(type: String) -> Map3DAssetCache.HouseModel:
	var path := GameArt.path(GameArt.HOUSE_MODELS, type)
	if not ResourceLoader.exists(path):
		Map3DWorldLoader.warn_once("houses:" + path, "map3d houses: no house scene at " + path)
		return null
	return Map3DAssetCache.house_model(path)  # loaded once, kept between views

