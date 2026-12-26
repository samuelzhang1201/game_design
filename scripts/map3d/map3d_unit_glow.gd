class_name Map3DUnitGlow
extends RefCounted
## A selected regiment piece's glow, a faint glow under the piece, never a box
## or a number: a grid, child of the
## piece's formation node, DRAPED on the ground under the figures (`place`),
## depth-tested so the figures
## draw over it. Its look is `scenes/map3d/materials/unit_select_glow.tres`
## (+ `unit_select_glow.gdshader`); its size is balance map3d_unit_glow_ratio ×
## the piece's half EXTENT, an ellipse (a line of four is long and thin).
## The band is narrow: `map3d_unit_glow_inner` to
## `map3d_unit_glow_peak`, set per piece as instance uniforms.
## A battle's block has one as a marching piece has, round all its men (`place_block`).

const MATERIAL := preload("res://scenes/map3d/materials/unit_select_glow.tres")
const NAME := "Glow"


## The piece's glow node, made on first use (no owner: never saved).
static func node_of(repo: DataRepository, piece: Map3DPiece) -> MeshInstance3D:
	var host := piece.build.node
	var glow := host.get_node_or_null(NAME) as MeshInstance3D
	if glow != null:
		return glow
	var quad := PlaneMesh.new()  # lies in its XZ plane
	var half: Vector2 = piece.build.extent * repo.bal("map3d_unit_glow_ratio")
	quad.size = half * 2.0
	glow = MeshInstance3D.new()
	glow.name = NAME
	glow.mesh = quad
	glow.material_override = MATERIAL
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.set_instance_shader_parameter("half_m", half)
	glow.set_instance_shader_parameter("inner", repo.bal("map3d_unit_glow_inner"))
	glow.set_instance_shader_parameter("peak", repo.bal("map3d_unit_glow_peak"))
	glow.visible = false
	host.add_child(glow)
	return glow


## Shown or hidden, and DRAPED on the ground: the quad's grid is laid over the
## heightmap under the piece (`height_at`, world XZ -> metres), so on a slope
## the ring lies on the slope's own face, never a flat plane floating over its
## low side. Each point sits map3d_unit_glow_lift of the piece's height over the
## ground; `k` is the piece's scale. Re-draped only when the piece is re-seated.
static func place(repo: DataRepository, height_at: Callable, piece: Map3DPiece, on: bool, k: float) -> void:
	if not on:
		__put_out(piece)
		return
	__lay(repo, height_at, piece, Transform3D.IDENTITY, piece.build.extent * repo.bal("map3d_unit_glow_ratio"),
		piece.build.height_m * k * repo.bal("map3d_unit_glow_lift"), [piece.seat.key, piece.build.node.transform])


## The same for a battle's block: one oval round its men as they are drawn, turned the way its front lies. A man
## out on his unit's ride counts where he set off from, so the ring keeps the block's place for him. The band is a thin
## line and the ground inside it is left as it is: several stand side by side.
static func place_block(repo: DataRepository, height_at: Callable, piece: Map3DPiece, on: bool) -> void:
	var battle := piece.battle
	if not on or battle.groups.is_empty():
		__put_out(piece)
		return
	var face := MapCoords.facing_vector(battle.lay_deg)
	var across := Vector2(face.y, -face.x)
	var low := Vector2.INF
	var high := -Vector2.INF
	var figure := Vector2.ZERO  # the half extent of its largest man
	var height := 0.0
	for group: Map3DPiece.Group in battle.groups:
		var man := group.figure
		var rider := man.figure.rider
		var at := rider.out.get_point_position(0) if rider != null else man.figure.at.xz
		var way := Vector2(at.dot(across), at.dot(face))
		low = low.min(way)
		high = high.max(way)
		var k := man.build.node.scale.x
		figure = figure.max(man.build.extent * k)
		height = maxf(height, man.build.height_m * k)
	var middle := (low + high) * 0.5
	var root := piece.build.node.position
	var centre := across * middle.x + face * middle.y - Vector2(root.x, root.z)
	var lie := Transform3D(Basis(Vector3(across.x, 0, across.y), Vector3.UP, Vector3(face.x, 0, face.y)),
		Vector3(centre.x, 0.0, centre.y))
	var half := ((high - low) * 0.5 + figure) * repo.bal("map3d_battle_glow_ratio")
	__lay(repo, height_at, piece, lie, half, height * repo.bal("map3d_unit_glow_lift"), [root, lie, half])
	var glow := node_of(repo, piece)
	glow.set_instance_shader_parameter("inner", repo.bal("map3d_battle_glow_inner"))
	glow.set_instance_shader_parameter("peak", repo.bal("map3d_battle_glow_peak"))
	glow.set_instance_shader_parameter("fill", 0.0)


static func __put_out(piece: Map3DPiece) -> void:
	var glow := piece.build.node.get_node_or_null(NAME) as MeshInstance3D
	if glow != null:
		glow.visible = false


## Lights the piece's glow, `half` in size and lying at `lie` in its node's frame; draped again only when `key` has
## changed.
static func __lay(repo: DataRepository, height_at: Callable, piece: Map3DPiece, lie: Transform3D, half: Vector2,
		lift_m: float, key: Array) -> void:
	var glow := node_of(repo, piece)
	if not glow.visible or piece.looks.glow_key != key:
		piece.looks.glow_key = key
		glow.transform = lie
		glow.set_instance_shader_parameter("half_m", half)
		glow.mesh = draped(repo, height_at, piece.build.node.transform * lie, half, lift_m)
	glow.visible = true


## The glow's mesh in its own frame, `host_xf` in the world: a GRID x GRID lattice over the
## quad (local half extent `half`), each vertex dropped onto the ground under
## its world position plus `lift_m`; UV 0..1 across the quad (the shader's).
static func draped(repo: DataRepository, height_at: Callable, host_xf: Transform3D, half: Vector2,
		lift_m: float) -> ArrayMesh:
	var n := int(repo.bal("map3d_unit_glow_grid"))
	var inv := host_xf.affine_inverse()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var u := float(i) / n
			var v := float(j) / n
			var local := Vector3((u * 2.0 - 1.0) * half.x, 0.0, (v * 2.0 - 1.0) * half.y)
			var w := host_xf * local
			verts.append(inv * Vector3(w.x, float(height_at.call(Vector2(w.x, w.z))) + lift_m, w.z))
			uvs.append(Vector2(u, v))
			normals.append(Vector3.UP)
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			idx.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Whether the piece's glow shows (tests).
static func shown(piece: Map3DPiece) -> bool:
	var glow := piece.build.node.get_node_or_null(NAME) as Node3D
	return glow != null and glow.visible
