class_name RoadGraph
extends RefCounted
## The pack's land routes as one network:
## roads and trails, their polyline vertices snapped to a courier_graph_snap_px
## grid and merged into nodes. The routes join each other MID-LINE, so by
## their burg endpoints alone the network falls into dozens of pieces; by
## shared vertices 97% of it is one. Positions are the pack's whole METRES
## (MapCoords.pack_to_metres); an edge's cost is its clear-road metres x 1000, so a metre of
## road on the plain costs 1000. Cached per pack, forgotten by load_map.
## The COURIER's network (courier_of_pack) adds the pack's
## rivers (kind "river", at road_speed's river pace) and sends every edge over
## ground too steep for a horse round it (MarchPath, water open): the detour
## rides as offroad / sea stretches, its cost their sum. The drawn network
## (of_pack: trade, the war economy) stays as drawn.
## Weather is not in the cost: the route is chosen once, on the static
## network; the weather changes the pace along it day by day.

const RIVER := "river"
## The kinds of a stretch off the network: across country, or over open water.
const ACROSS := ["offroad", "sea"]

var nodes: Array[Vector2i] = []
var edges: Array = []


static func of_pack(repo: DataRepository) -> RoadGraph:
	var kept := repo.derived_cache.bucket(&"road_graph")
	if not kept.has("roads"):
		kept["roads"] = build(repo, repo.routes)
	return kept["roads"]


## The courier's network: the routes, then the rivers, every edge over
## ground too steep gone round (the water-open grid of MarchPath).
static func courier_of_pack(repo: DataRepository) -> RoadGraph:
	var kept := repo.derived_cache.bucket(&"road_graph")
	var key := "courier:%d:%d" % [int(repo.bal("army_max_slope")), int(repo.bal("army_march_grid_px"))]
	if not kept.has(key):
		kept[key] = build(repo, repo.routes, repo.rivers, MarchPath.of_pack(repo, true))
	return kept[key]


static func build(repo: DataRepository, routes: Dictionary, rivers: Dictionary = {},
		grid: MarchPath = null) -> RoadGraph:
	var g := new()
	var snap := maxf(repo.bal("courier_graph_snap_px"), 0.001)
	var index: Dictionary = {}
	var codes := routes.keys()
	codes.sort()
	for code in codes:
		var r: Dictionary = routes[code]
		var group := String(r.get("group", ""))
		if not MapTerrain.ROAD_GROUPS.has(group):
			continue
		g._add_line(repo, index, snap, r["polyline"], String(MapTerrain.ROAD_GROUPS[group]), grid)
	var river_codes := rivers.keys()
	river_codes.sort()
	for code in river_codes:
		g._add_line(repo, index, snap, (rivers[code] as Dictionary)["polyline"], RIVER, grid)
	return g


func _add_line(repo: DataRepository, index: Dictionary, snap: float, polyline: PackedVector2Array,
		kind: String, grid: MarchPath) -> void:
	var prev := -1
	for p: Vector2 in polyline:
		var key := Vector2i(roundi(p.x / snap), roundi(p.y / snap))
		var id: int = index.get(key, -1)
		if id < 0:
			id = nodes.size()
			index[key] = id
			nodes.append(MapCoords.pack_to_metres(repo, p))
			edges.append([])
		if prev >= 0 and prev != id:
			_link(repo, prev, id, kind, grid)
		prev = id


static func factor_permille(repo: DataRepository, kind: String) -> int:
	return maxi(1, int(repo.road_speed.get(kind, 1000)))


## The height tier's per mille at a point in metres; 1000 off the land.
static func tier_permille(repo: DataRepository, at_m: Vector2) -> int:
	var cell := MapEconomy.cell_at(repo, MapCoords.metres_to_pack(repo, Vector2i(at_m)))
	if not repo.cells.has(cell):
		return 1000
	var tier := Elevation.tier_of(repo, float(repo.cells[cell]["height"])).tier
	return maxi(1, int(repo.road_speed.get("tier_" + tier, 1000)))


## Clear-road metres a stretch takes, rounded up: length x 10^9 / factor,
## the factor a product of per-milles out of 10^9 (segment x tier x weather).
static func stretch_need(length_m: int, factor: int) -> int:
	var f := maxi(1, factor)
	@warning_ignore("integer_division")  # rounded up, whole metres
	return (length_m * 1_000_000_000 + f - 1) / f


