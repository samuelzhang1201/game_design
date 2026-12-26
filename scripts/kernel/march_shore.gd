class_name MarchShore
extends RefCounted
## The shore a column's road keeps to (MarchPath): the pack's coast loops, the line the 3D map
## draws (MapEconomy.is_dry). A march-grid cell counts as land when half of it is, so a bay can
## lie across open cells; the road asks here whether a line crosses one.

var _coasts: Array[Dictionary] = []
var _m_per_px := 1
var _cell_m := 1
var _cols := 0
var _step_m := 1                      # army_march_shore_step_m
var _coastal := PackedByteArray()     # 1 per cell a coast loop passes through: only there is a point asked
var _dry_steps: Dictionary = {}       # Vector2i(cell id, cell id) -> bool


## The shore of `repo`'s pack over a grid of `cols` x `rows` cells of `cell_m` metres; null for a
## pack with no coast loops.
static func of(repo: DataRepository, cols: int, rows: int, cell_m: int) -> MarchShore:
	if repo.coasts.is_empty():
		return null
	var out := MarchShore.new()
	out._coasts = repo.coasts
	out._m_per_px = MapCoords.metres_per_pack_px(repo)
	out._cell_m = cell_m
	out._cols = cols
	out._step_m = maxi(1, int(repo.bal("army_march_shore_step_m")))
	out._coastal.resize(cols * rows)
	for row: Dictionary in repo.coasts:
		var loop: PackedVector2Array = row["polyline"]
		for i in loop.size():
			out.__mark(loop[i] * out._m_per_px, loop[(i + 1) % loop.size()] * out._m_per_px, rows)
	return out


## Whether the straight line a -> b (whole metres) crosses no water, asked every army_march_shore_step_m.
func dry(a: Vector2i, b: Vector2i) -> bool:
	var steps := maxi(1, ceili(Vector2(b - a).length() / _step_m))
	for i in steps + 1:
		@warning_ignore("integer_division")  # whole metres, in 64 bits: a Vector2i's own product overflows
		var at := Vector2i(a.x + (b.x - a.x) * i / steps, a.y + (b.y - a.y) * i / steps)
		@warning_ignore("integer_division")
		var id := at.y / _cell_m * _cols + at.x / _cell_m
		if id >= 0 and id < _coastal.size() and _coastal[id] == 1 \
				and not MapEconomy.is_dry_in(_coasts, Vector2(at) / _m_per_px):
			return false
	return true


## dry() from the centre of cell `a` to that of its neighbour `b`, kept.
func dry_step(a: Vector2i, b: Vector2i) -> bool:
	var ia := a.y * _cols + a.x
	var ib := b.y * _cols + b.x
	if _coastal[ia] == 0 and _coastal[ib] == 0:
		return true
	var key := Vector2i(mini(ia, ib), maxi(ia, ib))
	if not _dry_steps.has(key):
		@warning_ignore("integer_division")
		var half := Vector2i(_cell_m / 2, _cell_m / 2)
		_dry_steps[key] = dry(a * _cell_m + half, b * _cell_m + half)
	return _dry_steps[key]


func __mark(a: Vector2, b: Vector2, rows: int) -> void:
	var steps := maxi(1, ceili(a.distance_to(b) / _step_m))
	for i in steps + 1:
		var c := Vector2i((a.lerp(b, float(i) / steps) / _cell_m).floor())
		if c.x >= 0 and c.y >= 0 and c.x < _cols and c.y < rows:
			_coastal[c.y * _cols + c.x] = 1
