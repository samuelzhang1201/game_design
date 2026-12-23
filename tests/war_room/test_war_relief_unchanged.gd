extends GutTest
## A laid sheet's relief, worked out once per row and column (WarBake.heights,
## WarRoomTable.taper_collar) and written into sized arrays
## (WarRoomTable.build_mesh), is the same to the byte as the plain
## per-vertex forms below: the table's look must not move with its speed.

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


## The home sheet's relief: heights from the bake, the collar's taper, and
## the mesh with every optional field, then the mesh with none.
func test_the_home_sheets_relief_is_unchanged() -> void:
	var bake := WarBake.of(repo)
	if bake == null:
		pass_test("no bake in this checkout: the relief comes from the pack's bitmap")
		return
	var union := WarSheets.union(repo, [_home_sheet()])
	var rect: Rect2 = union["rect"]
	var cell: Rect2 = union.get("cell", rect)
	var table_w := WarRoomTable.width_for(repo, union)
	var depth := WarRoomTable.depth_m(rect, table_w)
	var nx := maxi(2, roundi(repo.bal("war_relief_grid") * minf(1.0, rect.size.x / rect.size.y)))
	var nz := WarRoomTable.rows_for(rect, nx)
	var raw := bake.heights(rect, nx, nz)
	assert_eq(raw, _plain_heights(bake, rect, nx, nz), "the bake's heights")
	var tapered := WarRoomTable.taper_collar(raw, nx, nz, rect, cell)
	assert_eq(tapered, _plain_taper(raw, nx, nz, rect, cell), "the collar's taper")
	var heights := WarRoomTable.clamp_sea(tapered)
	var y := WarRoomTable.table_y(repo, rect, table_w, 1.0)
	var shore := WarRoomTable.shore_share(repo, raw, nx, nz, table_w, depth)
	assert_eq(shore, _plain_shore(raw, nx, nz, table_w, depth), "the shore")
	var land := WarRoomTable.clamp_sea(raw)
	_assert_same_mesh(WarRoomTable.build_mesh(land, nx, nz, table_w, depth, y, raw, shore, heights),
		_plain_mesh(land, nx, nz, table_w, depth, y, raw, shore, heights), "the full mesh")
	_assert_same_mesh(WarRoomTable.build_mesh(land, nx, nz, table_w, depth, y),
		_plain_mesh(land, nx, nz, table_w, depth, y), "the mesh with no optional field")


## Small and uneven grids, two rows and two columns included.
func test_small_grids_are_unchanged() -> void:
	var rect := Rect2(630, 10, 670, 485)
	var cell := rect.grow(-60.0)
	for size: Vector2i in [Vector2i(2, 2), Vector2i(2, 5), Vector2i(7, 3), Vector2i(13, 11)]:
		var nx := size.x
		var nz := size.y
		var raw := PackedFloat32Array()
		for k in nx * nz:
			raw.append(sin(float(k) * 1.7) * 300.0 - 40.0)
		assert_eq(WarRoomTable.taper_collar(raw, nx, nz, rect, cell), _plain_taper(raw, nx, nz, rect, cell), "taper %s" % size)
		var shore := WarRoomTable.shore_share(repo, raw, nx, nz, 1.3, 0.9)
		assert_eq(shore, _plain_shore(raw, nx, nz, 1.3, 0.9), "shore %s" % size)
		var land := WarRoomTable.clamp_sea(raw)
		_assert_same_mesh(WarRoomTable.build_mesh(land, nx, nz, 1.3, 0.9, 0.002, raw, shore, land),
			_plain_mesh(land, nx, nz, 1.3, 0.9, 0.002, raw, shore, land), "mesh %s" % size)
		var bake := WarBake.of(repo)
		if bake != null:
			assert_eq(bake.heights(rect, nx, nz), _plain_heights(bake, rect, nx, nz), "heights %s" % size)


func _home_sheet() -> int:
	var state := SuiteData.campaign(repo, 44)
	var row: Dictionary = repo.provinces.get(MapManors.home_province(repo, state), {})
	return maxi(0, WarSheets.sheet_of(repo, Vector2(float(row.get("center_x", 0)), float(row.get("center_y", 0)))))


func _assert_same_mesh(got: ArrayMesh, want: ArrayMesh, what: String) -> void:
	var a := got.surface_get_arrays(0)
	var b := want.surface_get_arrays(0)
	for i in Mesh.ARRAY_MAX:
		assert_eq(var_to_bytes(a[i]), var_to_bytes(b[i]), "%s: array %d" % [what, i])


