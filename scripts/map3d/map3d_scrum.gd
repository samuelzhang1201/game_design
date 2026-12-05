class_name Map3DScrum
extends RefCounted
## The mixed fight's geometry (spec 2026-11-21-infantry-melee-scrum-design.md;
## owner: 双方兵人应该在战场上混在一起): each fighting unit's own lane and one
## fighting zone per opposed unit pairing (spec 2026-12-03-battle-standoff-and-lanes
## §3), a hashed target inside it per figure (Map3DMarchLag.unit), a bounded
## separation pass and greedy nearest pairing across it. Pure and view-only.


## A fighting zone: `centre`, the front's direction `along` (normalized), `half_len` along it and
## `half_depth` across it (`across` = `along` turned so `along.orthogonal()` gives it back).
static func zone(centre: Vector2, along: Vector2, half_len: float, half_depth: float) -> Dictionary:
	var al := along.normalized()
	return {"centre": centre, "along": al, "across": Vector2(-al.y, al.x), "half_len": half_len, "half_depth": half_depth}


## Each unit's lane span along the front (spec 2026-12-03-battle-standoff-and-lanes §3): `units` is
## code -> {"side": "a"|"b", "pts": Array[Vector2]}; its stands' extent along `along` ± `margin`,
## as Vector2(lo, hi). Neighbours of one side whose spans overlap are each clipped at the
## overlap's midpoint, so no two lanes of a side ever overlap.
static func spans(units: Dictionary, along: Vector2, margin: float) -> Dictionary:
	var al := along.normalized()
	var out: Dictionary = {}
	for code: String in units:
		var lo := INF
		var hi := -INF
		for p: Vector2 in units[code]["pts"]:
			lo = minf(lo, p.dot(al))
			hi = maxf(hi, p.dot(al))
		out[code] = Vector2(lo - margin, hi + margin)
	for side: String in ["a", "b"]:
		var codes := units.keys().filter(func(c: String) -> bool: return units[c]["side"] == side)
		codes.sort_custom(func(p: String, q: String) -> bool:
			var cp := (out[p] as Vector2).x + (out[p] as Vector2).y
			var cq := (out[q] as Vector2).x + (out[q] as Vector2).y
			return cp < cq if cp != cq else p < q)
		# ponytail: neighbours only; a lane overlapping two beyond its neighbour is clipped once
		for i in codes.size() - 1:
			var l: Vector2 = out[codes[i]]
			var r: Vector2 = out[codes[i + 1]]
			if l.y > r.x:
				var mid := (l.y + r.x) / 2.0
				out[codes[i]] = Vector2(l.x, mid)
				out[codes[i + 1]] = Vector2(mid, r.y)
	return out