func _link(repo: DataRepository, a: int, b: int, kind: String, grid: MarchPath = null) -> void:
	var length := int(round(Vector2(nodes[a]).distance_to(Vector2(nodes[b]))))
	var mid := (Vector2(nodes[a]) + Vector2(nodes[b])) * 0.5
	# cost units: clear-road metres x 1000, the weather held at 1000‰
	var cost := stretch_need(length, factor_permille(repo, kind) * tier_permille(repo, mid) * 1000) * 1000
	var via: Array = []   # the way round too-steep ground: [x_m, y_m, kind] each, ending on b
	if grid != null:
		var ca := grid.cell_of(nodes[a])
		var cb := grid.cell_of(nodes[b])
		if not grid.clear(nodes[a], nodes[b], [ca, cb]):
			var corners := grid.road(nodes[a], nodes[b])
			if corners.size() > 1:   # one corner back: no way round, the drawn edge stays
				via = _pieces(repo, grid, nodes[a], corners)
				length = 0
				cost = 0
				var at := nodes[a]
				for q: Array in via:
					var to := Vector2i(int(q[0]), int(q[1]))
					var len_i := int(round(Vector2(at).distance_to(Vector2(to))))
					length += len_i
					cost += _stretch_cost(repo, String(q[2]), at, to, len_i)
					at = to
	for e: Array in edges[a]:
		if int(e[0]) == b:
			if cost < int(e[3]):
				_set_edge(e, length, kind, cost, via)
				for f: Array in edges[b]:
					if int(f[0]) == a:
						_set_edge(f, length, kind, cost, _reversed(nodes[a], via))
			return
	edges[a].append([b, length, kind, cost, via])
	edges[b].append([a, length, kind, cost, _reversed(nodes[a], via)])


## A stretch's cost units: its need (kind pace x the tier where it starts, none
## on water) in clear-road metres x 1000.
static func _stretch_cost(repo: DataRepository, kind: String, from: Vector2i, to: Vector2i, length: int) -> int:
	var tier := 1000 if kind == "sea" else tier_permille(repo, (Vector2(from) + Vector2(to)) * 0.5)
	return stretch_need(length, factor_permille(repo, kind) * tier * 1000) * 1000


## The same way walked from its far end: the points before each end, each
## carrying the kind of the stretch it now closes.
static func _reversed(start: Vector2i, via: Array) -> Array:
	var out: Array = []
	for i in range(via.size() - 1, -1, -1):
		var p: Vector2i = start if i == 0 else Vector2i(int(via[i - 1][0]), int(via[i - 1][1]))
		out.append([p.x, p.y, String(via[i][2])])
	return out


static func _set_edge(e: Array, length: int, kind: String, cost: int, via: Array) -> void:
	e[1] = length
	e[2] = kind
	e[3] = cost
	e[4] = via


static func leg_kind(repo: DataRepository, a: Vector2i, b: Vector2i) -> String:
	var step := maxf(repo.bal("courier_sea_sample_km") * 1000.0, 1.0)
	var length := Vector2(a).distance_to(Vector2(b))
	for i in range(1, int(length / step) + 1):
		var p := Vector2(a).lerp(Vector2(b), float(i) * step / length)
		if MapEconomy.cell_at(repo, MapCoords.metres_to_pack(repo, Vector2i(p))) < 0:
			return "sea"
	return "offroad"


## The stretches of a leg off the network, [x_m, y_m, kind] each: round
## ground a horse cannot climb (the open grid's road), water at "sea" pace,
## land "offroad". No grid: one straight leg, "sea" when sampled off the land.
static func across(repo: DataRepository, grid: MarchPath, a: Vector2i, b: Vector2i) -> Array:
	if grid == null:
		return [[b.x, b.y, leg_kind(repo, a, b)]]
	return _pieces(repo, grid, a, grid.road(a, b))


## `corners` (the road after `from`) as stretches, each straight piece cut
## where it enters or leaves water.
static func _pieces(_repo: DataRepository, grid: MarchPath, from: Vector2i, corners: Array) -> Array:
	var out: Array = []
	var at := from
	for c: Vector2i in corners:
		for run: Array in grid.water_runs(at, c):
			var p: Vector2i = run[0]
			out.append([p.x, p.y, "sea" if bool(run[1]) else "offroad"])
		at = c
	return out


## The node nearest a point, the lowest id on a tie; among `reached` only
## (a shortest() dist array: -1 = unreached) when one is given. -1 if none.
## The squares round the point are read ring by ring, until no node of the next
## ring can be nearer than the best: every courier and supply road asks this twice.
func nearest(at_m: Vector2i, reached: Array = []) -> int:
	if _squares.is_empty():
		for id in nodes.size():
			var square := _square_of(nodes[id])
			_squares.get_or_add(square, []).append(id)
			_extent = Rect2i(square, Vector2i.ONE) if id == 0 else _extent.merge(Rect2i(square, Vector2i.ONE))
	var best := -1
	var best_d := INF
	var here := _square_of(at_m)
	var last := maxi(maxi(here.x - _extent.position.x, _extent.end.x - 1 - here.x),
		maxi(here.y - _extent.position.y, _extent.end.y - 1 - here.y))
	for ring in range(0, last + 1):
		var clear_m := float(ring - 1) * SQUARE_M   # no node of this ring stands nearer than this
		if best >= 0 and clear_m > 0.0 and clear_m * clear_m > best_d * 1.001:   # the margin: Vector2 rounds
			break
		for y in range(maxi(here.y - ring, _extent.position.y), mini(here.y + ring, _extent.end.y - 1) + 1):
			var edge := absi(y - here.y) == ring
			for x in range(here.x - ring, here.x + ring + 1, 1 if edge else maxi(1, 2 * ring)):
				for id: int in _squares.get(Vector2i(x, y), []):
					if not reached.is_empty() and int(reached[id]) < 0:
						continue
					var d := Vector2(nodes[id]).distance_squared_to(Vector2(at_m))
					if d < best_d or (d == best_d and id < best):
						best_d = d
						best = id
	return best


