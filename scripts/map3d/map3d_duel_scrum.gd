class_name Map3DDuelScrum
extends RefCounted
## The mixed fight in the duel driver (spec 2026-11-21-infantry-melee-scrum-design.md;
## 双方兵人应该在战场上混在一起): per battle one fighting ZONE per opposed unit
## pairing, each unit fighting in its own lane (Map3DScrum.lanes; spec
## 2026-12-03-battle-standoff-and-lanes §3), a point in it per figure (hashed, then
## kept while its zone is), each pair met at its blows' reach (Map3DDuel.pair_spacing)
## along its `pair_axis` and the rest pushed apart to `space_h` in bounded passes, `pass_rate` a second of the running clock
## (partners never, a pair moved whole), easing to none over `settle_passes`: fighters hold
## their ground and a newcomer finds room around them. A figure's `duel_offset` is its point less its stand: the battle
## walk takes it there paced, the saved point never moves. View-only.

var _pts: Dictionary = {}  ## battle id -> {figure key: its point in its zone, world XZ}
var _lanes: Dictionary = {}  ## battle id -> Map3DScrum.lanes (world XZ)
var _zone_of: Dictionary = {}  ## battle id -> {figure key: "a|b", the pairing its point was drawn in}
var _axes: Dictionary = {}  ## battle id -> {pair key: where b lay from a when they paired (Map3DDuel.pair_axis)}

var _passes: Dictionary = {}  ## battle id -> {figure key: [its partner ("" none), separation passes its point has had since]}
var _owed := 0.0  ## the part of a separation pass the clock has run but no frame has made yet


func targets(id: int) -> Dictionary: return _pts.get(id, {})
func lanes_of(id: int) -> Array: return _lanes.get(id, [])


## Where `code`'s stands on its saved stand-off line lie from its stands now, world XZ
## (BattleDeployment.line_offset_m): the battlefield is the ground between the LINES.
static func line_back(ctx: Map3DContext, game: Map3DGameView, battle: Dictionary, code: String) -> Vector2:
	var off := BattleDeployment.line_offset_m(ctx.repo, game.state(), battle, code)
	return ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, off)) - ctx.to_world(Vector2.ZERO) if off != Vector2i.ZERO else Vector2.ZERO


## Each striking unit's zones this frame, code -> [Map3DScrum.zone] over every battle (its lane);
## an archer unit drawn into a striker's zone owns none.
func unit_zones() -> Dictionary:
	var out: Dictionary = {}
	for id: int in _lanes:
		for lane: Dictionary in _lanes[id]:
			for code: String in lane.get("owners", []):
				if not out.has(code):
					out[code] = []
				(out[code] as Array).append(lane["zone"])
	return out


## Forget the battles not in `battles` (over, or no scrum this frame).
func keep(ids: Array) -> void:
	for id: int in _pts.keys():
		if not id in ids:
			_forget(id)


func _forget(id: int) -> void:
	_pts.erase(id)
	_lanes.erase(id)
	_zone_of.erase(id)
	_axes.erase(id)
	_passes.erase(id)


## How many separation passes `delta` s of the running clock (0 while it is paused) bring the mixed
## fights of `battles`, so a crowd settles alike at every frame rate. Past `settle_passes` of them a
## point no longer moves.
func passes_due(battles: Array, delta: float, tune: Dictionary) -> int:
	if not battles.any(func(b: Dictionary) -> bool: return b.get("scrum", false)):
		return 0
	_owed = minf(_owed + delta * float(tune["pass_rate"]), float(tune["settle_passes"]))
	var due := int(_owed)
	_owed -= due
	return due


