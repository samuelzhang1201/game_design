extends SceneTree
## Bring a pack's roads and trails off the sea and out of the rivers: where the drawn curve of one
## runs over the water, its course goes round by land (geography/routes.csv,
## the points and the length). A stretch with no way round within DETOUR
## times its length stays as it is, a ferry's; it is printed.
## Where one runs along inside a river, as wide as the 3D map draws it, its course goes along the
## bank and crosses the water square. The export runs a road and a river through the same cells.
## The rivers are the bake's own (rivers.json), which come of the pack's rivers and not of its
## routes; a pack without a bake keeps its roads until it has one.
## tools/map_import/import_azgaar.gd calls mend_pack after it has written a pack; by hand:
##   Godot --headless --path . -s tools/map_import/routes_ashore.gd [-- --map ID] [--settled]
## The routes are an input of the map's bake: bake it again afterwards.
## The bake runs it as its last step with --settled (tools/map3d/build_pack.sh), since only a
## bake knows where its rivers are drawn: it fails when a course was moved, which asks for
## another bake, or when one still lies in the water.

const GROUPS := ["roads", "trails"]
## In pack px (beria: 50 m of the 3D map each).
const LANDING := 1.5     ## a road this near a town may touch the water: its harbour
const BOX := 60          ## how far round a stretch the way by land is looked for
const DETOUR := 6.0
const STEP := 3          ## a course's new points stand this far apart
const SHORE := 2         ## a road would rather keep this far from the water
const SHORE_COST := 3.0
const RIVER_COST := 8.0
const TRIES := 4
## The way beside a river is looked for on a finer grid, FINE cells to a px.
const FINE := 4
const FINE_BOX := 10     ## px round a stretch
const BANK := 0.3        ## a road's middle keeps this far from the drawn water, px
const WADE_COST := 14.0  ## a cell of river against a cell of land: a crossing is short, not along
const BANK_COST := 1.5   ## ...and a cell just beside the water
const WET := 0.06        ## a road's middle this near the water has its edge in it, px
const CROSSING := 1.8    ## a road is over a river for this many widths at a slanting bridge, and CROSSING_MORE px
const CROSSING_MORE := 0.5


## The drawn rivers of a map near a spot: their middles and half widths, filed by px.
class Rivers:
	const SIDE := 4.0
	var __filed: Dictionary[Vector2i, PackedVector3Array] = {}  # (x, y, half width)

	func add(a: Vector2, b: Vector2, half_a: float, half_b: float) -> void:
		var n := maxi(ceili(a.distance_to(b) / 0.1), 1)
		for k in n + 1:
			var p := a.lerp(b, float(k) / n)
			var key := Vector2i((p / SIDE).floor())
			var got: PackedVector3Array = __filed.get(key, PackedVector3Array())
			got.append(Vector3(p.x, p.y, lerpf(half_a, half_b, float(k) / n)))
			__filed[key] = got

	func empty() -> bool:
		return __filed.is_empty()

	## (px from the nearest river's edge, less than 0 inside it; that river's width).
	func edge(p: Vector2) -> Vector2:
		var out := Vector2(INF, 0.0)
		var key := Vector2i((p / SIDE).floor())
		for y in range(-1, 2):
			for x in range(-1, 2):
				for q: Vector3 in __filed.get(key + Vector2i(x, y), PackedVector3Array()):
					var d := p.distance_to(Vector2(q.x, q.y)) - q.z
					if d < out.x:
						out = Vector2(d, q.z * 2.0)
		return out


func _init() -> void:
	var map := DataRepository.default_pack_id()
	var args := OS.get_cmdline_user_args()
	var at := args.find("--map")
	if at >= 0 and at + 1 < args.size():
		map = args[at + 1]
	var sea := Image.load_from_file(ProjectSettings.globalize_path("res://assets/maps/%s/world_sea_distance.png" % map))
	if sea == null:
		quit(1)
		return
	var got := mend_pack("res://data/maps/" + map, sea, drawn_rivers(map))
	if not got.written:
		quit(1)
		return
	if "--settled" in args and (got.moved > 0 or got.wet > 0):
		if got.moved > 0:
			print("routes_ashore: %d courses were moved off the water: bake the map again" % got.moved)
		if got.wet > 0:
			print("routes_ashore: %d courses still lie in the water" % got.wet)
		quit(1)
		return
	quit(0)


