class_name MarchClearance
extends RefCounted
## The geometry of unit clearance (spec docs/superpowers/specs/2026-10-14-unit-
## clearance-and-scouting-design.md §a, §b): every land unit is a disc whose
## radius is its arm's (`data/army/army_clearance.csv`); two units' centres stay
## at least D = r_a + r_b apart. Every function takes D per blocker, and works
## on the disc of D + 1 (the metre's margin that whole-metre rounding cannot eat).
## Pure whole-metre geometry: where a march first comes within C of a unit
## (`first_entry`), the halt point in front of it (`halt_point`), and the way
## round a clump of units (`detour`: an octagon round each, their convex hull,
## the shorter side of it, the right side on a tie). No random number, no state.
## The rule that applies it reads the state: who blocks (`clearance_blockers`,
## `ahead_blockers`, `hostile`) and what a walking column does about them
## (`clearance`); ArmyMarch acts on the answer.

## The octagon's corners, east first and on round to the south (y down): their
## signs on the two axes; a corner is round(R8 * these) from the centre.
const _DIRS := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
const _TOL := 1e-9


## The octagon's radius: ceil(D / cos 22.5 degrees) + 1, so every edge stands
## more than D from the centre even where a whole-metre stop rounds it.
static func r8(d: int) -> int:
	return int(ceil(float(d) / cos(deg_to_rad(22.5)))) + 1


## The eight corners of the octagon round `q` for clearance `d`; the diagonal
## corners round UP.
static func octagon(q: Vector2i, d: int) -> Array:
	var r := r8(d)
	var diag := int(ceil(float(r) * sqrt(0.5)))
	var out: Array = []
	for dir: Vector2i in _DIRS:
		var k := diag if dir.x != 0 and dir.y != 0 else r
		out.append(q + Vector2i(dir.x * k, dir.y * k))
	return out


## The convex hull of `points` (monotone chain, whole numbers, collinear points
## dropped), starting at the lowest x (then y).
static func hull(points: Array) -> Array:
	var pts := points.duplicate()
	pts.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
	var uniq: Array = []
	for p: Vector2i in pts:
		if uniq.is_empty() or uniq[uniq.size() - 1] != p:
			uniq.append(p)
	if uniq.size() < 3:
		return uniq
	var lower: Array = []
	for p: Vector2i in uniq:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], p) <= 0:
			lower.pop_back()
		lower.append(p)
	var upper: Array = []
	for i in range(uniq.size() - 1, -1, -1):
		var p: Vector2i = uniq[i]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], p) <= 0:
			upper.pop_back()
		upper.append(p)
	lower.pop_back()
	upper.pop_back()
	return lower + upper


## (b - o) x (p - o) in whole numbers.
static func _cross(o: Vector2i, b: Vector2i, p: Vector2i) -> int:
	return (b.x - o.x) * (p.y - o.y) - (b.y - o.y) * (p.x - o.x)


## The hull round the octagons of `centres` (`ds[i]` the clearance to centre i).
static func hull_of(centres: Array, ds: Array) -> Array:
	var pts: Array = []
	for i in centres.size():
		pts.append_array(octagon(centres[i], int(ds[i])))
	return hull(pts)


## Whether `p` lies in the hull (its edge included).
static func in_hull(h: Array, p: Vector2i) -> bool:
	if h.size() < 3:
		return false
	for i in h.size():
		if _cross(h[i], h[(i + 1) % h.size()], p) < 0:
			return false
	return true


## The indices of `centres` that make a clump with `first`: every centre whose
## octagon touches a member's (the centres within r8 + r8 of each other),
## transitively, but none further than `limit_m` from the first (a whole host
## strung out along a road is not ONE obstacle; the later passes take the rest)
## (ascending order).
static func clump(first: int, centres: Array, ds: Array, limit_m := 1 << 30) -> Array:
	var members := {first: true}
	var cap2 := limit_m * limit_m
	var grew := true
	while grew:
		grew = false
		for i in centres.size():
			if members.has(i) or dist2(centres[i], centres[first]) > cap2:
				continue
			for m: int in members:
				var reach := r8(int(ds[i])) + r8(int(ds[m]))
				var d: Vector2i = centres[i] - centres[m]
				if d.x * d.x + d.y * d.y <= reach * reach:
					members[i] = true
					grew = true
					break
	var out := members.keys()
	out.sort()
	return out


