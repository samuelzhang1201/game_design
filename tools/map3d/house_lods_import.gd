@tool
extends EditorScenePostImport
## A building of build_town_houses.py comes with its own four levels of detail as separate surfaces
## (material hh_roof2_inn: the roof of level 2). This folds them into one surface each for roof,
## wall and window, dressed for a church's dressed stone, trim for a part with a material of its own
## (a keep's ashlar, a fountain's water, a forge's embers), wheel for what turns about an axle and
## cloth for a sail, with the levels where the engine keeps the ones it makes itself, so that it
## picks one by the size on the screen.

## How far a level strays from the building, in metres: it is drawn where that is under a pixel.
const STRAYS_M: Array[float] = [0.0, 0.12, 0.45, 0.9]


func _post_import(scene: Node) -> Object:
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		node.mesh = _folded(node.mesh)
	return scene


func _folded(mesh: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.resource_name = mesh.resource_name
	for kind: String in ["roof", "wall", "dressed", "trim", "window", "wheel", "cloth"]:
		var arrays: Array = []
		var levels := {}
		var material: Material = null
		var last := 0
		for i in mesh.get_surface_count():
			var part := mesh.surface_get_material(i).resource_name.get_slice("_", 1)
			if part.left(-1) != kind:
				continue
			var own := mesh.surface_get_arrays(i)
			if arrays.is_empty():   # level 0 comes first
				arrays = own
				material = mesh.surface_get_material(i)
				last = (own[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
				continue
			var before := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var index := PackedInt32Array()
			for at: int in own[Mesh.ARRAY_INDEX]:
				index.append(at + before)
			if index.size() >= last:   # a roof can be the same in two levels
				continue
			last = index.size()
			levels[STRAYS_M[int(part.right(1))]] = index
			for slot in Mesh.ARRAY_INDEX:
				if own[slot] != null:
					arrays[slot].append_array(own[slot])
		if arrays.is_empty():       # a barn has no window
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], levels)
		out.surface_set_name(out.get_surface_count() - 1, kind)
		out.surface_set_material(out.get_surface_count() - 1, material)
	return out