## What mending a pack came to.
class Mended:
	var written := false  ## routes.csv was written
	var moved := 0        ## the roads and trails that go another way now
	var wet := 0          ## those that still lie over the sea or along in a river


## Mend the routes of the pack whose tables lie in `data_dir`; `sea`: its world_sea_distance.png,
## `drawn`: drawn_rivers.
static func mend_pack(data_dir: String, sea: Image, drawn: Rivers) -> Mended:
	var out := Mended.new()
	var path := data_dir + "/geography/routes.csv"
	var lines := FileAccess.get_file_as_string(path).split("\n")
	var steps := int(DataCsv.parse_csv("res://data/screens/map3d/balance.csv", ["key", "value"]).filter(
		func(r: Dictionary) -> bool: return r["key"] == "map_route_smoothing_steps")[0]["value"])
	var rivers: Array = DataCsv.parse_csv(data_dir + "/geography/rivers.csv", ["points"]).map(
		func(r: Dictionary) -> PackedVector2Array: return MapGeometry.parse_points(String(r["points"])))
	var rows: Array = DataCsv.parse_csv(path, ["route_code", "group", "points"])
	var land := rows.filter(func(r: Dictionary) -> bool: return String(r["group"]) in GROUPS)
	var before: Array = land.map(func(r: Dictionary) -> PackedVector2Array: return MapGeometry.parse_points(String(r["points"])))
	var towns: Dictionary = {}
	for burg: Dictionary in DataCsv.parse_csv(data_dir + "/political/burgs.csv", ["x", "y"]):
		towns[Vector2(float(burg["x"]), float(burg["y"]))] = true
	var after := off_rivers(mended(before, sea, rivers, steps, towns), sea, drawn, steps, towns)
	var new_rows: Dictionary = {}
	for i in land.size():
		var code := String(land[i]["route_code"])
		if before[i] != after[i]:
			new_rows[code] = after[i]
		var wet := over_sea(after[i], sea, steps, towns)
		if wet > 0.0:
			print("routes_ashore: %s stays over the sea for %.1f px" % [code, wet])
		var along := in_river(after[i], drawn, steps)
		if along > 0.0:
			print("routes_ashore: %s stays in a river for %.1f px" % [code, along])
		if wet > 0.0 or along > 0.0:
			out.wet += 1
	for i in lines.size():
		var code := lines[i].get_slice(",", 0)
		if new_rows.has(code):
			var course: PackedVector2Array = new_rows[code]
			var head := lines[i].rsplit(",", true, 2)[0]  # the last two fields hold no comma
			lines[i] = "%s,%s,%s" % [head, String.num(length_of(course), 1), "|".join(Array(course).map(
				func(p: Vector2) -> String: return "%s %s" % [__num(p.x), __num(p.y)]))]
	print("routes_ashore: %d of %d roads and trails go another way" % [new_rows.size(), land.size()])
	out.moved = new_rows.size()
	var f := FileAccess.open(path, FileAccess.WRITE)
	out.written = f != null and f.store_string("\n".join(lines))
	return out


## The rivers of map `map` as its bake draws them, in pack px; none without a bake.
static func drawn_rivers(map: String) -> Rivers:
	var out := Rivers.new()
	var dir := DataRepository.map3d_dir_of(map) + "/bake/"
	if not (FileAccess.file_exists(dir + "rivers.json") and FileAccess.file_exists(dir + "world.json")):
		print("routes_ashore: %s has no baked rivers; its roads may lie in them" % map)
		return out
	var world: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "world.json"))
	var m := float(world["m_per_px"])
	var origin := Vector2(world["pack_origin"][0], world["pack_origin"][1])
	for river: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(dir + "rivers.json"))["rivers"]:
		var points: Array = river["points"]
		for i in points.size() - 1:
			var a: Array = points[i]
			var b: Array = points[i + 1]
			out.add((Vector2(a[0], a[1]) - origin) / m, (Vector2(b[0], b[1]) - origin) / m, float(a[3]) * 0.5 / m, float(b[3]) * 0.5 / m)
	return out


## How far the drawn curve of `course` runs along inside a river; a crossing is none of it.
static func in_river(course: PackedVector2Array, drawn: Rivers, steps: int) -> float:
	return __waded(course, drawn, steps).size() * 0.1


