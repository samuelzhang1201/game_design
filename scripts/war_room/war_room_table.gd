class_name WarRoomTable
extends RefCounted
## The plotting table's maths: a sheet laid war_table_w_m wide, centred on the
## table's origin, x east and z south as the pack's own y; the relief from the
## pack's height field in REAL metres, raised by war_relief_exaggeration over
## the table's true scale. Pure but for build_mesh, which only makes an
## ArrayMesh.


static func depth_m(sheet_rect: Rect2, table_w: float) -> float:
	return table_w * sheet_rect.size.y / sheet_rect.size.x


## The laid sheet's width on the oak: war_table_w_m for one cell (always),
## else narrowed so a deep union (a 1 x 4 column of cells) is no deeper than
## war_table_max_depth_m. `sheet` is the WarSheets row or union.
static func width_for(repo: DataRepository, sheet: Dictionary) -> float:
	var w := repo.bal("war_table_w_m")
	var rect: Rect2 = sheet["rect"]
	if int(sheet.get("cols", 1)) * int(sheet.get("rows", 1)) <= 1 or rect.size.y <= 0.0:
		return w
	return minf(w, repo.bal("war_table_max_depth_m") * rect.size.x / rect.size.y)


## Table (x, z) metres of a pack px, the table's centre at 0.
static func to_table(sheet_rect: Rect2, table_w: float, px: Vector2) -> Vector2:
	var s := table_w / sheet_rect.size.x
	return (px - sheet_rect.position) * s - Vector2(table_w, depth_m(sheet_rect, table_w)) * 0.5


static func from_table(sheet_rect: Rect2, table_w: float, xz: Vector2) -> Vector2:
	var s := table_w / sheet_rect.size.x
	return (xz + Vector2(table_w, depth_m(sheet_rect, table_w)) * 0.5) / s + sheet_rect.position


## Metres above the waterline of one L8 relief value (0..255).
static func metres_of_relief(repo: DataRepository, value_0_255: float) -> float:
	return maxf(0.0, raw_metres_of_relief(repo, value_0_255))


## The same, unclamped: negative below the waterline (the sea's depth).
static func raw_metres_of_relief(repo: DataRepository, value_0_255: float) -> float:
	var units := value_0_255 * 100.0 / 255.0
	return (units - repo.bal("elevation_sea_level")) * repo.bal("elevation_m_per_unit")


## The pack's relief bitmap, uncompressed; null when it has none. On the main
## thread: a texture gives its image through the rendering server.
static func relief_of(repo: DataRepository) -> Image:
	if repo.relief_path.is_empty() or not ResourceLoader.exists(repo.relief_path):
		return null
	var tex := load(repo.relief_path) as Texture2D
	var img := tex.get_image() if tex != null else null
	if img != null and img.is_compressed():
		img.decompress()
	return img


## Real metres per vertex over the sheet, row-major (z outer); the sea is 0.
static func heights(repo: DataRepository, relief: Image, sheet_rect: Rect2, nx: int, nz: int) -> PackedFloat32Array:
	return _sample(repo, relief, sheet_rect, nx, nz, false)


## The same grid unclamped: negative at sea, so the shader can find the shore
## between vertices.
static func raw_heights(repo: DataRepository, relief: Image, sheet_rect: Rect2, nx: int, nz: int) -> PackedFloat32Array:
	return _sample(repo, relief, sheet_rect, nx, nz, true)


