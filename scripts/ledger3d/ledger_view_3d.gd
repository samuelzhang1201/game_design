# scripts/ledger3d/ledger_view_3d.gd
class_name LedgerView3D
extends Control
## The LEDGER's galaxy: every
## object the crown knows of is a small bright star in its tab's cluster, the
## links shade from one cluster's colour to the other's, on a warm black
## night. It draws a snapshot (Ledger.galaxy) and signals what the player did;
## it reads no session and changes no state. It renders into a SubViewport at
## WINDOW resolution shown by a TextureRect, and only while active. How a
## star or a link is drawn comes from its type's row alone (`cluster`, `star`,
## `look`): no type is named here, so a type or link type added
## in data is drawn with no change here.

signal sphere_selected(id: String)
signal thread_selected(id: String)
signal drill_requested(id: String)
signal orders_requested(id: String, at: Vector2)

const CLICK_SLOP := 10.0
const EGO_AT_REST := "character:you"  # the player, whose ties are lit while no one is selected
const STAR_SEGMENTS := 24          # a star sphere's radial segments
const STAR_RINGS := 12             # and its rings
const TITLE_INK_BLEND := 0.45      # a cluster's title: its colour this far toward the label ink
const HAZE_MIN_RADIUS_M := 8.0     # a cluster's haze never smaller than this mean spread
const RING_GAP_RINGS := 2.0        # the selection ring stands this many ring widths off the star
const STAR_MAT := preload("res://scenes/ledger/materials/star.tres")
const STAR_FAINT_MAT := preload("res://scenes/ledger/materials/star_faint.tres")
const LINK_MAT := preload("res://scenes/ledger/materials/link.tres")
const HAZE_MAT := preload("res://scenes/ledger/materials/haze.tres")
const SPARK_MAT := preload("res://scenes/ledger/materials/spark.tres")

@onready var _viewport: SubViewport = %Viewport
@onready var _display: TextureRect = %Display
@onready var _env: WorldEnvironment = %Env
@onready var _camera: Camera3D = %Camera
@onready var _stars: MultiMeshInstance3D = %Stars
@onready var _faint_stars: MultiMeshInstance3D = %FaintStars   # the dimmed ones, blended toward the sky
@onready var _sparks: MultiMeshInstance3D = %Sparks   # the current round every star, whole then dimmed (LedgerStarMotion)
@onready var _links: MeshInstance3D = %Links
@onready var _haze_root: Node3D = %Haze
@onready var _hud: LedgerHud = %Hud
## What the view and its components share (LedgerViewState); the links' style
## and the HUD's names are components.
var st := LedgerViewState.new()
var link_style: LedgerLinkStyle
var names: LedgerNames

var _orbit := LedgerOrbit.new()
var _lay := LedgerGalaxyLayout.new()
var _frame_ids: Array = []            # what the camera frames while _framed
var _star_cols := PackedColorArray()  # what each star wears, in st.order (the MultiMesh's own copy is the renderer's)
var _index_of: Dictionary = {}       # id -> its place in st.order
var _whole_cols := PackedColorArray()  # the colours dealt to the whole MultiMesh, in _whole
var _faint_cols := PackedColorArray()  # and to the blended one, in _faint
var _whole: Array[String] = []        # the stars drawn whole (opaque), in st.order
var _faint: Array[String] = []        # the dimmed stars (alpha under 1), drawn blended, in st.order
var _spark_ids: Array[String] = []    # the stars the current is dealt to: _whole then _faint (none at strength 0)
var _custom: Dictionary = {}          # id -> its seed and its current's weight (LedgerStarMotion.custom_of)
var _buffers: Dictionary = {}         # MultiMesh node name -> the instance buffer last handed to it
var _star_mat: ShaderMaterial
var _faint_mat: ShaderMaterial
var _spark_mat: ShaderMaterial
var _link_mat: ShaderMaterial
var _sky_mat: ShaderMaterial
var _haze: Dictionary = {}
var _ids_of_cluster: Dictionary = {}  # cluster -> its stars' ids, in st.order (read once a snapshot)
var _looks: Dictionary = {}         # link type -> its look (ledger_link_types.csv), read once a snapshot
var _framed := false
var _button := 0
var _press_at := Vector2.ZERO
var _moved := false
var _drag_id := ""
var _fly_left := 0.0
var _fly_from: Array = []
var _fly_to: Array = []
var _last_pose := Transform3D()


func _ready() -> void:
	link_style = LedgerLinkStyle.new(self, %Links)
	names = LedgerNames.new(self, %Hud)
	_display.texture = _viewport.get_texture()
	resized.connect(_fit_viewport)
	mouse_exited.connect(_on_exit)
	_fit_viewport()
	set_process(false)


