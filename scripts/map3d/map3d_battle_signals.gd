class_name Map3DBattleSignals
extends RefCounted
## Only copied, informed map fields enter this renderer. No battle state is read.

var _units: Dictionary = {}
var _signals: Array = []
var _nodes: Dictionary = {}


func apply_snapshot(snapshot: Dictionary) -> void:
	_units = snapshot.get("map_units", {}).duplicate(true)
	_signals = snapshot.get("battle_signals", []).duplicate(true)


## The battle projection's action for `code` (ATTACK, DEFEND, …), or "" outside a
## battle. Which clip it plays is map3d_animation.csv's `battle_<action>` row
## (Map3DSituations.regiment); an action with no row plays nothing of its own.
func action_of(code: String) -> String:
	return String(_units.get(code, {}).get("action", ""))


## Once a frame: `sync`, a battle block that changed its size (`height_m`, `extent`) first
## taken down, so its signals stand again off its new edge.
func follow(pieces: Dictionary, scenes: Dictionary, height_ratio: float, gap: float,
		repo: DataRepository, height_at: Callable) -> void:
	var unchanged := pieces.duplicate()
	var resized := false
	for code: String in pieces:
		var piece: Dictionary = pieces[code]
		if piece.get("layout", "") != "physical_groups":
			continue
		var dimensions := [piece["height_m"], piece["extent"]]
		if piece.get("signal_dimensions", dimensions) != dimensions:
			unchanged.erase(code)
			resized = true
		piece["signal_dimensions"] = dimensions
	if resized:
		sync(unchanged, scenes, height_ratio, gap, repo, height_at)
	sync(pieces, scenes, height_ratio, gap, repo, height_at)


## Signals accompany real, currently drawn pieces; ghosts never acquire live signals.
func sync(pieces: Dictionary, scenes: Dictionary, height_ratio: float, gap: float,
		repo: DataRepository, height_at: Callable) -> void:
	var live: Dictionary = {}
	for signal_row: Dictionary in _signals:
		var code := String(signal_row.get("unit_code", ""))
		var kind := String(signal_row.get("kind", ""))
		var scene := scenes.get(kind) as PackedScene
		if not pieces.has(code) or code.begins_with(Sighting.GHOST_CODE) or scene == null:
			continue
		var piece: Dictionary = pieces[code]
		var root: Node3D = piece["node"]
		var key := String(signal_row.get("key", ""))
		if key == "":
			continue
		if _nodes.has(key) and (not is_instance_valid(_nodes[key]) or (_nodes[key] as Node3D).get_parent() != root):
			_drop(key)
		if not _nodes.has(key):
			var node := scene.instantiate() as Node3D
			root.add_child(node)
			var model_h := Map3DUnits.model_size(node).y
			node.scale *= float(piece["height_m"]) * height_ratio / model_h
			var extent: Vector2 = piece["extent"]
			node.position = Vector3(extent.x * gap * (-1.0 if kind == "herald" else 1.0), 0.0, 0.0)
			var anim := Map3DUnits.find_anim(node)
			if anim != null:
				var row := Map3DAnimator.row_of(repo.map3d_animation,
					Map3DSituations.SIGNAL_HERALD if kind == "herald" else Map3DSituations.SIGNAL_STANDARD)
				Map3DAnimator.act([anim], String(row.get("action", "")), float(row.get("blend_s", 0.0)))
			_nodes[key] = node
		Map3DUnitRig.plant(repo, height_at, {"node": root, "height_m": piece["height_m"], "figs": [_nodes[key]]})
		live[key] = true
	for key: String in _nodes.keys():
		if not live.has(key):
			_drop(key)


func _drop(key: String) -> void:
	if is_instance_valid(_nodes[key]):
		(_nodes[key] as Node3D).queue_free()
	_nodes.erase(key)


func count() -> int:
	return _nodes.size()