## A scrum battle's pairs into `wanted` (key -> [fa, fb]) and `taken`: a pair of
## `pairs` whose two figures still fight in one zone keeps on, the rest pair nearest
## within their zone; then every point is pulled to its pair and kept apart by `due` passes, inside
## its own zone. A side with no figure drawn: no scrum. Marks each figure dealt to a
## zone `scrum` (its battle id) and `zone` (its pairing).
func pair(battle: Dictionary, figs: Dictionary, pairs: Dictionary, wanted: Dictionary, taken: Dictionary,
		tune: Dictionary, h: float, due: int) -> void:
	var id := int(battle["id"])
	if (battle["a"] as Array).is_empty() or (battle["b"] as Array).is_empty():
		_forget(id)
		return
	var units: Dictionary = {}  # code -> {side, pts, keys}
	var strikes: Dictionary = {}
	var means := {"a": Vector2.ZERO, "b": Vector2.ZERO}
	for side: String in ["a", "b"]:
		for f: Dictionary in battle[side]:
			var code := String(f["code"])
			if not units.has(code):
				units[code] = {"side": side, "pts": [], "keys": [], "line": []}
			(units[code]["pts"] as Array).append(f["xz"])
			(units[code]["line"] as Array).append((f["xz"] as Vector2) + (f["piece"] as Dictionary).get("line_back", Vector2.ZERO))
			(units[code]["keys"] as Array).append(f["key"])
			strikes[code] = strikes.get(code, false) or Map3DDuel.strikes(f["art"])
			means[side] += (f["xz"] as Vector2) / float((battle[side] as Array).size())
	var along: Vector2 = -(battle["across"] as Vector2)  # the attackers' front (the old one-area scrum's orientation)
	if along == Vector2.ZERO:
		along = (means["b"] - means["a"]).orthogonal()
	if along == Vector2.ZERO:
		along = Vector2.RIGHT
	var lanes := Map3DScrum.lanes(units, along, float(tune.get("lane_margin_h", 0.0)) * h, float(tune["depth_h"]) * h,
		float(tune["space_h"]) * h, strikes, float(tune.get("line_clear_h", 0.0)) * h)
	var old: Dictionary = _pts.get(id, {})
	var was_zone: Dictionary = _zone_of.get(id, {})
	var pts: Dictionary = {}
	var zone_of: Dictionary = {}
	var zones: Dictionary = {}  # "a|b" -> zone
	var sides: Dictionary = {}  # "a|b" -> {"a": [fig], "b": [fig]}
	for lane: Dictionary in lanes:
		var zk := "%s|%s" % [lane["a"], lane["b"]]
		var zone: Dictionary = lane["zone"]
		zones[zk] = zone
		sides[zk] = {"a": [], "b": []}
		lane["owners"] = [lane["a"], lane["b"]].filter(func(c: String) -> bool: return strikes.get(c, false))
		var mean := {}
		for code: String in [lane["a"], lane["b"]]:
			mean[code] = Vector2.ZERO
			var mine := (lane["keys"] as Array).filter(func(k: String) -> bool: return figs[k]["code"] == code)
			for k: String in mine:
				mean[code] += (figs[k]["xz"] as Vector2) / float(mine.size())
		for key: String in lane["keys"]:
			var f: Dictionary = figs[key]
			var loose: bool = lane["loose"]  # a turned lane: its men meet anywhere along it
			pts[key] = old[key] if old.has(key) and was_zone.get(key, "") == zk else Map3DScrum.target(key, zone,
				mean[f["code"]], float(tune["cross"]), zone["centre"] if loose else f["xz"],
				float(zone["half_len"]) if loose else float(tune["spread_h"]) * h)
			zone_of[key] = zk
			f["scrum"] = id
			f["zone"] = zk
			(sides[zk][units[f["code"]]["side"]] as Array).append(f)
	_lanes[id] = lanes
	var mine: Array = []
	for key: String in pairs:
		var ka := String(pairs[key]["figs"][0]["key"])
		var kb := String(pairs[key]["figs"][1]["key"])
		if figs.has(ka) and figs.has(kb) and not taken.has(ka) and not taken.has(kb) \
				and zone_of.has(ka) and zone_of.get(ka) == zone_of.get(kb):
			mine.append([key, ka, kb])
			taken[ka] = true
			taken[kb] = true
	var free := func(side: Array) -> Array:
		return side.filter(func(f: Dictionary) -> bool: return not taken.has(f["key"])).map(
			func(f: Dictionary) -> Dictionary: return {"key": f["key"], "xz": pts[f["key"]]})
	for zk: String in sides:
		for p: Dictionary in Map3DScrum.pairs_nearest(free.call(sides[zk]["a"]), free.call(sides[zk]["b"]), float(tune["pair_h"]) * h):
			mine.append(["%s|%s" % [p["a"], p["b"]], p["a"], p["b"]])
			taken[p["a"]] = true
			taken[p["b"]] = true
	var partner: Dictionary = {}
	var was_axes: Dictionary = _axes.get(id, {})
	var axes: Dictionary = {}
	for row: Array in mine:
		wanted[row[0]] = [figs[row[1]], figs[row[2]]]
		var close := Map3DDuel.pair_spacing(figs[row[1]], figs[row[2]], float(tune["close_h"]), float(tune.get("press_h", 0.0)),
			float(tune.get("skin_m", 0.0)))
		var mid: Vector2 = (pts[row[1]] + pts[row[2]]) / 2.0  # a pair meets halfway, at its blows' reach
		axes[row[0]] = was_axes.get(row[0], pts[row[2]] - pts[row[1]])  # kept: turning the laid line again would spin it
		var dir := Map3DDuel.pair_axis(axes[row[0]], figs[row[1]], figs[row[2]])
		row.append_array([dir * close / 2.0, mid])  # half the pair's line, a's side to b's, and its middle
		pts[row[1]] = mid - row[3]
		pts[row[2]] = mid + row[3]
		partner[row[1]] = row[2]
		partner[row[2]] = row[1]
	var was_passes: Dictionary = _passes.get(id, {})
	var passes: Dictionary = {}
	for key: String in pts:
		var mate := String(partner.get(key, ""))
		var had: Array = was_passes.get(key, ["", 0])
		passes[key] = [mate, int(had[1]) if had[0] == mate and was_zone.get(key, "") == zone_of[key] else 0]
	_passes[id] = passes
	hold(pts, mine, partner, zones, zone_of)
	for i in due:
		var pushed := Map3DScrum.separate(pts, float(tune["space_h"]) * h, float(tune["push_h"]) * h, partner)
		for key: String in pts:  # each pass counts for less, so a point comes to rest: a zone with no room for
			# everyone's space has no still answer, and its figures would shuffle about in it for as long as they fight
			pts[key] = (pts[key] as Vector2).lerp(pushed[key], maxf(0.0, 1.0 - int(passes[key][1]) / maxf(1.0, float(tune["settle_passes"]))))
			passes[key][1] += 1
		hold(pts, mine, partner, zones, zone_of)
	_pts[id] = pts
	_zone_of[id] = zone_of
	_axes[id] = axes