func bind(repo: DataRepository) -> void:
	st.repo = repo
	st.pal = repo.ledger_palette
	for c: Dictionary in repo.ledger_clusters:
		# a colour not in the palette (validate names it) draws in the planned grey
		st.cluster_col[String(c["cluster"])] = st.pal.get(String(c["colour"]), st.pal["sphere_planned"])
	_orbit.distance = repo.bal("ledger_camera_distance")
	_orbit.pitch = repo.bal("ledger_camera_pitch_deg")
	_orbit.min_distance = repo.bal("ledger_camera_min_m")
	_orbit.max_distance = repo.bal("ledger_camera_max_m")
	var env := _env.environment
	env.glow_intensity = repo.bal("ledger_glow_intensity")
	env.glow_hdr_threshold = repo.bal("ledger_glow_threshold")
	_sky_mat = env.sky.sky_material.duplicate() as ShaderMaterial
	env.sky.sky_material = _sky_mat
	_sky_mat.set_shader_parameter("bg_top", st.pal["sky_top"])
	_sky_mat.set_shader_parameter("bg_bottom", st.pal["sky_bottom"])
	_sky_mat.set_shader_parameter("neb_a", st.pal["nebula_a"])
	_sky_mat.set_shader_parameter("neb_b", st.pal["nebula_b"])
	_sky_mat.set_shader_parameter("star_col", st.pal["stars"])
	_star_mat = STAR_MAT.duplicate() as ShaderMaterial
	_faint_mat = STAR_FAINT_MAT.duplicate() as ShaderMaterial
	for m: ShaderMaterial in [_star_mat, _faint_mat]:
		m.set_shader_parameter("emit", repo.bal("ledger_star_emit"))
		m.set_shader_parameter("rim_gain", repo.bal("ledger_star_rim"))
		m.set_shader_parameter("metal", repo.bal("ledger_star_metallic"))
		m.set_shader_parameter("rough", repo.bal("ledger_star_roughness"))
		# the generated matcap (its texture is the .tres's)
		m.set_shader_parameter("matcap_mix", repo.bal("ledger_star_matcap_mix"))
		m.set_shader_parameter("matcap_gain", repo.bal("ledger_star_matcap_gain"))
		m.set_shader_parameter("matcap_white", repo.bal("ledger_star_matcap_white"))
		LedgerStarMotion.bind_wobble(m, repo)
	_stars.material_override = _star_mat
	_faint_stars.material_override = _faint_mat
	_spark_mat = SPARK_MAT.duplicate() as ShaderMaterial
	LedgerStarMotion.bind_spark(_spark_mat, repo)
	_sparks.material_override = _spark_mat
	_link_mat = LINK_MAT.duplicate() as ShaderMaterial
	_link_mat.set_shader_parameter("pulses", repo.bal("ledger_light_pulses"))
	_link_mat.set_shader_parameter("dashes_per_m", repo.bal("ledger_dashes_per_m"))
	_link_mat.set_shader_parameter("edge_soft", repo.bal("ledger_link_edge_soft"))
	_link_mat.set_shader_parameter("light_gain", repo.bal("ledger_light_gain"))
	# the generated strand (its texture is the .tres's)
	for key: String in ["mix", "widen", "px", "power", "gain", "white"]:
		_link_mat.set_shader_parameter("strand_" + key, repo.bal("ledger_link_strand_" + key))
	_link_mat.set_shader_parameter("glow_virtuous", st.pal["loop_virtuous"])
	_link_mat.set_shader_parameter("glow_vicious", st.pal["loop_vicious"])
	LedgerStarMotion.bind_wobble(_link_mat, repo)   # a link's ends move with its stars
	_links.material_override = _link_mat
	_hud.style(UiPalette.role_font("body"), repo.bal("ledger_label_px"), st.pal["label_ink"], st.pal["label_halo"],
		int(repo.bal("ledger_label_halo_px")))
	_hud.style_gauges(repo.bal("ledger_gauge_radius_px"), repo.bal("ledger_gauge_width_px"),
		repo.bal("ledger_gauge_gap_px"), repo.bal("ledger_gauge_caption_px"), st.pal["gauge_fill"], st.pal["gauge_track"])
	st.title_font = UiPalette.role_font("header")
	_hud.style_title(st.title_font, repo.bal("ledger_title_px"))
	_hud.style_ring(st.pal["focus_ring"], repo.bal("ledger_ring_px"))
	_hud.style_halo(repo.bal("ledger_label_halo_soft_px"), repo.bal("ledger_label_halo_soft_alpha"))
	_apply_camera()


func window_scale() -> float:
	return maxf(get_viewport().get_final_transform().get_scale().x, 1.0)


