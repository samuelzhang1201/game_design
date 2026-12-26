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

var __kept: Dictionary[String, Kept] = {}  ## by unit
var cuts := 0  ## how often the boxes were worked out (tests)


## Ground that is kept clear, world metres.
class Box:
	var at := Vector2.ZERO  ## its centre, XZ
	var half := Vector2.ZERO  ## half its sides, in the frame turned by `angle`
	var angle := 0.0
	var pad := 0.0  ## how wide its ragged edge is
	var y := 0.0  ## the ground's height

	func _init(p_at: Vector2, p_half: Vector2, p_angle: float, p_pad: float, p_y: float) -> void:
		at = p_at
		half = p_half
		angle = p_angle
		pad = p_pad
		y = p_y

	## Whether it, its ragged edge and the crowns on that edge all lie past one of `frame`'s planes.
	func outside(frame: Array[Plane]) -> bool:
		var middle := Vector3(at.x, y, at.y)
		var reach := half.length() + pad * 3.0
		return frame.any(func(p: Plane) -> bool: return p.distance_to(middle) > reach)


## The ground a unit's men took when it was last looked at. While the piece rests where it stood
## then, they take the same.
class Kept:
	var ground := Rect2()  ## in the frame turned by `angle`
	var angle := 0.0
	var node := 0  ## the piece's node, if it rested then; else 0
	var stood := Transform3D.IDENTITY  ## and where that stood

	func _init(p_ground: Rect2, p_angle: float) -> void:
		ground = p_ground
		angle = p_angle

	func rests_at(piece: Map3DPiece) -> bool:
		return node == piece.build.node.get_instance_id() and stood == piece.build.node.global_transform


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
## `far_m`. A box takes new ground at once and gives it back at map3d_unit_clear_back_mps, so a man
## stepping in and out of a duel never makes the wood behind him twitch. A box wholly outside
## `frame` (the camera's frustum planes) is left out: every crown's vertex pays for every box.
func boxes(units: Map3DLayerUnits, repo: DataRepository, eye: Vector2, far_m: float, delta: float,
		frame: Array[Plane] = []) -> Array[Box]:
	cuts += 1
	var out: Array[Box] = []
	var seen: Dictionary[String, Kept] = {}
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
			var rests := units.rests(code)
			var kept: Kept = __kept.get(code)
			if not rests or kept == null or not kept.rests_at(piece):
				kept = __ground_of(piece, rider, kept, repo, delta)
			if kept != null:
				kept.node = piece.build.node.get_instance_id() if rests else 0
				kept.stood = piece.build.node.global_transform
				seen[code] = kept
				out.append(Box.new(kept.ground.get_center().rotated(kept.angle), kept.ground.size * 0.5, kept.angle, pad, node_y))
			# he stands clear of his men, before or behind them: the ground between keeps its trees
			if rider != null:
				for at in rider.clear_at():
					out.append(Box.new(at, Vector2.ZERO, 0.0, pad, node_y))
	__kept = seen
	out = out.filter(func(b: Box) -> bool: return not b.outside(frame))
	out.sort_custom(func(a: Box, b: Box) -> bool:
		return eye.distance_squared_to(a.at) < eye.distance_squared_to(b.at))
	return out.slice(0, MAX_BOXES)


## The ground `piece`'s men take now, from what they took `was` (null: nothing); null with no men.
static func __ground_of(piece: Map3DPiece, rider: Map3DCommanderRider, was: Kept, repo: DataRepository, delta: float) -> Kept:
	var men := figures(piece).filter(func(f: Node3D) -> bool: return f != rider and f.is_inside_tree())
	if men.is_empty():
		return null
	var angle := _angle(piece)
	var now := span(men.map(func(f: Node3D) -> Vector2: return Vector2(f.global_position.x, f.global_position.z)), angle)
	# a march carries its box along whole; only a battle's men move inside theirs
	if piece.in_battle() and was != null and is_equal_approx(was.angle, angle):
		now = eased(was.ground, now, repo.bal("map3d_unit_clear_back_mps") * delta)
	return Kept.new(now, angle)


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
		return MapCoords.facing_vector(piece.battle.facing_deg).angle()
	var ahead := piece.build.node.global_basis.z
	return Vector2(ahead.x, ahead.z).angle()