## The battle's fighting zones, one per opposed unit PAIRING (spec 2026-12-03 §3 and its 2026-12-05
## rulings): `units` is code -> {"side", "pts": Array[Vector2], "keys": Array} (a figure's key beside
## its stand; optional "line": its stands on its stand-off LINE, `pts` with none), `strikes` code ->
## whether its arm strikes. Two opposed units whose spans overlap (one of them a striker) share that
## overlap along the front (a sliver of one widened to the narrower unit's front, inside the two
## units' own lanes), centred in the middle of the open ground between their two lines. The
## battlefield is that ground and no more (owner 2026-12-05: 不要擅自把战场扩大！混战战场就是双方
## 对峙的中间那一块): a zone is `depth` deep, and one that cannot hold its figures `space` apart grows
## DEEPER, never longer, up to the ground between the lines less `clear` before each. A striker whose
## span meets no foe's turns to the nearest foe unit along the front (ties: code): its zone runs from
## that foe's near edge to its own, at least its own width (`loose`: its figures spread along it all).
## A unit in several zones deals its figures, in order along the front, in runs sized by each
## zone's length. Returns [{"a", "b", "loose", "keys", "zone"}] in (a, b) order.
static func lanes(units: Dictionary, along: Vector2, margin: float, depth: float, space: float, strikes: Dictionary,
		clear := 0.0) -> Array:
	var al := along.normalized()
	var sp := spans(units, al, margin)
	var codes := units.keys()
	codes.sort()
	var mine := codes.filter(func(c: String) -> bool: return units[c]["side"] == "a")
	var theirs := codes.filter(func(c: String) -> bool: return units[c]["side"] == "b")
	var out: Array = []
	var paired: Dictionary = {}
	for a: String in mine:
		for b: String in theirs:
			var lo := maxf((sp[a] as Vector2).x, (sp[b] as Vector2).x)
			var hi := minf((sp[a] as Vector2).y, (sp[b] as Vector2).y)
			if hi > lo and (strikes.get(a, false) or strikes.get(b, false)):
				out.append({"a": a, "b": b, "loose": false, "lo": lo, "hi": hi})
				paired[a] = true
				paired[b] = true
	for code: String in codes:  # a striker facing no foe's span turns to the nearest foe
		if paired.has(code) or not strikes.get(code, false):
			continue
		var best := ""
		var gap := INF
		for foe: String in (theirs if units[code]["side"] == "a" else mine):
			var g := maxf((sp[foe] as Vector2).x - (sp[code] as Vector2).y, (sp[code] as Vector2).x - (sp[foe] as Vector2).y)
			if g < gap:
				gap = g
				best = foe
		if best == "":
			continue
		var s: Vector2 = sp[code]
		var f: Vector2 = sp[best]
		var w := s.y - s.x
		var lo := f.y if f.y <= s.x else minf(s.y, f.x - w)
		var hi := maxf(s.x, f.y + w) if f.y <= s.x else f.x
		out.append({"a": code if units[code]["side"] == "a" else best, "b": best if units[code]["side"] == "a" else code,
			"loose": true, "lo": lo, "hi": hi})
		paired[code] = true
		paired[best] = true  # the foe it turned to fights it there: it never turns back on it too
	out.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return "%s|%s" % [p["a"], p["b"]] < "%s|%s" % [q["a"], q["b"]])
	# two units that only half face each other: a sliver of overlap widens to the narrower unit's
	# front about its middle, inside the two units' own lanes and clear of the zones beside it
	var by_front := out.duplicate()
	by_front.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return float(p["lo"]) + float(p["hi"]) < float(q["lo"]) + float(q["hi"]))
	for i in by_front.size():
		var row: Dictionary = by_front[i]
		var sa: Vector2 = sp[row["a"]]
		var sb: Vector2 = sp[row["b"]]
		var grow := (minf(sa.y - sa.x, sb.y - sb.x) - (float(row["hi"]) - float(row["lo"]))) / 2.0
		if row["loose"] or grow <= 0.0:
			continue
		row["lo"] = maxf(float(row["lo"]) - grow, maxf(minf(sa.x, sb.x), float(by_front[i - 1]["hi"]) if i > 0 else -INF))
		row["hi"] = minf(float(row["hi"]) + grow, minf(maxf(sa.y, sb.y), float(by_front[i + 1]["lo"]) if i + 1 < by_front.size() else INF))
	for row: Dictionary in out:
		row["keys"] = []
	for code: String in codes:  # each unit's figures dealt over its zones in order along the front
		var rows := out.filter(func(r: Dictionary) -> bool: return r["a"] == code or r["b"] == code)
		rows.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return float(p["lo"]) + float(p["hi"]) < float(q["lo"]) + float(q["hi"]))
		var order: Array = []
		for i in (units[code]["keys"] as Array).size():
			order.append([(units[code]["pts"][i] as Vector2).dot(al), String(units[code]["keys"][i])])
		order.sort()
		var runs := deal(order.map(func(o: Array) -> String: return o[1]), rows.map(func(r: Dictionary) -> float: return float(r["hi"]) - float(r["lo"])))
		for i in rows.size():
			(rows[i]["keys"] as Array).append_array(runs[i])
	var across := Vector2(-al.y, al.x)
	var line := func(code: String) -> Vector2:  # the unit's line across the front, its two ranks: (lo, hi)
		var out_line := Vector2(INF, -INF)
		for p: Vector2 in units[code].get("line", units[code]["pts"]):
			out_line = Vector2(minf(out_line.x, p.dot(across)), maxf(out_line.y, p.dot(across)))
		return out_line
	for row: Dictionary in out:
		var la: Vector2 = line.call(row["a"])
		var lb: Vector2 = line.call(row["b"])
		var a_low := la.x + la.y < lb.x + lb.y
		var near_a := la.y if a_low else la.x  # each line's rank nearer the other
		var near_b := lb.x if a_low else lb.y
		var room := (near_b - near_a) * (1.0 if a_low else -1.0) - 2.0 * clear
		var length := float(row["hi"]) - float(row["lo"])
		var need := (row["keys"] as Array).size() * space * space / length if length > 0.0 else 0.0
		var centre: Vector2 = al * (float(row["lo"]) + float(row["hi"])) / 2.0 + across * (near_a + near_b) / 2.0
		row["zone"] = zone(centre, al, length / 2.0, clampf(need, depth, maxf(depth, room)) / 2.0)
		row.erase("lo")
		row.erase("hi")
	return out


## `keys` (in order) dealt into contiguous runs sized by `shares` (any scale), one run per share;
## the cut after share i falls at round(n x the shares so far / their total), every run given at
## least one key while there are enough (no zone left without a man of the unit).
static func deal(keys: Array, shares: Array) -> Array:
	var total := 0.0
	for s: float in shares:
		total += s
	var n := keys.size()
	var m := shares.size()
	var out: Array = []
	var sofar := 0.0
	var from := 0
	for i in m:
		sofar += float(shares[i])
		var to := roundi(n * sofar / total) if total > 0.0 and i < m - 1 else n
		if n >= m:
			to = clampi(to, from + 1, n - (m - 1 - i))
		out.append(keys.slice(from, to))
		from = to
	return out