const SQUARE_M := 25000
var _squares: Dictionary = {}   # Vector2i square -> the ids of its nodes, made at the first nearest()
var _extent := Rect2i()         # the squares that hold any


static func _square_of(at_m: Vector2i) -> Vector2i:
	return Vector2i(floori(float(at_m.x) / SQUARE_M), floori(float(at_m.y) / SQUARE_M))


## Dijkstra from one node (ties by id). A graph never changes once built, so
## each start's tree is run ONCE and kept (the month's supply plan would run it
## afresh every time); the tree is shared, so its arrays are read-only.
func shortest(from_id: int) -> Dictionary:
	if _trees.has(from_id):
		return _trees[from_id]
	var tree := _dijkstra(from_id)
	(tree["dist"] as Array).make_read_only()
	(tree["prev"] as Array).make_read_only()
	tree.make_read_only()
	_trees[from_id] = tree
	return tree


## Trees run so far by shortest(), {start id: tree}, and how many (a test seam).
var _trees: Dictionary = {}
var dijkstra_runs := 0


func _dijkstra(from_id: int) -> Dictionary:
	dijkstra_runs += 1
	var n := nodes.size()
	var dist: Array[int] = []
	var prev: Array[int] = []
	dist.resize(n)
	dist.fill(-1)
	prev.resize(n)
	prev.fill(-1)
	if from_id < 0 or from_id >= n:
		return {"dist": dist, "prev": prev}
	# The nodes to walk from, each -(cost x n + id), sorted: the cheapest (the lowest id on
	# a tie) is the last. The engine's own search and insert, not a heap in script.
	var queue := PackedInt64Array([-from_id])
	dist[from_id] = 0
	while not queue.is_empty():
		var key := -queue[queue.size() - 1]
		queue.resize(queue.size() - 1)
		@warning_ignore("integer_division")  # the cost packed above the id
		var d := key / n
		var u := key % n
		if d != dist[u]:
			continue
		for e: Array in edges[u]:
			var v := int(e[0])
			var nd := d + int(e[3])
			if dist[v] < 0 or nd < dist[v]:
				dist[v] = nd
				prev[v] = u
				queue.insert(queue.bsearch(-(nd * n + v)), -(nd * n + v))
	return {"dist": dist, "prev": prev}


## The waypoints from the tree's start to `goal`, each [x_m, y_m, kind of the
## edge into it]; the start node itself is not included.
func route(tree: Dictionary, goal: int) -> Array:
	var prev: Array = tree["prev"]
	var chain: Array[int] = []
	var at := goal
	while at >= 0:
		chain.push_front(at)
		at = int(prev[at])
	var out: Array = []
	for i in range(1, chain.size()):
		var e := _edge_between(chain[i - 1], chain[i])
		if e.is_empty() or (e[4] as Array).is_empty():
			out.append([nodes[chain[i]].x, nodes[chain[i]].y, String(e[2]) if not e.is_empty() else "offroad"])
		else:
			out.append_array((e[4] as Array).duplicate(true))
	return out


func _kind_between(u: int, v: int) -> String:
	var e := _edge_between(u, v)
	return String(e[2]) if not e.is_empty() else "offroad"


func _edge_between(u: int, v: int) -> Array:
	for e: Array in edges[u]:
		if int(e[0]) == v:
			return e
	return []


## The waypoints from one point to another, [x_m, y_m, kind] each (the kind
## of the stretch INTO it): across country to the nearest road node, the
## courier network's fastest route (roads, trails and rivers, gone round
## ground too steep) to the reached node nearest the target, across country
## (water open, at sea pace) to the target; the off-network legs go round
## scarps by MarchPath's water-open grid. Farther than
## courier_offroad_max_km from any node: one such leg.
static func ride_between(repo: DataRepository, from_px: Vector2, to_px: Vector2) -> Array:
	var a := MapCoords.pack_to_metres(repo, from_px)
	var b := MapCoords.pack_to_metres(repo, to_px)
	var g := courier_of_pack(repo)
	var grid := MarchPath.of_pack(repo, true)
	var reach := float(repo.bal("courier_offroad_max_km")) * 1000.0
	var start := g.nearest(a)
	if start < 0 or Vector2(a).distance_to(Vector2(g.nodes[start])) > reach:
		return across(repo, grid, a, b)
	var tree := g.shortest(start)
	var goal := g.nearest(b, tree["dist"])
	# a start ON the network (the capital is a road node) takes no leg to itself
	var way: Array = [] if g.nodes[start] == a else across(repo, grid, a, g.nodes[start])
	way.append_array(g.route(tree, goal))
	way.append_array(across(repo, grid, g.nodes[goal], b))
	return way
