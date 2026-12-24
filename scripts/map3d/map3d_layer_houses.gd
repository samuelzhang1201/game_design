@tool
class_name Map3DLayerHouses
extends Node3D
## The settlements' house clusters (node World/Houses): a MultiMesh per house
## type and settlement (one per type for them all when zoomed out), every
## instance standing on the terrain under
## it, rebuilt only when the camera has moved map3d_house_rebuild_move_m — cut
## once per camera pose, never per frame.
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
var _instances: Dictionary = {}       # type|burg -> shadowed MultiMeshInstance3D
var _far: Dictionary = {}             # type|burg -> unshadowed MultiMeshInstance3D
var _selected_batches: Array[MultiMeshInstance3D] = []
var _casters := Map3DShadowCasters.new()  # the batches of the settlements near enough to cast
var _meshes: Dictionary = {}          # type -> shared tinted mesh
var _cull_aabbs: Dictionary = {}      # type -> mesh bounds including shader motion
var _aabbs: Dictionary = {}           # type -> its mesh's AABB, for the footprint
## What the last refresh() draws of each type: {type: the packs of its settlements, nearest first}.
var __drawn: Dictionary = {}
var _wall_tints := PackedVector3Array()
var _roof_tints := PackedVector3Array()
var _trim_tints := PackedVector3Array()


func _ready() -> void:
	set_process(not Engine.is_editor_hint())


func _process(_delta: float) -> void:
	seat_ahead(SEAT_AHEAD_USEC)
	if ctx == null:
		return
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
		for mmi: MultiMeshInstance3D in _selected_batches:
			mmi.visible = _lod_shown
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
		_instances.clear()
		_selected_batches.clear()
		_casters.clear()
		_far.clear()
		_meshes.clear()
		_cull_aabbs.clear()
		__drawn.clear()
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
	_instances.clear()
	_selected_batches.clear()
	_casters.clear()
	_meshes.clear()
	_cull_aabbs.clear()
	_aabbs.clear()
	__drawn.clear()
	__packs.clear()
	__unbatched.clear()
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
	_far.clear()
	for type: String in ctx.repo.map3d_houses:
		if not Map3DHouses.has_model(ctx.repo.map3d_houses[type]):
			continue
		var model := _model_of(type)
		if model.is_empty():
			continue
		var mesh: Mesh = model["mesh"]
		var drawn := Map3DHouseMaterials.tinted(mesh, model["materials"], _wall_tints, _roof_tints,
			weather, surface_mats, _trim_tints)
		_meshes[type] = drawn
		_aabbs[type] = mesh.get_aabb()
		_cull_aabbs[type] = _animated_bounds(drawn)



## Rebuild the instances for this camera position; true when it did. A move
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
		__packs.clear()
		for node: MultiMeshInstance3D in _instances.values() + _far.values(): node.hide(); node.queue_free()
		_instances.clear(); _far.clear()
		_selected_batches.clear()
		__unbatched.clear()
	var shown := Map3DHouses.visible_burgs(houses, _burg_pos, camera_xz,
		ctx.repo.bal("map3d_house_view_m"), _budget())
	# Only the settlements within map3d_house_shadow_m cast their shadows
	# (every house drawn into every cascade would be half the
	# geometry drawn), and of those only what is high enough on the screen
	# (Map3DShadowCasters); the rest go to unshadowed MultiMeshes.
	var reach := ctx.repo.bal("map3d_house_shadow_m") if cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m") else -1.0
	var near := shown.filter(func(c: String) -> bool: return (_burg_pos[c] as Vector2).distance_to(camera_xz) <= reach)
	var far := shown.filter(func(c: String) -> bool: return (_burg_pos[c] as Vector2).distance_to(camera_xz) > reach)
	__drawn.clear()
	for node: MultiMeshInstance3D in _selected_batches:
		node.hide()
	_selected_batches.clear()
	_casters.clear()
	__fill(_instances, near, houses, true)
	__fill(_far, far, houses, false)
	__unbatched.assign(shown if reach < 0.0 else [])
	__unbatched.reverse()
	if aprons: aprons.show_burgs(shown, houses, _aabbs)
	if streets: streets.show_burgs(shown)
	if quays: quays.show_burgs(shown, near, camera_xz)
	if walls: walls.show_burgs(shown, near, houses, camera_xz)
	if fires: fires.show_burgs(shown, houses)
	if national_flags: national_flags.sync(shown, houses)
	return true


