class_name Map3DStreets
extends RefCounted
## A settlement's own streets, lanes and market as the bake laid them (bake/streets.csv), and the
## mesh they are drawn with (Map3DLayerStreets). Pure and static.

const COLUMNS := ["burg_code", "rank", "half_m", "points"]
## A street's mesh has a point this often along and across, so that it lies on the ground.
const CELL_M := 6.0

enum Rank {MAIN, SIDE, LANE, MARKET}


class Street:
	var rank := Rank.LANE
	var half := 3.0  ## half its width in metres; a market has none
	var points := PackedVector2Array()  ## its middle line, a market's corners, world XZ


## The bake's streets.csv by settlement; {} without the file. Its points are metres from the
## settlement's own; `place` says where that is (code -> world XZ, INF for one not on the map).
static func load_csv(path: String, place: Callable) -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}
	if not FileAccess.file_exists(path):
		return out
	for row in DataCsv.parse_csv(path, COLUMNS):
		var code := String(row["burg_code"])
		var at: Vector2 = place.call(code)
		if not at.is_finite():
			continue
		var street := Street.new()
		street.rank = int(row["rank"]) as Rank
		street.half = float(row["half_m"])
		for pair in String(row["points"]).split("|", false):
			var xz := pair.split(" ", false)
			street.points.append(at + Vector2(float(xz[0]), float(xz[1])))
		if street.points.size() < (4 if street.rank == Rank.MARKET else 2):
			continue
		if not out.has(code):
			out[code] = []
		out[code].append(street)
	return out


## A market's corners as a ring, whatever order the file has them in.
static func ring(market: Street) -> PackedVector2Array:
	var middle := middle_of(market)
	var corners := Array(market.points)
	corners.sort_custom(func(a: Vector2, b: Vector2) -> bool: return (a - middle).angle() < (b - middle).angle())
	return PackedVector2Array(corners)


static func middle_of(market: Street) -> Vector2:
	var sum := Vector2.ZERO
	for p in market.points:
		sum += p
	return sum / market.points.size()


## Points on the street's line no farther than `step` apart.
static func walk(street: Street, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([street.points[0]])
	for i in range(1, street.points.size()):
		var a := street.points[i - 1]
		var b := street.points[i]
		var n := maxi(ceili(a.distance_to(b) / step), 1)
		for k in n:
			out.append(a.lerp(b, float(k + 1) / n))
	return out


## All of a settlement's `streets` as one surface's arrays, flat at y 0 (the shader lays them on the
## ground), the lanes first and the market over all; `paved`: the market has cobbles. UV is the
## place on a street in metres (along, across), UV2 its length and width, COLOR.r cobbles, COLOR.g how
## much carts have worn it. [] with none.
static func arrays(streets: Array, paved: bool) -> Array:
	var grid := Grid.new()
	var order := streets.duplicate()
	order.sort_custom(func(a: Street, b: Street) -> bool: return __turn(a.rank) < __turn(b.rank))
	for street: Street in order:
		if street.rank == Rank.MARKET:
			var c := ring(street)
			var size := Vector2(c[0].distance_to(c[1]), c[1].distance_to(c[2]))
			var cells := Vector2i((size / CELL_M).ceil()).maxi(1)
			var rows: Array[PackedVector2Array] = []
			for i in cells.x + 1:
				var row := PackedVector2Array()
				for k in cells.y + 1:
					row.append(c[0].lerp(c[1], float(i) / cells.x).lerp(c[3].lerp(c[2], float(i) / cells.x), float(k) / cells.y))
				rows.append(row)
			grid.add(rows, size, Color(1.0 if paved else 0.0, 0.0, 0.0))
			continue
		var line := walk(street, CELL_M)
		var across := maxi(ceili(street.half * 2.0 / CELL_M), 1)
		var strip: Array[PackedVector2Array] = []
		for i in line.size():
			var way := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
			var side := Vector2(-way.y, way.x) * street.half
			var row := PackedVector2Array()
			for k in across + 1:
				row.append(line[i] + side * (2.0 * k / across - 1.0))
			strip.append(row)
		var length := 0.0
		for i in range(1, line.size()):
			length += line[i].distance_to(line[i - 1])
		grid.add(strip, Vector2(length, street.half * 2.0), Color(0.0, [1.0, 0.7, 0.2][street.rank], 0.0))
	return grid.arrays()


static func __turn(rank: Rank) -> int:
	return 10 if rank == Rank.MARKET else -rank


class Grid:
	var __v := PackedVector3Array()
	var __uv := PackedVector2Array()
	var __size := PackedVector2Array()
	var __c := PackedColorArray()
	var __i := PackedInt32Array()


	## Rows of points, evenly spaced over a piece `size` metres long and wide.
	func add(rows: Array[PackedVector2Array], size: Vector2, look: Color) -> void:
		var base := __v.size()
		var wide := rows[0].size()
		for i in rows.size():
			for k in wide:
				__v.append(Vector3(rows[i][k].x, 0.0, rows[i][k].y))
				__uv.append(size * Vector2(float(i) / (rows.size() - 1), float(k) / (wide - 1)))
				__size.append(size)
				__c.append(look)
		for i in rows.size() - 1:
			for k in wide - 1:
				var a := base + i * wide + k
				__i.append_array(PackedInt32Array([a, a + wide, a + 1, a + 1, a + wide, a + wide + 1]))  # its front up, to the sun


	func arrays() -> Array:
		if __v.is_empty():
			return []
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = __v
		out[Mesh.ARRAY_TEX_UV] = __uv
		out[Mesh.ARRAY_TEX_UV2] = __size
		out[Mesh.ARRAY_COLOR] = __c
		out[Mesh.ARRAY_INDEX] = __i
		return out