## Every point of `pts` held inside its zone, a pair (a row of `mine`: its key, a, b, half its line, its
## middle) moved whole: pressed in on each other, or its line turned by a clamp, its figures would slide out
## to every blow's reach on planted feet and face the old line.
static func hold(pts: Dictionary, mine: Array, partner: Dictionary, zones: Dictionary, zone_of: Dictionary) -> void:
	for key: String in pts:
		if not partner.has(key):
			pts[key] = Map3DScrum.inside(pts[key], zones[zone_of[key]])
	for row: Array in mine:
		var push_a: Vector2 = pts[row[1]] - (row[4] - row[3])
		var push_b: Vector2 = pts[row[2]] - (row[4] + row[3])
		var at: Vector2 = row[4] + (push_a if push_a.length_squared() >= push_b.length_squared() else push_b)
		var zone: Dictionary = zones[zone_of[row[1]]]
		# the middle held in the zone less half the pair's line each way: both figures are then inside
		var half: Vector2 = row[3]
		row[4] = Map3DScrum.inside(at, zone.merged({
			"half_len": maxf(0.0, float(zone["half_len"]) - absf(half.dot(zone["along"]))),
			"half_depth": maxf(0.0, float(zone["half_depth"]) - absf(half.dot(zone["across"])))}, true))
		pts[row[1]] = row[4] - row[3]
		pts[row[2]] = row[4] + row[3]


