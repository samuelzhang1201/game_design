class_name WarPlans
extends StateRecord
## The WAR ROOM's plans: the player's own paper on the plotting table — SUPPOSED enemy pieces
## (one land arm, a headcount, a side) and the staff's STROKES (axis arrows, front lines,
## phase lines, objectives). `state.war_plans`, saved whole, in whole metres of the pack's
## measure; no kernel rule reads them (WarGround's read-only reading of a supposed piece
## aside). Written only through the kernel's commands. Every write raises `rev`, the key the
## room's caches turn on.


## A supposed enemy host, standing where the player put it.
class Piece extends StateRecord:
	const ALWAYS: Array[String] = ["arm", "heads", "side", "x_m", "y_m", "facing_deg"]
	var arm := ""
	var heads := 0
	var side := UNKNOWN      # a kingdom's code, or UNKNOWN
	var x_m := 0
	var y_m := 0
	var facing_deg := 0      # 0 east, 90 south

	func _always() -> Array[String]:
		return ALWAYS

	## Where it stands, in pack px.
	func at_px(repo: DataRepository) -> Vector2:
		return ArmyRoute.metres_to_pack(repo, Vector2i(x_m, y_m))


## A mark of the staff's crayon or pen.
class Stroke extends StateRecord:
	const ALWAYS: Array[String] = ["kind", "colour", "dashed", "flip", "name", "pts", "r_m"]
	const SOMETIMES: Array[String] = ["of"]
	var kind := ""                  # a row of war_plan_kinds
	var colour := "ink"             # one of COLOURS
	var dashed := false             # saved as 0 or 1
	var flip := 0                   # a front's teeth: 0 the drawer's right, 1 the left
	var name := ""
	var pts: Array[Vector2i] = []   # its control points, a ring's centre; saved as pairs
	var r_m := 0                    # a ring's radius, 0 for any other
	var of := ""                    # the supposed piece or intel hint a red arrow is drawn for, "" none

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func clone() -> Stroke:
		return super() as Stroke

	func to_dict() -> Dictionary:
		var d := super()
		d["dashed"] = 1 if dashed else 0
		d["pts"] = pts.map(func(p: Vector2i) -> Array: return [p.x, p.y])
		return d

	func read(d: Dictionary) -> void:
		var typed := d.duplicate()
		typed["dashed"] = int(d.get("dashed", 0)) != 0
		typed["pts"] = MarchRoute.from_pairs(d.get("pts", []))
		super(typed)

	## Its control points in pack px.
	func points_px(repo: DataRepository) -> PackedVector2Array:
		var out := PackedVector2Array()
		for p in pts:
			out.append(ArmyRoute.metres_to_pack(repo, p))
		return out

	## Its radius in pack px (0 but for a ring).
	func radius_px(repo: DataRepository) -> float:
		return ArmyRoute.metres_to_pack(repo, Vector2i(r_m, 0)).x

	## The pack-px box it covers (a ring by its rim).
	func bounds_px(repo: DataRepository) -> Rect2:
		var line := points_px(repo)
		var box := Rect2(line[0], Vector2.ZERO)
		for p in line:
			box = box.expand(p)
		return box.grow(maxf(radius_px(repo), 0.5))


