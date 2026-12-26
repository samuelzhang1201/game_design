@tool
class_name Map3DLayerTrees
extends Node3D
## The 3D map's woods (node World/Trees): the bake's tree clumps
## (tools/map3d/bake_trees.py → bake/trees.bin) drawn as MultiMeshes in fixed
## map3d_tree_chunk_m squares, each level of detail of a square one MultiMesh for the clumps of
## as many crowns, whatever their species (the kind column, data/screens/map3d/map3d_tree_species.csv)
## and variant (Map3DTreeCards), shown by Godot's own visibility range — the photo cards out to map3d_tree_card_far_m
## from the camera, then the same clumps thinned to map3d_tree_card_thin out to
## map3d_tree_card_thin_far_m (each switch faded over map3d_tree_card_fade_m), nothing
## past it (the ground's canopy tint). Past map3d_lod_trees_m of camera distance the
## whole wood is HIDDEN, shown again under it by map3d_lod_margin_m. Built ONCE at load:
## no per-pose rebuild. The photo cards throw shadows in the squares near enough for a tree of
## middle height to be map3d_shadow_min_px high on the screen. Takes everything from Map3DContext — never the session. The
## crown atlas the photo cards wear (tools/map3d/build_tree_atlas.py).
## Where the crown walls a town (Map3DLayerWalls), the clumps on the wall's line are felled.
const CROWN_ATLAS := "res://assets/3D/vegetation/crowns/crowns_atlas.png"
const ROW := 6
## A clump whose middle is no farther than this from a step of a new wall is in its way.
const FELL_M := 10.0
## Floats one clump takes in its MultiMesh's buffer: the 3x4 transform, then the colour.
const BUFFER_STRIDE := 16

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var _count := 0
var _nodes := 0
## Every chunk's node hangs under this one (unowned), which the height gate
## hides: the layer's own `visible` stays the theme's (Map3DView.set_manor_theme).
var _woods: Node3D
var _shown := true
var _units: Map3DLayerUnits  ## whose drawn pieces clear the woods (_process)
var _ground := Map3DUnitGround.new()
## The boxes last handed to the material, as the shader takes them (clear_box, clear_turn).
var __clear_box := PackedVector4Array()
var __clear_turn := PackedVector4Array()
var __walls: Map3DLayerWalls  ## whose new walls fell the trees in their way
var __felled: Dictionary[String, bool] = {}  ## the towns whose line is clear
var __cleared: Array = []  ## what they were worked out from: who stands where, and the camera
var _far_m := 0.0  ## the farthest a crown is drawn from the camera
var __squares: Dictionary[Vector2i, Array] = {}  ## square -> its nodes that may cast
var __casting: Dictionary[Vector2i, bool] = {}  ## the squares whose nodes do
var __cast_eye := Vector3.INF  ## where the eye was when the squares were last looked through
var __cast_reach := 0.0  ## how far they cast then
var __cards_end_m := 0.0  ## past this from the eye no square that may cast is drawn
## Editor preview (the world opened in the editor's 3D
## view): the woods from the pack's bake alone, unowned, never saved.
@export var preview := false: set = set_preview


func set_preview(on: bool) -> void:
	preview = on
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	Map3DPreview.clear_generated(self)
	if on:
		var c := Map3DPreview.context_for(self)
		Map3DPreview.prepare(self, c)
		if not c.meta.is_empty():
			build(c, c.cam)
	Map3DPreview.sync_viewport(self)


## The clearing reads where every piece and commander stands THIS frame, so the layer
## steps after all of them: the Units layer comes after it in the world scene, and a
## commander places himself in his own _process. Read before him, on a frame his
## block's root moves he still stands at his old offset from it, a hundred metres off,
## and the crown he stands on shows for that one frame.
const AFTER_PIECES := 1


func _init() -> void:
	process_priority = AFTER_PIECES


