class_name Map3DImpactBursts
extends RefCounted
## The pooled one-shot bursts at a blow's meeting point: sparks on a block, dust
## on a hit, each kind a one-shot GPUParticles3D scene authored in the editor
## (`GameArt.IMPACT_BURSTS`, an ArtTable by kind) in FIGURE HEIGHTS: a burst is
## sized to the pair's figure height by its node's scale. That reaches its spread, its speed
## and the sparks, which lie along their flight; dust turned to the camera (a billboard) keeps
## its size whatever the node's, so there the burst's own copy of the quad is sized.
## At most `max_live` burn at once; an idle one of its kind is restarted
## before a new one is made. A blow farther than `near_m` from `eye` shows none; past `full_m` a burst grows
## with the distance, so a blow is still seen from where a battle is watched. A burst burns until its `finished` (a one-shot's
## `emitting` drops after its first frame). Its nodes carry no owner.

var eye := Vector3.INF  ## where the camera stands; INF: nothing is too far
var near_m := INF
var full_m := INF  ## to here a burst has its own size; farther off it grows with the distance, so it stays as large on screen
var _parent: Node3D
var _table: ArtTable
var _max_live: int
var _pool: Dictionary = {}  ## kind -> [GPUParticles3D]
var _live: Dictionary = {}  ## GPUParticles3D -> true while it burns


func _init(parent: Node3D, table: ArtTable, max_live: int) -> void:
	_parent = parent
	_table = table
	_max_live = max_live


## Shows one `kind` burst at `at`, `size` figure heights to the scene's one;
## false when it is too far, `max_live` already burn or the kind has no scene.
func burst(kind: String, at: Vector3, size := 1.0) -> bool:
	if eye.is_finite() and at.distance_to(eye) > near_m:
		return false
	var scene := _table.of(kind) as PackedScene if _table != null else null
	if scene == null or not is_instance_valid(_parent) or live_count() >= _max_live:
		return false
	var pool: Array = _pool.get(kind, [])
	_pool[kind] = pool
	var node: GPUParticles3D = null
	for p: Variant in pool:
		if is_instance_valid(p) and not _live.has(p):
			node = p
			break
	if node == null:
		node = scene.instantiate() as GPUParticles3D
		if node == null:
			return false
		node.draw_pass_1 = node.draw_pass_1.duplicate()  # its own quad, sized per burst if it is a billboard
		node.set_meta("quad", (node.draw_pass_1 as QuadMesh).size)
		node.finished.connect(func() -> void: _live.erase(node))
		_parent.add_child(node)
		pool.append(node)
	if eye.is_finite():
		size *= maxf(at.distance_to(eye) / full_m, 1.0)
	node.global_position = at
	node.scale = Vector3.ONE * size
	if __faces_camera(node):
		(node.draw_pass_1 as QuadMesh).size = (node.get_meta("quad") as Vector2) * size
	node.restart()
	_live[node] = true
	return true


static func __faces_camera(node: GPUParticles3D) -> bool:
	var look := (node.draw_pass_1 as QuadMesh).material as BaseMaterial3D
	return look != null and look.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED


func live_count() -> int:
	for node: Variant in _live.keys():
		if not is_instance_valid(node):
			_live.erase(node)
	return _live.size()
