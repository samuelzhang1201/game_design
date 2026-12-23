class_name Map3DUnitFires
extends RefCounted
## The fires of the armies by night. A unit on the march carries torches, one man in BEARERS and
## its commander, each in the fist army_art.csv `torch` names; in a battle its reserves hold them,
## no fighting hand. A unit that stands has a campfire on the free ground by its men, on the side
## of its tents. They hang on the figures' own bones and are looked at a few times a second, only at night,
## so a resting unit stays at rest; at dawn they are all taken away. Only the pieces drawn have
## fires: a foe out of sight and a ghost have none. Their light is the Fires layer's to cast
## (`lights`). View-only.

const SHAFT_WOOD := preload("res://scenes/map3d/materials/torch_shaft.tres")
const LOOK_S := 0.25
const BEARERS := 2
const COMMANDER_GRIP := "h_rein_hand.l"
## In a figure's own metres: a torch's flame, its shaft and how much of it is above the hand.
const FLAME_M := 0.42
const SHAFT_M := 0.75
const ABOVE_M := 0.5
## A campfire lies on the land and has the land's measure, not the piece's (metres); its light is
## that of a fire this tall beside a man of the size he has in a battle, or no piece would be lit.
const CAMPFIRE_M := 3.6
const CAMPFIRE_GLOW := 0.8
const WAYS := 12  ## round the men a free place for the campfire is sought
const KINDLE_S := 1.2
## A unit casts one light: its campfire's, or for all its torches a stronger one, hung higher.
const CAMPFIRE_LIGHT := 2.2
const TORCH_LIGHT := 5.0
const TORCH_LIFT := 2.0

enum Kind {NONE, MARCH, STAND, BATTLE}

var __flame: ShaderMaterial
var __wood: Material
var __shaft: Mesh
var __logs: Mesh
var __units: Dictionary[String, Lit] = {}
var __grips: Dictionary[String, Basis] = {}  ## model -> how a torch sits in the hand
var __wait := 0.0


## One unit's fires.
class Lit:
	var kind := Kind.NONE
	var of: Array = []  ## what they were lit for: the piece, and a battle's groups
	var nodes: Array[Node3D] = []  ## all of theirs, freed with them
	var light: Light


## Where a unit's fires cast light from: a flame `tall` world metres high.
class Light:
	var node: Node3D
	var tall := 0.0
	var share := CAMPFIRE_LIGHT  ## its strength beside a town's fire of its height
	var ground := false  ## a campfire, no torch in a hand
	var lift := 0.8  ## how high over the flame's foot it hangs, in heights


## The towns' flame and wood (the Fires layer's); without them no fire is lit.
func wear(flame: ShaderMaterial, wood: Material) -> void:
	__flame = flame
	__wood = wood


## The lights of the units drawn, one each.
func lights() -> Array[Light]:
	var out: Array[Light] = []
	for code in __units:
		var light := __units[code].light
		if light != null and is_instance_valid(light.node) and light.node.is_visible_in_tree():
			out.append(light)
	return out


func clear() -> void:
	for code: String in __units.keys():
		__put_out(code)


## A look at the pieces, when it is due: each unit's fires are those of what it does now.
func step(layer: Map3DLayerUnits, pieces: Dictionary, walk: Map3DUnitWalk, delta: float) -> void:
	__wait -= delta
	if __wait > 0.0 or __flame == null:
		return
	__wait = LOOK_S
	if Map3DDaylight.lamps() <= 0.0:
		clear()
		return
	for code: String in __units.keys():
		if not pieces.has(code):
			__put_out(code)
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if code.begins_with(Sighting.GHOST_CODE) or piece.seat.camp_scale <= 0.0:
			continue
		var kind := Kind.BATTLE if piece.in_battle() else Kind.MARCH if walk.marching(layer.game, code) else Kind.STAND
		var of := [piece.build.node.get_instance_id(), piece.battle.sample_key if piece.in_battle() else walk.position_of(code) if kind == Kind.STAND else null]
		var lit: Lit = __units.get(code)
		if lit != null and lit.kind == kind and lit.of == of:
			continue
		__put_out(code)
		lit = Lit.new()
		lit.kind = kind
		lit.of = of
		__units[code] = lit
		if kind == Kind.STAND:
			__camp(layer, code, piece, walk, lit)
		else:
			__arm(layer.ctx.repo, code, piece, lit)