## The houses of the settlements `codes` in batches, kept in `book`. A settlement's own batch of a
## type is filled once and never changes; it is culled by itself.
func __fill(book: Dictionary, codes: Array, houses: Dictionary, shadows: bool) -> void:
	var by_type: Dictionary = {}  # type -> {settlement: its pack}
	for code: String in codes:
		var packs := __packs_of(code, houses[code])
		for type: String in packs:
			if not by_type.has(type): by_type[type] = {}
			by_type[type][code] = packs[type]
	# At distant zooms most settlements are visible: one batch per type.
	var joined := cam.distance > ctx.repo.bal("map3d_house_shadow_view_m") and codes.size() > 1
	for type: String in by_type:
		var packs: Dictionary = by_type[type]
		if not __drawn.has(type): __drawn[type] = []
		(__drawn[type] as Array).append_array(packs.values())
		if joined:
			__show_batch(__joined_batch(book, type, packs, shadows), shadows)
			continue
		for code: String in packs:
			__show_batch(__own_batch(book, type, code, packs[code], shadows), shadows)


## Settlement `code`'s own batch of a type, filled when it is first asked for.
func __own_batch(book: Dictionary, type: String, code: String, pack: Dictionary, shadows: bool) -> MultiMeshInstance3D:
	var made: MultiMeshInstance3D = book.get(type + "|" + code)
	if made != null:
		return made
	made = __new_batch(book, type, code, shadows)
	made.set_meta("tall_m", Map3DHouses.tall_of(pack["xf"], _aabbs[type]))
	made.multimesh.instance_count = (pack["xf"] as Array).size()
	made.multimesh.buffer = pack["buf"]
	made.custom_aabb = __box_of(pack, type)
	return made


## The one batch of a type for all of `packs`, filled again only when they are other settlements'.
func __joined_batch(book: Dictionary, type: String, packs: Dictionary, shadows: bool) -> MultiMeshInstance3D:
	var node: MultiMeshInstance3D = book.get(type + "|")
	if node == null:
		node = __new_batch(book, type, "", shadows)
	var codes := packs.keys()
	codes.sort()
	if codes == node.get_meta("codes", []):
		return node
	node.set_meta("codes", codes)
	var buffer := PackedFloat32Array()
	var count := 0
	for pack: Dictionary in packs.values():
		buffer.append_array(pack["buf"])
		count += (pack["xf"] as Array).size()
	node.multimesh.instance_count = count
	node.multimesh.buffer = buffer
	if _cull_aabbs[type] != _aabbs[type]:  # the engine's own bounds know no motion
		var box := __box_of(packs[codes[0]], type)
		for pack: Dictionary in packs.values():
			box = box.merge(__box_of(pack, type))
		node.custom_aabb = box
	return node


func __new_batch(book: Dictionary, type: String, code: String, shadows: bool) -> MultiMeshInstance3D:
	var node := Map3DHouseMaterials.multimesh_instance(type + "__" + code + ("" if shadows else "__far"), _meshes[type], shadows)
	node.set_meta("house_type", type)
	node.set_meta("burg_code", code)
	add_child(node)
	book[type + "|" + code] = node
	return node


func __show_batch(node: MultiMeshInstance3D, shadows: bool) -> void:
	_selected_batches.append(node)
	if shadows:
		_casters.add(node, node.custom_aabb, node.get_meta("tall_m"))
	node.visible = _lod_shown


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


## {settlement: {type: Map3DHouses.pack's {buf, xf, picks}}} for the types it has: they never
## change for a houses dictionary (refresh() forgets them when it is another, as does build()).
var __packs: Dictionary = {}


func __packs_of(code: String, rows: Array) -> Dictionary:
	if not __packs.has(code):
		var by_type: Dictionary = {}
		for h: Dictionary in rows:
			if not _meshes.has(h["type"]): continue
			if not by_type.has(h["type"]): by_type[h["type"]] = []
			(by_type[h["type"]] as Array).append(h)
		for type: String in by_type:
			by_type[type] = packed(by_type[type], type)
		__packs[code] = by_type
	return __packs[code]


## The box round a pack's houses, their motion included; kept on it.
func __box_of(pack: Dictionary, type: String) -> AABB:
	if not pack.has("box"):
		pack["box"] = Map3DHouses.box_of(pack["xf"], _cull_aabbs[type])
	return pack["box"]


