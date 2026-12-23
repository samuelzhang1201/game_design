class_name Map3DUnitGround
extends RefCounted
## What a drawn piece does to the land it stands on, so that its figures stand ON it and
## apart from it: the crowns and hedges inside its footprint are gone (the boxes
## Map3DLayerTrees hands to tree_card.gdshader), and the ground at each figure's feet is
## shaded (SHADE, a soft patch lying on his seat). The sun's own shadows are kept faint by
## rule (Map3DSun) and half the day fainter still, so they cannot seat a figure by themselves.
## View only: nothing here is saved or read by the kernel.

## The shade under one figure, 1 x 1 m before it is scaled; its darkness and its fall-off are
## edited in the scene. A flat sprite and not a Decal: a decal is priced at every pixel its box
## covers, whatever is drawn there, and a battle's figures up close fill the screen.
const SHADE := preload("res://scenes/map3d/unit_contact_shade.tscn")
const SHADE_NAME := "ContactShade"
## The boxes tree_card.gdshader holds (its CLEAR_MAX); the farthest from the camera drop out.
const MAX_BOXES := 64

## code -> the ground kept clear for it, [Rect2 in its own frame, the frame's angle, where it
## stood if it rested then (_stand)]: while it rests there its men take the same ground.
var _kept: Dictionary = {}


## A shade under every figure of `piece` and its commander: the figure's own standing extent
## and a rim round it, map3d_unit_shade_rim x its narrower side (a share of the LONG side
## ran a rank of horses' shades together into one black field). Added once a figure.
static func shade(repo: DataRepository, piece: Map3DPiece) -> void:
	var rim := repo.bal("map3d_unit_shade_rim")
	for fig: Node3D in figures(piece):
		if fig.has_node(SHADE_NAME):
			continue
		var body: Node3D = fig.get_child(0) if fig is Map3DCommanderRider else fig
		var half := Map3DUnits.stand_extent(body)
		half += Vector2.ONE * minf(half.x, half.y) * rim
		var patch := SHADE.instantiate() as Sprite3D
		patch.name = SHADE_NAME
		patch.scale = Vector3(half.x * 2.0, 1.0, half.y * 2.0)
		fig.add_child(patch)  # no owner: never saved into the authored scene


## Every figure of `piece`, in either layout, its commander last.
static func figures(piece: Map3DPiece) -> Array:
	var out: Array = []
	if piece.in_battle():
		for group: Map3DPiece.Group in piece.battle.groups:
			out.append_array(group.figure.build.figs)
	else:
		out.append_array(piece.build.figs)
	var rider := Map3DCommanderRider.of_piece(piece)
	if rider != null:
		out.append(rider)
	return out


## The ground the pieces of `units` keep clear now, nearest `eye` (world XZ) first, none past
## `far_m`: [{at: centre, half: half extents, angle, pad, y: the ground's height}], world metres. A box takes new
## ground at once and gives it back at map3d_unit_clear_back_mps, so a man stepping in and
## out of a duel never makes the wood behind him twitch. A box wholly outside `frame` (the
## camera's frustum planes) is left out: every crown's vertex pays for every box.
func boxes(units: Map3DLayerUnits, repo: DataRepository, eye: Vector2, far_m: float, delta: float,
		frame: Array[Plane] = []) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	if units.shown:
		for code: String in units.shown_positions():
			var piece := units.built_piece(code)
			if piece == null or not piece.build.node.visible \
					or eye.distance_to(units.shown_positions()[code]) > far_m:
				continue
			var high := Map3DUnitGround.height_of(piece)
			var pad := high * repo.bal("map3d_unit_clear_pad")
			var node_y := piece.build.node.global_position.y
			var rider := Map3DCommanderRider.of_piece(piece)
			var stand := _stand(piece) if units.rests(code) else []
			var was: Array = _kept.get(code, [])
			var box := was if not stand.is_empty() and not was.is_empty() and was[2] == stand else _box_of(piece, rider, was, repo, delta)
			if not box.is_empty():
				seen[code] = [box[0], box[1], stand]
				var ground: Rect2 = box[0]
				out.append({"at": ground.get_center().rotated(box[1]), "half": ground.size * 0.5, "angle": box[1], "pad": pad, "y": node_y})
			# he stands clear of his men, before or behind them: the ground between keeps its trees
			var stands: Array = rider.clear_at() if rider != null else []
			if not stands.is_empty():
				out.append({"at": stands[0], "half": Vector2.ZERO,
					"angle": 0.0, "pad": pad, "y": node_y})
	_kept = seen
	out = out.filter(func(b: Dictionary) -> bool: return not _outside(b, frame))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return eye.distance_squared_to(a["at"]) < eye.distance_squared_to(b["at"]))
	return out.slice(0, MAX_BOXES)


## The piece's node and where it stands.
static func _stand(piece: Map3DPiece) -> Array:
	return [piece.build.node.get_instance_id(), piece.build.node.global_transform]


## The ground `piece`'s men take now, [Rect2, its frame's angle], from what they took `was`; [] with none.
static func _box_of(piece: Map3DPiece, rider: Map3DCommanderRider, was: Array, repo: DataRepository, delta: float) -> Array:
	var men := figures(piece).filter(func(f: Node3D) -> bool: return f != rider and f.is_inside_tree())
	if men.is_empty():
		return []
	var angle := _angle(piece)
	var now := span(men.map(func(f: Node3D) -> Vector2: return Vector2(f.global_position.x, f.global_position.z)), angle)
	# a march carries its box along whole; only a battle's men move inside theirs
	if piece.in_battle() and not was.is_empty() and is_equal_approx(was[1], angle):
		now = eased(was[0], now, repo.bal("map3d_unit_clear_back_mps") * delta)
	return [now, angle]


## Whether a box, its ragged edge and the crowns on that edge all lie past one of `frame`'s planes.
static func _outside(box: Dictionary, frame: Array[Plane]) -> bool:
	var at := Vector3(box["at"].x, box["y"], box["at"].y)
	var reach: float = (box["half"] as Vector2).length() + box["pad"] * 3.0
	return frame.any(func(p: Plane) -> bool: return p.distance_to(at) > reach)


## The box round `points` (world XZ) in the frame turned by `angle`.
static func span(points: Array, angle: float) -> Rect2:
	var box := Rect2((points[0] as Vector2).rotated(-angle), Vector2.ZERO)
	for p: Vector2 in points:
		box = box.expand(p.rotated(-angle))
	return box


## `was` carried toward `now`: each side out at once, back in by `back` metres at most.
static func eased(was: Rect2, now: Rect2, back: float) -> Rect2:
	var lo := Vector2(minf(now.position.x, was.position.x + back), minf(now.position.y, was.position.y + back))
	var hi := Vector2(maxf(now.end.x, was.end.x - back), maxf(now.end.y, was.end.y - back))
	return Rect2(lo, hi - lo)


## A figure's drawn height, world metres.
static func height_of(piece: Map3DPiece) -> float:
	if piece.in_battle():
		return piece.battle.height_m  # already world metres (Map3DBattleGroups.place)
	return piece.build.height_m * piece.build.node.global_basis.get_scale().x


## The way the piece's ranks run, as an angle in world XZ.
static func _angle(piece: Map3DPiece) -> float:
	if piece.in_battle():
		return WarFront.facing_vector(piece.battle.facing_deg).angle()
	var ahead := piece.build.node.global_basis.z
	return Vector2(ahead.x, ahead.z).angle()