## Figure `key`'s point inside `area`, the same every call: across the line in
## its own side's half (the side whose mean stand is `side`) and past the centre
## line by at most `cross` of the other half (1: anywhere across); along the
## front within `spread` of its own `stand` (a wide battle is fought where its
## units stand).
static func target(key: String, zone: Dictionary, side: Vector2, cross: float, stand: Vector2, spread: float) -> Vector2:
	var hl := float(zone["half_len"])
	var at := ((stand - (zone["centre"] as Vector2)).dot(zone["along"]))
	var u := clampf(at + (Map3DMarchLag.unit(key + "|u") * 2.0 - 1.0) * minf(spread, 2.0 * hl), -hl, hl)
	var own := -1.0 if (side - (zone["centre"] as Vector2)).dot(zone["across"]) < 0.0 else 1.0
	var v := own * lerpf(-cross, 1.0, Map3DMarchLag.unit(key + "|v"))
	return zone["centre"] + (zone["along"] as Vector2) * u + (zone["across"] as Vector2) * v * float(zone["half_depth"])


## `p` held inside `area` (its along and across coordinates clamped).
static func inside(p: Vector2, zone: Dictionary) -> Vector2:
	var d: Vector2 = p - zone["centre"]
	var hl := float(zone["half_len"])
	var hd := float(zone["half_depth"])
	return zone["centre"] + (zone["along"] as Vector2) * clampf(d.dot(zone["along"]), -hl, hl) \
		+ (zone["across"] as Vector2) * clampf(d.dot(zone["across"]), -hd, hd)


## One separation pass over `points` (key -> XZ): every two closer than `space`
## are pushed apart equally along their line (two on one spot along +X), each
## point's move at most `push_max`; keys taken in sorted order. Two that are
## `partner`s (key -> key) are never pushed: a pair stands at its blows' reach.
static func separate(points: Dictionary, space: float, push_max: float, partner := {}) -> Dictionary:
	var keys := points.keys()
	keys.sort()
	var n := keys.size()
	var at := PackedVector2Array()
	at.resize(n)
	var move := PackedVector2Array()
	move.resize(n)
	# Only neighbours are compared: each point lies in a cell a little over `space` wide, and two
	# points closer than `space` are in the same or touching cells. A point's neighbours are taken
	# in key order, as every pair was, so the pushes sum to the same value bit for bit.
	var cell := maxf(space, 0.0) * 1.001
	var cells: Dictionary = {}   # Vector2i -> [index], ascending
	var home: Array[Vector2i] = []
	for i in n:
		at[i] = points[keys[i]]
		var c := Vector2i((at[i] / cell).floor()) if cell > 0.0 else Vector2i.ZERO
		home.append(c)
		if not cells.has(c):
			cells[c] = []
		(cells[c] as Array).append(i)
	for i in n:
		if cell <= 0.0:
			break   # no room asked for: nobody is pushed
		var near := PackedInt32Array()
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j: int in cells.get(home[i] + Vector2i(dx, dy), []):
					if j > i:
						near.append(j)
		near.sort()
		for j: int in near:
			if partner.get(keys[i], "") == keys[j]:
				continue
			var d := at[j] - at[i]
			var gap := d.length()
			if gap >= space:
				continue
			var dir := d / gap if gap > 0.0 else Vector2.RIGHT
			var half := (space - gap) / 2.0
			move[i] -= dir * half
			move[j] += dir * half
	var out: Dictionary = {}
	for i in n:
		out[keys[i]] = at[i] + move[i].limit_length(push_max)
	return out


## Pairs of `a` and `b` figures ({key, xz}) nearest first (ties: by keys), each
## figure once, none farther apart than `reach`: [{a, b}] (keys).
static func pairs_nearest(a: Array, b: Array, reach: float) -> Array:
	var all: Array = []
	for fa: Dictionary in a:
		for fb: Dictionary in b:
			var d := (fa["xz"] as Vector2).distance_to(fb["xz"])
			if d <= reach:
				all.append([d, String(fa["key"]), String(fb["key"])])
	all.sort_custom(func(p: Array, q: Array) -> bool:
		return p[0] < q[0] if p[0] != q[0] else (p[1] < q[1] if p[1] != q[1] else p[2] < q[2]))
	var taken: Dictionary = {}
	var out: Array = []
	for row: Array in all:
		if not taken.has("a" + row[1]) and not taken.has("b" + row[2]):
			taken["a" + row[1]] = true
			taken["b" + row[2]] = true
			out.append({"a": row[1], "b": row[2]})
	return out