func __put_out(code: String) -> void:
	if not __units.has(code):
		return
	for node in __units[code].nodes:
		if is_instance_valid(node):
			node.queue_free()
	__units.erase(code)


## Torches in the hands of `piece`'s bearers.
func __arm(repo: DataRepository, code: String, piece: Map3DPiece, lit: Lit) -> void:
	var men: Array[Node3D] = []
	if piece.in_battle():
		var rear := piece.battle.groups.filter(func(g: Map3DPiece.Group) -> bool: return g.role == "reserve")
		for i in range(0, rear.size(), BEARERS):
			men.append((rear[i] as Map3DPiece.Group).figure.build.node)
	else:
		for i in range(0, piece.build.figs.size(), BEARERS):
			men.append(piece.build.figs[i])
	var hand := String((repo.army_art.get(piece.build.model, {}) as Dictionary).get("torch", ""))
	for man in men:
		__torch(man, piece.build.model, hand, lit, piece.seat.camp_scale)
	var rider := Map3DCommanderRider.of_piece(piece)
	if rider != null:
		__torch(rider, "commander", COMMANDER_GRIP, lit, piece.seat.camp_scale)
	for k in lit.nodes.size():
		__kindle(lit.nodes[k].find_child("Flame", true, false), code, k, true)


## A torch in `man`'s fist, standing upright as he holds it on the march. `held` is the bone in the
## middle of the fist, where what the hand holds hangs; for a model without one, its hand's bone
## (which begins at the wrist) and how far along it the fist is, in metres. "": no hand is free.
func __torch(man: Node3D, model: String, held: String, lit: Lit, k: float) -> void:
	var skeletons := man.find_children("*", "Skeleton3D", true, false)
	if held == "" or skeletons.is_empty():
		return
	var hand := held.get_slice(" ", 0)
	var skeleton: Skeleton3D = skeletons[0]
	if skeleton.find_bone(hand) < 0:
		return
	if not __grips.has(model):
		var up := Map3DUnitRig.local_to(man, skeleton).basis
		__grips[model] = march_pose(skeleton, hand, Map3DUnits.find_anim(man)).orthonormalized().inverse() \
			* up.orthonormalized().inverse() * Basis.from_scale(Vector3.ONE / up.get_scale().x)
	var grip := BoneAttachment3D.new()
	grip.name = "Torch"
	grip.bone_name = hand
	skeleton.add_child(grip)
	var torch := Node3D.new()
	torch.basis = __grips[model]
	if hand != held:
		torch.position = Vector3.UP * held.get_slice(" ", 1).to_float() * __grips[model].get_scale().x
	grip.add_child(torch)
	if __shaft == null:
		var s := Map3DWallMasonry.Surface.new()
		s.pole(Vector3.UP * (ABOVE_M - SHAFT_M), Vector3.UP * ABOVE_M, 0.022, Map3DWallMasonry.WOOD)
		__shaft = ArrayMesh.new()
		(__shaft as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays())
	var shaft := MeshInstance3D.new()
	shaft.mesh = __shaft
	shaft.material_override = Map3DFigureFront.front_of(SHAFT_WOOD)  # drawn over the houses as he is
	torch.add_child(shaft)
	var flame := __flame_of(FLAME_M)
	flame.position = Vector3.UP * ABOVE_M
	torch.add_child(flame)
	lit.nodes.append(grip)
	if lit.light == null:
		lit.light = Light.new()
		lit.light.node = flame
		lit.light.tall = FLAME_M * k
		lit.light.share = TORCH_LIGHT
		lit.light.lift = TORCH_LIFT