func _fit_viewport() -> void:
	var s := window_scale()
	_viewport.size = Vector2i(maxi(1, int(size.x * s)), maxi(1, int(size.y * s)))
	if st.repo != null and not st.snap.is_empty() and not is_equal_approx(window_scale(), link_style.styled_ws):
		link_style.rebuild()  # widths and shifts are in window px
	if _framed and st.repo != null and not st.snap.is_empty():
		_frame_on(_frame_ids, true)
	if st.repo != null:
		update_link_uniforms()
		if not st.snap.is_empty():
			_place_stars()       # the camera stands still, but a star and its name are
			names.update_hud()   # at another place on a chart of another size


func set_active(on: bool) -> void:
	visible = on
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	set_process(on)
	if on:
		_fit_viewport()
	else:
		_viewport.size = Vector2i(2, 2)  # its render targets freed while shut


## Draw a snapshot. Stars already placed keep their places (the layout is
## warm: the same stars settle no further, other stars only briefly); a
## star under a drag or the selection that is no longer drawn
## lets go. `keep_camera` holds the camera where it stands — no framing, and a
## framing in hand stops following the chart — else the camera frames the
## chosen cluster. `select_id`, when given, is selected as the chart is drawn
## (one restyle, not a second by select()).
func show_snapshot(snap: Dictionary, keep_camera: bool, select_id: String = "") -> void:
	st.snap = snap
	st.nodes.clear()
	_looks.clear()
	for r: Dictionary in st.repo.ledger_links:
		_looks[String(r["link_id"])] = String(r.get("look", "flow"))
	st.hub_type.clear()
	for r: Dictionary in st.repo.ledger_types:
		st.hub_type[String(r["type_id"])] = String(r.get("hub", "1")) != "0"
	var degree := {}
	for n: Dictionary in snap["nodes"]:
		st.nodes[String(n["id"])] = n
	for l: Dictionary in snap["links"]:
		for e: String in [String(l["from"]), String(l["to"])]:
			degree[e] = int(degree.get(e, 0)) + 1
	st.order.clear()
	for id: String in st.nodes:
		st.order.append(id)
	st.order.sort()
	_index_of.clear()
	_ids_of_cluster.clear()
	for i in st.order.size():
		_index_of[st.order[i]] = i
		var c := cluster_of(st.order[i])
		if not _ids_of_cluster.has(c):
			_ids_of_cluster[c] = []
		(_ids_of_cluster[c] as Array).append(st.order[i])
	st.size.clear()
	for id: String in st.order:
		st.size[id] = drawn_radius(st.nodes[id], int(degree.get(id, 0)))
	_lay.setup(st.repo, snap)
	for id: String in st.drawn.keys():
		if not st.nodes.has(id):
			st.drawn.erase(id)
	if select_id != "":
		st.selected = select_id
	if not st.nodes.has(st.selected):
		st.selected = ""
	if not st.nodes.has(st.hovered):
		st.hovered = ""
	if _drag_id != "" and not st.nodes.has(_drag_id):
		_end_gesture()
	_sync_drawn()
	_build_stars()
	_build_haze()
	_restyle()
	if keep_camera:
		_framed = false
	else:
		_frame_on(_cluster_ids(), true)
	names.update_hud()


## A star's DRAWN radius (metres): its layout radius, a planned (ghost)
## star's held to an ordinary small star's (ledger_star_planned_max), all at
## ledger_star_draw_scale — small stars whose glow carries the size. The layout
## keeps the full radius for its forces.
func drawn_radius(node: Dictionary, degree: int) -> float:
	var r := LedgerGalaxyLayout.size_of(st.repo, node, degree)
	if String(node.get("status", "live")) == "planned":
		r = minf(r, st.repo.bal("ledger_star_planned_max"))
	return r * st.repo.bal("ledger_star_draw_scale")


func select(id: String) -> void:
	st.selected = id if st.nodes.has(id) else ""
	_restyle()
	names.update_hud()


func front_view() -> void:
	_frame_on(_cluster_ids(), false)


## Choose a cluster ("all" for the whole galaxy): the camera flies to frame it
## and the other clusters dim; nothing is hidden.
func focus_cluster(cluster_id: String) -> void:
	st.cluster = cluster_id
	_restyle()
	_frame_on(_cluster_ids(), false)
	names.update_hud()


## Frame a star and its lineage at full strength (LedgerLineage: its links,
## its flow chain, its own ties — not the dimmer ties of its ties), by LIVE
## links only: a planned (ghost) link's far end does not pull the camera.
func frame_web(id: String) -> void:
	if not st.nodes.has(id):
		return
	var ids: Array = [id]
	var star_set: Dictionary = lineage(id, false)["stars"]
	for s: String in star_set:
		if s != id and int(star_set[s]) == LedgerLineage.FULL:
			ids.append(s)
	_frame_on(ids, false)


## The lineage a selection of `id` lights (LedgerLineage.of over this
## snapshot, ledger_lineage_tie_hops); `with_planned` false leaves out a
## planned link's far end.
func lineage(id: String, with_planned: bool = true) -> Dictionary:
	return LedgerLineage.of(st.snap, id, look, int(st.repo.bal("ledger_lineage_tie_hops")), with_planned)