static func _sample(repo: DataRepository, relief: Image, sheet_rect: Rect2, nx: int, nz: int, raw: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(nx * nz)
	var scale := maxf(repo.bal("map_relief_scale"), 1.0)
	var w := relief.get_width()
	var h := relief.get_height()
	for j in nz:
		for i in nx:
			var px := sheet_rect.position + sheet_rect.size * Vector2(float(i) / float(nx - 1), float(j) / float(nz - 1))
			var x := clampi(int(px.x / scale), 0, w - 1)
			var y := clampi(int(px.y / scale), 0, h - 1)
			var v := relief.get_pixel(x, y).r * 255.0
			out[j * nx + i] = raw_metres_of_relief(repo, v) if raw else metres_of_relief(repo, v)
	return out


## The relief tapered to flat across the collar (exaggerated, the
## collar's ground would rear up over the index chart): whole inside the neat line
## `cell`, smoothstepped to nothing at the sheet's own edge. Only land is
## lowered — a sea vertex keeps its depth, so the shore stays where it is.
static func taper_collar(raw: PackedFloat32Array, nx: int, nz: int, rect: Rect2, cell: Rect2) -> PackedFloat32Array:
	var out := raw.duplicate()
	var cw := maxf((rect.size.x - cell.size.x) * 0.5, 0.0001)
	var ch := maxf((rect.size.y - cell.size.y) * 0.5, 0.0001)
	# a vertex's distance out across x depends on i alone, across y on j alone
	# (Vector2's arithmetic is per component): each is worked out once
	var col_dx := PackedFloat64Array()
	col_dx.resize(nx)
	for i in nx:
		var p := rect.position + rect.size * Vector2(float(i) / float(maxi(nx - 1, 1)), 0.0)
		col_dx[i] = maxf(maxf(cell.position.x - p.x, p.x - cell.end.x), 0.0) / cw
	for j in nz:
		var p := rect.position + rect.size * Vector2(0.0, float(j) / float(maxi(nz - 1, 1)))
		var dy := maxf(maxf(cell.position.y - p.y, p.y - cell.end.y), 0.0) / ch
		var row := j * nx
		for i in nx:
			var k := row + i
			if out[k] > 0.0:
				out[k] *= 1.0 - smoothstep(0.0, 1.0, clampf(maxf(col_dx[i], dy), 0.0, 1.0))
	return out


## Raw metres held at the sea line (the relief and the contours stand on land).
static func clamp_sea(raw: PackedFloat32Array) -> PackedFloat32Array:
	var out := raw.duplicate()
	for i in out.size():
		out[i] = maxf(out[i], 0.0)
	return out


## Table metres up for `metres` of real height: the table's true scale times
## war_relief_exaggeration.
static func table_y(repo: DataRepository, sheet_rect: Rect2, table_w: float, metres: float) -> float:
	var metres_per_px := float(MapCoords.metres_per_pack_px(repo))
	return metres / metres_per_px * (table_w / sheet_rect.size.x) * repo.bal("war_relief_exaggeration")


## Table metres from each vertex to the nearest land vertex (0 on land), a
## two-pass chamfer over the grid: where the sea is hatched, off the shore. The
## relief has no depth below the waterline, so the shore's distance stands in.
## A sheet with no land at all reads as `far` everywhere.
static func shore_distance(raw_m: PackedFloat32Array, nx: int, nz: int, dx: float, dz: float, far: float) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(nx * nz)
	var diag := sqrt(dx * dx + dz * dz)
	for k in nx * nz:
		d[k] = 0.0 if raw_m[k] >= 0.0 else far
	for j in nz:
		for i in nx:
			var k := j * nx + i
			var best := d[k]
			if best == 0.0:   # land: nothing is nearer
				continue
			if i > 0:
				best = minf(best, d[k - 1] + dx)
			if j > 0:
				best = minf(best, d[k - nx] + dz)
				if i > 0:
					best = minf(best, d[k - nx - 1] + diag)
				if i < nx - 1:
					best = minf(best, d[k - nx + 1] + diag)
			d[k] = best
	for j in range(nz - 1, -1, -1):
		for i in range(nx - 1, -1, -1):
			var k := j * nx + i
			var best := d[k]
			if best == 0.0:
				continue
			if i < nx - 1:
				best = minf(best, d[k + 1] + dx)
			if j < nz - 1:
				best = minf(best, d[k + nx] + dz)
				if i < nx - 1:
					best = minf(best, d[k + nx + 1] + diag)
				if i > 0:
					best = minf(best, d[k + nx - 1] + diag)
			d[k] = best
	return d


## Bilinear real metres at a table (x, z).
static func height_at(heights_m: PackedFloat32Array, nx: int, nz: int, table_w: float, depth: float,
		xz: Vector2) -> float:
	var u := clampf((xz.x / table_w + 0.5) * float(nx - 1), 0.0, float(nx - 1))
	var v := clampf((xz.y / depth + 0.5) * float(nz - 1), 0.0, float(nz - 1))
	var i0 := mini(int(u), nx - 2)
	var j0 := mini(int(v), nz - 2)
	var fu := u - float(i0)
	var fv := v - float(j0)
	var a := lerpf(heights_m[j0 * nx + i0], heights_m[j0 * nx + i0 + 1], fu)
	var b := lerpf(heights_m[(j0 + 1) * nx + i0], heights_m[(j0 + 1) * nx + i0 + 1], fu)
	return lerpf(a, b, fv)


## Where a ray meets the relief: the flat table first, then refined against
## y_at(Vector2 xz) -> table y. Vector3.INF when the ray does not point down.
static func ray_hit(origin: Vector3, dir: Vector3, y_at: Callable) -> Vector3:
	if dir.y >= -0.000001:
		return Vector3.INF
	var y := 0.0
	var p := origin
	for _i in 4:
		var t := (y - origin.y) / dir.y
		p = origin + dir * t
		y = float(y_at.call(Vector2(p.x, p.z)))
	return Vector3(p.x, y, p.z)


## The relief as one mesh in vertex order row-major (z outer): UV = the sheet
## 0..1, UV2.x = the vertex's real metres, UV2.y = its unclamped metres
## (`raw_m`, negative at sea; the clamped metres when none is given),
## y = metres × y_scale; `shore_t` (0 at the shore .. 1 far off it, any scale
## the caller likes) rides in COLOR.r — 8-bit, so a fade and not a measure. Normals come
## from the grid's own gradient so the vertex order stays the contract.
static func build_mesh(heights_m: PackedFloat32Array, nx: int, nz: int, table_w: float, depth: float,
		y_scale: float, raw_m: PackedFloat32Array = PackedFloat32Array(),
		shore_t: PackedFloat32Array = PackedFloat32Array(),
		shape_m: PackedFloat32Array = PackedFloat32Array()) -> ArrayMesh:
	return mesh_of(mesh_arrays(heights_m, nx, nz, table_w, depth, y_scale, raw_m, shore_t, shape_m))


## build_mesh's surface arrays: the whole of its work but the upload, so a
## background thread may do it (WarRelief).
static func mesh_arrays(heights_m: PackedFloat32Array, nx: int, nz: int, table_w: float, depth: float,
		y_scale: float, raw_m: PackedFloat32Array = PackedFloat32Array(),
		shore_t: PackedFloat32Array = PackedFloat32Array(),
		shape_m: PackedFloat32Array = PackedFloat32Array()) -> Array:
	# `shape_m` (when given) raises the vertices and turns the normals — the
	# collar tapered flat — while `heights_m` / `raw_m` still carry the TRUE
	# metres for the contours and the shore (tapered metres drew false rings
	# and a phantom coast in the collar)
	var form := shape_m if not shape_m.is_empty() else heights_m
	var true_m := raw_m if not raw_m.is_empty() else heights_m
	var n := nx * nz
	var verts := PackedVector3Array()
	verts.resize(n)
	var normals := PackedVector3Array()
	normals.resize(n)
	var uvs := PackedVector2Array()
	uvs.resize(n)
	var uv2s := PackedVector2Array()
	uv2s.resize(n)
	var colors := PackedColorArray()
	colors.resize(n)
	var dx := table_w / float(nx - 1)
	var dz := depth / float(nz - 1)
	# the arrays are sized once and written in place: an append per vertex and
	# an Array per quad cost more than the relief itself
	for j in nz:
		var v := float(j) / float(nz - 1)
		var row := j * nx
		var north_row := maxi(j - 1, 0) * nx
		var south_row := mini(j + 1, nz - 1) * nx
		var span_z := dz * float(mini(j + 1, nz - 1) - maxi(j - 1, 0))
		for i in nx:
			var k := row + i
			var u := float(i) / float(nx - 1)
			verts[k] = Vector3((u - 0.5) * table_w, form[k] * y_scale, (v - 0.5) * depth)
			uvs[k] = Vector2(u, v)
			uv2s[k] = Vector2(heights_m[k], true_m[k])
			colors[k] = Color(shore_t[k] if not shore_t.is_empty() else 0.0, 0.0, 0.0, 1.0)
			var west := form[row + maxi(i - 1, 0)]
			var east := form[row + mini(i + 1, nx - 1)]
			var sx := (east - west) * y_scale / (dx * float(mini(i + 1, nx - 1) - maxi(i - 1, 0)))
			var sz := (form[south_row + i] - form[north_row + i]) * y_scale / span_z
			normals[k] = Vector3(-sx, 1.0, -sz).normalized()
	var idx := PackedInt32Array()
	idx.resize((nx - 1) * (nz - 1) * 6)
	var q := 0
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			idx[q] = a
			idx[q + 1] = a + 1
			idx[q + 2] = a + nx
			idx[q + 3] = a + 1
			idx[q + 4] = a + nx + 1
			idx[q + 5] = a + nx
			q += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


static func mesh_of(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Relief rows for `nx` columns at the sheet's own ratio (at least 2).
static func rows_for(sheet_rect: Rect2, nx: int) -> int:
	@warning_ignore("narrowing_conversion")
	return maxi(2, roundi(float(nx) * sheet_rect.size.y / sheet_rect.size.x))


## Each vertex's distance from the shore as a share (0..1) of the sea-hatch
## reach: the mesh's COLOR.r.
static func shore_share(repo: DataRepository, raw_m: PackedFloat32Array, nx: int, nz: int, table_w: float, depth: float) -> PackedFloat32Array:
	var reach := maxf(repo.bal("war_sea_hatch_reach_m"), 0.001)
	var shore := shore_distance(raw_m, nx, nz, table_w / float(nx - 1), depth / float(nz - 1), reach)
	for k in shore.size():
		shore[k] = minf(shore[k] / reach, 1.0)
	return shore


## A level relief (no relief image): zero metres everywhere.
static func flat(nx: int, nz: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(nx * nz)
	return out
