class_name Map3DLayerDust
extends Node3D
## MARCH DUST (node World/Dust): a marching column raises dust — small puffs at every figure's
## feet that join into a cloud from behind its rear rank, widening, drifting down the one wind
## and thinning out. Puffs rise by the metres WALKED (Map3DLayerUnits.shown_positions), on the
## ground that gives them (Map3DDustGround), only while the clock runs.
##
## A column has one number, its `run`: the metres it has walked, or, while it stands, the time at
## the rate that ends a whole tail in `settle_days`. A puff's age is the run since it rose over
## its tail, so the cloud is one shape behind slow guns and fast horse and at every clock speed,
## a paused clock holds it and a halted column's settles. A puff is written ONCE, when it rises;
## march_dust.gdshader ages it from the run. Each column is a MultiMesh of its own with its true
## bounds (the engine sorts columns and skips those off screen), its puffs in the order they rose,
## read the other way when the camera stands before it, so the far ones are drawn first.
##
## A piece is one world size at every zoom (Map3DUnits.height_m), so every size here is a share
## of it. Presentation only: nothing is saved or read by the kernel. Never the session.

const MATERIAL := preload("res://scenes/map3d/materials/march_dust.tres")
## One puff in the MultiMesh's buffer: a 3x4 transform and the custom data.
const STRIDE := 16

## Raise dust at all.
@export var dust_on := true
## A row of puffs every this share of a piece's height walked.
@export var step_share := 0.16
## The days a halted column's dust takes to settle.
@export var settle_days := 0.5
## How much each arm raises (army_art.csv pieces); `foot_share` the rest.
@export var arm_share: Dictionary[String, float] = {"cavalry": 1.0, "royal": 1.0, "artillery": 1.0}
@export var foot_share := 0.8
## What the ground and the weather let rise.
@export var ground: Map3DDustGround

@export_group("Feet")
## How long a puff at the feet lasts (piece heights walked), its size, and how far it strays.
@export var feet_tail := 1.6
@export var feet_size := 0.22
@export var feet_spread := 0.1

@export_group("Cloud")
## The same for the cloud behind the rear rank, and how far behind it rises.
@export var tail_share := 4.0
@export var cloud_size := 0.7
@export var cloud_back := 0.2
## A puff of it to every this much of the column's width (at least one), `cloud_most` at most.
@export var cloud_across := 0.8
@export var cloud_most := 2

@export_group("")
## A puff's size varies by this share either way.
@export var size_jitter := 0.3

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var _units: Map3DLayerUnits
var _wind: Map3DLayerWind
var _sun: Map3DSun
var _mat: ShaderMaterial
var _quad: QuadMesh
var _cols: Dictionary[String, Column] = {}  ## by the unit's code
var _last_now := -1.0
var _writes := 0


## A unit's dust.
class Column:
	var node: MultiMeshInstance3D  ## null while it has none in the air
	var run := 0.0  ## metres walked, and as many more as its standing dust has aged by
	var last := Vector2.ZERO  ## where it was, xz
	var rose := 0.0  ## the run the last row rose at
	var walks := false  ## it walked this frame
	var raised := 0  ## rows so far
	var dirty := false  ## a row its buffer lacks
	var rows: Array[Row] = []  ## oldest first


## What rose at one step of a column.
class Row:
	var run := 0.0  ## the column's, when it rose
	var at := Vector3.ZERO
	var h := 0.0  ## the piece's height
	var cloud := PackedFloat32Array()  ## puffs, STRIDE floats each
	var feet := PackedFloat32Array()


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, weather: Map3DLayerWeather = null, p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	_units = get_node_or_null("../Units") as Map3DLayerUnits
	_wind = get_node_or_null("../Wind") as Map3DLayerWind
	_sun = get_node_or_null("../Sun") as Map3DSun
	if ground == null:
		ground = Map3DDustGround.new()
	ground.bind(ctx, weather)
	_mat = MATERIAL.duplicate() as ShaderMaterial
	_quad = QuadMesh.new()
	_quad.material = _mat
	clear()


## Clear air (a new game, a load, the figures put away).
func clear() -> void:
	for code: String in _cols:
		if _cols[code].node != null:
			_cols[code].node.queue_free()
	_cols.clear()


## The look the puffs wear, with what the code sets on it.
func material() -> ShaderMaterial: return _mat


