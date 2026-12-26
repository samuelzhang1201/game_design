@tool
class_name Map3DCityFlags
extends Node3D
## Physical roof standards share the settlements' admission and visibility.
@export var flag_scene: PackedScene
@export var realm_flags: ArtTable
@export var flag_scale := 6.0
var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
var _houses: Node3D
var _flags: Dictionary = {}
var _shown: Array = []
var _rows: Dictionary = {}
var _tops: Dictionary = {}
var _ownership := 0
var __dressed: Dictionary[String, bool] = {}  ## the settlements whose flag wears its realm's cloth
var __parts: Dictionary[String, Array] = {}  ## each flag's meshes, which cast its shadow
var _casters := Map3DShadowCasters.new()

func bind(context: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, houses: Node3D) -> void:
	ctx = context
	cam = p_cam
	game = p_game
	_houses = houses

func clear() -> void:
	for flag: Node in _flags.values(): flag.queue_free()
	_flags.clear()
	__dressed.clear()
	__parts.clear()
	_casters.clear()
	_shown.clear()
	_rows.clear()

func sync(codes: Array, rows: Dictionary) -> void:
	if ctx == null or flag_scene == null: return
	var owners := __owners()
	if owners != _ownership:
		_ownership = owners
		__dressed.clear()  # a town may fly another realm's
	var gone := _shown.filter(func(code: String) -> bool: return not codes.has(code))
	for code: String in gone:
		if _flags.has(code): (_flags[code] as Node3D).hide()
	var stay := _shown if gone.is_empty() and not __dressed.is_empty() else []
	if stay.is_empty(): _casters.clear()
	var come := codes.filter(func(code: String) -> bool: return not stay.has(code))
	_shown = codes.duplicate()
	_rows = rows
	for code: String in come: show_burg(code, rows)

func __owners() -> int:
	var state := game.state()
	return state.province_owner.hash() if state != null else 0

## Settlement `code`'s flag stood, hidden until it is shown.
func make_ready(code: String, rows: Dictionary) -> void:
	if ctx == null or flag_scene == null or _flags.has(code): return
	if __dress(code, rows): (_flags[code] as Node3D).hide()

## Show settlement `code`'s flag beside those shown, stood on the roof of its landmark if it is not yet.
func show_burg(code: String, rows: Dictionary) -> void:
	if ctx == null or flag_scene == null: return
	if not _shown.has(code): _shown.append(code)
	if not __dress(code, rows): return
	var flag: Map3DNationalFlag = _flags[code]
	flag.visible = true  # the parent gates distance; a far ownership refresh must not hide children
	for part: GeometryInstance3D in __parts[code]:
		_casters.add(part, AABB(flag.position, Vector3.ZERO), flag.cloth_m() * flag_scale)

## Settlement `code`'s flag stands and wears its realm's cloth; false when it has none.
func __dress(code: String, rows: Dictionary) -> bool:
	if __dressed.has(code): return true
	var texture := Map3DNationalFlag.texture_for(ctx.repo, realm_flags,
		Map3DNationalFlag.city_realm(ctx.repo, game.state(), code))
	if texture != null and not _flags.has(code): __raise(code, rows)
	if not _flags.has(code): return false
	if texture == null:
		(_flags[code] as Node3D).hide()
		return false
	(_flags[code] as Map3DNationalFlag).set_texture(texture)
	__dressed[code] = true
	return true

## The roof tops of every building a flag may stand on, for the map's load: a mesh is read back from the
## graphics card for its own, 4 to 12 ms, which a frame that finds a new place does not have.
func measure(rows: Dictionary) -> void:
	for code: String in rows:
		if not (rows[code] as Array).is_empty():
			__top_of(__bearer(rows[code]).type)

## The building of a settlement's `rows` that bears its flag: its landmark, else its first house.
func __bearer(rows: Array) -> Map3DHouse:
	for h: Map3DHouse in rows:
		if ctx.repo.house_kind(h.type).role == "landmark":
			return h
	return rows[0]

## The highest point of building `type`'s mesh; null without a model.
func __top_of(type: String) -> Variant:
	if not _tops.has(type):
		var model := Map3DAssetCache.house_model(GameArt.path(GameArt.HOUSE_MODELS, type))
		_tops[type] = roof_top(model.mesh) if model != null else null
	return _tops[type]

## Stand settlement `code`'s flag; none on a building without a model.
func __raise(code: String, rows: Dictionary) -> void:
	var h := __bearer(rows[code])
	var top: Variant = __top_of(h.type)
	if top == null:
		return
	var flag := flag_scene.instantiate() as Map3DNationalFlag
	flag.name = "Flag_" + code
	add_child(flag)
	_flags[code] = flag
	__parts[code] = flag.find_children("*", "GeometryInstance3D")
	var seat: Vector2 = _houses._seat(h)
	var roof := Map3DHouses.transform_of(h, seat.y) * (top as Vector3)
	flag.position = roof - Vector3.UP * flag_scale * 0.06
	flag.scale = Vector3.ONE * flag_scale

func _process(_delta: float) -> void:
	if ctx == null: return
	if __owners() != _ownership: sync(_shown, _rows)
	visible = _houses.visible and cam.distance <= ctx.repo.bal("map3d_lod_houses_m")
	if visible:
		_casters.step(cam)

static func roof_top(mesh: Mesh) -> Vector3:
	var top := Vector3(0.0, -INF, 0.0)
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for point: Vector3 in vertices:
			if point.y > top.y: top = point
	return top if top.is_finite() else Vector3.ZERO