const ALWAYS: Array[String] = ["pieces", "strokes", "next_id", "rev"]
const UNKNOWN := "unknown"
## The two tables, as `clear` names them.
const PIECES := "pieces"
const STROKES := "strokes"
const COLOURS := ["blue", "red", "ink"]
const _ROMAN := [[10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]

var pieces: Dictionary[String, Piece] = {}     ## "p<n>" -> Piece
var strokes: Dictionary[String, Stroke] = {}   ## "s<n>" -> Stroke
var next_id := 0                               ## the last number given, to either
var rev := 0


func _always() -> Array[String]:
	return ALWAYS


func clone() -> WarPlans:
	return super() as WarPlans


## The plans of `state`, to be written (StateRecord.to_write).
static func edit_of(state: GameState) -> WarPlans:
	state.war_plans = state.war_plans.to_write() as WarPlans
	return state.war_plans


## The land arms a supposed piece may be: every unit type that is not a
## separate force (the fleet), in the pack's order.
static func arms(repo: DataRepository) -> Array:
	var out: Array = []
	var types: Dictionary = repo.world_table("military", "unit_types")
	for arm: String in types:
		if String((types[arm] as Dictionary).get("separate", "0")) != "1":
			out.append(arm)
	return out


## The sides a supposed host may take: every kingdom but the crown's, by code,
## then Unknown.
static func sides(repo: DataRepository) -> Array:
	var mine := repo.resolve_realm("player_realm")
	var out: Array = repo.kingdoms.keys().filter(func(k: String) -> bool: return k != mine)
	out.sort()
	out.append(UNKNOWN)
	return out


## Heads as the form keeps them: within war_plan_heads_min..max, a whole
## number of war_plan_heads_step (the nearest).
static func heads_of(repo: DataRepository, heads: int) -> int:
	var step := maxi(int(repo.bal("war_plan_heads_step")), 1)
	var h := roundi(float(heads) / float(step)) * step
	return clampi(h, int(repo.bal("war_plan_heads_min")), int(repo.bal("war_plan_heads_max")))


## The side the Place form offers first: the ground's holder when foreign,
## else the side chosen last, else Unknown.
static func default_side(repo: DataRepository, state: GameState, pos: Vector2, last: String) -> String:
	var cell := MapEconomy.cell_at(repo, pos)
	var prov := MapManors.province_of(repo, cell, state) if cell >= 0 else ""
	var holder := MapOwnership.owner_of(repo, state, prov) if prov != "" else ""
	if holder != "" and holder != repo.resolve_realm("player_realm") and repo.kingdoms.has(holder):
		return holder
	return last if last in sides(repo) else UNKNOWN


static func __on_land(repo: DataRepository, pos: Vector2) -> bool:
	var cell := MapEconomy.cell_at(repo, pos)
	return cell >= 0 and not MapTerrain.is_water(repo.cells[cell])


func __number() -> int:
	next_id += 1
	return next_id


func __changed() -> void:
	touch()
	rev += 1


# --- supposed pieces --------------------------------------------------------

## Why a supposed piece cannot stand there, a message; "" when it can.
func refusal(repo: DataRepository, arm: String, side: String, pos: Vector2) -> Variant:
	if not arm in arms(repo):
		return Msg.make("war.plan.refused.arm")
	if not side in sides(repo):
		return Msg.make("war.plan.refused.side")
	if not __on_land(repo, pos):
		return Msg.make("war.plan.refused.on_land")
	var cap := int(repo.bal("war_plan_pieces_max"))
	if pieces.size() >= cap:
		return Msg.make("war.plan.refused.pieces_full", {"cap": cap})
	return ""


## Places a supposed piece; its id, "" when refused.
func place(repo: DataRepository, arm: String, heads: int, side: String, pos: Vector2, facing_deg := 0) -> String:
	if not Msg.is_blank(refusal(repo, arm, side, pos)):
		return ""
	__changed()
	var p := Piece.new()
	__describe(repo, p, arm, heads, side)
	__stand(repo, p, pos, facing_deg)
	var id := "p%d" % __number()
	pieces[id] = p
	return id


static func __describe(repo: DataRepository, p: Piece, arm: String, heads: int, side: String) -> void:
	p.arm = arm
	p.heads = heads_of(repo, heads)
	p.side = side


static func __stand(repo: DataRepository, p: Piece, pos: Vector2, facing_deg: int) -> void:
	var m := ArmyRoute.pack_to_metres(repo, pos)
	p.x_m = m.x
	p.y_m = m.y
	p.facing_deg = posmod(facing_deg, 360)


func move_piece(repo: DataRepository, id: String, to_px: Vector2, facing_deg: int) -> bool:
	if not pieces.has(id) or not __on_land(repo, to_px):
		return false
	__changed()
	__stand(repo, pieces[id], to_px, facing_deg)
	return true


func edit_piece(repo: DataRepository, id: String, arm: String, heads: int, side: String) -> bool:
	if not pieces.has(id) or not arm in arms(repo) or not side in sides(repo):
		return false
	__changed()
	__describe(repo, pieces[id], arm, heads, side)
	return true


## The supposed pieces standing in a pack-px rect, in the order of their ids.
func pieces_in(repo: DataRepository, rect: Rect2) -> Dictionary[String, Piece]:
	var out: Dictionary[String, Piece] = {}
	var ids := pieces.keys()
	ids.sort()
	for id: String in ids:
		if rect.has_point(pieces[id].at_px(repo)):
			out[id] = pieces[id]
	return out


## The supposed piece nearest a pack point within `km` of the pack's measure,
## null when none.
func piece_near(repo: DataRepository, at: Vector2, km: float) -> Piece:
	var reach := km * WarSheets.px_per_unit(repo)
	var best: Piece = null
	for p: Piece in pieces_in(repo, Rect2(at - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)).values():
		var d := p.at_px(repo).distance_to(at)
		if d <= reach:
			reach = d
			best = p
	return best


# --- both -------------------------------------------------------------------

## Removes a piece or a stroke by id; a piece takes the red arrows drawn
## for it (`of`) with it.
func remove(id: String) -> bool:
	if not pieces.has(id) and not strokes.has(id):
		return false
	__changed()
	pieces.erase(id)
	strokes.erase(id)
	for sid: String in strokes.keys():
		if strokes[sid].of == id:
			strokes.erase(sid)
	return true


## Removes every piece (`kind` PIECES) or stroke (STROKES) lying in a rect;
## how many went.
func clear(repo: DataRepository, kind: String, rect: Rect2) -> int:
	var hits: Array = pieces_in(repo, rect).keys() if kind == PIECES else strokes_in(repo, rect).keys()
	if hits.is_empty():
		return 0
	__changed()
	for id: String in hits:
		pieces.erase(id)
		strokes.erase(id)
	return hits.size()


## Puts a snapshot of the plans back (the room's undo): a change like any other.
func restore(snapshot: WarPlans) -> void:
	__changed()
	var back := snapshot.clone()
	pieces = back.pieces
	strokes = back.strokes
	next_id = back.next_id
	rev = maxi(rev, back.rev + 1)


# --- strokes ----------------------------------------------------------------

## Why a stroke cannot be drawn; "" when it can. A path needs two points to
## war_plan_points_max; a ring one point and a radius.
func stroke_refusal(repo: DataRepository, kind: String, colour: String, pts_px: PackedVector2Array, r_px: float,
		name: String) -> Variant:
	if not repo.war_plan_kinds.has(kind):
		return Msg.make("war.plan.refused.mark")
	if not colour in COLOURS:
		return Msg.make("war.plan.refused.colour")
	var shape: Variant = __shape_refusal(repo, kind, pts_px, r_px)
	if not Msg.is_blank(shape):
		return shape
	if name.length() > int(repo.bal("war_plan_name_chars")):
		return Msg.make("war.plan.refused.name_long", {"letters": int(repo.bal("war_plan_name_chars"))})
	var cap := int(repo.bal("war_plan_strokes_max"))
	if strokes.size() >= cap:
		return Msg.make("war.plan.refused.marks_full", {"cap": cap})
	return ""


static func __shape_refusal(repo: DataRepository, kind: String, pts_px: PackedVector2Array, r_px: float) -> Variant:
	match String(repo.war_plan_kinds[kind]["gesture"]):
		"ring":
			if pts_px.size() != 1 or r_px <= 0.0:
				return Msg.make("war.plan.refused.ring")
		"point":
			if pts_px.size() != 1:
				return Msg.make("war.plan.refused.point")
		_:
			if pts_px.size() < 2:
				return Msg.make("war.plan.refused.line_short")
	if pts_px.size() > int(repo.bal("war_plan_points_max")):
		return Msg.make("war.plan.refused.line_long", {"points": int(repo.bal("war_plan_points_max"))})
	return ""


static func __set_shape(repo: DataRepository, s: Stroke, pts_px: PackedVector2Array, r_px: float) -> void:
	s.pts.clear()
	for p in pts_px:
		s.pts.append(ArmyRoute.pack_to_metres(repo, p))
	s.r_m = ArmyRoute.pack_to_metres(repo, Vector2(r_px, 0.0)).x


## Draws a stroke; its id, "" when refused. `flip` its facing (a front's
## teeth: 0 the drawer's right, 1 the left; -1 the right); `of` the supposed
## piece or intel hint a red arrow is drawn for, "" none.
func draw(repo: DataRepository, kind: String, colour: String, pts_px: PackedVector2Array, r_px: float, name: String,
		dashed := false, flip := -1, of := "") -> String:
	if not Msg.is_blank(stroke_refusal(repo, kind, colour, pts_px, r_px, name)):
		return ""
	__changed()
	var s := Stroke.new()
	s.kind = kind
	s.colour = colour
	s.dashed = dashed
	s.flip = 1 if flip == 1 else 0
	s.name = name
	s.of = of
	__set_shape(repo, s, pts_px, r_px)
	var id := "s%d" % __number()
	strokes[id] = s
	return id


## A front's facing: the stored `flip` that puts its teeth on the side of
## `pts` (its control points, any y-down frame) where the NEAREST of
## `targets` lies — 0 the drawer's right, 1 the left; with no target, the
## left.
static func facing_flip(pts: PackedVector2Array, targets: Array) -> int:
	if pts.size() < 2 or targets.is_empty():
		return 1
	var best := INF
	var flip := 1
	for t: Vector2 in targets:
		for i in range(1, pts.size()):
			var q := Geometry2D.get_closest_point_to_segment(t, pts[i - 1], pts[i])
			var d := q.distance_to(t)
			if d < best:
				best = d
				var dir := (pts[i] - pts[i - 1]).normalized()
				flip = 0 if (t - q).dot(Vector2(-dir.y, dir.x)) > 0.0 else 1
	return flip


## What a front of `colour` faces (pack px): for red, the blue strokes'
## points and `ours` (our pieces); for blue, the red strokes' points and the
## supposed pieces; nothing for ink. The stroke `except_id` is left out.
func opposing_points(repo: DataRepository, colour: String, ours: Array, except_id := "") -> Array:
	var out: Array = []
	if not colour in ["red", "blue"]:
		return out
	var other := "blue" if colour == "red" else "red"
	var ids := strokes.keys()
	ids.sort()
	for id: String in ids:
		if id != except_id and strokes[id].colour == other:
			out.append_array(Array(strokes[id].points_px(repo)))
	if colour == "red":
		out.append_array(ours)
	else:
		for p: Piece in pieces_in(repo, Rect2(-Vector2.ONE * 1e9, Vector2.ONE * 2e9)).values():
			out.append(p.at_px(repo))
	return out


## The strokes whose box touches a pack-px rect, in the order they were drawn.
func strokes_in(repo: DataRepository, rect: Rect2) -> Dictionary[String, Stroke]:
	var out: Dictionary[String, Stroke] = {}
	var ids := strokes.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return a.substr(1).to_int() < b.substr(1).to_int())
	for id: String in ids:
		if strokes[id].bounds_px(repo).intersects(rect):
			out[id] = strokes[id]
	return out