## Both figures of a scrum pair aimed at each other; whether either changed.
func aim_pair(figs: Array, tune: Dictionary) -> bool:
	var a := aim(figs[0], [figs[1]], tune)
	var b := aim(figs[1], [figs[0]], tune)
	return a or b


## A scrum figure walks to its point and faces `foe` (its partner's point, or a
## waiting figure's nearest foe), turned by its arm's `Map3DDuel.bearing`; set only past `settle_h` of a move, and while
## it walks only past `step_max_h`, so small pushes never restart its walk.
## A long way (past `step_max_h`), or one that goes past `side_h` across its body, turns into it
## (`step_up`): its MARCH only treads fore and aft, so facing its foe it would slide sideways.
## Any other short one steps facing its foe. Whether it changed.
func aim(f: Dictionary, foes: Array, tune: Dictionary) -> bool:
	var pts: Dictionary = _pts.get(int(f["scrum"]), {})
	if not pts.has(f["key"]):
		return false
	var me: Vector2 = pts[f["key"]]
	var near := Vector2.INF
	for g: Dictionary in foes:
		if g.get("zone", "") != f.get("zone", ""):
			continue  # a foe of another pairing is not his to face
		var at: Vector2 = pts.get(g["key"], g["xz"])
		if near == Vector2.INF or me.distance_squared_to(at) < me.distance_squared_to(near):
			near = at
	var child: Dictionary = f["child"]
	var walk: Dictionary = child.get("walk", {})
	if child.has("pace") and child.get("walking", false) and walk.has("s") and not walk.has("charged"):
		# the walk it was given into the fight (Map3DBattleGroups.walk_figure, at its MARCH's own pace) is a
		# charge: the same ground in less time, its MARCH played that much faster by the ground it covers
		walk["s"] = float(walk["s"]) / float(child["pace"])
		walk["charged"] = true
	var offset: Vector2 = me - (f["xz"] as Vector2)
	var was: Vector2 = child.get("duel_offset", Vector2.INF)
	var step_max := float(tune["step_max_h"]) * float(f["h"])
	if was == Vector2.INF:
		child["pace"] = float(tune.get("charge_pace", 1.0))  # into the fight at the charge (2026-12-05: 快速行进到战场)
	else:
		child.erase("pace")
	var yaw := Map3DUnits.facing_yaw(Map3DDuel.strike_heading(near - me, f.get("art", {})), float(child.get("stand_deg", 0.0))) if near != Vector2.INF \
		else float(child.get("duel_yaw", 0.0))
	if was != Vector2.INF and child.get("walking", false) and was.distance_to(offset) <= step_max:
		return false  # walking, a short push waits for its arrival: a restarted walk re-begins its turn (a glide)
	if was != Vector2.INF and was.distance_to(offset) <= float(tune["settle_h"]) * float(f["h"]):
		if absf(angle_difference(float(child.get("duel_yaw", yaw)), yaw)) <= deg_to_rad(float(tune["turn_deg"])):
			return false
		child["duel_yaw"] = yaw  # in its place, but its foe is another: it turns where it stands
		return true
	child["duel_offset"] = offset
	child["duel_yaw"] = yaw
	child["scrum_far"] = true  # its way back to its slot is a walk too (Map3DDuelPace.release)
	var way := offset - (Vector2.ZERO if was == Vector2.INF else was)
	var across := absf(way.dot(Vector2(cos(yaw), -sin(yaw))))  # what Map3DDuelPace.step_rate treads is the rest
	var far := way.length() > step_max or across > float(tune.get("side_h", INF)) * float(f["h"])
	if far or child.get("step_up", false):
		child["step_up"] = true
		child.erase("step_facing")
	elif not child.get("walking", false):
		child["step_facing"] = true
	return true
