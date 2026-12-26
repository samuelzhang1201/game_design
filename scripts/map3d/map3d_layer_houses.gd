@tool
class_name Map3DLayerHouses
extends Node3D
## The settlements' house clusters (node World/Houses): a MultiMesh per house
## type and settlement (one per type for them all when zoomed out), every
## instance standing on the terrain under
## it, chosen again only when the camera has moved map3d_house_rebuild_move_m — cut
## once per camera pose, never per frame.
##
## A settlement not shown before is made ready first: its houses seated and packed, its batches,
## its aprons and its flag. That is a work of the frame's share (FrameShare). The settlement nearest
## to the camera comes first and is made whole at once, so a camera carried far off finds the place
## it looks at in that frame and the others a few frames later.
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
var __own: Dictionary[String, Node3D] = {}  ## settlement -> what holds its own batches, one a type, once made: one node to show and hide
var __joint: Dictionary[String, MultiMeshInstance3D] = {}  ## type -> the one batch of it for all settlements far out
var _casters := Map3DShadowCasters.new()  # the batches of the settlements near enough to cast
var _meshes: Dictionary = {}          # type -> shared tinted mesh
var _cull_aabbs: Dictionary = {}      # type -> mesh bounds including shader motion
var _aabbs: Dictionary = {}           # type -> its mesh's AABB, for the footprint
var __shown: Array[String] = []  ## the settlements to draw, the nearest first
var __near: Dictionary[String, bool] = {}  ## those of them close enough to cast shadows
var __far_out := false  ## they are all to share a batch a type
var __unready: Array[String] = []  ## those of them still to make ready, the nearest last
var __standing: Dictionary[String, bool] = {}  ## the settlements drawn in their own batches; true: they may cast
var __cast: Dictionary[String, bool] = {}  ## the settlements whose own batches have ever cast: the others' never need telling
var __sharing: Array[String] = []  ## the settlements drawn in the joint batches
var _wall_tints := PackedVector3Array()
var _roof_tints := PackedVector3Array()
var _trim_tints := PackedVector3Array()


func _ready() -> void:
	set_process(not Engine.is_editor_hint())