## Squared distance in whole numbers.
static func dist2(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return d.x * d.x + d.y * d.y


## Where the segment a->b first comes within D + 1 of `q`: the smaller root of
## |a + t(b - a) - q| = D + 1 in [0, 1], rounded to whole metres and, were the
## rounding to leave it inside, stepped back along the path one metre at a time
## until it stands at least D + 1 away. `a` itself when the segment never
## enters the disc, or `a` is already inside it.
static func halt_point(a: Vector2i, b: Vector2i, q: Vector2i, pair: int) -> Vector2i:
	var c := pair + 1
	var t := _entry_t(a, b, q, c)
	if t < 0.0:
		return a
	var d := Vector2(b - a)
	var span_m := d.length()
	var way := d / span_m if span_m > 0.0 else Vector2.ZERO
	var along := t * span_m
	var p := Vector2i(int(round(float(a.x) + way.x * along)), int(round(float(a.y) + way.y * along)))
	var back := 0.0
	while dist2(p, q) < c * c and along - back > 0.0:
		back += 1.0
		var s := maxf(along - back, 0.0)
		p = Vector2i(int(round(float(a.x) + way.x * s)), int(round(float(a.y) + way.y * s)))
	return p


## The segment parameter at which a->b enters the disc (centre q, radius c) in
## [0, 1]; -1.0 when it does not. From a point already INSIDE the disc: 0.0 when
## the leg closes on the centre (it is stopped on the spot), -1.0 when it only
## walks away from it.
static func _entry_t(a: Vector2i, b: Vector2i, q: Vector2i, c: int) -> float:
	if dist2(a, q) < c * c:
		return 0.0 if (b.x - a.x) * (q.x - a.x) + (b.y - a.y) * (q.y - a.y) > 0 else -1.0
	# 64-bit scalars (a Vector2 is 32-bit and loses the tangent)
	var dx := float(b.x - a.x)
	var dy := float(b.y - a.y)
	var fx := float(a.x - q.x)
	var fy := float(a.y - q.y)
	var qa := dx * dx + dy * dy
	if qa <= 0.0:
		return -1.0
	var qb := 2.0 * (fx * dx + fy * dy)
	var qc := fx * fx + fy * fy - float(c) * float(c)
	var disc := qb * qb - 4.0 * qa * qc
	if disc <= 0.0:
		return -1.0   # a pass at exactly c touches, never enters
	var t := (-qb - sqrt(disc)) / (2.0 * qa)
	return t if t >= 0.0 and t <= 1.0 else -1.0


## The first disc a walk along `here` -> `path` enters: {index (into `centres`),
## leg (the index into `path` of the leg's end; the leg starts at `here` or the
## point before), at (the halt point, whole metres), dist (metres along the
## path to it)}; `ds[i]` is the clearance to centre i. {} when none is entered. Within one leg the disc entered at
## the smallest parameter wins, ties to the lower index.
static func first_entry(here: Vector2i, path: Array, centres: Array, ds: Array) -> Dictionary:
	var prev := here
	var walked := 0.0
	for i in path.size():
		var p: Vector2i = path[i]
		var best_t := 2.0
		var best := -1
		for k in centres.size():
			var t := _entry_t(prev, p, centres[k], int(ds[k]) + 1)
			if t >= 0.0 and t < best_t:
				best_t = t
				best = k
		if best >= 0:
			var at := halt_point(prev, p, centres[best], int(ds[best]))
			return {"index": best, "leg": i, "at": at, "dist": walked + Vector2(prev).distance_to(Vector2(at))}
		walked += Vector2(prev).distance_to(Vector2(p))
		prev = p
	return {}


## Where the segment a->b crosses the hull's edges: [{t, edge}] (the edge i runs
## h[i] -> h[i + 1]) in segment order.
static func _crossings(a: Vector2i, b: Vector2i, h: Array) -> Array:
	var out: Array = []
	var d := Vector2(b - a)
	for i in h.size():
		var u: Vector2i = h[i]
		var e := Vector2(h[(i + 1) % h.size()] - u)
		var den := d.x * e.y - d.y * e.x
		if absf(den) < _TOL:
			continue
		var w := Vector2(u - a)
		var t := (w.x * e.y - w.y * e.x) / den
		var s := (w.x * d.y - w.y * d.x) / den
		if t >= -_TOL and t <= 1.0 + _TOL and s >= -_TOL and s <= 1.0 + _TOL:
			out.append({"t": clampf(t, 0.0, 1.0), "edge": i})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return float(x["t"]) < float(y["t"]) or (float(x["t"]) == float(y["t"]) and int(x["edge"]) < int(y["edge"])))
	return out


