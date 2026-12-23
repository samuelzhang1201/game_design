class_name Map3DWideGround
extends RefCounted
## The ground as the camera's height follows it (Map3DCameraRig): averaged over a stretch as
## wide as the view, so that a pan over hills does not lift and drop the picture. Read once
## from the bake's own heights (bake/height_war.r16) into a pyramid of images, each half as
## fine as the one before. A world without terrain or bake has its bare ground instead.

const VERTICES := 4  ## of the bake to a side of the finest cell

var __ctx: Map3DContext
var __levels: Array[Image] = []
var __cell_m := 0.0
var __corner := Vector2.ZERO  ## the first cell's corner, world XZ
var __sea_y := 0.0


func _init(p_ctx: Map3DContext) -> void:
	__ctx = p_ctx
	var dir := p_ctx.repo.map3d_dir() + "/bake"
	if p_ctx.terrain == null or not FileAccess.file_exists(dir + "/height_war.r16"):
		return
	var world: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/world.json"))
	var vertex_m := float(world["vertex_m"])
	__cell_m = vertex_m * VERTICES
	__corner = Vector2(float(world["pack_origin"][0]), float(world["pack_origin"][1])) - Vector2.ONE * vertex_m * 0.5
	__sea_y = float(world["sea_y"])
	var image := Image.create_from_data(int(world["vertices"][0]), int(world["vertices"][1]), false,
		Image.FORMAT_RH, FileAccess.get_file_as_bytes(dir + "/height_war.r16"))
	image.shrink_x2()
	image.shrink_x2()
	while true:
		__levels.append(image)
		if mini(image.get_width(), image.get_height()) < 8:
			break
		image = image.duplicate() as Image
		image.shrink_x2()


## The ground round `xz`, averaged over about `reach_m`.
func mean(xz: Vector2, reach_m: float) -> float:
	if __levels.is_empty():
		return __ctx.height_at(xz)
	var level := clampf(log(maxf(reach_m, 1.0) / __cell_m) / log(2.0), 0.0, __levels.size() - 1.0)
	var fine := mini(int(level), __levels.size() - 2)
	return lerpf(__smooth(fine, xz, 0), __smooth(fine + 1, xz, 0), level - fine)


## The highest ground close to `xz`, rising and falling smoothly.
func top(xz: Vector2) -> float:
	return __ctx.height_at(xz) if __levels.is_empty() else __smooth(0, xz, 1)


## Image `level` at `xz` by a quadratic spline over 3 x 3 cells, each the highest of the
## cells within `round_it` of it. Smooth in its slope too, which a bilinear reading is not.
func __smooth(level: int, xz: Vector2, round_it: int) -> float:
	var image := __levels[level]
	var last := image.get_size() - Vector2i.ONE
	var at := (xz - __corner) / (__cell_m * pow(2.0, level)) - Vector2.ONE * 0.5
	var mid := at.round()
	var wx := __weights(at.x - mid.x)
	var wy := __weights(at.y - mid.y)
	var out := 0.0
	for j in 3:
		for i in 3:
			var high := __sea_y
			for dy in range(-round_it, round_it + 1):
				for dx in range(-round_it, round_it + 1):
					high = maxf(high, image.get_pixelv((Vector2i(mid) + Vector2i(i - 1 + dx, j - 1 + dy)).clamp(Vector2i.ZERO, last)).r)
			out += wx[i] * wy[j] * high
	return out


static func __weights(f: float) -> Vector3:
	return Vector3(0.5 * (0.5 - f) * (0.5 - f), 0.75 - f * f, 0.5 * (0.5 + f) * (0.5 + f))
