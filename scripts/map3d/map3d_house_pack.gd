class_name Map3DHousePack
extends RefCounted
## The houses of one type, of one settlement or farm or of several, as a MultiMesh takes them
## (Map3DHouses.pack): where each stands, and the buffer of them all.

const BUFFER_STRIDE := 16  ## floats of one instance: its 3x4 transform row by row, then its custom data

var type := ""  ## the houses' type
var transforms: Array[Transform3D] = []  ## one for each house, in the order of their rows
## BUFFER_STRIDE floats for each of them; the custom data is its (wall, roof, trim) variant.
var buffer := PackedFloat32Array()

var __boxed := false
var __box := AABB()


func _init(p_type: String) -> void:
	type = p_type


## How many houses it holds.
func size() -> int:
	return transforms.size()


## The (wall, roof) variant of each house.
func variants() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for n in size():
		out.append(Vector2i(int(buffer[n * BUFFER_STRIDE + 12]), int(buffer[n * BUFFER_STRIDE + 13])))
	return out


## Takes in the houses of `other`, a pack of the same type, after its own.
func append(other: Map3DHousePack) -> void:
	transforms.append_array(other.transforms)
	buffer.append_array(other.buffer)
	__boxed = false


## The box round all of its houses (at least one), each of box `mesh_box`; made once, since a type
## has one box.
func box(mesh_box: AABB) -> AABB:
	if not __boxed:
		__boxed = true
		__box = transforms[0] * mesh_box
		for t in transforms.slice(1):
			__box = __box.merge(t * mesh_box)
	return __box


## The height of the highest of them, metres (a house's with the footing under its walls).
func tall(mesh_box: AABB) -> float:
	var out := 0.0
	for t in transforms:
		out = maxf(out, t.basis.y.length() * mesh_box.size.y)
	return out