## Frame an opened province and the stars it unfolded (its manors, towns
## and buildings: every star whose home is it), as frame_web frames a web.
func frame_opened(province_id: String) -> void:
	if not st.nodes.has(province_id):
		return
	var ids: Array = [province_id]
	for id: String in st.order:
		if String((st.nodes[id] as Dictionary).get("home_id", "")) == province_id:
			ids.append(id)
	_frame_on(ids, false)


func cluster() -> String:
	return st.cluster


## The selected star's id, or "".
func selected() -> String:
	return st.selected


## Where the stars stand and how much settling is left (tests, tools).
func layout() -> LedgerGalaxyLayout:
	return _lay


func orbit() -> LedgerOrbit:
	return _orbit


func camera() -> Camera3D:
	return _camera


func link_material() -> ShaderMaterial:
	return _link_mat


func star_materials() -> Array[ShaderMaterial]:
	return [_star_mat, _faint_mat]


func spark_material() -> ShaderMaterial:
	return _spark_mat


## The current round the stars: one instance per drawn star, the whole ones
## then the dimmed ones, laid as they are (tests, tools).
func sparks() -> MultiMeshInstance3D:
	return _sparks


## The stars the current is dealt to, in its instances' order.
func spark_ids() -> Array[String]:
	return _spark_ids


## The stars drawn whole, then the dimmed ones, in their MultiMeshes' order.
func dealt() -> Array:
	return [_whole, _faint]


## A star's custom data: its seed (x, y) and its current's weight (z).
func star_custom(id: String) -> Color:
	return _custom.get(id, Color(0, 0, 0, 0))


## The instance buffer last handed to a star MultiMesh ("Stars",
## "FaintStars" or "Sparks"), in LedgerStarMotion.pack's layout: what the
## renderer was given (a headless run's dummy renderer keeps none of it).
func instance_buffer(node_name: String) -> PackedFloat32Array:
	return _buffers.get(node_name, PackedFloat32Array())


func stars() -> Array[String]:
	return st.order


func drawn(id: String) -> Vector3:
	return st.drawn.get(id, Vector3.ZERO)


func segments() -> Array:
	return st.segs


func star_colour(id: String) -> Color:
	var i := int(_index_of.get(id, -1))
	return _star_cols[i] if i >= 0 and i < _star_cols.size() else Color(0, 0, 0, 0)


## Settles the chart at once and ends any ease (tests and shots).
func settle_now() -> void:
	while not _lay.settled():
		_lay.step(10)
	_sync_drawn()
	_place_stars()
	link_style.relay()
	_place_haze()
	if _framed:
		_frame_on(_frame_ids, true)
	elif not _fly_to.is_empty():
		_ease_camera(1.0)
	_fly_left = 0.0
	_apply_camera()
	update_link_uniforms()
	names.update_hud()


func screen_pos_of(id: String) -> Variant:
	if not st.drawn.has(id) or _camera.is_position_behind(st.drawn[id]):
		return null
	return _camera.unproject_position(st.drawn[id]) / window_scale()


# --- stars, links, haze ------------------------------------------------------

func _sync_drawn() -> void:
	for id: String in st.order:
		st.drawn[id] = _lay.pos[id]


func _build_stars() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = STAR_SEGMENTS
	sphere.rings = STAR_RINGS
	# the current round each star: a quad the shader turns to the camera
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	for mi: MultiMeshInstance3D in [_stars, _faint_stars, _sparks]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true   # the star's seed (and its current's weight)
		mm.mesh = (quad as Mesh) if mi == _sparks else (sphere as Mesh)
		mi.multimesh = mm


## Deals the stars between the whole (opaque) and the dimmed (blended)
## MultiMesh by what each wears now, then places them.
func _fill_stars() -> void:
	_whole.clear()
	_faint.clear()
	var whole_cols := PackedColorArray()
	var faint_cols := PackedColorArray()
	for i in st.order.size():
		if _star_cols[i].a >= 1.0:
			_whole.append(st.order[i])
			whole_cols.append(_star_cols[i])
		else:
			_faint.append(st.order[i])
			faint_cols.append(_star_cols[i])
	_whole_cols = whole_cols
	_faint_cols = faint_cols
	_custom.clear()
	for i in st.order.size():
		_custom[st.order[i]] = LedgerStarMotion.custom_of(st.repo, st.order[i], _star_cols[i].a, st.order[i] == st.selected)
	_spark_ids = []
	if LedgerStarMotion.sparks_on(st.repo):
		_spark_ids.append_array(_whole)
		_spark_ids.append_array(_faint)
	for pair: Array in [[_stars, _whole], [_faint_stars, _faint], [_sparks, _spark_ids]]:
		var mm: MultiMesh = (pair[0] as MultiMeshInstance3D).multimesh
		var n: int = (pair[1] as Array).size()
		if mm != null and mm.instance_count != n:
			mm.instance_count = n
	_place_stars()