## `courses` with every stretch along a river led beside it, through the same `towns`. Where they
## meet in the water they meet on its bank instead.
static func off_rivers(courses: Array, sea: Image, drawn: Rivers, steps: int, towns: Dictionary) -> Array:
	if drawn.empty():
		return courses
	var used: Dictionary = {}
	for course: PackedVector2Array in courses:
		for p in course:
			used[p] = int(used.get(p, 0)) + 1
	var waded: Array = courses.map(func(course: PackedVector2Array) -> PackedVector2Array: return __waded(course, drawn, steps))
	var moved: Dictionary = {}
	for i in courses.size():
		for p: Vector2 in courses[i]:
			if int(used[p]) > 1 and not towns.has(p) and not moved.has(p) and drawn.edge(p).x < BANK \
					and Array(waded[i]).any(func(q: Vector2) -> bool: return q.distance_to(p) < 1.0):
				moved[p] = __on_bank(p, sea, drawn)
	var joints := towns.duplicate()
	for p: Vector2 in used:
		if int(used[p]) > 1:
			joints[moved.get(p, p)] = true
	var out: Array = []
	for course: PackedVector2Array in courses:
		var line := course.duplicate()
		for i in line.size():
			line[i] = moved.get(line[i], line[i])
		for t in TRIES:
			var next := __beside(line, sea, drawn, joints, steps)
			if next == line:
				break
			line = next
		out.append(line)
	return out


## The spots of the drawn curve, a tenth of a px apart, that lie in a river for longer than a crossing.
static func __waded(course: PackedVector2Array, drawn: Rivers, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var run := PackedVector2Array()
	var wide := 0.0
	var curve := MapGeometry.smooth_open(course, steps)
	for i in curve.size() - 1:
		var n := maxi(ceili(curve[i].distance_to(curve[i + 1]) * 10.0), 1)
		for k in n:
			var p := curve[i].lerp(curve[i + 1], float(k) / n)
			var edge := drawn.edge(p)
			if edge.x < WET:
				run.append(p)
				wide = maxf(wide, edge.y)
			if edge.x >= WET or (i == curve.size() - 2 and k == n - 1):
				if run.size() * 0.1 > CROSSING * wide + CROSSING_MORE:
					out.append_array(run)
				run.clear()
				wide = 0.0
	return out


## The dry spot nearest `p` that keeps BANK from every river.
static func __on_bank(p: Vector2, sea: Image, drawn: Rivers) -> Vector2:
	for ring in range(1, 8 * FINE):
		var best := INF
		var out := p
		for k in 24:
			var q := (p + Vector2.from_angle(TAU * k / 24.0) * ring / FINE).snapped(Vector2.ONE * 0.01)
			var edge := drawn.edge(q).x
			if __depth(sea, Vector2i(q)) == 0 and edge >= BANK and edge < best:
				best = edge
				out = q
		if best < INF:
			return out
	return p


## `course` with the ways beside the river put in for the stretches that lie along in it.
static func __beside(course: PackedVector2Array, sea: Image, drawn: Rivers, joints: Dictionary, steps: int) -> PackedVector2Array:
	var bad: Dictionary[int, bool] = {}
	for p in __waded(course, drawn, steps):
		bad[__leg_of(course, p)] = true
	if bad.is_empty():
		return course
	var out := PackedVector2Array([course[0]])
	var i := 0
	while i < course.size() - 1:
		if not bad.has(i):
			out.append(course[i + 1])
			i += 1
			continue
		var from := i
		while from > 0 and not joints.has(course[from]) and drawn.edge(course[from]).x < BANK:
			from -= 1
		var to := i + 1
		while to < course.size() - 1 and not joints.has(course[to]) and (bad.has(to) or drawn.edge(course[to]).x < BANK):
			to += 1
		out.resize(maxi(out.size() - (i - from), 1))
		var way := __by_bank(course[from], course[to], sea, drawn)
		if way.is_empty() or length_of(way) > length_of(course.slice(from, to + 1)) * DETOUR:
			way = course.slice(from, to + 1)
		out.append_array(way.slice(1))
		i = to
	return out


static func __leg_of(course: PackedVector2Array, p: Vector2) -> int:
	var best := INF
	var out := 0
	for i in course.size() - 1:
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, course[i], course[i + 1]))
		if d < best:
			best = d
			out = i
	return out