## Houses of one type seated on the ground and packed for a MultiMesh of mesh_of(type) (Map3DHouses.pack).
func packed(rows: Array, type: String) -> Dictionary:
	return Map3DHouses.pack(rows, _seat.bind(type), _wall_tints.size(), _roof_tints.size(), _trim_tints.size())


## The mesh `type` is drawn in, with the tints and the weather on it; null when it has none.
func mesh_of(type: String) -> Mesh:
	return _meshes.get(type)


## Each type's box: {type: AABB}.
func boxes() -> Dictionary:
	return _aabbs


## Where a house stands, (lowest, seat) — sampled ONCE and kept on its row:
## re-sampling a 5x5 grid under every house each rebuild cost ~40 ms a pan.
## How it stands is its table's `seat` (Map3DHouses.seat_of).
func _seat(h: Dictionary, type: String) -> Vector2:
	if not h.has("_seat"):
		var r := ctx.repo
		h["_seat"] = Map3DHouses.seat_of(h, r.map3d_houses.get(type, {}), _aabbs[type],
			float(ctx.meta.get("sea_y", 0.0)), r.bal("map3d_pier_deck_m"), r.bal("map3d_house_ground_inset"),
			int(r.bal("map3d_house_ground_samples")), r.bal("map3d_house_seat_clear_m"), ctx.height_at,
			r.bal("map3d_house_door_step_m"), r.bal("map3d_house_bury_m"))
	return h["_seat"]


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
		var h: Dictionary = _seating.pop_back()
		if _aabbs.has(h["type"]):
			_seat(h, h["type"])


const BATCH_AHEAD_USEC := 2000  ## how long of each frame makes the settlements' own batches
## They are made with the camera nearer than this many times map3d_house_shadow_view_m.
const BATCH_AHEAD := 4.0
var __unbatched: Array[String] = []  ## the settlements batch_ahead has still to take up, the nearest last
## The camera rests or is on its way in: only then is what stands nearer made ahead (the farms' too),
## and not while the map is dragged past.
var may_go_near := false
var __target_was := Vector2.INF  ## the camera's target and distance a frame ago
var __distance_was := 0.0


## Farther out than map3d_house_shadow_view_m the settlements share a batch a type; nearer, each has
## its own. Makes those ahead, hidden, for `usec` microseconds, so that the frame which crosses the
## line has only to show them.
func batch_ahead(usec: int) -> void:
	if __unbatched.is_empty() or cam.distance > ctx.repo.bal("map3d_house_shadow_view_m") * BATCH_AHEAD:
		return
	var reach := ctx.repo.bal("map3d_house_shadow_m")
	var until := Time.get_ticks_usec() + usec
	while not __unbatched.is_empty() and Time.get_ticks_usec() < until:
		var code: String = __unbatched.pop_back()
		var near := (_burg_pos[code] as Vector2).distance_to(_built_at) <= reach
		var book := _instances if near else _far
		var packs := __packs_of(code, _pos_of[code])
		for type: String in packs:
			if not book.has(type + "|" + code):
				__own_batch(book, type, code, packs[type], near).hide()


## Instances per type, for the tests and the bench.
func counts() -> Dictionary:
	var out: Dictionary = {}
	for type: String in _meshes:
		out[type] = transforms_of(type).size()
	return out


## Test seam: the Transform3D of each instance of `type` the last refresh() drew, the nearest
## settlement's first. Under GUT's headless dummy renderer a MultiMesh gives back no transform (its
## storage is missing), so a test reads here what was packed for it: refresh()'s own height lookup
## and yaw/scale maths, not a value the test supplied itself.
func transforms_of(type: String) -> Array:
	return __drawn_of(type, "xf")


## Test seam: the (wall, roof) variant of each instance of `type`, in transforms_of()'s order.
func variants_of(type: String) -> Array:
	return __drawn_of(type, "picks")


func __drawn_of(type: String, what: String) -> Array:
	var out: Array = []
	for pack: Dictionary in __drawn.get(type, []):
		out.append_array(pack[what])
	return out


func _budget() -> int:
	return int(Map3DQuality.num(qual.q(), "house_budget"))


## `type`'s scene's {mesh, materials} (Map3DAssetCache.house_model), {} when
## it has none.
func _model_of(type: String) -> Dictionary:
	var path := GameArt.path(GameArt.HOUSE_MODELS, type)
	if not ResourceLoader.exists(path):
		Map3DWorldLoader.warn_once("houses:" + path, "map3d houses: no house scene at " + path)
		return {}
	return Map3DAssetCache.house_model(path)  # loaded once, kept between views