static func _point_on(a: Vector2i, b: Vector2i, t: float) -> Vector2i:
	return Vector2i(int(round(float(a.x) + float(b.x - a.x) * t)), int(round(float(a.y) + float(b.y - a.y) * t)))


## The length of a polyline as the sum of its edges each rounded to whole metres.
static func length_of(pts: Array) -> int:
	var n := 0
	for i in range(1, pts.size()):
		n += int(round(Vector2(pts[i - 1]).distance_to(Vector2(pts[i]))))
	return n


## The way round the clump `centres` for a walk along `here` -> `path`: the
## hull's two sides between the path's first crossing E and last crossing X,
## the shorter by whole metres (a tie goes to the RIGHT hand: cross(X - E,
## v - E) > 0, +y heading east in the y-down frame), a side any of whose legs
## `leg_ok(a, b)` refuses given up for the other. Returns {kind "route", path
## (the whole new road: the points before E, E, the hull's corners, X, the
## points after X), entry E, exit X} or {kind "wait", at E} when both sides are
## closed (or the walk has no clean crossing: it starts inside the hull, `dist` 0);
## `dist` is the metres of the road up to E, where the column stands. `leg_ok` unset: every leg is open.
static func detour(here: Vector2i, path: Array, centres: Array, ds: Array, leg_ok := Callable(), hull_in := []) -> Dictionary:
	var h: Array = hull_in if not hull_in.is_empty() else hull_of(centres, ds)
	var n := h.size()
	var inside := in_hull(h, here)
	var first := {}
	var last := {}
	var first_leg := -1
	var last_leg := -1
	var prev := here
	var walked := 0.0
	var e_dist := 0.0
	for i in path.size():
		var cr := _crossings(prev, path[i], h)
		if not cr.is_empty():
			if first.is_empty():
				first = cr[0]
				first["a"] = prev
				first["b"] = path[i]
				first_leg = i
				e_dist = walked + Vector2(prev).distance_to(Vector2(_point_on(prev, path[i], float(first["t"]))))
			last = cr[cr.size() - 1]
			last["a"] = prev
			last["b"] = path[i]
			last_leg = i
		walked += Vector2(prev).distance_to(Vector2(path[i]))
		prev = path[i]
	if last.is_empty() or n < 3:
		return {"kind": "wait", "at": here, "dist": 0}
	var e_pt: Vector2i
	var i_e: int
	if inside:
		# the column stands inside the hull (a camp slot 1500 m from a unit, a
		# neighbour's octagon reaching it): it steps out by the nearest point of
		# the hull's edge and goes round from there
		var best := INF
		i_e = 0
		e_pt = here
		for i in n:
			var q := Geometry2D.get_closest_point_to_segment(Vector2(here), Vector2(h[i]), Vector2(h[(i + 1) % n]))
			var d := q.distance_to(Vector2(here))
			if d < best:
				best = d
				i_e = i
				e_pt = Vector2i(int(round(q.x)), int(round(q.y)))
		first_leg = 0
		e_dist = 0.0
	else:
		e_pt = _point_on(first["a"], first["b"], float(first["t"]))
		i_e = int(first["edge"])
	var x_pt := _point_on(last["a"], last["b"], float(last["t"]))
	var i_x := int(last["edge"])
	var fwd: Array = [e_pt]
	var back: Array = [e_pt]
	if i_e != i_x:
		var k := (i_e + 1) % n
		while true:
			fwd.append(h[k])
			if k == i_x:
				break
			k = (k + 1) % n
		k = i_e
		while true:
			back.append(h[k])
			if k == (i_x + 1) % n:
				break
			k = (k - 1 + n) % n
	fwd.append(x_pt)
	back.append(x_pt)
	fwd = MarchRoute.distinct(fwd)
	back = MarchRoute.distinct(back)
	var sides: Array = []
	for side: Array in [fwd, back]:
		sides.append({"pts": side, "len": length_of(side), "right": _rightness(e_pt, x_pt, side)})
	var order := [0, 1]
	var l0 := int(sides[0]["len"])
	var l1 := int(sides[1]["len"])
	if l1 < l0 or (l1 == l0 and int(sides[1]["right"]) > int(sides[0]["right"])):
		order = [1, 0]
	for k2: int in order:
		var s: Dictionary = sides[k2]
		if _open(s["pts"], leg_ok):
			var out: Array = path.slice(0, first_leg)
			out.append_array(s["pts"])
			out.append_array(path.slice(last_leg))
			return {"kind": "route", "path": MarchRoute.distinct(out), "entry": e_pt, "exit": x_pt}
	return {"kind": "wait", "at": e_pt, "dist": int(e_dist)}


