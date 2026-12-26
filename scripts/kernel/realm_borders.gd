class_name RealmBorders
extends RefCounted
## What the borders look like while who holds what stays as it is: each kingdom's outline, its pins
## and seams, and each province's loops.
##
## Provinces tile their kingdom exactly (the importer checks that every state cell carries one),
## so a kingdom's live border is the merge of the loops of the provinces it
## currently holds — drop every edge two of its own provinces share and the
## internal seams disappear, leaving the outline.
##
## It is made of the repository and of the two maps that say what has moved, copied, and keeps what
## it has worked out. So it never reads a state, and one made on the main thread may be handed to
## another and read there (Map3DBorderDraft). Kernel-pure: no Nodes, no RNG, no wall clock.

var __repo: DataRepository
## Province -> the kingdom that holds it, and manor -> its province, where they are not the pack's.
var __province_owner: Dictionary
var __manor_province: Dictionary
## By kingdom.
var __outlines: Dictionary = {}
var __seams: Dictionary = {}
var __pins: Dictionary = {}


func _init(repo: DataRepository, province_owner: Dictionary, manor_province: Dictionary) -> void:
	__repo = repo
	__province_owner = province_owner.duplicate()
	__manor_province = manor_province.duplicate()


## The borders as they are now, kept on the state (StateCache, bucket &"realm_borders") until
## something they depend on moves: the repository, who holds each province, and (a manor annexed
## across the border reshapes two provinces without moving either) which province each manor lies
## in. So a transfer or an annexation needs no call to drop them.
static func of(repo: DataRepository, state: GameState) -> RealmBorders:
	var kept := StateCache.of(state, &"realm_borders")
	var version := hash([repo.get_instance_id(), 0 if state == null else state.province_owner.hash(),
		0 if state == null else state.manor_province.hash()])
	if kept.get("version", null) != version:
		kept["version"] = version
		kept["borders"] = now(repo, state)
	return kept["borders"]


## The borders as they are now, the caller's own to keep or to hand to a thread. No state: the pack's.
static func now(repo: DataRepository, state: GameState) -> RealmBorders:
	if state == null:
		return RealmBorders.new(repo, {}, {})
	return RealmBorders.new(repo, state.province_owner, state.manor_province)


## The kingdoms that have a border: those that hold a province, in the pack's order.
func realms() -> Array[String]:
	if __repo.province_borders.is_empty():
		var out: Array[String] = []
		out.assign(__repo.borders.keys())
		return out
	return MapOwnership.holders_in(__repo, __province_owner)


## A kingdom's border as closed loops in native map coordinates — the merge
## of the loops of the provinces it holds. Falls back to the pack's own
## borders.csv loops when the pack ships no province outlines, so an older
## pack still draws.
func outline_of(kingdom_code: String) -> Array:
	if __outlines.has(kingdom_code):
		return __outlines[kingdom_code]
	var loops: Array = []
	if __repo.province_borders.is_empty():
		loops = __repo.borders.get(kingdom_code, [])
	else:
		loops = __merge_loops(__held_loops(kingdom_code))
	__outlines[kingdom_code] = loops
	return loops


## The seams inside a kingdom: every edge walked by
## exactly two of the loops of the provinces it holds NOW, as one two-point
## segment each — the province view draws them dashed. The outline's edges
## are walked once and never appear here, so a conquered province's former
## seams vanish from its old owner and it draws none against new neighbours
## until it shares an owner with them. Cached beside the outlines.
func seams_of(kingdom_code: String) -> Array:
	if __seams.has(kingdom_code):
		return __seams[kingdom_code]
	var counted := __count_edges(__held_loops(kingdom_code))
	var out: Array = []
	for e in counted["order"]:
		if int(counted["count"][e]) == 2:
			out.append(PackedVector2Array([counted["point"][e[0]], counted["point"][e[1]]]))
	__seams[kingdom_code] = out
	return out


## Per loop of outline_of, 1 where the ring meets a junction: three or more
## kingdoms meet there, or the kingdoms along the ring change there (a border
## reaching the coast, or a third realm). Pinning these makes both kingdoms
## that share an edge smooth it the same way (MapGeometry.smooth_closed_through).
func outline_pins(kingdom_code: String) -> Array:
	if __pins.has(kingdom_code):
		return __pins[kingdom_code]
	var owners := {}  # __key(point) -> {kingdom: true}
	for code in realms():
		for loop: PackedVector2Array in outline_of(code):
			for pt in loop:
				var key := __key(pt)
				if not owners.has(key):
					owners[key] = {}
				owners[key][code] = true
	var out: Array = []
	for loop: PackedVector2Array in outline_of(kingdom_code):
		var n := loop.size()
		var pins := PackedByteArray()
		pins.resize(n)
		for i in n:
			var here: Dictionary = owners.get(__key(loop[i]), {})
			var before: Dictionary = owners.get(__key(loop[(i - 1 + n) % n]), {})
			var after: Dictionary = owners.get(__key(loop[(i + 1) % n]), {})
			var edge_in := __shared(here, before)
			var edge_out := __shared(here, after)
			pins[i] = 1 if here.size() >= 3 or edge_in != edge_out else 0
		out.append(pins)
	__pins[kingdom_code] = out
	return out