## Gives a stroke other points, and a ring another radius (below 0: as it is).
func reshape(repo: DataRepository, id: String, pts_px: PackedVector2Array, r_px := -1.0) -> bool:
	if not strokes.has(id):
		return false
	var r := strokes[id].radius_px(repo) if r_px < 0.0 else r_px
	if not Msg.is_blank(__shape_refusal(repo, strokes[id].kind, pts_px, r)):
		return false
	__changed()
	__set_shape(repo, strokes[id], pts_px, r)
	return true


func shift(repo: DataRepository, id: String, offset_px: Vector2) -> bool:
	if not strokes.has(id):
		return false
	var pts := strokes[id].points_px(repo)
	for i in pts.size():
		pts[i] += offset_px
	return reshape(repo, id, pts)


## Changes a stroke's `colour`, `dashed`, `flip` or `name`.
func restyle(repo: DataRepository, id: String, changes: Dictionary) -> bool:
	if not strokes.has(id):
		return false
	if changes.has("colour") and not String(changes["colour"]) in COLOURS:
		return false
	if changes.has("name") and String(changes["name"]).length() > int(repo.bal("war_plan_name_chars")):
		return false
	__changed()
	var s := strokes[id]
	s.colour = String(changes.get("colour", s.colour))
	s.name = String(changes.get("name", s.name))
	s.dashed = bool(changes.get("dashed", s.dashed))
	s.flip = 1 if int(changes.get("flip", s.flip)) != 0 else 0
	return true


## The first default name of a kind no stroke carries yet ("Line II",
## "Obj. B", "3"); "" for a kind with none.
func next_name(repo: DataRepository, kind: String) -> String:
	var pattern := String((repo.war_plan_kinds.get(kind, {}) as Dictionary).get("name_default", ""))
	if pattern == "":
		return ""
	var used := {}
	for s: Stroke in strokes.values():
		if s.kind == kind:
			used[s.name] = true
	var n := 1
	while true:
		var name := pattern.format({"roman": roman(n), "letter": letters(n), "n": str(n)})
		if not used.has(name):
			return name
		n += 1
	return ""


static func roman(n: int) -> String:
	var out := ""
	var left := n
	for pair: Array in _ROMAN:
		while left >= int(pair[0]):
			out += String(pair[1])
			left -= int(pair[0])
	return out if n <= 39 else str(n)


## 1 -> A, 26 -> Z, 27 -> AA (the sheets' own column letters).
static func letters(n: int) -> String:
	return WarSheets.column_letters(n - 1)