## 1 when the side bulges to the right of E -> X (the farthest corner decides),
## else 0.
static func _rightness(e_pt: Vector2i, x_pt: Vector2i, side: Array) -> int:
	var best := 0
	var best_abs := -1
	for p: Vector2i in side:
		var cr := _cross(e_pt, x_pt, p)
		if absi(cr) > best_abs:
			best_abs = absi(cr)
			best = cr
	return 1 if best > 0 else 0


static func _open(side: Array, leg_ok: Callable) -> bool:
	if not leg_ok.is_valid():
		return true
	for i in range(1, side.size()):
		if not bool(leg_ok.call(side[i - 1], side[i])):
			return false
	return true

## The whole-metre place of `entry` written into the clearance's record (a unit
## that moved, settled or halted), when it is in the record.
static func _note_place(blockers: Dictionary, code: String, entry: Dictionary) -> void:
	if blockers.is_empty() or not (blockers["pos"] as Dictionary).has(code) or not entry.has("x_m"):
		return
	var at := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	blockers["pos"][code] = at
	blockers["moving"][code] = String(entry.get("order", ArmySystem.ORDER_STANDBY)) == ArmySystem.ORDER_MARCH
	var i := int((blockers["index"] as Dictionary)[code])
	(blockers["xs"] as Array)[i] = at.x
	(blockers["ys"] as Array)[i] = at.y


