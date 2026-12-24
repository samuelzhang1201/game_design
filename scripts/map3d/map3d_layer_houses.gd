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
## Test seam: the Transform3D of each instance packed into each type's
## MultiMeshes in the last refresh(), in instance order: under GUT's headless
## dummy renderer a MultiMesh gives back no transform (its
## storage is missing), so a test reads what refresh() handed it here.
var _transforms: Dictionary = {}      # type -> Array[Transform3D], instance order
## Test seam: the (wall, roof) variant given to each instance in the last
## refresh(), in instance order, like _transforms.
var _variants: Dictionary = {}        # type -> Array[Vector2i]
var _wall_tints := PackedVector3Array()
var _roof_tints := PackedVector3Array()
var _trim_tints := PackedVector3Array()


func _ready() -> void:
	set_process(not Engine.is_editor_hint())


func _process(_delta: float) -> void:
	seat_ahead(SEAT_AHEAD_USEC)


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
		_transforms.clear()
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
	_transforms.clear()
	_variants.clear()
	_chunks.clear()
	_by_type.clear()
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
		_chunks.clear()
		_by_type.clear()
		for node: MultiMeshInstance3D in _instances.values() + _far.values(): node.hide(); node.queue_free()
		_instances.clear(); _far.clear()
		_selected_batches.clear()
	var shown := Map3DHouses.visible_burgs(houses, _burg_pos, camera_xz,
		ctx.repo.bal("map3d_house_view_m"), _budget())
	# Only the settlements within map3d_house_shadow_m cast their shadows
	# (every house drawn into every cascade would be half the
	# geometry drawn), and of those only what is high enough on the screen
	# (Map3DShadowCasters); the rest go to unshadowed MultiMeshes.
	var reach := ctx.repo.bal("map3d_house_shadow_m") if cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m") else -1.0
	var near := shown.filter(func(c: String) -> bool: return (_burg_pos[c] as Vector2).distance_to(camera_xz) <= reach)
	var far := shown.filter(func(c: String) -> bool: return (_burg_pos[c] as Vector2).distance_to(camera_xz) > reach)
	_transforms.clear()
	_variants.clear()
	for node: MultiMeshInstance3D in _selected_batches:
		node.hide()
	_selected_batches.clear()
	_casters.clear()
	for type: String in _meshes:
		var xforms: Array[Transform3D] = []
		var picks: Array[Vector2i] = []
		_fill(_instances, type, near, houses, xforms, picks, true)
		_fill(_far, type, far, houses, xforms, picks, false)
		_transforms[type] = xforms
		_variants[type] = picks
	if aprons: aprons.show_burgs(shown, houses, _aabbs)
	if streets: streets.show_burgs(shown)
	if quays: quays.show_burgs(shown, near, camera_xz)
	if walls: walls.show_burgs(shown, near, houses, camera_xz)
	if fires: fires.show_burgs(shown, houses)
	if national_flags: national_flags.sync(shown, houses)
	return true


## Immutable settlement chunks retain transforms/tints and independent native culling.
func _fill(book: Dictionary, type: String, codes: Array, houses: Dictionary,
		xforms: Array[Transform3D], picks: Array[Vector2i], shadows: bool) -> void:
	var chunks: Dictionary = {}
	if cam.distance > ctx.repo.bal("map3d_house_shadow_view_m") and codes.size() > 1:
		# At distant zooms most clusters are visible: one batch per type.
		var buffer := PackedFloat32Array()
		var joined_transforms: Array = []
		var joined_picks: Array = []
		for code: String in codes:
			var chunk := _chunk(code, type, houses[code])
			buffer.append_array(chunk["buf"])
			joined_transforms.append_array(chunk["xf"])
			joined_picks.append_array(chunk["picks"])
		chunks[""] = {"buf": buffer, "xf": joined_transforms, "picks": joined_picks}
	else:
		for code: String in codes: chunks[code] = _chunk(code, type, houses[code])
	for code: String in chunks:
		var chunk: Dictionary = chunks[code]
		var transforms: Array = chunk["xf"]
		if transforms.is_empty(): continue
		var key := type + "|" + code
		var created := not book.has(key)
		if created:
			var mm_node := Map3DHouseMaterials.multimesh_instance(type + "__" + code + ("__far" if not shadows else ""), _meshes[type], shadows)
			mm_node.set_meta("house_type", type)
			mm_node.set_meta("burg_code", code)
			mm_node.set_meta("tall_m", Map3DHouses.tall_of(transforms, _aabbs[type]))
			add_child(mm_node)
			book[key] = mm_node
		var node: MultiMeshInstance3D = book[key]
		if created or code == "":
			node.multimesh.instance_count = transforms.size()
			node.multimesh.buffer = chunk["buf"]
			if code != "" or _cull_aabbs[type] != _aabbs[type]:
				node.custom_aabb = Map3DHouses.box_of(transforms, _cull_aabbs[type])
		_selected_batches.append(node)
		if shadows:
			_casters.add(node, node.custom_aabb, node.get_meta("tall_m"))
		node.visible = _lod_shown
		xforms.append_array(transforms)
		picks.append_array(chunk["picks"])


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


## {burg code + type: Map3DHouses.pack's {buf, xf, picks}} — each settlement's
## houses of a type, kept for the next rebuild: they never change for a houses
## dictionary (refresh() forgets them when it is another, as does build()).
var _chunks: Dictionary = {}
var _by_type: Dictionary = {}  ## burg code -> {type: its houses of it}, forgotten with the chunks


func _chunk(code: String, type: String, all_rows: Array) -> Dictionary:
	var key := code + "|" + type
	if not _chunks.has(key):
		if not _by_type.has(code):  # dealt once, not looked through again for every type
			_by_type[code] = {}
			for h: Dictionary in all_rows:
				if not _by_type[code].has(h["type"]):
					_by_type[code][h["type"]] = []
				(_by_type[code][h["type"]] as Array).append(h)
		_chunks[key] = packed(_by_type[code].get(type, []), type)
	return _chunks[key]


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


## Instances per type, for the tests and the bench.
func counts() -> Dictionary:
	var out: Dictionary = {}
	for type: String in _meshes:
		out[type] = (_transforms.get(type, []) as Array).size()
	return out


## Test seam: the Transform3D given to instance `i` of `type`'s MultiMeshes in
## the last refresh(), in instance order (see _transforms' note on why a test
## reads this instead of the MultiMesh). Exercises
## refresh()'s own height lookup and yaw/scale maths, not a value the test
## supplied itself.
func transforms_of(type: String) -> Array:
	return _transforms.get(type, [])


## Test seam: the (wall, roof) variant each instance of `type` wore in the
## last refresh(), in instance order.
func variants_of(type: String) -> Array:
	return _variants.get(type, [])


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