## The place of `bone` in its skeleton as clip MARCH begins; its rest without the clip.
static func march_pose(skeleton: Skeleton3D, bone: String, anim: AnimationPlayer) -> Basis:
	var name := Map3DAnimator.clip_named(anim, "MARCH") if anim != null else ""
	var clip := anim.get_animation(name) if name != "" else null
	var turns: Dictionary[String, int] = {}
	if clip != null:
		for t in clip.get_track_count():
			if clip.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				turns[String(clip.track_get_path(t).get_concatenated_subnames())] = t
	var out := Basis.IDENTITY
	var i := skeleton.find_bone(bone)
	while i >= 0:
		var own := skeleton.get_bone_name(i)
		var turn := Basis(clip.rotation_track_interpolate(turns[own], 0.0)) if turns.has(own) else skeleton.get_bone_rest(i).basis.orthonormalized()
		out = turn * out
		i = skeleton.get_bone_parent(i)
	return out


## The campfire of a unit that stands: on the first free ground round its men, from their rear on;
## none where houses, roads or water leave no room.
func __camp(layer: Map3DLayerUnits, code: String, piece: Map3DPiece, walk: Map3DUnitWalk, lit: Lit) -> void:
	var ctx := layer.ctx
	var ground := ctx.clear_ground.find(ctx, layer.qual.road_step()) if ctx.meta.has("pack_px") else null
	if ground == null:
		lit.kind = Kind.NONE  # looked at again until the ground is known
		return
	var k := piece.seat.camp_scale
	var at := walk.position_of(code)
	var tall := CAMPFIRE_M
	var out := piece.build.half_w_m * k + tall * 2.0
	var rear := walk.yaw_of(code)
	var tents := layer.tents_of(code)
	for i in WAYS:
		@warning_ignore("integer_division")
		var turn := rear + TAU / WAYS * ((i + 1) / 2) * (1.0 if i % 2 == 0 else -1.0)
		var p := at + Vector2(sin(turn), cos(turn)) * out
		var r := tall * 0.6
		if bool(ground.at_sea.call(p)) or not ground.clear(PackedVector2Array([p + Vector2(-r, -r), p + Vector2(r, -r), p + Vector2(r, r), p + Vector2(-r, r)])) \
				or tents.any(func(t: Rect2) -> bool: return t.grow(r).has_point(p)):
			continue
		var fire := Node3D.new()
		fire.name = "Campfire_" + code.replace(":", "_")
		layer.add_child(fire)  # no owner: never saved into the authored scene
		fire.global_position = Vector3(p.x, ctx.height_at(p), p.y)
		if __logs == null:
			__logs = Map3DTownFires.pile(false)
		var wood := MeshInstance3D.new()
		wood.mesh = __logs
		wood.material_override = __wood
		wood.scale = Vector3.ONE * tall
		wood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # the light hangs right over it
		fire.add_child(wood)
		var flame := __flame_of(tall)
		flame.position = Vector3.UP * tall * Map3DTownFires.FOOT
		fire.add_child(flame)
		__kindle(flame, code, 0, false)
		lit.nodes.append(fire)
		lit.light = Light.new()
		lit.light.node = flame
		lit.light.ground = true
		lit.light.tall = CAMPFIRE_GLOW * k / ctx.repo.bal("map3d_piece_size")
		return


func __flame_of(tall: float) -> MeshInstance3D:
	var flame := MeshInstance3D.new()
	flame.name = "Flame"
	flame.mesh = QuadMesh.new()
	flame.material_override = __flame
	flame.scale = Vector3.ONE * tall
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.custom_aabb = AABB(Vector3.ONE * -2.0, Vector3.ONE * 4.0)
	return flame


## Fire number `k` of `code` comes up, in its own time.
static func __kindle(flame: MeshInstance3D, code: String, k: int, carried: bool) -> void:
	flame.set_instance_shader_parameter("own_phase", fposmod(absi(code.hash()) % 1000 * 0.001 + k * 0.618, 1.0))
	flame.set_instance_shader_parameter("carried", 1.0 if carried else 0.0)
	flame.set_instance_shader_parameter("lit", 0.0)
	flame.create_tween().tween_method(func(v: float) -> void: flame.set_instance_shader_parameter("lit", v), 0.0, 1.0, KINDLE_S)