static func __by_bank(a: Vector2, b: Vector2, sea: Image, drawn: Rivers) -> PackedVector2Array:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(Vector2i(a), Vector2i.ZERO).expand(Vector2i(b)).grow(FINE_BOX).intersection(Rect2i(Vector2i.ZERO, sea.get_size()))
	grid.region = Rect2i(grid.region.position * FINE, grid.region.size * FINE)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var ends: Array[Vector2i] = [Vector2i(a * FINE), Vector2i(b * FINE)]
	for y in range(grid.region.position.y, grid.region.end.y):
		for x in range(grid.region.position.x, grid.region.end.x):
			var c := Vector2i(x, y)
			if __depth(sea, c / FINE) > 0 and not c in ends:
				grid.set_point_solid(c)
				continue
			var edge := drawn.edge((Vector2(c) + Vector2(0.5, 0.5)) / FINE).x
			grid.set_point_weight_scale(c, WADE_COST if edge < BANK else (BANK_COST if edge < BANK * 2.0 else 1.0))
	var cells := grid.get_id_path(ends[0], ends[1])
	if cells.is_empty():
		return PackedVector2Array()
	var out := PackedVector2Array([a])
	for k in range(FINE, cells.size() - FINE + 1, FINE):
		out.append(((Vector2(cells[k]) + Vector2(0.5, 0.5)) / FINE).snapped(Vector2.ONE * 0.01))
	out.append(b)
	return out


## `courses` with every stretch over the sea led round by land, through the same `towns` (their
## points) as before. Where they meet at sea they meet on the nearest land instead.
static func mended(courses: Array, sea: Image, rivers: Array, steps: int, towns: Dictionary) -> Array:
	var used: Dictionary = {}  # point -> how many courses meet there
	for course: PackedVector2Array in courses:
		for p in course:
			used[p] = int(used.get(p, 0)) + 1
	var moved: Dictionary = {}
	for p: Vector2 in used:
		if int(used[p]) > 1 and not towns.has(p) and __depth(sea, Vector2i(p)) > 0:
			moved[p] = __ashore(p, sea)
	var river_px: Dictionary = {}
	for river: PackedVector2Array in rivers:
		for i in river.size() - 1:
			for k in ceili(river[i].distance_to(river[i + 1])) + 1:
				river_px[Vector2i(river[i].move_toward(river[i + 1], k))] = true
	var joints := towns.duplicate()
	for p: Vector2 in used:
		if int(used[p]) > 1:
			joints[moved.get(p, p)] = true
	var out: Array = []
	for course: PackedVector2Array in courses:
		var line := course.duplicate()
		for i in line.size():
			line[i] = moved.get(line[i], line[i])
		for t in TRIES:
			var next := __round(line, sea, river_px, joints, towns, steps, SHORE + t)
			if next == line:
				break
			line = next
		out.append(line)
	return out


## How far the drawn curve of `course` runs over the sea, its harbours left out.
static func over_sea(course: PackedVector2Array, sea: Image, steps: int, towns: Dictionary) -> float:
	return __wet(course, sea, steps, towns).size() * 0.5


static func length_of(course: PackedVector2Array) -> float:
	var out := 0.0
	for i in course.size() - 1:
		out += course[i].distance_to(course[i + 1])
	return out