## Lays every star where it is drawn now, and its current with it: ONE
## buffer per MultiMesh (transform, colour, seed and weight per instance,
## LedgerStarMotion.pack), the current's built from the very transforms its
## stars are given.
func _place_stars() -> void:
	var laid := {}   # id -> its transform now
	var cap := st.repo.bal("ledger_star_max_px") * window_scale()
	for ids: Array[String] in [_whole, _faint]:
		for id: String in ids:
			var r := minf(float(st.size[id]), cap * m_per_px_at(st.drawn[id]))
			laid[id] = Transform3D(Basis().scaled(Vector3(r, r, r)), st.drawn[id])
	# a dimmed star the camera has come right up to (another cluster's, seen
	# from inside the chosen one) fades out rather than fill the view as a
	# blurred disc: its body's alpha and its current's weight
	var faint_cols := _faint_cols
	var custom := _custom
	var near := {}
	for k in _faint.size():
		var f := near_fade(_faint[k])
		if f < 1.0:
			near[k] = f
	if not near.is_empty():
		faint_cols = _faint_cols.duplicate()
		custom = _custom.duplicate()
		for k: int in near:
			var id := _faint[k]
			var c: Color = faint_cols[k]
			c.a *= float(near[k])
			faint_cols[k] = c
			var u: Color = custom[id]
			u.b *= float(near[k])
			custom[id] = u
	_buffers.clear()
	var whole := LedgerStarMotion.pack(_whole, laid, _whole_cols, custom)
	var faint := LedgerStarMotion.pack(_faint, laid, faint_cols, custom)
	# the current's stars are the whole ones, then the dimmed: their buffers end to end
	var sparks_buf := PackedFloat32Array() if _spark_ids.is_empty() else whole + faint
	for group: Array in [[_stars, _whole, whole], [_faint_stars, _faint, faint], [_sparks, _spark_ids, sparks_buf]]:
		var mi: MultiMeshInstance3D = group[0]
		var ids: Array[String] = group[1]
		if mi.multimesh == null or mi.multimesh.instance_count != ids.size():
			continue
		var buf: PackedFloat32Array = group[2]
		_buffers[String(mi.name)] = buf
		if not ids.is_empty():
			mi.multimesh.buffer = buf


## How much of a star stands as the camera nears it: 1, down to 0 between
## ledger_near_fade_start and _end of the camera's distance to its target
## (a share, so it holds at every zoom).
func near_fade(id: String) -> float:
	if not st.drawn.has(id):
		return 1.0
	var ref := maxf(_orbit.distance, 1e-3)
	var d := (st.drawn[id] as Vector3).distance_to(_camera.transform.origin)
	return smoothstep(ref * st.repo.bal("ledger_near_fade_end"), ref * st.repo.bal("ledger_near_fade_start"), d)


## A star's radius as drawn NOW (metres): its drawn radius, held to
## ledger_star_max_px of screen (close in, a pool
## grew into a 70 px shaded ball).
func _draw_r(id: String) -> float:
	var cap := st.repo.bal("ledger_star_max_px") * window_scale() * m_per_px_at(st.drawn[id])
	return minf(float(st.size[id]), cap)


func cluster_of(id: String) -> String:
	return String((st.nodes.get(id, {}) as Dictionary).get("cluster", ""))


func look(l: Dictionary) -> String:
	return String(_looks.get(String(l["type"]), "flow"))


## Colours and fades from the selection and the chosen cluster, then the links.
func _restyle() -> void:
	st.near.clear()
	st.lineage_links.clear()
	if st.selected != "":
		var lin := lineage(st.selected)
		st.near = lin["stars"]
		st.lineage_links = lin["links"]
	_star_cols.resize(st.order.size())
	for i in st.order.size():
		_star_cols[i] = _star_colour(st.order[i])
	_fill_stars()
	link_style.rebuild()
	_place_haze()


func _star_colour(id: String) -> Color:
	var n: Dictionary = st.nodes[id]
	var c: Color = st.cluster_col.get(cluster_of(id), st.pal["sphere_planned"])
	var f := 1.0
	# a planned (ghost) star: its own cluster's colour, desaturated and
	# faint — not yet built, never a neutral grey clay ball
	if String(n.get("status", "live")) == "planned":
		c = Color.from_hsv(c.h, c.s * st.repo.bal("ledger_star_planned_sat"), c.v)
		f = st.repo.bal("ledger_star_planned_fade")
	if st.selected != "" and st.near.has(id):
		# the selected lineage reads WHOLE, whatever the tab: at its own
		# level, never under the tab's dimming
		if int(st.near[id]) == LedgerLineage.FAR:
			f = minf(f, st.repo.bal("ledger_lineage_far_fade"))
		return Color(c, f)
	if st.selected != "":
		f = minf(f, st.repo.bal("ledger_focus_fade"))
	if st.cluster != "all" and cluster_of(id) != st.cluster:
		f = minf(f, st.repo.bal("ledger_galaxy_other_fade"))
	return Color(c, f)


