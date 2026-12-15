class_name Map3DDuel
extends RefCounted
## Front-rank infantry duels (spec 2026-11-16-infantry-duel-animation-design.md;
## 主要是要临场感，可以做成好看但和数字无关的表演). Pure: which figures pair,
## and each pair's hashed turns (Map3DMarchLag.unit), so a replay looks the same.
## View-only: the kernel never sees it.


## `art`'s `contact`: clip -> the share of its length where the blade meets
## (a strike), the shield is fully up (BLOCK) or the jolt lands (HIT).
static func contact_of(art: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for part: String in String(art.get("contact", "")).split(";", false):
		var kv := part.split(":", false)
		if kv.size() == 2 and kv[1].strip_edges().is_valid_float():
			out[kv[0].strip_edges()] = float(kv[1])
	return out


## `art`'s `reach`: STRIKE clip -> where its blow strikes at its `contact` share,
## model metres, Vector2(side, forward) (side + = the figure's right): what its
## hands hold reaching farthest forward, measured off the installed clip
## (tests/map3d/test_duel_reach.gd re-measures it).
static func reach_of(art: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for part: String in String(art.get("reach", "")).split(";", false):
		var kv := part.split(":", false)
		var xy := kv[1].split(",", false) if kv.size() == 2 else PackedStringArray()
		if xy.size() == 2:
			out[kv[0].strip_edges()] = Vector2(float(xy[0]), float(xy[1]))
	return out


## A figure's model -> drawn scale (its drawn height over its model height), 0 unknown.
static func scale_of(f: Dictionary) -> float:
	var model_h := float((f["child"] as Dictionary).get("height_m", 0.0))
	return float(f["h"]) / model_h if model_h > 0.0 else 0.0


## `art`'s `knock`: the share of the knock-back its struck figure is slid by, 1 when blank.
## 0 for an arm whose HIT clips carry the recoil in their own steps (a horse's four
## planted hooves show any slide).
static func knock_of(art: Dictionary) -> float:
	var cell := String(art.get("knock", ""))
	return float(cell) if cell.is_valid_float() else 1.0


## How far apart, drawn metres, `s` and `d` stand when `s` strikes `d` with
## `clip`: its blow's reach plus `skin_m` model metres of the struck figure
## (its tip stops at the chest, never runs through to the centre), at least their
## `clearance` less `press_h` of the shorter figure (the boxes hold shields and
## gear: bodies in a melee press together that far); a strike with no measured
## reach (or a figure with no model height): `close_h` of the taller figure.
static func spacing(s: Dictionary, d: Dictionary, clip: String, close_h: float, press_h := 0.0, skin_m := 0.0) -> float:
	var reach: Variant = reach_of(s["art"]).get(clip)
	var k := scale_of(s)
	if reach == null or k <= 0.0:
		return close_h * maxf(float(s["h"]), float(d["h"]))
	return maxf((reach as Vector2).length() * k + skin_m * scale_of(d),
		clearance(s, d) - press_h * minf(float(s["h"]), float(d["h"])))


## The least distance at which `a`'s and `b`'s drawn rest boxes (child `extent`
## half side, half length) stand clear of each other, each facing the other
## turned by its arm's `bearing` (riders flank to flank): separating axes along
## the line between them, the smallest over each box's two axes.
static func clearance(a: Dictionary, b: Dictionary) -> float:
	var u := Vector2.RIGHT
	var fa := u.rotated(-bearing(a.get("art", {})))
	var fb := (-u).rotated(-bearing(b.get("art", {})))
	var ea: Vector2 = ((a["child"] as Dictionary).get("extent", Vector2.ZERO) as Vector2) * scale_of(a)
	var eb: Vector2 = ((b["child"] as Dictionary).get("extent", Vector2.ZERO) as Vector2) * scale_of(b)
	var reach := func(e: Vector2, fwd: Vector2, n: Vector2) -> float:
		return e.x * absf(n.dot(fwd.orthogonal())) + e.y * absf(n.dot(fwd))
	var best := INF
	for n: Vector2 in [fa, fa.orthogonal(), fb, fb.orthogonal()]:
		var along := absf(n.dot(u))
		if along > 0.001:
			best = minf(best, (reach.call(ea, fa, n) + reach.call(eb, fb, n)) / along)
	return best if best < INF else 0.0


## Whether `s`'s blow `clip` reaches `d`: `s` facing `d` turned by its
## bearing, `d` brought onto the blow at its `spacing` (Map3DDuelMelee.meet)
## facing `s` turned by its own, the blow's tip lies inside `d`'s rest box —
## a rider's low stab at a footman never reaches a rider flank to flank. An
## unmeasured blow (or figure) counts as reaching.
static func lands(s: Dictionary, d: Dictionary, clip: String, close_h: float, press_h := 0.0, skin_m := 0.0) -> bool:
	var reach: Variant = reach_of(s["art"]).get(clip)
	var kd := scale_of(d)
	if reach == null or scale_of(s) <= 0.0 or kd <= 0.0:
		return true
	var f := Vector2(0.0, 1.0)  # s's forward; its right is f turned a quarter
	var r := (reach as Vector2) * scale_of(s)
	var tip := f.rotated(PI / 2.0) * r.x + f * r.y
	var at := tip.normalized() * spacing(s, d, clip, close_h, press_h, skin_m)
	var fd := (-f.rotated(bearing(s["art"]))).rotated(-bearing(d.get("art", {})))
	var box: Vector2 = ((d["child"] as Dictionary).get("extent", Vector2.ZERO) as Vector2) * kd
	var rel := tip - at
	return absf(rel.dot(fd.rotated(PI / 2.0))) <= box.x + 0.001 and absf(rel.dot(fd)) <= box.y + 0.001


## The blows `s` throws at `d`: its STRIKE clips that `lands` (all, when none does).
static func strikes_at(s: Dictionary, d: Dictionary, close_h: float, press_h := 0.0, skin_m := 0.0) -> Array:
	var all: Array = Map3DClipChain.of_column(s["art"], "duel").get("STRIKE", [])
	var reach := all.filter(func(clip: String) -> bool: return lands(s, d, clip, close_h, press_h, skin_m))
	return reach if not reach.is_empty() else all


## Where a pair stands: the least of its turns' `spacing`, every blow each
## figure throws at the other (`strikes_at`), so between blows it stands as
## close as its shortest blow (a longer blow's turn opens out to its reach).
static func pair_spacing(a: Dictionary, b: Dictionary, close_h: float, press_h := 0.0, skin_m := 0.0) -> float:
	# Asked for every pair of the mixed fight every frame, and the same every frame: kept by
	# everything it reads (each figure's duel and reach cells, drawn height, model height and
	# rest box; the three tunings). Working it out afresh was most of that fight's cost.
	var key := [_shape(a), _shape(b), close_h, press_h, skin_m]
	if not _spacings.has(key):
		if _spacings.size() >= 8192:
			_spacings.clear()   # ponytail: a full wipe; statures make a key per pair, a long war many
		_spacings[key] = pair_spacing_uncached(a, b, close_h, press_h, skin_m)
	return _spacings[key]


static var _spacings: Dictionary = {}  ## pair_spacing's answers by what it read


## What `pair_spacing` reads of one figure.
static func _shape(f: Dictionary) -> Array:
	var art: Dictionary = f.get("art", {})
	var child: Dictionary = f.get("child", {})
	return [String(art.get("duel", "")), String(art.get("reach", "")), float(f["h"]),
		float(child.get("height_m", 0.0)), child.get("extent", Vector2.ZERO)]


static func pair_spacing_uncached(a: Dictionary, b: Dictionary, close_h: float, press_h: float, skin_m: float) -> float:
	var least := INF
	for sd: Array in [[a, b], [b, a]]:
		if not strikes(sd[0]["art"]):
			continue
		for clip: String in strikes_at(sd[0], sd[1], close_h, press_h, skin_m):
			least = minf(least, spacing(sd[0], sd[1], clip, close_h, press_h, skin_m))
	return least if least < INF else close_h * maxf(float(a["h"]), float(b["h"]))


## How far an arm turns off its foe (radians, + = the foe on its right): the
## mean bearing of its blows' reach, so a rider who strikes to his right side
## presents it and his spear meets the foe (0: none measured).
static func bearing(art: Dictionary) -> float:
	var sum := 0.0
	var reach := reach_of(art)
	for r: Vector2 in reach.values():
		sum += atan2(r.x, r.y)
	return sum / reach.size() if not reach.is_empty() else 0.0


## The line a pair stands along (a -> b), from `base` (where b lay from a when
## they paired): turned by the pair's mean `bearing`, so each faces about `base`
## and two riders who strike to the right pass flank to flank, never one behind
## the other along the line they came in on (seen down it, one hid the other).
static func pair_axis(base: Vector2, a: Dictionary, b: Dictionary) -> Vector2:
	return base.normalized().rotated((bearing(a.get("art", {})) + bearing(b.get("art", {}))) / 2.0)


## The heading a figure faces to strike a foe lying `to_foe` from it: turned
## off it by its arm's `bearing`, so its blows' forward reach points at the foe.
static func strike_heading(to_foe: Vector2, art: Dictionary) -> Vector2:
	return to_foe.rotated(-bearing(art))


## Whether an arm duels: its `duel` names HIT or STRIKE clips, and every STRIKE,
## BLOCK and HIT clip it names is installed on `anim` with its `contact` share
## (DEATH is the fall's, not the duel's). An arm with no STRIKE (the archers) only
## takes blows, one with no BLOCK takes every blow with a HIT, one with no HIT
## takes a blow with no reply clip: it holds its guard.
static func duels(art: Dictionary, anim: AnimationPlayer) -> bool:
	var kinds := Map3DClipChain.of_column(art, "duel")
	var contact := contact_of(art)
	if anim == null or not (kinds.has("HIT") or kinds.has("STRIKE")):
		return false
	for kind: String in ["STRIKE", "BLOCK", "HIT"]:
		for clip: String in kinds.get(kind, []):
			if not contact.has(clip) or Map3DUnits.clip_named(anim, clip) == "":
				return false
	return true


## Whether an arm strikes in a duel (its `duel` names STRIKE clips).
static func strikes(art: Dictionary) -> bool:
	return String(art.get("duel", "")).contains("STRIKE:")


## How many reply variants a pair's turn hashes over: the most BLOCK or HIT clips
## either figure names, at least 1.
static func reply_count(figs: Array) -> int:
	var n := 1
	for f: Dictionary in figs:
		var kinds := Map3DClipChain.of_column(f["art"], "duel")
		n = maxi(n, maxi((kinds.get("BLOCK", []) as Array).size(), (kinds.get("HIT", []) as Array).size()))
	return n


## Two that only take blows never pair: such pairs leave `wanted`, their figures `taken`.
static func drop_strikeless(wanted: Dictionary, taken: Dictionary) -> void:
	for key: String in wanted.keys():
		var pair: Array = wanted[key]
		if not strikes(pair[0]["art"]) and not strikes(pair[1]["art"]):
			wanted.erase(key)
			taken.erase(pair[0]["key"])
			taken.erase(pair[1]["key"])


## Turn `turn`'s striker `s`, struck `d` and reply `kind` for pair `figs`: one
## that only takes blows (the archers) is struck every turn; one with no BLOCK takes a HIT.
static func cast(figs: Array, turn: Dictionary) -> Dictionary:
	var s: Dictionary = figs[0] if turn["striker"] == "a" else figs[1]
	var d: Dictionary = figs[1] if turn["striker"] == "a" else figs[0]
	if not strikes(s["art"]):
		var was := s
		s = d
		d = was
	var kind := String(turn["reply"]) if Map3DClipChain.of_column(d["art"], "duel").has(turn["reply"]) else "HIT"
	return {"s": s, "d": d, "kind": kind}


## The front figures of the two sides paired along the front (`across`), never
## crossing: each side sorted along it, the shorter laid against the longer at
## the offset closest along the front (ties: the smallest), a pair farther apart
## than `reach_m` dropped. `a`, `b`: [{key, xz}]; returns [{a, b}] (keys).
static func pairs(a: Array, b: Array, across: Vector2, reach_m: float) -> Array:
	var along := func(rows: Array) -> Array:
		var sorted := rows.duplicate()
		sorted.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return (p["xz"] as Vector2).dot(across) < (q["xz"] as Vector2).dot(across))
		return sorted
	var sa: Array = along.call(a)
	var sb: Array = along.call(b)
	var short_a := sa.size() <= sb.size()
	var s: Array = sa if short_a else sb
	var l: Array = sb if short_a else sa
	var best := 0
	var best_sum := INF
	for o in l.size() - s.size() + 1:
		var sum := 0.0
		for i in s.size():
			sum += absf((s[i]["xz"] as Vector2).dot(across) - (l[i + o]["xz"] as Vector2).dot(across))
		if sum < best_sum:
			best_sum = sum
			best = o
	var out: Array = []
	for i in s.size():
		var pa: Dictionary = s[i] if short_a else l[i + best]
		var pb: Dictionary = l[i + best] if short_a else s[i]
		if (pa["xz"] as Vector2).distance_to(pb["xz"]) <= reach_m:
			out.append({"a": pa["key"], "b": pb["key"]})
	return out


## Turn `n` of pair `pair_key`: who strikes ("a" is the battle's attacking side),
## which of `strikes` strike clips, BLOCK or HIT and which of `variants` of it,
## and the guard pause after (`rest_u`, 0..1 of the balance range). Turn 0 is
## a's; each later turn the other's, unless `double` gives the same striker again;
## a b turn is taken by a by `steal`. `hit` is the share of HIT replies.
static func turn(pair_key: String, n: int, strikes: int, variants: int, steal: float, double: float,
		hit: float) -> Dictionary:
	var u := func(k: int, field: String) -> float: return Map3DMarchLag.unit("%s|duel|%d|%s" % [pair_key, k, field])
	var striker := "a"
	for k in range(1, n + 1):
		if u.call(k, "who") >= double:
			striker = "b" if striker == "a" else "a"
		if striker == "b" and u.call(k, "steal") < steal:
			striker = "a"
	return {"striker": striker, "strike": mini(int(u.call(n, "strike") * strikes), strikes - 1),
		"reply": "HIT" if u.call(n, "reply") < hit else "BLOCK",
		"reply_variant": mini(int(u.call(n, "variant") * variants), variants - 1), "rest_u": u.call(n, "rest")}


## When, from a turn's start, the strike and the reply begin so the blade's
## contact (`strike_share` of `strike_len`) meets the reply's (`reply_share` of
## `reply_len`): the earlier starts at 0; `contact_at` is when they meet (the
## impact's instant, Map3DImpact); `end` is when the later clip ends.
static func timing(strike_len: float, strike_share: float, reply_len: float, reply_share: float) -> Dictionary:
	var gap := strike_len * strike_share - reply_len * reply_share  # how much later the reply starts
	var strike_at := maxf(-gap, 0.0)
	var reply_at := maxf(gap, 0.0)
	return {"strike_at": strike_at, "reply_at": reply_at, "contact_at": strike_at + strike_len * strike_share, "end": maxf(strike_at + strike_len, reply_at + reply_len)}