func _process(_delta: float) -> void:
	if ctx == null:
		return
	may_go_near = cam.target == __target_was or cam.distance < __distance_was
	var rests := cam.target == __target_was and cam.distance == __distance_was
	__target_was = cam.target
	__distance_was = cam.distance
	var ahead := FrameShare.shares(ctx.share) and not is_busy()
	__make_ahead(__batching, ahead and may_go_near and not __unbatched.is_empty()
		and cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m") * BATCH_AHEAD)
	__make_ahead(__seating, ahead and rests and not (_unseated.is_empty() and _to_seat.is_empty()))


## Hands `work` over while it is `due`, and takes it back when it is not.
func __make_ahead(work: FrameWork, due: bool) -> void:
	if due:
		FrameShare.soon(ctx.share, work)
	else:
		work.drop()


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
	__making.from_next = true  # the frame that finds them has made the nearest whole already
	__seating.distance = ctx.repo.bal("map3d_house_view_m")  # what no view has asked for lies beyond it
	if not cam.camera_moved.is_connected(_on_camera_moved):
		cam.camera_moved.connect(_on_camera_moved)
	if aprons: aprons.bind(ctx, cam, self)
	if streets: streets.bind(ctx, cam, self)
	if quays: quays.bind(ctx, self)
	if walls: walls.bind(ctx, game, self)
	if fires: fires.bind(ctx, cam, qual, self, walls)
	if farms: farms.bind(ctx, cam, self)
	if national_flags: national_flags.bind(ctx, cam, game, self)


## Cut once per camera pose, never per frame — the rig's own ground target,
## not the camera's eye, which swings with the pitch.
func _on_camera_moved() -> void:
	var shown := Map3DGeometry.lod_shown(_lod_shown, cam.distance, ctx.repo.bal("map3d_lod_houses_m"), ctx.repo.bal("map3d_lod_margin_m"))
	if shown != _lod_shown:
		_lod_shown = shown
		for node in __holders_drawn():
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
		if not ctx.repo.map3d_houses[type].has_model():
			continue
		var model := _model_of(type)
		if model == null:
			continue
		var drawn := Map3DHouseMaterials.tinted(model, _wall_tints, _roof_tints,
			weather, surface_mats, _trim_tints)
		_meshes[type] = drawn
		_aabbs[type] = model.mesh.get_aabb()
		_cull_aabbs[type] = _animated_bounds(drawn)
	if national_flags and national_flags.ctx != null: national_flags.measure(ctx.houses())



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
				_burg_pos[code] = ctx.to_world(ctx.repo.burgs[code].at)
		__file_cells()
		_pos_of = houses
		_unseated = _burg_pos.keys()
		_to_seat = []
		for node: Node3D in __own.values() + __joint.values():
			node.hide()
			node.queue_free()
		__forget()
	__shown.assign(Map3DHouses.visible_burgs(houses, __round(camera_xz), camera_xz,
		ctx.repo.bal("map3d_house_view_m"), _budget()))
	# Only the settlements within map3d_house_shadow_m cast their shadows
	# (every house drawn into every cascade would be half the
	# geometry drawn), and of those only what is high enough on the screen
	# (Map3DShadowCasters).
	var casts := cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m")
	var reach := ctx.repo.bal("map3d_house_shadow_m")
	__near.clear()
	for code in __shown:
		if casts and (_burg_pos[code] as Vector2).distance_to(camera_xz) <= reach:
			__near[code] = true
	# At distant zooms most settlements are visible: one batch per type.
	__far_out = not casts and __shown.size() > 1
	__unbatched.assign([] if casts else __shown)
	__unbatched.reverse()
	__unready.assign(__shown.filter(func(code: String) -> bool: return not __is_ready(code)))
	__unready.reverse()
	__draw()
	if is_busy():
		FrameShare.soon(ctx.share, __making)
		while __unready.has(__shown[0]):  # the settlement looked at stands in this frame
			__making.step()
	var near := __near.keys()
	if streets: streets.show_burgs(__shown)
	if quays: quays.show_burgs(__shown, near, camera_xz)
	if walls: walls.show_burgs(__shown, near, houses, camera_xz)
	if fires: fires.show_burgs(__shown, houses)
	return true


func __file_cells() -> void:
	__cells.clear()
	var side := ctx.repo.bal("map3d_house_view_m")
	for code: String in _burg_pos:
		var at: Vector2 = _burg_pos[code]
		__cells.get_or_add(Vector2i((at / side).floor()), {})[code] = at


## The settlements within map3d_house_view_m of `xz`, and some beyond: code -> where it stands.
func __round(xz: Vector2) -> Dictionary:
	var home := Vector2i((xz / ctx.repo.bal("map3d_house_view_m")).floor())
	var out := {}
	for x in range(-1, 2):
		for z in range(-1, 2):
			out.merge(__cells.get(home + Vector2i(x, z), {}))
	return out


## Every settlement chosen made ready and drawn at once: for the map's load, which nobody sees, and
## for tests.
func finish() -> void:
	__making.finish()
	if fires: fires.finish()


## Whether settlements to be drawn are still being made ready. The layers fed with them, and the farms,
## put their own making off until they are: one frame does not carry the work of all.
func is_busy() -> bool:
	return not __unready.is_empty()


## Whether settlement `code` can be drawn as the camera's distance asks.
func __is_ready(code: String) -> bool:
	return __packs.has(code) and (__far_out or __own.has(code))


## The settlements chosen being made ready: what the player waits for.
var __making := FrameWork.new(FrameWork.For.NOW, __make_step)
const SEATS_A_STEP := 8  ## how many houses one step seats


## One step of it, the nearest settlement first: some of its houses seated, or all of it packed, or
## its batches, its apron and its flag made and drawn. Those that are to share batches, or that still
## do, are drawn together with the last.
func __make_step() -> bool:
	if __unready.is_empty():
		return true
	var code: String = __unready.back()
	if not __packs.has(code):
		if not __seat_some(_pos_of[code]):
			__packs[code] = packs_of(_pos_of[code])
		return false
	__unready.pop_back()
	if aprons: aprons.make_ready(code, _pos_of, _aabbs)
	if national_flags: national_flags.make_ready(code, _pos_of)
	if not __far_out:
		__make_own(code)
		if not __sharing.has(code):
			__add(code)
			_casters.step(cam)
	if is_busy():
		return false
	if __far_out or not __sharing.is_empty():
		__draw()
		_casters.step(cam)
	return true


## Seats the next SEATS_A_STEP houses of `rows` that are not; false when all of them were.
func __seat_some(rows: Array) -> bool:
	var seated := 0
	for h: Map3DHouse in rows:
		if h.seat.is_finite() or not _aabbs.has(h.type):
			continue
		if seated == SEATS_A_STEP:
			return true
		_seat(h)
		seated += 1
	return seated > 0


## Draws the settlements chosen that are ready. Joint batches that hold any of them stay as they are
## until the last is ready: they are not filled twice, and no house goes missing while settlements
## that shared get their own.
func __draw() -> void:
	var ready: Array[String] = __shown.filter(__is_ready)
	if is_busy() and __shown.any(func(code: String) -> bool: return __sharing.has(code)):
		for code in ready:
			if not __far_out and not __sharing.has(code) and not __standing.has(code):
				__add(code)
		return
	for code: String in __standing.keys():
		if __far_out or not ready.has(code):
			__own[code].hide()
			__standing.erase(code)
	for type in __joint:
		__joint[type].hide()
	__sharing.clear()
	_casters.clear()
	if aprons: aprons.show_burgs(ready, _pos_of, _aabbs)
	if national_flags: national_flags.sync(ready, _pos_of)
	if __far_out:
		__join(ready)
		return
	for code in ready:
		__stand(code)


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
		__own[code].visible = _lod_shown
		if near or __cast.has(code):
			for node: MultiMeshInstance3D in __own[code].get_children():
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			__cast[code] = true
	if near:
		for node: MultiMeshInstance3D in __own[code].get_children():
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
	var own := Node3D.new()
	own.name = "own_" + code
	own.hide()
	var packs: Dictionary[String, Map3DHousePack] = __packs[code]
	for type in packs:
		var pack := packs[type]
		var node := __new_batch(type, code)
		own.add_child(node)
		node.set_meta("tall_m", pack.tall(_aabbs[type]))
		node.multimesh.instance_count = pack.size()
		node.multimesh.buffer = pack.buffer
		node.custom_aabb = pack.box(_cull_aabbs[type])
	add_child(own)
	__own[code] = own


## The one batch of a type for all of `codes`, filled again only when they are other settlements.
func __joint_batch(type: String, codes: Array) -> MultiMeshInstance3D:
	if not __joint.has(type):
		__joint[type] = __new_batch(type, "")
		__joint[type].hide()
		add_child(__joint[type])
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


## A batch, still empty and in no tree yet, that casts no shadow.
func __new_batch(type: String, code: String) -> MultiMeshInstance3D:
	var node := Map3DHouseMaterials.multimesh_instance(type + "__" + code, _meshes[type], false)
	node.set_meta("house_type", type)
	return node


## Test seam: every batch there is, drawn or not.
func batches() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	out.assign(find_children("*", "MultiMeshInstance3D", true, false))
	return out


## What is to be shown and hidden for the batches drawn.
func __holders_drawn() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for code in __standing:
		out.append(__own[code])
	for type in __joint:
		if __sharing.any(func(code: String) -> bool: return __packs[code].has(type)):
			out.append(__joint[type])
	return out


## Drops all that was made of the settlements; their nodes are the caller's to free.
func __forget() -> void:
	for work: FrameWork in [__making, __seating, __batching]:
		work.drop()
	__own.clear()
	__joint.clear()
	__packs.clear()
	__shown.clear()
	__near.clear()
	__unready.clear()
	__unbatched.clear()
	__standing.clear()
	__cast.clear()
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
var __cells: Dictionary[Vector2i, Dictionary] = {}  ## _burg_pos by squares map3d_house_view_m wide: only those round the camera are looked through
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
		h.seat = Map3DHouses.seat_of(h, r.house_kind(h.type), _aabbs[h.type],
			float(ctx.meta.get("sea_y", 0.0)), r.bal("map3d_pier_deck_m"), r.bal("map3d_house_ground_inset"),
			int(r.bal("map3d_house_ground_samples")), r.bal("map3d_house_seat_clear_m"), ctx.height_at,
			r.bal("map3d_house_door_step_m"), r.bal("map3d_house_bury_m"))
	return h.seat


## Houses no view has asked for yet being seated, the settlement nearest to the camera first: the
## first look at a place then costs what a later one does. Only in a frame in which the camera rests:
## one in which it moves has the most to do already, and nobody waits for these.
var __seating := FrameWork.new(FrameWork.For.AHEAD, __seat_step)
var _unseated: Array = []  ## the settlements whose houses it has still to take up, by code
var _to_seat: Array = []  ## the houses of the one it is at


func __seat_step() -> bool:
	if _to_seat.is_empty() and not _unseated.is_empty():
		var next: String = _unseated[0]
		for code: String in _unseated:
			if cam.target.distance_squared_to(_burg_pos[code]) < cam.target.distance_squared_to(_burg_pos[next]):
				next = code
		_unseated.erase(next)
		_to_seat = _pos_of[next]
	if not __seat_some(_to_seat):
		_to_seat = []
	return _to_seat.is_empty() and _unseated.is_empty()


## Farther out than map3d_house_shadow_view_m all settlements share a batch a type; nearer, each has
## its own. These are made ahead, hidden, so that the frame which crosses the line has only to show them.
var __batching := FrameWork.new(FrameWork.For.AHEAD, __batch_step)
## They are made with the camera nearer than this many times map3d_house_shadow_view_m.
const BATCH_AHEAD := 4.0
var __unbatched: Array[String] = []  ## the settlements it has still to take up, the nearest last
## The camera rests or is on its way in: only then is what stands nearer made ahead (the farms' too),
## and not while the map is dragged past.
var may_go_near := false
var __target_was := Vector2.INF  ## the camera's target and distance a frame ago
var __distance_was := 0.0


func __batch_step() -> bool:
	if not __unbatched.is_empty():
		__make_own(__unbatched.pop_back())
	return __unbatched.is_empty()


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
	return qual.q().house_budget


## `type`'s model; null when it has none.
func _model_of(type: String) -> Map3DAssetCache.HouseModel:
	var path := GameArt.path(GameArt.HOUSE_MODELS, type)
	if not ResourceLoader.exists(path):
		Map3DWorldLoader.warn_once("houses:" + path, "map3d houses: no house scene at " + path)
		return null
	return Map3DAssetCache.house_model(path)  # loaded once, kept between views