## The spots of the drawn curve, half a px apart, where the map cuts it for the sea (Map3DLayerRoads.sea_test).
static func __wet(course: PackedVector2Array, sea: Image, steps: int, towns: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var harbours: Array = Array(course).filter(func(p: Vector2) -> bool: return towns.has(p))
	var curve := MapGeometry.smooth_open(course, steps)
	for i in curve.size() - 1:
		var long := curve[i].distance_to(curve[i + 1])
		var n := maxi(ceili(long * 2.0), 1)
		for k in n:
			var p := curve[i].lerp(curve[i + 1], float(k) / n)
			if __depth(sea, Vector2i(p)) > 0 and not harbours.any(func(at: Vector2) -> bool: return at.distance_to(p) < LANDING):
				out.append(p)
	return out


static func __depth(sea: Image, px: Vector2i) -> int:
	return sea.get_pixel(clampi(px.x, 0, sea.get_width() - 1), clampi(px.y, 0, sea.get_height() - 1)).r8


## The land nearest `p`, SHORE from the water where there is such a spot not much farther.
static func __ashore(p: Vector2, sea: Image) -> Vector2:
	var reach := __depth(sea, Vector2i(p)) + SHORE + 2
	var out := p
	var best := INF
	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			var c := Vector2i(p) + Vector2i(x, y)
			if __depth(sea, c) > 0:
				continue
			var spot := Vector2(c) + Vector2(0.5, 0.5)
			var far := spot.distance_to(p) + __sides_wet(sea, c, SHORE) * SHORE
			if far < best:
				best = far
				out = spot
	return out


## On how many of its four sides `c` has water `shore` px away.
static func __sides_wet(sea: Image, c: Vector2i, shore: int) -> int:
	var out := 0
	for d: Vector2i in [Vector2i(shore, 0), Vector2i(-shore, 0), Vector2i(0, shore), Vector2i(0, -shore)]:
		if __depth(sea, c + d) > 0:
			out += 1
	return out


## `course` with the ways round its wet stretches put in, as it was where there is none.
static func __round(course: PackedVector2Array, sea: Image, river_px: Dictionary, joints: Dictionary, towns: Dictionary,
		steps: int, shore: int) -> PackedVector2Array:
	var wet := __wet(course, sea, steps, towns)
	if wet.is_empty():
		return course
	var bad: Array[bool] = []
	bad.resize(course.size() - 1)
	bad.fill(false)
	for p in wet:
		var best := INF
		var at := 0
		for i in course.size() - 1:
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, course[i], course[i + 1]))
			if d < best:
				best = d
				at = i
		bad[at] = true
	var out := PackedVector2Array([course[0]])
	var i := 0
	while i < course.size() - 1:
		if not bad[i]:
			out.append(course[i + 1])
			i += 1
			continue
		var from := i
		while from > 0 and not joints.has(course[from]) and __depth(sea, Vector2i(course[from])) > 0:
			from -= 1
		var to := i + 1
		# on to dry land, but never past a point where others join
		while to < course.size() - 1 and not joints.has(course[to]) and (bad[to] or __depth(sea, Vector2i(course[to])) > 0):
			to += 1
		out.resize(maxi(out.size() - (i - from), 1))
		var way := __by_land(course[from], course[to], sea, river_px, shore)
		var straight := length_of(course.slice(from, to + 1))
		if way.is_empty() or length_of(way) > straight * DETOUR:
			way = course.slice(from, to + 1)
		out.append_array(way.slice(1))
		i = to
	return out


static func __by_land(a: Vector2, b: Vector2, sea: Image, river_px: Dictionary, shore: int) -> PackedVector2Array:
	var box := Rect2i(Vector2i(a), Vector2i.ZERO).expand(Vector2i(b)).grow(BOX).intersection(Rect2i(Vector2i.ZERO, sea.get_size()))
	var grid := AStarGrid2D.new()
	grid.region = box
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var ends: Array[Vector2i] = [Vector2i(a), Vector2i(b)]
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			var c := Vector2i(x, y)
			if __depth(sea, c) > 0 and not c in ends:
				grid.set_point_solid(c)
				continue
			var at_end := mini((c - ends[0]).length_squared(), (c - ends[1]).length_squared()) <= STEP * STEP
			var cost := RIVER_COST if river_px.has(c) and not at_end else 1.0
			grid.set_point_weight_scale(c, cost + SHORE_COST * __sides_wet(sea, c, shore))
	# a harbour's own px can lie in the water: the first land beside it is its landing
	for end: Vector2i in ends:
		for y in range(-1, 2):
			for x in range(-1, 2):
				if __depth(sea, end) > 0 and __depth(sea, end + Vector2i(x, y)) == 1 and grid.is_in_boundsv(end + Vector2i(x, y)):
					grid.set_point_solid(end + Vector2i(x, y), false)
	var cells := grid.get_id_path(ends[0], ends[1])
	if cells.is_empty():
		return PackedVector2Array()
	var out := PackedVector2Array([a])
	for k in range(STEP, cells.size() - STEP + 1, STEP):
		out.append(Vector2(cells[k]) + Vector2(0.5, 0.5))
	out.append(b)
	return out


static func __num(v: float) -> String:
	return str(int(v)) if v == floorf(v) else String.num(v, 2)