func update_link_uniforms() -> void:
	if _link_mat == null:
		return
	var h := float(maxi(_viewport.size.y, 1))
	for m: ShaderMaterial in [_link_mat, _spark_mat]:
		m.set_shader_parameter("px_per_dist", 2.0 * tan(deg_to_rad(_camera.fov) * 0.5) / h)
	_link_mat.set_shader_parameter("star_cap_px", st.repo.bal("ledger_star_max_px") * window_scale())
	_spark_mat.set_shader_parameter("ring_out_px", LedgerStarMotion.ring_out_px(st.repo, RING_GAP_RINGS, window_scale()))
	_spark_mat.set_shader_parameter("ring_band_px", LedgerStarMotion.ring_band_px(st.repo, window_scale()))


func _build_haze() -> void:
	for c in _haze_root.get_children():
		c.queue_free()
	_haze.clear()
	for row: Dictionary in st.repo.ledger_clusters:
		var mi := MeshInstance3D.new()
		mi.mesh = QuadMesh.new()
		var m := HAZE_MAT.duplicate() as ShaderMaterial
		m.set_shader_parameter("tint", st.pal.get(String(row["colour"]), st.pal["sphere_planned"]))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_haze_root.add_child(mi)
		_haze[String(row["cluster"])] = mi
	_place_haze()


func _place_haze() -> void:
	for c: String in _haze:
		var mi: MeshInstance3D = _haze[c]
		var ids: Array = _ids_of_cluster.get(c, [])
		var sum := Vector3.ZERO
		var n := ids.size()
		for id: String in ids:
			sum += st.drawn[id]
		mi.visible = n > 0
		if n == 0:
			continue
		var mid := sum / float(n)
		var rad := 0.0
		for id: String in ids:
			rad += (st.drawn[id] as Vector3).distance_to(mid)
		rad = maxf(rad / float(n), HAZE_MIN_RADIUS_M)
		(mi.mesh as QuadMesh).size = Vector2.ONE * rad * st.repo.bal("ledger_haze_scale")
		mi.position = mid
		var dim := st.repo.bal("ledger_galaxy_other_fade") if st.cluster != "all" and c != st.cluster else 1.0
		(mi.material_override as ShaderMaterial).set_shader_parameter("strength", st.repo.bal("ledger_haze_strength") * dim)


# --- camera ------------------------------------------------------------------

func _cluster_ids() -> Array:
	if st.cluster == "all":
		return st.order.duplicate()
	return st.order.filter(func(id: String) -> bool: return cluster_of(id) == st.cluster)


## Frames `ids` (the camera flies there unless `instant`) and holds them
## framed: while the chart settles or eases, each moved frame frames them
## again, until the player moves the camera.
func _frame_on(ids: Array, instant: bool) -> void:
	_frame_ids = ids
	var to := _frame_target(ids)
	if to.is_empty():
		return
	_fly_from = [_orbit.target, _orbit.distance, _orbit.yaw, _orbit.pitch]
	_fly_to = to
	_framed = true
	_fly_left = 0.0 if instant else st.repo.bal("ledger_galaxy_fly_s")
	if _fly_left <= 0.0:
		_ease_camera(1.0)


## [target, distance, yaw, pitch] that frame `ids` as they stand now, or [].
func _frame_target(ids: Array) -> Array:
	var points: Array[Vector3] = []
	for id: String in ids:
		if not st.drawn.has(id):
			continue
		var r := float(st.size.get(id, 1.0))
		points.append((st.drawn[id] as Vector3) - Vector3(r, r, r))
		points.append((st.drawn[id] as Vector3) + Vector3(r, r, r))
	if points.is_empty():
		return []
	var sz := size if size.x >= 2.0 and size.y >= 2.0 else Vector2(1280, 720)
	var side := st.repo.bal("ledger_frame_side_px") / sz.x
	var top := (st.repo.bal("ledger_frame_top_px") + _title_reach_px()) / sz.y
	var bottom := st.repo.bal("ledger_frame_bottom_px") / sz.y
	var safe := Rect2(side, top, maxf(1.0 - 2.0 * side, 0.1), maxf(1.0 - top - bottom, 0.1))
	var pitch := st.repo.bal("ledger_camera_pitch_deg")
	var f := LedgerOrbit.frame(points, 0.0, pitch, _camera.fov, sz.x / sz.y, safe)
	if f.is_empty():
		return []
	return [f["target"], clampf(float(f["distance"]), _orbit.min_distance, _orbit.max_distance), 0.0, pitch]