## Test seams: the puffs in the air ("" every column's), a column's run, and the buffers written so far.
func puff_count(code := "") -> int:
	var n := 0
	for c: String in _cols:
		if code == "" or c == code:
			for row in _cols[c].rows:
				n += (row.cloud.size() + (row.feet.size() if _feet_hang(_cols[c], row) else 0)) / STRIDE
	return n
func run_of(code: String) -> float: return _cols[code].run if _cols.has(code) else 0.0
func rows_of(code: String) -> Array[Row]: return _cols[code].rows if _cols.has(code) else ([] as Array[Row])
func writes() -> int: return _writes


## Per FRAME, after the pieces have stepped.
func step() -> void:
	if ctx == null or _units == null or _mat == null:
		return
	var st := game.state()
	if not dust_on or not visible or st == null or not _units.shown:
		clear()
		return
	var now := float(st.absolute_day()) + game.day_share()
	if absf(now - _last_now) > 1.5:
		clear()  # another day than the one this dust rose on: a load
		_last_now = now
	var days := maxf(now - _last_now, 0.0)
	_last_now = maxf(now, _last_now)
	var ref_m := Map3DGeometry.distance_for_bar(ctx.repo, ctx.meta, ctx.repo.bal("map3d_zoom_start_scale"), cam.view_size.y)
	var h := Map3DUnits.height_m(ctx.repo, ctx.repo.bal("map3d_fov_deg"), cam.view_size.y, ref_m) * ctx.repo.bal("map3d_piece_size")
	if game.clock_speed() > 0:
		var shown := _units.shown_positions()
		for code: String in shown:
			_walk(code, shown[code], h)
		for code: String in _cols.keys():
			_settle(code, days, h)
	_light(h)


## A column's walk this frame: a row of puffs every step_share × `h` of it.
func _walk(code: String, xz: Vector2, h: float) -> void:
	if not _cols.has(code):
		_cols[code] = Column.new()
		_cols[code].last = xz
		return
	var col := _cols[code]
	var from := col.last
	var d := from.distance_to(xz)
	col.last = xz
	var piece := _units.built_piece(code)
	# a jump (a frame's walk is metres) bridges nothing; a battle has its own bursts
	col.walks = d >= 0.01 and d <= h * 2.0 and (piece == null or not piece.in_battle())
	if not col.walks:
		return
	var run := col.run
	var step_m := maxf(h * step_share, 1.0)
	var rose := maxf(col.rose, run - step_m)  # none owed for the time it stood
	var ahead := (xz - from) / d
	while rose + step_m <= run + d:
		rose += step_m
		_raise(code, col, piece, rose, xz - ahead * (run + d - rose), ahead, h)
	col.rose = rose
	col.run = run + d


## One row of puffs, risen when the column's run was `run` and its middle at `xz`.
func _raise(code: String, col: Column, piece: Map3DPiece, run: float, xz: Vector2, ahead: Vector2, h: float) -> void:
	var dust := ground.at(xz)
	dust.x *= arm_share.get(piece.build.footprint if piece != null else "", foot_share)
	if dust.x <= 0.0:
		return
	var n := col.raised
	col.raised = n + 1
	var feet := PackedFloat32Array()
	var across := ahead.orthogonal()
	var back := 0.0  # the rear rank and the two flanks, from the middle
	var wide := Vector2.ZERO
	var share := Map3DQuality.num(qual.q(), "march_dust_feet")
	var figs := Map3DUnitGround.figures(piece) if piece != null else []
	for i in figs.size():
		var fig: Node3D = figs[i]
		if not fig.is_inside_tree():
			continue
		var at := fig.global_position
		var off := Vector2(at.x, at.z) - col.last
		back = minf(back, off.dot(ahead))
		wide = Vector2(minf(wide.x, off.dot(across)), maxf(wide.y, off.dot(across)))
		var sd := seed_of(code, n * 64 + i)
		if fposmod(sd * 7.0, 1.0) >= share:
			continue
		var foot := xz + off + (across * (sd - 0.5) + ahead * (fposmod(sd * 13.0, 1.0) - 0.5)) * 2.0 * feet_spread * h
		_puff(feet, Vector3(foot.x, at.y, foot.y), feet_size * h, feet_tail * h, run, sd, dust, false)
	var cloud := PackedFloat32Array()
	var many := clampi(ceili((wide.y - wide.x) / maxf(cloud_across * h, 1.0)), 1, cloud_most)
	for i in many:
		var sd := seed_of(code, n * 64 + 60 + i)
		var side := lerpf(wide.x, wide.y, (float(i) + sd) / float(many)) if many > 1 or wide.y > wide.x else (sd - 0.5) * h
		var p := xz + ahead * (back - cloud_back * h) + across * side
		_puff(cloud, Vector3(p.x, ctx.height_at(p), p.y), cloud_size * h, tail_share * h, run, sd, dust, true)
	var row := Row.new()
	row.run = run
	row.at = Vector3(xz.x, ctx.height_at(xz), xz.y)
	row.h = h
	row.cloud = cloud
	row.feet = feet
	col.rows.append(row)
	col.dirty = true


