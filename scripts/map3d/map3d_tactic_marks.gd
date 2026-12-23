class_name Map3DTacticMarks
extends MultiMeshInstance3D
## The places a tactic would give a unit's men, laid on the ground while the player points at it in
## the stand-off's panel: an arrowhead a man, pointing the way he would look. View-only; the unit's
## men do not move for it. `Map3DLayerUnits` owns the one there is.

const MATERIAL := preload("res://scenes/map3d/materials/tactic_mark.tres")


func _init() -> void:
	name = "TacticMarks"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material_override = MATERIAL
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = __arrowhead()


## Lays the places of `tactic` for the block `piece`; none for a unit in no battle.
func lay(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, tactic: String) -> void:
	if piece == null or not piece.in_battle() or piece.battle.groups.is_empty() or tactic == "":
		clear()
		return
	var shape := Map3DBattleGroups.shape_of(ctx, cam, piece, tactic)
	var size := minf(shape.pitch.x, shape.pitch.y) * ctx.repo.bal("map3d_tactic_mark_share")
	multimesh.instance_count = piece.battle.groups.size()
	for i: int in piece.battle.groups.size():
		var place := Map3DBlock.place_of(ctx.repo, tactic, piece.battle.groups[i].slot)
		var xz := Map3DBattleGroups.spot_xz(piece.battle, shape, place)
		var look := WarFront.facing_vector(piece.battle.facing_deg + place.turn_deg)
		var sit := Map3DUnits.seat_at(ctx.repo, ctx.height_at, xz, Vector2(0.5, 0.5), 0.0, size)
		var basis := Map3DBattleGroups.seat_basis(sit["normal"], atan2(-look.x, -look.y)).scaled(Vector3.ONE * size)
		multimesh.set_instance_transform(i, Transform3D(basis,
			Vector3(xz.x, ctx.height_at(xz) + ctx.repo.bal("map3d_tactic_mark_lift_m"), xz.y)))
	show()


func clear() -> void:
	hide()
	multimesh.instance_count = 0


## A flat arrowhead one metre long, its tip at -Z.
static func __arrowhead() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, -0.5), Vector3(0.42, 0, 0.5), Vector3(0, 0, 0.24), Vector3(-0.42, 0, 0.5)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out