## Design px from the highest star's disc to the top of its cluster's title
## (a name line, then the title over it — see names.update_hud), which the framing
## keeps clear under the screen's top chrome.
func _title_reach_px() -> float:
	return st.repo.bal("ledger_label_lift_px") + st.repo.bal("ledger_label_px") + st.repo.bal("ledger_title_px") * 0.95


func _ease_camera(t: float) -> void:
	var k := smoothstep(0.0, 1.0, t)
	_orbit.target = (_fly_from[0] as Vector3).lerp(_fly_to[0], k)
	_orbit.distance = lerpf(float(_fly_from[1]), float(_fly_to[1]), k)
	_orbit.yaw = lerpf(float(_fly_from[2]), float(_fly_to[2]), k)
	_orbit.pitch = lerpf(float(_fly_from[3]), float(_fly_to[3]), k)
	_apply_camera()


func _apply_camera() -> void:
	_camera.transform = _orbit.pose()


func _process(delta: float) -> void:
	if st.repo == null or st.snap.is_empty():
		return
	var moved := not _lay.settled()
	if moved:
		_lay.step_within(st.repo.bal("ledger_galaxy_ms_per_frame"))
		_settle_frame()
	if _fly_left > 0.0:
		_fly_left = maxf(_fly_left - delta, 0.0)
		_ease_camera(1.0 - _fly_left / maxf(st.repo.bal("ledger_galaxy_fly_s"), 0.001))
	if moved or not _camera.transform.is_equal_approx(_last_pose):
		if not moved:
			_place_stars()  # the screen cap moves with the camera
		_last_pose = _camera.transform
		update_link_uniforms()
		names.update_hud()


## One frame of a moving chart (settling): the
## stars, the links' ends and the haze follow, and a framed camera frames
## what it framed again — mid-flight, the flight's end is re-aimed instead.
func _settle_frame() -> void:
	_sync_drawn()
	_place_stars()
	link_style.relay()
	_place_haze()
	if not _framed:
		return
	var to := _frame_target(_frame_ids)
	if to.is_empty():
		return
	if _fly_left > 0.0:
		_fly_to = to
	else:
		_fly_from = to
		_fly_to = to
		_ease_camera(1.0)


# --- picking and input -------------------------------------------------------

## Metres per SubViewport px at a point.
func m_per_px_at(p: Vector3) -> float:
	var h := float(maxi(_viewport.size.y, 1))
	return p.distance_to(_camera.global_position) * 2.0 * tan(deg_to_rad(_camera.fov) * 0.5) / h


func screen_radius(id: String) -> float:
	return _draw_r(id) / m_per_px_at(st.drawn[id]) / window_scale()


## A place on the screen (design px) inside the view.
func _in_view(at: Variant) -> bool:
	return at != null and Rect2(Vector2.ZERO, size).has_point(at as Vector2)


func _ray(pos: Vector2) -> Array:
	var px := LedgerPick.screen_to_viewport(pos, window_scale())
	return [_camera.project_ray_origin(px), _camera.project_ray_normal(px)]


## A segment's two ends in the world, its strand's screen shift applied (what
## link.gdshader draws, so what a click meets).
func seg_ends(seg: Dictionary) -> Array:
	var a: Vector3 = seg["a"]
	var b: Vector3 = seg["b"]
	var shift := float(seg["shift_px"])
	if shift == 0.0:
		return [a, b]
	var mid := (a + b) * 0.5
	# link.gdshader's rule: toward the eye
	var to_cam := _camera.global_position - mid
	var across := (b - a).cross(to_cam)
	if across.length_squared() < 1e-8:
		return [a, b]
	var off := across.normalized() * shift * m_per_px_at(mid)
	return [a + off, b + off]


## A star under the pointer (the nearest along the ray), else the link
## NEAREST the pointer on the screen among those within reach: the ribbons
## are drawn without depth, so which one is "in front" means nothing to the
## eye, and two links of a dense galaxy can cross or run side by side.
func _pick(pos: Vector2) -> Dictionary:
	var ray := _ray(pos)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	var spheres: Array = []
	# A real surface wins before any expanded click area. Small stars still
	# receive ledger_star_pick_min_px assistance when the ray hits no surface.
	var least_px := st.repo.bal("ledger_star_pick_min_px") * window_scale()
	for id: String in st.order:
		spheres.append({"id": id, "pos": st.drawn[id], "draw_radius": _draw_r(id),
			"radius": maxf(_draw_r(id), least_px * m_per_px_at(st.drawn[id]))})
	var hit := LedgerPick.pick(o, d, spheres)
	if not hit.is_empty():
		return hit
	var best := INF
	var least := st.repo.bal("ledger_pick_min_px") * window_scale()
	for seg: Dictionary in st.segs:
		var ends := seg_ends(seg)
		var q := LedgerPick.ray_segment(o, d, ends[0], ends[1])
		# how far off the link the pointer is, in SubViewport px at the link
		var px := q.x / maxf(m_per_px_at(o + d * q.y), 1e-9)
		if px > maxf(float(seg["width_px"]) * 0.5, least):
			continue
		if px < best:
			best = px
			hit = {"kind": "thread", "id": String(seg["id"])}
	return hit