## The units that hold ground for clearance, in code order: every land unit
## with men under arms — the crown's, the foes', and the roster's others at
## their pack places — {codes, pos (code -> whole metres), r (code -> its
## clearance radius, ArmyGround.unit_radius), realm (code -> kingdom), side
## (code -> "crown" | "foe" | "other"), maxr, hostile (a cache of kingdom pairs
## at war)}. {} when the rule is off (army_clearance_on 0). A fleet holds none.
static func clearance_blockers(repo: DataRepository, state: GameState) -> Dictionary:
	if not ArmyGround.clearance_on(repo) or state == null:
		return {}
	var all := ArmySystem.roster(repo, state)
	var info := _unit_info(repo, state, all)
	var keys: Array = info["codes"]
	if not state.foes.is_empty():
		for f: Variant in state.foes:
			if not all.has(f):
				keys = keys + [f]
		keys.sort()
	var codes: Array = []
	var pos: Dictionary = {}
	var side: Dictionary = {}
	var rad: Dictionary = {}
	var realm: Dictionary = {}
	var xs: Array = []
	var ys: Array = []
	var rs: Array = []
	var moving: Dictionary = {}
	var maxr := 0
	var rows: Dictionary = info["rows"]
	var spread := _deployment_reach(repo, state)
	for k: Variant in keys:
		var code := String(k)
		var row: Array = rows.get(code, [])
		if row.is_empty():
			continue                       # a fleet, or no such unit
		var st: Dictionary = {}
		var kind := "other"
		if state.foes.has(code):
			st = state.foes[code]
			kind = "foe"
		elif state.regiments.has(code):
			st = state.regiments[code]
			kind = "crown"
		if ArmySystem.living_count(repo, state, code) <= 0:
			continue
		codes.append(code)
		side[code] = kind
		moving[code] = String(st.get("order", ArmySystem.ORDER_STANDBY)) == ArmySystem.ORDER_MARCH
		realm[code] = row[2]
		var at: Vector2i = Vector2i(int(st["x_m"]), int(st["y_m"])) if st.has("x_m") \
			else ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, all[code]))
		var radius := int(row[1])
		# Its deployed groups are the ground it holds; a retreating column is leaving
		# that ground, and BattleGroups.motion still keeps its rows off every disc.
		if spread.has(code) and not bool(st.get("battle_retreat", false)):
			radius = maxi(radius, _group_reach(repo, spread[code], at, state, code))
		rad[code] = radius
		maxr = maxi(maxr, radius)
		pos[code] = at
		xs.append(at.x)
		ys.append(at.y)
		rs.append(radius)
	var index: Dictionary = {}
	for i in codes.size():
		index[codes[i]] = i
	return {"codes": codes, "pos": pos, "r": rad, "realm": realm, "side": side, "maxr": maxr, "hostile": {},
		"moving": moving,
		"xs": xs, "ys": ys, "rs": rs, "index": index,
		"player": repo.resolve_realm("player_realm"), "raider": repo.resolve_realm("raider_realm"),
		"diplomacy": repo.world_table("political", "diplomacy")}


