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


## The battle's fighting zones, one per opposed unit PAIRING (spec 2026-12-03 §3): `units` is
## code -> {"side", "pts": Array[Vector2], "keys": Array} (a figure's key beside its stand),
## `strikes` code -> whether its arm strikes. Two opposed units whose spans overlap (one of them a
## striker) share that overlap, `depth` deep, centred across the line midway between their means;
## one that cannot hold its figures `space` apart grows longer, never deeper (owner 2026-11-29: a
## fight short of room spreads wider along its front), and zones that then overlap push each other
## apart along the front, so no zone ever reaches into another. A striker whose span meets
## no foe's turns to the nearest foe unit along the front (ties: code): its zone runs from that
## foe's near edge to its own, at least its own width (`loose`: its figures spread along it all).
## A unit in several zones deals its figures, in order along the front, in runs sized by each
## zone's length. Returns [{"a", "b", "loose", "keys", "zone"}] in (a, b) order.
static func lanes(units: Dictionary, along: Vector2, margin: float, depth: float, space: float, strikes: Dictionary) -> Array:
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
	var mean := func(code: String) -> float:
		var sum := 0.0
		for p: Vector2 in units[code]["pts"]:
			sum += p.dot(across)
		return sum / maxf((units[code]["pts"] as Array).size(), 1.0)
	# short of room a zone grows longer, never deeper (owner 2026-11-29: a fight short of room spreads
	# wider along its front); zones that then overlap push each other apart along the front, each by half
	for row: Dictionary in out:
		var need := (row["keys"] as Array).size() * space * space / depth if space > 0.0 and depth > 0.0 else 0.0
		var grow := maxf(0.0, need - (float(row["hi"]) - float(row["lo"]))) / 2.0
		row["lo"] = float(row["lo"]) - grow
		row["hi"] = float(row["hi"]) + grow
	var order := out.duplicate()
	order.sort_custom(func(p: Dictionary, q: Dictionary) -> bool:
		return float(p["lo"]) + float(p["hi"]) < float(q["lo"]) + float(q["hi"]))
	for pass_i in order.size():  # ponytail: neighbour passes, enough for a battle's few zones
		for i in order.size() - 1:
			var over := float(order[i]["hi"]) - float(order[i + 1]["lo"])
			if over > 0.0:
				for k: String in ["lo", "hi"]:
					order[i][k] = float(order[i][k]) - over / 2.0
					order[i + 1][k] = float(order[i + 1][k]) + over / 2.0
	for row: Dictionary in out:
		var half_depth := depth / 2.0
		var length := float(row["hi"]) - float(row["lo"])
		var centre: Vector2 = al * (float(row["lo"]) + float(row["hi"])) / 2.0 + across * (float(mean.call(row["a"])) + float(mean.call(row["b"]))) / 2.0
		row["zone"] = zone(centre, al, length / 2.0, half_depth)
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
	var move: Dictionary = {}
	for key: String in keys:
		move[key] = Vector2.ZERO
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			if partner.get(keys[i], "") == keys[j]:
				continue
			var d: Vector2 = points[keys[j]] - points[keys[i]]
			var gap := d.length()
			if gap >= space:
				continue
			var dir := d / gap if gap > 0.0 else Vector2.RIGHT
			var half := (space - gap) / 2.0
			move[keys[i]] -= dir * half
			move[keys[j]] += dir * half
	var out: Dictionary = {}
	for key: String in keys:
		out[key] = (points[key] as Vector2) + (move[key] as Vector2).limit_length(push_max)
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
