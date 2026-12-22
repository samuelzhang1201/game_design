class_name Map3DHouseApron
extends RefCounted
## The skirt round a house's foot:
## packed dirt round a countryside house, brick paving round a town's or a
## city's. GEOMETRY only, pure and static: the apron's corners from the mesh's
## footprint, and where the one grid lies to cover them; Map3DLayerAprons
## draws a settlement's at once in its authored materials. Every
## number is in data/screens/map3d/map3d_aprons.csv; which kind a settlement gets
## is `map3d_settlements.apron`, which types wear one `map3d_houses.apron`.
## Never reaches for the session.


## The apron kind of a burg group ("dirt" / "brick"), "" when the group has none.
static func kind_of(group: String, repo: DataRepository) -> String:
	var row: Dictionary = repo.map3d_settlements.get(group, {})
	return String(row.get("apron", ""))


## Whether a house type wears an apron.
static func wears(type: String, repo: DataRepository) -> bool:
	return String(repo.map3d_houses.get(type, {}).get("apron", "0")) == "1"


## The apron's four world-XZ corners for house `h` — the mesh's own footprint
## (`box`, its AABB, times the house's scale and stretch) plus `margin_m` on
## every side, turned with the house: (-x,-z), (+x,-z), (+x,+z), (-x,+z).
static func corners(h: Dictionary, box: AABB, margin_m: float) -> PackedVector2Array:
	var at: Vector2 = h["at"]
	var s := float(h["scale"])
	var st := s * float(h.get("stretch", 1.0))
	var turn := Basis(Vector3.UP, deg_to_rad(float(h["yaw_deg"])))
	var lo := Vector2(box.position.x * st - margin_m, box.position.z * s - margin_m)
	var hi := Vector2(box.end.x * st + margin_m, box.end.z * s + margin_m)
	var out := PackedVector2Array()
	for p: Vector2 in [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]:
		var w: Vector3 = turn * Vector3(p.x, 0.0, p.y)
		out.append(Vector2(at.x + w.x, at.y + w.z))
	return out


## The grid every apron is: `n` x `n` cells over the unit square (x, z 0..1), UV the same.
static func grid(n: int) -> ArrayMesh:
	n = maxi(n, 1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var uv := Vector2(float(i) / n, float(j) / n)
			verts.append(Vector3(uv.x, 0.0, uv.y))
			normals.append(Vector3.UP)
			uvs.append(uv)
	for j in n:
		for i in n:
			var k := j * (n + 1) + i
			idx.append_array([k, k + 1, k + n + 1, k + 1, k + n + 2, k + n + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Where the grid lies to cover the quad `c` (corners()), at height 0: its shader lays it on the
## ground, and lifts it in screen px, as the roads'.
static func place(c: PackedVector2Array) -> Transform3D:
	var du := c[1] - c[0]
	var dv := c[3] - c[0]
	return Transform3D(Vector3(du.x, 0.0, du.y), Vector3.UP, Vector3(dv.x, 0.0, dv.y), Vector3(c[0].x, 0.0, c[0].y))