func counts() -> Dictionary:
	return {"clumps": _count, "nodes": _nodes}


## Whether the woods are drawn at the camera's distance now (the height gate).
func woods_shown() -> bool:
	return _woods != null and _woods.visible


## Per frame, after the pieces and their commanders have stepped (AFTER_PIECES): the cards'
## edge for the view's MSAA, and the crowns under the drawn regiments go.
func _process(delta: float) -> void:
	if material != null and ctx != null and material.shader in [CARD_SHADER, SMOOTH_SHADER]:
		var want := SMOOTH_SHADER if smooth_edge(ctx.repo, qual.q(), cam.distance) else CARD_SHADER
		if material.shader != want:
			material.shader = want
	if _units == null or material == null or cam.camera == null or not woods_shown():
		return
	var frame := cam.camera.get_frustum()
	var now := [_units, _units.stands(), _units.shown, frame, material, _far_m]
	if now == __cleared:
		return
	__cleared = now
	var eye := Vector2(cam.camera.global_position.x, cam.camera.global_position.z)
	var rows := _ground.boxes(_units, ctx.repo, eye, _far_m, delta, frame)
	var box := PackedVector4Array()
	var turn := PackedVector4Array()
	for r in rows:
		box.append(Vector4(r.at.x, r.at.y, r.half.x, r.half.y))
		turn.append(Vector4(cos(r.angle), sin(r.angle), r.pad, 0.0))
	if box == __clear_box and turn == __clear_turn:
		return
	__clear_box = box
	__clear_turn = turn
	material.set_shader_parameter("clear_count", rows.size())
	material.set_shader_parameter("clear_box", box)
	material.set_shader_parameter("clear_turn", turn)


func _on_camera_moved() -> void:
	gate(cam.distance)
	if woods_shown():
		__cast()