func _gui_input(event: InputEvent) -> void:
	if st.repo == null:
		return
	if event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		if _button != 0:
			_on_drag(event as InputEventMouseMotion)
		else:
			_on_hover((event as InputEventMouseMotion).position)
	elif event is InputEventMagnifyGesture:
		_framed = false
		_orbit.zoom(1.0 / maxf((event as InputEventMagnifyGesture).factor, 0.01))
		_apply_camera()
		accept_event()
	elif event is InputEventPanGesture:
		_framed = false
		_orbit.pan(-(event as InputEventPanGesture).delta * st.repo.bal("ledger_pan_gesture_px"), _pan_m_per_px())
		_apply_camera()
		accept_event()


func _pan_m_per_px() -> float:
	return _orbit.metres_per_px(_camera.fov, size.y)


## The hovered star's id, or "".
func hovered() -> String:
	return st.hovered


## The pointer left the view: nothing is hovered — its tooltip, its gauges
## and its name go with it.
func _on_exit() -> void:
	if st.hovered == "":
		return
	st.hovered = ""
	tooltip_text = ""
	if st.repo != null:
		names.update_hud()


## Hover names a star (it draws nothing: only a clicked object is ringed).
func _on_hover(pos: Vector2) -> void:
	var hit := _pick(pos)
	var id := String(hit["id"]) if String(hit.get("kind", "")) == "sphere" else ""
	if id == st.hovered:
		return
	st.hovered = id
	tooltip_text = String(st.nodes[id]["label"]) if id != "" else ""
	names.update_hud()


func _on_button(mb: InputEventMouseButton) -> void:
	if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var f := st.repo.bal("ledger_zoom_factor")
		_framed = false
		_orbit.zoom(1.0 / f if mb.button_index == MOUSE_BUTTON_WHEEL_UP else f)
		_apply_camera()
		accept_event()
		return
	if mb.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	accept_event()
	if mb.pressed:
		_button = mb.button_index
		_press_at = mb.position
		_moved = false
		_drag_id = ""
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var pressed_on := _pick(mb.position)
			if String(pressed_on.get("kind", "")) == "sphere":
				_drag_id = String(pressed_on["id"])
				if mb.double_click:
					_button = 0
					drill_requested.emit(_drag_id)
		return
	if _button != mb.button_index:
		return
	var was := _button
	_button = 0
	if _moved:
		return
	var hit := _pick(mb.position)
	if was == MOUSE_BUTTON_RIGHT:
		if not hit.is_empty():
			orders_requested.emit(String(hit["id"]), mb.position)
		return
	match String(hit.get("kind", "")):
		"sphere":
			select(String(hit["id"]))
			sphere_selected.emit(String(hit["id"]))
		"thread":
			thread_selected.emit(String(hit["id"]))
		_:
			select("")
			sphere_selected.emit("")


func _end_gesture() -> void:
	_button = 0
	_drag_id = ""
	_moved = false


func _on_drag(mm: InputEventMouseMotion) -> void:
	if not _moved and mm.position.distance_to(_press_at) < CLICK_SLOP:
		return
	_moved = true
	# any drag drops the framing: a pan or turn moves the camera, and a star
	# held under the pointer must not have the camera re-frame beneath it
	_framed = false
	if _button == MOUSE_BUTTON_RIGHT:
		_orbit.turn(mm.relative.x, mm.relative.y, st.repo.bal("ledger_turn_deg_per_px"))
	elif _drag_id != "":
		_drag_to(_drag_id, mm.position)
	else:
		_orbit.pan(mm.relative, _pan_m_per_px())
	_apply_camera()
	accept_event()


## A dragged star slides in the plane through it facing the camera and is PINNED there for this viewing; the rest
## settle round it.
func _drag_to(id: String, pos: Vector2) -> void:
	if not st.drawn.has(id):
		_end_gesture()
		return
	var ray := _ray(pos)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	var n := -_camera.global_transform.basis.z
	var denom := d.dot(n)
	if absf(denom) < 1e-5:
		return
	var t := ((st.drawn[id] as Vector3) - o).dot(n) / denom
	if t <= 0.0:
		return
	var at := o + d * t
	_lay.pin(id, at)
	st.drawn[id] = _lay.pos[id]
	_place_stars()
	link_style.relay()
	names.update_hud()