## The kingdoms two neighbouring points of a ring have in common, sorted.
static func __shared(a: Dictionary, b: Dictionary) -> Array:
	var out: Array = []
	for k in a:
		if b.has(k):
			out.append(k)
	out.sort()
	return out


## The loops of every province a kingdom holds, in pack order so the result is stable.
func __held_loops(kingdom_code: String) -> Array:
	var out: Array = []
	for code: String in __repo.provinces:
		if MapOwnership.holder_in(__repo, __province_owner, code) == kingdom_code:
			out.append_array(province_loops(code))
	return out


## A province's outline NOW: the pack's loops, with the
## outline of every manor annexed into it added and of every manor annexed
## out of it cut away. Cells share the provinces' exact vertices, so the
## merge by edge parity makes a border cell a bump on the province that took
## it and a notch in the one that lost it. The pack's loops when nothing
## touching the province has moved.
func province_loops(code: String) -> Array:
	var pack: Array = __repo.province_borders.get(code, [])
	if __manor_province.is_empty():
		return pack
	var extra: Array = []
	for key: String in __manor_province:
		var cell := int(key)
		var to := String(__manor_province[key])
		var from := __repo.manor(cell).province_code
		if to != code and from != code:
			continue
		var row: Dictionary = __repo.cells.get(cell, {})
		if row.is_empty():
			continue
		extra.append(MapEconomy.cell_polygon(__repo, row))
	if extra.is_empty():
		return pack
	return __merge_loops(pack + extra)


## Merge closed loops into the outline of their union: an edge walked by two
## of the loops is an internal seam between two provinces of the same owner,
## so it is dropped; what remains is chained back into closed rings.
##
## Loops share exact vertex coordinates (they come from the same Azgaar
## mesh), so edges are matched on their quantised endpoints rather than by
## identity.
static func __merge_loops(loops: Array) -> Array:
	var counted := __count_edges(loops)
	var edge_count: Dictionary = counted["count"]
	var edge_order: Array = counted["order"]
	var point_of: Dictionary = counted["point"]
	# Adjacency over the edges walked an odd number of times — the union's boundary.
	var adjacent: Dictionary = {}
	var boundary: Array = []
	for e in edge_order:
		# An ODD count is the boundary: once for two provinces' seam-free
		# union, and three times where an annexed cell's edge meets both.
		if int(edge_count[e]) % 2 != 1:
			continue
		boundary.append(e)
		for v in [e[0], e[1]]:
			if not adjacent.has(v):
				adjacent[v] = []
			(adjacent[v] as Array).append(e)
	var used: Dictionary = {}
	var out: Array = []
	for start in boundary:
		if used.has(start):
			continue
		var ring := PackedVector2Array()
		var e = start
		var v = e[0]
		while true:
			used[e] = true
			ring.append(point_of[v])
			v = e[1] if e[0] == v else e[0]
			var next_edge = null
			for cand in (adjacent[v] as Array):
				if not used.has(cand):
					next_edge = cand
					break
			if next_edge == null:
				break
			e = next_edge
		if ring.size() >= 3:
			out.append(ring)
	return out


## How many loops walk each undirected edge, in first-seen order, with a
## representative point per vertex key. Once = the union's boundary, twice
## = a seam between two provinces of the same owner.
static func __count_edges(loops: Array) -> Dictionary:
	var edge_count: Dictionary = {}
	var edge_order: Array = []
	var point_of: Dictionary = {}
	for loop: PackedVector2Array in loops:
		for i in loop.size():
			var a := __key(loop[i])
			var b := __key(loop[(i + 1) % loop.size()])
			if a == b:
				continue
			point_of[a] = loop[i]
			point_of[b] = loop[(i + 1) % loop.size()]
			var e := __edge(a, b)
			if edge_count.has(e):
				edge_count[e] = int(edge_count[e]) + 1
			else:
				edge_count[e] = 1
				edge_order.append(e)
	return {"count": edge_count, "order": edge_order, "point": point_of}


## Vertex identity: Azgaar coordinates carry two decimals, so a hundredth of
## a native pixel is well below the mesh's own resolution and two provinces
## meeting at a vertex always agree on this key.
static func __key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * 100.0), roundi(p.y * 100.0))


## Undirected edge, smaller endpoint first, so the two provinces sharing it
## produce the same key.
static func __edge(a: Vector2i, b: Vector2i) -> Array:
	if a.x < b.x or (a.x == b.x and a.y <= b.y):
		return [a, b]
	return [b, a]