## Turns the shadows of the squares on and off that came into reach or left it, once the eye has
## moved map3d_shadow_step_m. Only the squares round the eye are looked at.
func __cast() -> void:
	if cam.camera == null or __squares.is_empty():
		return
	var eye := cam.camera.global_position
	var reach := minf(cam.shadow_reach_m(_kept.tall_m), __cards_end_m)
	if reach == __cast_reach and eye.distance_to(__cast_eye) < ctx.repo.bal("map3d_shadow_step_m"):
		return
	__cast_eye = eye
	__cast_reach = reach
	var chunk := ctx.repo.bal("map3d_tree_chunk_m")
	var at := Vector2(eye.x, eye.z)
	var from := Vector2i(((at - Vector2.ONE * reach) / chunk).floor())
	var to := Vector2i(((at + Vector2.ONE * reach) / chunk).floor())
	var on: Dictionary[Vector2i, bool] = {}
	for x in range(from.x, to.x + 1):
		for z in range(from.y, to.y + 1):
			var key := Vector2i(x, z)
			if not __squares.has(key):
				continue
			var near := at.clamp(Vector2(key) * chunk, Vector2(key + Vector2i.ONE) * chunk)
			var ground := _kept.ground[key]
			if eye.distance_to(Vector3(near.x, ground, near.y)) <= reach:
				on[key] = true
	for key in __casting:
		if not on.has(key):
			__set_cast(key, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	for key in on:
		if not __casting.has(key):
			__set_cast(key, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	__casting = on


func __set_cast(square: Vector2i, how: GeometryInstance3D.ShadowCastingSetting) -> void:
	for node: GeometryInstance3D in __squares[square]:
		node.cast_shadow = how


## The height gate: hidden past map3d_lod_trees_m, shown again only once the
## camera is map3d_lod_margin_m back under it.
func gate(distance: float) -> void:
	if ctx == null or _woods == null:
		return
	_shown = Map3DGeometry.lod_shown(_shown, distance, ctx.repo.bal("map3d_lod_trees_m"),
		ctx.repo.bal("map3d_lod_margin_m"))
	_woods.visible = _shown


func build(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	_units = get_node_or_null("../Units") as Map3DLayerUnits
	__walls = get_node_or_null("../Walls") as Map3DLayerWalls
	if __walls != null and not __walls.wall_built.is_connected(__fell):
		__walls.wall_built.connect(__fell)
	__felled.clear()
	__clear_box = PackedVector4Array()
	__clear_turn = PackedVector4Array()
	__cleared = []
	for c in get_children():
		if c.owner == null:
			c.queue_free()
	_count = 0
	_nodes = 0
	__squares.clear()
	__casting.clear()
	__cast_eye = Vector3.INF
	_woods = Node3D.new()
	_woods.name = "Woods"
	add_child(_woods)
	if not cam.camera_moved.is_connected(_on_camera_moved):
		cam.camera_moved.connect(_on_camera_moved)
	var repo := ctx.repo
	if repo.bal("map3d_tree_on") <= 0.0:
		return
	# by its res:// path: exported, the res:// tree is the pack (Map3DLayerThemes.load_field_map)
	var path := repo.map3d_dir() + "/bake/trees.bin"
	if not FileAccess.file_exists(path):
		Map3DWorldLoader.warn_once("trees:" + path,
			"Map3DView: no bake/trees.bin — no woods (tools/map3d/bake_trees.py)")
		return
	var density := clampf(repo.bal("map3d_tree_density"), 0.0, 1.0) * qual.q().tree_density
	# photo cards (the 3D crowns read fake below a 20 km scale):
	# drawn out to map3d_tree_card_far_m, then thinned
	var cards := repo.bal("map3d_tree_cards") > 0.0 and ResourceLoader.exists(CROWN_ATLAS) \
		and not repo.map3d_tree_species.is_empty()
	# The clumps are kept between views (Map3DAssetCache's rule: ~0.5 s a
	# screen swap), by every input they are made of; the nodes are this view's.
	var look: Array = [path, FileAccess.get_modified_time(path), density, cards,
		repo.map3d_tree_species.map(func(species: TreeSpecies) -> Array: return species.look())]
	for k: String in ["map3d_tree_chunk_m", "map3d_tree_scale", "map3d_tree_size_spread", "map3d_tree_card_thin",
			"map3d_tree_variants", "map3d_tree_thin_cell_m"]:
		look.append(repo.bal(k))
	var key := var_to_str(look).md5_text()
	if key != _kept_key:
		_kept = _plan(FileAccess.get_file_as_bytes(path).to_float32_array(), density, cards)
		_kept_key = key
	material = _kept.material
	var near := repo.bal("map3d_tree_card_far_m") if cards else repo.bal("map3d_tree_near_m")
	var far := repo.bal("map3d_tree_card_thin_far_m") if cards else repo.bal("map3d_tree_far_m")
	_far_m = far
	var margin := repo.bal("map3d_tree_card_fade_m") if cards else repo.bal("map3d_tree_margin_m")
	var fade := margin
	__cards_end_m = near + fade
	for one in _kept.chunks:
		var own_far := one.far_m  # a species with its own far_m (a hedge's row) ends there
		var node := MultiMeshInstance3D.new()
		node.multimesh = one.multimesh
		node.position = one.centre
		# the 3D clumps cast at both levels: a plain square without its shadows reads
		# as a lighter tile in the wood; the switch dithers over the margin
		node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		# the thinned far cards cast none: past map3d_tree_card_far_m a crown's shadow is under a px
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if cards and one.level == 1 \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if one.level == 0:
			node.visibility_range_end = minf(near, own_far) if own_far > 0.0 else near
			# a species' own far_m fades over half of it: the woods' margin would keep
			# a hedge solid kilometres past its end (Godot fades after the end)
			node.visibility_range_end_margin = minf(fade, own_far * 0.5) if own_far > 0.0 else fade
		else:
			node.visibility_range_begin = near
			node.visibility_range_begin_margin = margin
			node.visibility_range_end = far
			node.visibility_range_end_margin = margin
		_woods.add_child(node)
		_nodes += 1
		if cards and one.level == 0:
			var square := Vector2i((Vector2(node.position.x, node.position.z) / repo.bal("map3d_tree_chunk_m")).floor())
			__squares.get_or_add(square, []).append(node)
			__casting[square] = true
	_count = _kept.count
	_shown = true
	gate(cam.distance)


## Takes out the clumps on the line of the wall the crown builds round `code`. The woods' MultiMeshes
## are every view's (_kept): the square that loses one gets a copy of its own.
func __fell(code: String) -> void:
	var line := __walls.crown_line(code)
	if line.is_empty() or __felled.has(code) or _woods == null:
		return
	__felled[code] = true
	var bounds := Rect2((line[0] as Map3DHouse).at, Vector2.ZERO)
	for step: Map3DHouse in line:
		bounds = bounds.expand(step.at)
	bounds = bounds.grow(FELL_M)
	var chunk := ctx.repo.bal("map3d_tree_chunk_m")
	for node: MultiMeshInstance3D in _woods.get_children():
		var middle := Vector2(node.position.x, node.position.z)
		if not bounds.intersects(Rect2(middle - Vector2.ONE * chunk * 0.5, Vector2.ONE * chunk)):
			continue
		var buffer := node.multimesh.buffer
		var felled := false
		for o in range(0, buffer.size(), BUFFER_STRIDE):
			var at := middle + Vector2(buffer[o + 3], buffer[o + 11])
			if bounds.has_point(at) and line.any(func(step: Map3DHouse) -> bool: return step.at.distance_to(at) <= FELL_M):
				for k in 12:
					buffer[o + k] = 0.0
				felled = true
		if felled:
			var own := node.multimesh.duplicate() as MultiMesh
			own.buffer = buffer
			node.multimesh = own


static var _kept_key := ""
static var _kept: Plan


## The woods as they are drawn, made of the bake's rows (_plan).
class Plan:
	var material: ShaderMaterial
	var count := 0  ## clumps
	var tall_m := 0.0  ## a tree's middle height; 0 for the 3D clumps
	var ground: Dictionary[Vector2i, float] = {}  ## square -> the height of the ground at one of its clumps
	var chunks: Array[Chunk] = []


## The clumps of one square that share a MultiMesh, at one level of detail.
class Chunk:
	var multimesh: MultiMesh
	var centre := Vector3.ZERO  ## its square's
	var level := 0  ## 0 near, 1 far
	var far_m := 0.0  ## where its species ends by itself; 0 with the woods

	func _init(p_multimesh: MultiMesh, p_centre: Vector3, p_level: int, p_far_m := 0.0) -> void:
		multimesh = p_multimesh
		centre = p_centre
		level = p_level
		far_m = p_far_m


## The woods' MultiMeshes from the bake's rows.
func _plan(data: PackedFloat32Array, density: float, cards: bool) -> Plan:
	var repo := ctx.repo
	@warning_ignore("integer_division")
	var n := data.size() / ROW
	var chunk := repo.bal("map3d_tree_chunk_m")
	var size_k := repo.bal("map3d_tree_scale")
	var size_spread := repo.bal("map3d_tree_size_spread")
	var variants := maxi(int(repo.bal("map3d_tree_variants")), 1)
	var thin_cell := repo.bal("map3d_tree_thin_cell_m")
	var tints := {}   # kind -> [lo, hi]
	var crowns := {}   # kind -> Vector2i(its clumps' crowns, its own far_m): only the enabled with cells
	var line := {}   # kind -> the line of its first layout in the book
	var heights := {}   # kind -> its trees' middle height
	var tall_sum := 0.0
	var out := Plan.new()
	var layouts: Array[Map3DTreeCards.Layout] = []
	var meshes := {}   # cards: crowns -> the mesh; else Vector3i(kind, variant, level) -> it
	var reach := {}   # crowns -> how far the widest layout of as many reaches
	var mat := _card_material() if cards else _material()
	for species in repo.map3d_tree_species:
		var kind := species.kind
		tints[kind] = [species.tint_lo, species.tint_hi]
		if not cards:
			var form := Map3DTreeMesh.CONIFER if species.conifer else Map3DTreeMesh.BROADLEAF
			for v in variants:
				for lod in 2:
					meshes[Vector3i(kind, v, lod)] = Map3DTreeMesh.clump(form, lod, v)
		elif species.enabled and not species.cells.is_empty():
			crowns[kind] = Vector2i(species.crowns, roundi(species.far_m))
			line[kind] = layouts.size()
			heights[kind] = 0.0
			for v in variants:
				var layout := Map3DTreeCards.layout(species, v)
				layouts.append(layout)
				heights[kind] += layout.middle_height() / variants
				reach[crowns[kind].x] = maxf(reach.get(crowns[kind].x, 0.0), layout.reach)
	if cards:
		mat.set_shader_parameter("layouts", Map3DTreeCards.book(layouts))
		for count_of: int in reach:
			meshes[count_of] = Map3DTreeCards.mesh(count_of, reach[count_of])
	for m: ArrayMesh in meshes.values():
		m.surface_set_material(0, mat)
	# chunk key -> what shares a MultiMesh (cards: `crowns`; else Vector2i(kind, variant)) -> its rows
	var groups := {}
	var g := {}  # the square of the row before: the bake lists a square's clumps in runs
	var last := Vector2i.MAX
	for i in n:
		var x := data[i * ROW]
		var z := data[i * ROW + 2]
		# a lower density thins EVENLY over the ground (an ordered dither by
		# place), never in random holes
		if density < 1.0 and Map3DGeometry.thin_rank(x, z, thin_cell) >= density:
			continue
		var kind := int(data[i * ROW + 5])
		if cards and not crowns.has(kind):
			continue
		var key := Vector2i(floori(x / chunk), floori(z / chunk))
		var sub: Vector2i = crowns[kind] if cards else Vector2i(kind, i % variants)
		if key != last:
			if not groups.has(key):
				groups[key] = {}
				out.ground[key] = data[i * ROW + 1]
			g = groups[key]
			last = key
		var rows_of: PackedInt32Array = g.get(sub, PackedInt32Array())
		rows_of.append(i)   # a packed array is a value: write it back
		g[sub] = rows_of
		out.count += 1
		if cards:
			tall_sum += float(heights[kind]) * data[i * ROW + 4] * size_k
	# one whole buffer a MultiMesh: an instance set by itself makes the renderer keep
	# one more copy of them all in main memory
	var fill := func(rows: PackedInt32Array, mesh: Mesh, centre: Vector3, lod: int) -> MultiMesh:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = rows.size()
		var buffer := PackedFloat32Array()
		buffer.resize(rows.size() * BUFFER_STRIDE)
		for j in rows.size():
			var i := rows[j]
			var from := i * ROW
			var kind := int(data[from + 5])
			# a wood of old trees and young ones, not one even carpet
			var grow := 1.0 + size_spread * (float((i * 2246822519) % 1009) / 1009.0 * 2.0 - 1.0)
			var sz := data[from + 4] * size_k * grow
			var turn := Basis(Vector3.UP, data[from + 3]).scaled(Vector3(sz, sz, sz))
			var at := Vector3(data[from], data[from + 1], data[from + 2]) - centre
			var o := j * BUFFER_STRIDE
			Map3DGeometry.write_transform(buffer, o, Transform3D(turn, at))
			var tint := tint_of(tints.get(kind, [Color.WHITE, Color.WHITE]), i)
			buffer[o + 12] = tint.r
			buffer[o + 13] = tint.g
			buffer[o + 14] = tint.b
			# a card clump's layout: its row's variant near, the first one far
			buffer[o + 15] = float(int(line[kind]) + (i % variants if lod == 0 else 0)) if cards else 1.0
		mm.buffer = buffer
		return mm
	var thin := repo.bal("map3d_tree_card_thin")
	for key: Vector2i in groups:
		g = groups[key]
		var centre := Vector3((key.x + 0.5) * chunk, 0.0, (key.y + 0.5) * chunk)
		for sub: Vector2i in g:
			var rows: PackedInt32Array = g[sub]
			if not cards:
				for lod in 2:
					out.chunks.append(Chunk.new(fill.call(rows, meshes[Vector3i(sub.x, sub.y, lod)], centre, lod), centre, lod))
				continue
			out.chunks.append(Chunk.new(fill.call(rows, meshes[sub.x], centre, 0), centre, 0, float(sub.y)))
			# the far level is the same clumps THINNED evenly; what ends at its own far_m has none
			var far_rows := _thinned(data, rows, thin, thin_cell) if sub.y == 0 else PackedInt32Array()
			if not far_rows.is_empty():
				out.chunks.append(Chunk.new(fill.call(far_rows, meshes[sub.x], centre, 1), centre, 1))
	out.material = mat
	out.tall_m = tall_sum / maxi(out.count, 1)
	return out


## `rows` kept where Map3DGeometry.thin_rank (on a 2x coarser square, so the
## near level's own thinning never empties it) is under `share`.
static func _thinned(data: PackedFloat32Array, rows: PackedInt32Array, share: float, cell: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in rows:
		if Map3DGeometry.thin_rank(data[i * ROW] + cell * 0.5, data[i * ROW + 2] + cell * 0.5, cell * 2.0) < share:
			out.append(i)
	return out


## A clump's tint: its species' tint_lo..tint_hi, each channel by the row's own hash.
static func tint_of(range_lohi: Array, i: int) -> Color:
	var lo: Color = range_lohi[0]
	var hi: Color = range_lohi[1]
	var h := float((i * 40503) % 997) / 997.0
	var h2 := float((i * 69069) % 991) / 991.0
	return Color(lerpf(lo.r, hi.r, h), lerpf(lo.g, hi.g, h2), lerpf(lo.b, hi.b, 1.0 - h))


## The one material every clump shares: a copy of SWAY_MAT or CARD_MAT
## (Map3DLayerWind sets the wind's uniforms on it each frame).
var material: ShaderMaterial

## The 3D clumps' look (leaf clumps, a hue per crown, a natural
## saturation, no sheen), edited in the inspector; the wind's uniforms are
## Map3DLayerWind's.
const SWAY_MAT := preload("res://scenes/map3d/materials/tree_sway.tres")
## The photo cards' look over the crown atlas, edited in the inspector.
const CARD_MAT := preload("res://scenes/map3d/materials/tree_card.tres")
## The cards' two shaders: the hard cut, and the same smoothed through MSAA.
const CARD_SHADER := preload("res://scripts/map3d/tree_card.gdshader")
const SMOOTH_SHADER := preload("res://scripts/map3d/tree_card_smooth.gdshader")


## Whether the cards smooth their cut-out edges (alpha to coverage): only where the view
## wears MSAA, a high or ultra tier nearer than map3d_close_effects_m; with none the
## smoothing has no samples to spread over, so low and medium keep the hard cut.
static func smooth_edge(repo: DataRepository, quality: GraphicsTier, distance_m: float) -> bool:
	return Map3DCloseEffects.msaa(repo, quality, distance_m) > 1


func _material() -> ShaderMaterial:
	material = SWAY_MAT.duplicate() as ShaderMaterial
	return material


func _card_material() -> ShaderMaterial:
	material = CARD_MAT.duplicate() as ShaderMaterial
	return material