## The saved groups of every unit in a live battle, code -> rows.
static func _deployment_reach(_repo: DataRepository, state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for b: Dictionary in state.battles:
		var groups: Dictionary = b.get("groups", {})
		for code: Variant in groups:
			out[String(code)] = groups[code]
	return out


## The radius that covers a unit's groups round `anchor`: the farthest group's
## distance rounded up to whole metres, plus half the group spacing.
static func _group_reach(repo: DataRepository, rows: Array, anchor: Vector2i, state: GameState, code: String) -> int:
	var far := 0
	for g: Dictionary in rows:
		var dx := int(g["x_m"]) - anchor.x
		var dy := int(g["y_m"]) - anchor.y
		var d2 := dx * dx + dy * dy
		var d := int(sqrt(float(d2)))
		while d * d < d2:
			d += 1
		while d > 0 and (d - 1) * (d - 1) >= d2:
			d -= 1
		far = maxi(far, d)
	@warning_ignore("integer_division")
	return far + int(BattleGroups.piece(repo, state, code).get("radius_m", 0))


## What never changes about a roster unit: [headcount, clearance radius, kingdom]
## by code (a fleet has no row), with the sorted codes — kept on the state
## (StateCache, bucket &"army_units") for the roster it was made from (the
## roster's rows are immutable; a changed size rebuilds).
static func _unit_info(repo: DataRepository, state: GameState, all: Dictionary) -> Dictionary:
	var info := StateCache.of(state, &"army_units")
	var key := [all.size(), repo.get_instance_id(), int(repo.bal("army_clearance_on"))]
	if info.get("key", []) == key and is_same(info.get("all"), all):
		return info
	var rows: Dictionary = {}
	var codes: Array = all.keys()
	codes.sort()
	for code: String in codes:
		var reg: Dictionary = all[code]
		if String(reg.get("is_naval", "0")) == "1":
			continue
		rows[code] = [ArmySystem.headcount(repo, reg), ArmyGround.unit_radius(repo, reg), String(reg.get("kingdom_code", ""))]
	info["key"] = key
	info["all"] = all
	info["rows"] = rows
	info["codes"] = codes
	return info


## Whether two kingdoms are at war with each other for clearance: the player's
## and the raider's, or a pair whose diplomacy row says Enemy (cached).
static func hostile(blockers: Dictionary, ka: String, kb: String) -> bool:
	if ka == kb:
		return false
	var key := ka + "|" + kb
	var cache: Dictionary = blockers["hostile"]
	if cache.has(key):
		return bool(cache[key])
	var player := String(blockers["player"])
	var raider := String(blockers["raider"])
	var war := (ka == player and kb == raider) or (ka == raider and kb == player)
	if not war:
		var dip: Dictionary = blockers["diplomacy"]
		war = String((dip.get("%s>%s" % [ka, kb], {}) as Dictionary).get("stance", "")) == "Enemy" \
			or String((dip.get("%s>%s" % [kb, ka], {}) as Dictionary).get("stance", "")) == "Enemy"
	cache[key] = war
	return war


## Whether two of the record's units are at war: their kingdoms are (the raider
## realm's standing units too, not only its hosts, 2026-10-15 R-D).
static func _enemies(blockers: Dictionary, a: String, b: String) -> bool:
	if blockers.is_empty():
		return false
	var realm: Dictionary = blockers["realm"]
	return hostile(blockers, String(realm.get(a, "")), String(realm.get(b, "")))


## The clearance record the day's previews share (the map asks for every piece
## when a day turns): built once per state, day and set of places, not per piece,
## and kept on the state (StateCache, bucket &"army_ahead").


static func ahead_blockers(repo: DataRepository, state: GameState) -> Dictionary:
	var sig := 0
	for table: Dictionary in [state.regiments, state.foes]:
		for c: Variant in table:
			var e: Dictionary = table[c]
			sig = hash([sig, int(e.get("x_m", 0)), int(e.get("y_m", 0))])
	for code: String in state.military_rosters:
		sig = hash([sig, code, ArmySystem.living_count(repo, state, code)])
	for b: Dictionary in state.battles:     # a deployment's layout sets its units' radii
		sig = hash([sig, b.get("groups", {})])
	var key := hash([state.get_instance_id(), repo.get_instance_id(), state.absolute_day(), sig,
		state.regiments.size(), state.foes.size(), int(repo.bal("army_clearance_on"))])
	var ahead := StateCache.of(state, &"army_ahead")
	if int(ahead.get("key", 0)) != key or not ahead.has("blockers"):
		ahead["key"] = key
		ahead["blockers"] = clearance_blockers(repo, state)
	return ahead["blockers"]


## The clearance's verdict on a day's walk of `walk` metres along `here` ->
## `path` (whole metres): the first unit whose disc (the two arms' radii, plus a
## metre) the walk enters within today's reach; a unit already inside the disc
## stops it only if the leg closes on it. {kind "free", path} when none;
## {kind "halt", at, blocker} before a unit AT WAR with it (anywhere on the
## road), or before a unit standing within clearance of the destination, or
## one whose clump's hull holds the destination; else {kind "detour", path,
## members, blocker} round the clump of the other units (MarchClearance.detour,
## each leg checked against the march grid) or {kind "wait", dist, blocker}
## (the metres up to where it must stand) when neither side of it is open.
## `seed_names` are the units an earlier pass of the day went round: kept in the clump.
static func clearance(repo: DataRepository, state: GameState, code: String, entry: Dictionary, here: Vector2i,
		path: Array, walk: float, blockers: Dictionary, seed_names: Array = []) -> Dictionary:
	var rs := int((blockers["r"] as Dictionary)[code])
	var dest := Vector2i(int(entry["dest_x_m"]), int(entry["dest_y_m"]))
	# only the units near today's walk can matter: a box round the part of the
	# road it can cover (wide enough for a clump's octagons once something is hit)
	var box_lo := here
	var box_hi := here
	var acc := 0.0
	var prev := here
	for p: Vector2i in path:
		box_lo = Vector2i(mini(box_lo.x, p.x), mini(box_lo.y, p.y))
		box_hi = Vector2i(maxi(box_hi.x, p.x), maxi(box_hi.y, p.y))
		acc += Vector2(prev).distance_to(Vector2(p))
		prev = p
		if acc > walk:
			break
	var near := _near_units(code, blockers, box_lo, box_hi, rs + int(blockers["maxr"]) + 8, rs)
	var hit := MarchClearance.first_entry(here, path, near["centres"], near["ds"])
	if hit.is_empty() or float(hit["dist"]) > walk:
		return {"kind": "free", "path": path}
	var margin := 3 * (rs + int(blockers["maxr"])) + 8
	near = _near_units(code, blockers, box_lo, box_hi, margin, rs)
	var names: Array = near["names"]
	var centres: Array = near["centres"]
	var ds: Array = near["ds"]
	hit = MarchClearance.first_entry(here, path, centres, ds)
	if hit.is_empty() or float(hit["dist"]) > walk:
		return {"kind": "free", "path": path}
	var bi := int(hit["index"])
	var blocker := String(names[bi])
	var dm := int(ds[bi]) + 1
	# A withdrawing column goes round an enemy too: halted there it could neither
	# fight nor ever leave. Every other march stands before the enemy it meets.
	var withdrawing := bool(entry.get("battle_retreat", false)) or int(entry.get("disengaging", 0)) == 1 \
		or BattleSystem.homeward(state, code)
	if (_enemies(blockers, code, blocker) and not withdrawing) or MarchClearance.dist2(dest, centres[bi]) < dm * dm:
		return {"kind": "halt", "at": hit["at"], "leg": hit["leg"], "blocker": blocker}
	# go round: the units not at war with it whose octagons touch the first's, and each other's
	var friends: Array = []
	var friend_centres: Array = []
	var friend_ds: Array = []
	var first := 0
	for i in names.size():
		if i == bi:
			first = friends.size()
		# a clump is the first unit and the units STANDING round it; a column on the
		# march is its own obstacle (a host strung out on a road is not one wall)
		if i == bi or ((withdrawing or not _enemies(blockers, code, String(names[i]))) and not bool((blockers["moving"] as Dictionary)[names[i]])):
			friends.append(i)
			friend_centres.append(centres[i])
			friend_ds.append(ds[i])
	var members: Array = MarchClearance.clump(first, friend_centres, friend_ds, margin)
	for fi in friends.size():     # and the units an earlier pass went round
		if not fi in members and String(names[friends[fi]]) in seed_names:
			members.append(fi)
	var round_centres: Array = []
	var round_ds: Array = []
	var round_names: Array = []
	for m: int in members:
		round_centres.append(friend_centres[m])
		round_ds.append(friend_ds[m])
		round_names.append(names[friends[m]])
	var round_hull := MarchClearance.hull_of(round_centres, round_ds)
	if MarchClearance.in_hull(round_hull, dest):
		return {"kind": "halt", "at": hit["at"], "leg": hit["leg"], "blocker": blocker}
	var grid: MarchPath = null if ArmyRoute.is_naval(repo, state, code) else MarchPath.of_pack(repo)
	var leg_ok := Callable()
	if grid != null:
		leg_ok = func(a: Vector2i, b: Vector2i) -> bool:
			return grid.clear(a, b, [grid.cell_of(a), grid.cell_of(b)])
	var d := MarchClearance.detour(here, path, round_centres, round_ds, leg_ok, round_hull)
	if String(d["kind"]) == "wait":
		return {"kind": "wait", "dist": int(d["dist"]), "blocker": blocker}
	return {"kind": "detour", "path": d["path"], "members": round_names, "blocker": blocker}


## The units standing in the box round a walk, widened by `margin`: {names,
## centres, ds} with ds the pair clearance to a mover of radius `rs`.
static func _near_units(code: String, blockers: Dictionary, lo: Vector2i, hi: Vector2i, margin: int, rs: int) -> Dictionary:
	var names: Array = []
	var centres: Array = []
	var ds: Array = []
	var all_codes: Array = blockers["codes"]
	var xs: Array = blockers["xs"]
	var ys: Array = blockers["ys"]
	var rr: Array = blockers["rs"]
	var x0 := lo.x - margin
	var y0 := lo.y - margin
	var x1 := hi.x + margin
	var y1 := hi.y + margin
	for i in all_codes.size():
		var qx: int = xs[i]
		var qy: int = ys[i]
		if qx < x0 or qx > x1 or qy < y0 or qy > y1:
			continue
		var o: String = all_codes[i]
		if o == code:
			continue
		names.append(o)
		centres.append(Vector2i(qx, qy))
		ds.append(rs + int(rr[i]))
	return {"names": names, "centres": centres, "ds": ds}