## One puff onto a buffer: the transform holds its size, its tail (metres) and 2 for the cloud's
## (1 a foot's) on its three axes; the data the run it rose at, its seed, how much rises, how white.
func _puff(to: PackedFloat32Array, at: Vector3, size: float, tail: float, run: float, sd: float, dust: Vector2, cloud: bool) -> void:
	to.append_array([size * (1.0 + (sd - 0.5) * 2.0 * size_jitter), 0.0, 0.0, at.x, 0.0, tail, 0.0, at.y,
		0.0, 0.0, 2.0 if cloud else 1.0, at.z, run, sd, dust.x, dust.y])


## Whether a row's feet puffs still hang.
func _feet_hang(col: Column, row: Row) -> bool:
	return col.run - row.run < feet_tail * row.h


## A column's dust as it stands: the settled rows dropped, its buffer written anew if one rose.
func _settle(code: String, days: float, h: float) -> void:
	var col := _cols[code]
	if not _units.shown_positions().has(code):
		col.walks = false  # drawn no more: its dust settles where it hangs
	if not col.walks:
		col.run = col.run + days * tail_share * h / maxf(settle_days, 0.01)
	var rows := col.rows
	while not rows.is_empty() and col.run - rows[0].run >= tail_share * rows[0].h:
		rows.pop_front()
	var node := col.node
	if rows.is_empty():
		if node != null:
			node.queue_free()
			col.node = null
		if not _units.shown_positions().has(code):
			_cols.erase(code)
		return
	if col.dirty:
		node = _write(col, h)
		col.dirty = false
	node.set_instance_shader_parameter("run", col.run)


## The column's puffs into its MultiMesh, the far end of its trail first.
func _write(col: Column, h: float) -> MultiMeshInstance3D:
	var rows := col.rows
	var node := col.node
	if node == null:
		node = MultiMeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.use_custom_data = true
		node.multimesh.mesh = _quad
		add_child(node)  # no owner: never saved into the authored scene
		col.node = node
	var eye := cam.camera.global_position if cam.camera != null and cam.camera.is_inside_tree() else Vector3.ZERO
	var first := rows[0].at
	var last := rows[-1].at
	var oldest_first := eye.distance_squared_to(first) >= eye.distance_squared_to(last)
	var buffer := PackedFloat32Array()
	var box := AABB(last, Vector3.ZERO)
	for i in rows.size():
		var row := rows[i if oldest_first else rows.size() - 1 - i]
		box = box.expand(row.at)
		buffer.append_array(row.cloud)
		if _feet_hang(col, row):
			buffer.append_array(row.feet)
	@warning_ignore("integer_division")  # whole puffs
	var n := buffer.size() / STRIDE
	if node.multimesh.instance_count != n:
		node.multimesh.instance_count = n
	node.multimesh.buffer = buffer
	node.custom_aabb = box.grow(h * 4.0)  # the piece's reach, the drift and the swelling
	_writes += 1
	return node


## The wind the dust drifts on and the sun that lights it.
func _light(h: float) -> void:
	if _cols.is_empty():
		return
	_mat.set_shader_parameter("drift_m", (_wind.direction() if _wind != null else Vector2.RIGHT) * h)
	if _sun != null and _sun.is_inside_tree():
		_mat.set_shader_parameter("sun_to", _sun.global_basis.z)
		# beside the day's light: the puffs' own colours are as seen by day, so only dusk tints them
		var now := _sun.light_color.srgb_to_linear()
		var day := _sun.day_color.srgb_to_linear()
		_mat.set_shader_parameter("sun_color", Vector3(now.r / maxf(day.r, 0.01), now.g / maxf(day.g, 0.01), now.b / maxf(day.b, 0.01))
			* (_sun.light_energy / maxf(_sun.day_energy, 0.01)))


## A 0..1 seed from a column and its puff's count (the same dust every run).
static func seed_of(code: String, n: int) -> float:
	return float(hash([code, n]) & 0xffff) / 65536.0
