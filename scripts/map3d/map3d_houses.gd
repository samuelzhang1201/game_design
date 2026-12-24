class_name Map3DHouses
extends RefCounted
## Which of a settlement's baked houses are shown, and where. Pure and static: the bake decided WHERE every house stands
## AND HOW MANY (tools/map3d/bake_streets.py), never by its live population —
## so this only decides WHICH settlements are near enough to build at all,
## and drops whole settlements, farthest first, to stay inside the instance
## budget. Never reaches for the session — tests/map3d/test_map3d_preview.gd
## scans this directory for it.

const COLUMNS := ["burg_code", "rank", "x_m", "z_m", "yaw_deg", "type", "scale", "height_scale"]


## What the codes of the buildings that are no settlement's begin with in houses.csv: a farmstead's, its
## manor's cell after it (tools/map3d/bake_farmsteads.py), and a mill's (tools/map3d/bake_works.py).
const LONE: Array[String] = ["manor_", "mill_"]


## Whether a code of houses.csv is a farmstead's or a mill's, not a settlement's.
static func is_lone(code: String) -> bool:
	return LONE.any(func(start: String) -> bool: return code.begins_with(start))


## `all` of load_csv's groups that are farmsteads and mills, or, with `lone` false, the settlements'.
static func only(all: Dictionary, lone: bool) -> Dictionary:
	var out: Dictionary = {}
	for code: String in all:
		if is_lone(code) == lone:
			out[code] = all[code]
	return out