## WarBake.heights, sampled vertex by vertex.
func _plain_heights(bake: WarBake, rect: Rect2, nx: int, nz: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(nx * nz)
	var a := bake._vertex(rect.position)
	var b := bake._vertex(rect.end)
	var lo_x := clampi(floori(minf(a.x, b.x)), 0, bake._fw - 1)
	var hi_x := clampi(ceili(maxf(a.x, b.x)) + 1, 0, bake._fw - 1)
	var lo_z := clampi(floori(minf(a.y, b.y)), 0, bake._fh - 1)
	var hi_z := clampi(ceili(maxf(a.y, b.y)) + 1, 0, bake._fh - 1)
	var cols := hi_x - lo_x + 1
	var rows := hi_z - lo_z + 1
	var f := FileAccess.open(bake._dir + "/" + bake._file, FileAccess.READ)
	var block := PackedFloat32Array()
	block.resize(cols * rows)
	for r in rows:
		f.seek(((lo_z + r) * bake._fw + lo_x) * bake._bytes)
		var raw := f.get_buffer(cols * bake._bytes)
		@warning_ignore("integer_division")
		var n := mini(raw.size() / bake._bytes, cols)
		for c in n:
			block[r * cols + c] = raw.decode_half(c * 2) if bake._bytes == 2 else raw.decode_float(c * 4)
	f.close()
	for j in nz:
		for i in nx:
			var px := rect.position + rect.size * Vector2(float(i) / float(maxi(nx - 1, 1)), float(j) / float(maxi(nz - 1, 1)))
			var v := bake._vertex(px)
			var u := clampf(v.x - float(lo_x), 0.0, float(cols - 1))
			var w := clampf(v.y - float(lo_z), 0.0, float(rows - 1))
			var i0 := mini(int(u), maxi(cols - 2, 0))
			var j0 := mini(int(w), maxi(rows - 2, 0))
			var i1 := mini(i0 + 1, cols - 1)
			var j1 := mini(j0 + 1, rows - 1)
			var fu := u - float(i0)
			var fv := w - float(j0)
			var top := lerpf(block[j0 * cols + i0], block[j0 * cols + i1], fu)
			var bot := lerpf(block[j1 * cols + i0], block[j1 * cols + i1], fu)
			out[j * nx + i] = lerpf(top, bot, fv) - bake._sea_y
	return out


## WarRoomTable.taper_collar, vertex by vertex.
func _plain_taper(raw: PackedFloat32Array, nx: int, nz: int, rect: Rect2, cell: Rect2) -> PackedFloat32Array:
	var out := raw.duplicate()
	var cw := maxf((rect.size.x - cell.size.x) * 0.5, 0.0001)
	var ch := maxf((rect.size.y - cell.size.y) * 0.5, 0.0001)
	for j in nz:
		for i in nx:
			var p := rect.position + rect.size * Vector2(float(i) / float(maxi(nx - 1, 1)), float(j) / float(maxi(nz - 1, 1)))
			var dx := maxf(maxf(cell.position.x - p.x, p.x - cell.end.x), 0.0) / cw
			var dy := maxf(maxf(cell.position.y - p.y, p.y - cell.end.y), 0.0) / ch
			var t := clampf(maxf(dx, dy), 0.0, 1.0)
			var k := j * nx + i
			if out[k] > 0.0:
				out[k] *= 1.0 - smoothstep(0.0, 1.0, t)
	return out


## WarRoomTable.shore_share, every vertex compared with every neighbour of its pass.
func _plain_shore(raw: PackedFloat32Array, nx: int, nz: int, table_w: float, depth: float) -> PackedFloat32Array:
	var reach := maxf(repo.bal("war_sea_hatch_reach_m"), 0.001)
	var dx := table_w / float(nx - 1)
	var dz := depth / float(nz - 1)
	var d := PackedFloat32Array()
	for m in raw:
		d.append(0.0 if m >= 0.0 else reach)
	var steps := [[Vector2i(-1, 0), dx], [Vector2i(0, -1), dz], [Vector2i(-1, -1), sqrt(dx * dx + dz * dz)],
		[Vector2i(1, -1), sqrt(dx * dx + dz * dz)]]
	for back: int in [1, -1]:   # down the grid, then back up it with the steps turned round
		for n in nx * nz:
			var k := n if back == 1 else nx * nz - 1 - n
			@warning_ignore("integer_division")
			var at := Vector2i(k % nx, k / nx)
			var best := d[k]
			for s: Array in steps:
				var from := at + (s[0] as Vector2i) * back
				if from.x >= 0 and from.x < nx and from.y >= 0 and from.y < nz:
					best = minf(best, d[from.y * nx + from.x] + float(s[1]))
			d[k] = best
	for k in d.size():
		d[k] = minf(d[k] / reach, 1.0)
	return d


## WarRoomTable.build_mesh, appended vertex by vertex.
func _plain_mesh(heights_m: PackedFloat32Array, nx: int, nz: int, table_w: float, depth: float,
		y_scale: float, raw_m: PackedFloat32Array = PackedFloat32Array(),
		shore_t: PackedFloat32Array = PackedFloat32Array(),
		shape_m: PackedFloat32Array = PackedFloat32Array()) -> ArrayMesh:
	var form := shape_m if not shape_m.is_empty() else heights_m
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	var dx := table_w / float(nx - 1)
	var dz := depth / float(nz - 1)
	for j in nz:
		for i in nx:
			var u := float(i) / float(nx - 1)
			var v := float(j) / float(nz - 1)
			var m := heights_m[j * nx + i]
			verts.append(Vector3((u - 0.5) * table_w, form[j * nx + i] * y_scale, (v - 0.5) * depth))
			uvs.append(Vector2(u, v))
			uv2s.append(Vector2(m, raw_m[j * nx + i] if not raw_m.is_empty() else m))
			colors.append(Color(shore_t[j * nx + i] if not shore_t.is_empty() else 0.0, 0.0, 0.0, 1.0))
			var west := form[j * nx + maxi(i - 1, 0)]
			var east := form[j * nx + mini(i + 1, nx - 1)]
			var north := form[maxi(j - 1, 0) * nx + i]
			var south := form[mini(j + 1, nz - 1) * nx + i]
			var sx := (east - west) * y_scale / (dx * float(mini(i + 1, nx - 1) - maxi(i - 1, 0)))
			var sz := (south - north) * y_scale / (dz * float(mini(j + 1, nz - 1) - maxi(j - 1, 0)))
			normals.append(Vector3(-sx, 1.0, -sz).normalized())
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			idx.append_array([a, a + 1, a + nx, a + 1, a + nx + 1, a + nx])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