## The bake's houses.csv, grouped by burg and sorted by rank. A missing file
## is {} — a build without houses draws none, as the other optional bake
## inputs do.
static func load_csv(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var rows := DataCsv.parse_csv(path, COLUMNS)
	if DataRepository.last_error != "":
		return {}
	var out: Dictionary = {}
	for r: Dictionary in rows:
		var code := String(r["burg_code"])
		if not out.has(code):
			out[code] = []
		(out[code] as Array).append({
			"burg_code": code,
			"rank": int(r["rank"]),
			"at": Vector2(float(r["x_m"]), float(r["z_m"])),
			"yaw_deg": float(r["yaw_deg"]),
			"type": String(r["type"]),
			"scale": float(r["scale"]),
			"height_scale": float(r["height_scale"]),
			# a blank stretch is 1, a blank wall / roof -1 (the hash picks)
			"stretch": float(r["stretch"]) if String(r.get("stretch", "")) != "" else 1.0,
			"wall": int(r["wall"]) if String(r.get("wall", "")) != "" else -1,
			"roof": int(r["roof"]) if String(r.get("roof", "")) != "" else -1,
			# the height of a building that does not take its own from the ground (seat_of's "own")
			"y": float(r["y_m"]) if String(r.get("y_m", "")) != "" else 0.0,
		})
	for code: String in out:
		(out[code] as Array).sort_custom(func(a, b): return int(a["rank"]) < int(b["rank"]))
	return out


## The settlements to build now, nearest first (ties by code): those within
## `view_m` until the next would pass `budget` houses — whole settlements are
## dropped, never half a village. `burg_pos` is {code: world XZ}. One that IS
## built shows every house the bake gave it.
static func visible_burgs(houses: Dictionary, burg_pos: Dictionary, camera_xz: Vector2,
		view_m: float, budget: int) -> Array:
	var near: Array = []
	for code: String in houses:
		if not burg_pos.has(code):
			continue
		var d: float = (burg_pos[code] as Vector2).distance_to(camera_xz)
		if d > view_m:
			continue
		near.append({"code": code, "d": d})
	near.sort_custom(func(a, b): return a["d"] < b["d"] if a["d"] != b["d"] else a["code"] < b["code"])
	var out: Array = []
	var used := 0
	for e: Dictionary in near:
		var want := (houses[e["code"]] as Array).size()
		if used + want > budget:
			break
		out.append(e["code"])
		used += want
	return out


## The ground under a house. A
## building cannot tilt with the ground as a wargame piece does — walls stand
## plumb — so it is seated by the HIGHEST ground anywhere under its footprint
## (seat()); the downhill side, which that
## leaves in the air, shows the stone footing every house mesh carries under
## its walls (tools/map3d/blender_houses/kit.py FOOT_M), as on a real hillside.
## Sampled over an n x n grid (footprint_grid): a crest between the corners would come
## up through the floor. Vector3(lowest, highest, centre's); `height_at` world XZ -> m.
static func ground_under(h: Dictionary, box: AABB, inset: float, samples: int,
		height_at: Callable) -> Vector3:
	var lo := INF
	var hi := -INF
	var pts := footprint_grid(h, box, inset, samples)
	for c in pts:
		var y := float(height_at.call(c))
		lo = minf(lo, y)
		hi = maxf(hi, y)
	return Vector3(lo, hi, float(height_at.call(h["at"])))


## Where a house stands on ground_under's Vector3(lowest, highest, centre): its
## highest ground plus `clear` (map3d_house_seat_clear_m: the drawn
## Terrain3D surface is triangles between 20 m vertices, the sampled one
## bilinear, and the two part by centimetres on a slope). With `door`, the ground
## before its front door, it stands lower, one `step` over that, so that one walks
## in from the street; the slope behind then covers the foot of its back wall, but
## never more than `bury` of it. Returns Vector2(lowest, seat).
static func seat(ground: Vector3, clear: float, door := INF, step := 0.0, bury := 0.0) -> Vector2:
	var top := ground.y + clear
	return Vector2(ground.x, clampf(door + step, top - bury, top))


## The ground's spot a metre before the middle of a house's front (the mesh's +z), world XZ.
static func door_xz(h: Dictionary, box: AABB) -> Vector2:
	var out := Basis(Vector3.UP, deg_to_rad(float(h["yaw_deg"]))) * Vector3(0.0, 0.0, box.end.z * float(h["scale"]) + 1.0)
	return h["at"] + Vector2(out.x, out.z)


## An n x n grid of world XZ points over a house's footprint (the mesh's own
## AABB shrunk by `inset`, turned and scaled as the house is), corners
## included; n below 2 is its centre alone.
static func footprint_grid(h: Dictionary, box: AABB, inset: float, n: int) -> PackedVector2Array:
	var at: Vector2 = h["at"]
	var s: float = float(h["scale"])
	var st: float = s * float(h.get("stretch", 1.0))
	var turn := Basis(Vector3.UP, deg_to_rad(float(h["yaw_deg"])))
	var c := box.get_center()
	var hx := box.size.x * 0.5 * inset
	var hz := box.size.z * 0.5 * inset
	var out := PackedVector2Array()
	if n < 2:
		var w0: Vector3 = turn * (Vector3(c.x * st, 0, c.z * s))
		out.append(at + Vector2(w0.x, w0.z))
		return out
	for i in n:
		for j in n:
			var u := -1.0 + 2.0 * float(i) / float(n - 1)
			var v := -1.0 + 2.0 * float(j) / float(n - 1)
			var w: Vector3 = turn * Vector3((c.x + u * hx) * st, 0, (c.z + v * hz) * s)
			out.append(at + Vector2(w.x, w.z))
	return out


## Which of `count` variants a house wears (Map3DLayerHouses' tints,
## not all one colour): a hash of where it stands and of
## `salt` (0 the wall, 1 the roof, so the two vary apart), so a house keeps
## its colours across every rebuild and every run. Pure.
static func variant_of(h: Dictionary, count: int, salt: int) -> int:
	if count <= 1:
		return 0
	var baked := int(h.get("wall" if salt == 0 else "roof", -1)) if salt < 2 else -1
	if baked >= 0:
		return baked % count
	var at: Vector2 = h["at"]
	var x := int(roundf(at.x * 10.0))
	var z := int(roundf(at.y * 10.0))
	var k := (x * 73856093) ^ (z * 19349663) ^ (salt * 83492791)
	k = (k ^ (k >> 13)) * 1274126177
	return absi(k ^ (k >> 16)) % count


## `tints` in order as LINEAR multipliers: the colours are sRGB, and a
## multiplier on an sRGB albedo is its linear power on the linear one.
static func tints_of(tints: PackedColorArray) -> PackedVector3Array:
	var out := PackedVector3Array()
	for c: Color in tints:
		out.append(Vector3(pow(c.r, 2.2), pow(c.g, 2.2), pow(c.b, 2.2)))
	if out.is_empty():
		out.append(Vector3.ONE)
	return out


## Floats one instance takes: the 3x4 transform row by row, then custom data.
const BUFFER_STRIDE := 16


## Houses placed and packed for a MultiMesh: {buf: its buffer (BUFFER_STRIDE
## floats each, the custom data the (wall, roof, trim) variant), xf: [Transform3D],
## picks: [Vector2i]}, in row order. `seat_of` gives a row's (lowest, seat).
static func pack(rows: Array, seat_fn: Callable, walls: int, roofs: int, trims: int = 1) -> Dictionary:
	var buf := PackedFloat32Array()
	buf.resize(rows.size() * BUFFER_STRIDE)
	var xforms: Array[Transform3D] = []
	var picks: Array[Vector2i] = []
	for n in rows.size():
		var h: Dictionary = rows[n]
		var t := transform_of(h, (seat_fn.call(h) as Vector2).y)
		var pick := Vector2i(variant_of(h, walls, 0), variant_of(h, roofs, 1))
		xforms.append(t)
		picks.append(pick)
		var o := n * BUFFER_STRIDE
		Map3DGeometry.write_transform(buf, o, t)
		buf[o + 12] = float(pick.x)
		buf[o + 13] = float(pick.y)
		buf[o + 14] = float(variant_of(h, trims, 2))
	return {"buf": buf, "xf": xforms, "picks": picks}


## The world transform of one baked row: yaw, scaled by `scale` (x also by
## its `stretch`, along the house's own x) and vertically by `scale *
## height_scale`, upright at `height` (Map3DHouses.seat). Pure.
static func transform_of(h: Dictionary, height: float) -> Transform3D:
	var at: Vector2 = h["at"]
	var s: float = float(h["scale"])
	var height_scale: float = float(h["height_scale"])
	var turn := Basis(Vector3.UP, deg_to_rad(float(h["yaw_deg"])))
	turn = turn * Basis.from_scale(Vector3(s * float(h.get("stretch", 1.0)),
		s * height_scale, s))
	return Transform3D(turn, Vector3(at.x, height, at.y))


## The box round every instance of a mesh of box `mesh_box` that stands at `xforms` (at least one).
static func box_of(xforms: Array, mesh_box: AABB) -> AABB:
	var out: AABB = xforms[0] * mesh_box
	for t: Transform3D in xforms.slice(1):
		out = out.merge(t * mesh_box)
	return out


## The height of the highest of them, metres (a house's with the footing under its walls).
static func tall_of(xforms: Array, mesh_box: AABB) -> float:
	var out := 0.0
	for t: Transform3D in xforms:
		out = maxf(out, t.basis.y.length() * mesh_box.size.y)
	return out


## Where a row of a type stands, Vector2(lowest, seat), by its table's `seat`
## (data/screens/map3d/map3d_houses.csv): "sea" a pier's deck `deck_m` over the sea, "water"
## a moored ship's waterline on it, "own" the height its row gives (a crane on its quay's walk, a
## watermill at its river's water), "ground" a small thing (a stall, a barrel, a haystack) the
## height of the ground at its middle: it follows the ground, with no footing, no pad and no step
## under it, and the bake places it only where the ground hardly falls across it (map3d_bake.csv
## ground_max_drop_m). Anything else stands on its highest ground (seat()), with a footing down to
## the steepest plot's foot, a house or a church (role house, landmark) with its door at the
## street. `box`:
## the AABB. A "wall" row (has_model) is never seated.
static func seat_of(h: Dictionary, row: Dictionary, box: AABB, sea_y: float, deck_m: float,
		inset: float, samples: int, clear: float, height_at: Callable, step := 0.0, bury := 0.0) -> Vector2:
	match String(row.get("seat", "")):
		"sea":
			return Vector2(sea_y, sea_y + deck_m)
		"water":
			return Vector2(sea_y, sea_y)
		"own":
			return Vector2(h["y"], h["y"])
		"ground":
			var middle := float(height_at.call(h["at"]))
			return Vector2(middle, middle)
	var ground := ground_under(h, box, inset, samples, height_at)
	if String(row.get("role", "")) in ["house", "landmark"]:
		return seat(ground, clear, float(height_at.call(door_xz(h, box))), step, bury)
	return seat(ground, clear)


## Whether a type's houses are drawn each from its model: not a town's walls, gates and
## towers (`seat` wall), which Map3DLayerWalls builds.
static func has_model(row: Dictionary) -> bool: return String(row.get("seat", "")) != "wall"


## The first MeshInstance3D with a mesh in a house type's scene
## (Map3DAssetCache.house_model).
static func first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node
	for c in node.get_children():
		var m := first_mesh_instance(c)
		if m != null:
			return m
	return null
