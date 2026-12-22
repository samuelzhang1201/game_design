class_name Map3DLayerFires
extends Node3D
## The towns' fires (node World/Fires), fed by its sibling Houses layer with the settlements it
## shows: bonfires on their open ground (Map3DTownFires) and the torches and baskets of their
## walls (Map3DLayerWalls). By day the wood lies there; the flames come up with the towns' lamps
## at dusk, each in its own time. Every flame is an instance of one MultiMesh in the exported
## material; the few nearest the view also cast light (graphics_quality.csv `fire_lights`), with
## no shadows. Never reaches for the session.

@export var flame: ShaderMaterial
@export var wood: ShaderMaterial

@export_group("Light")
@export var light_color := Color(1.0, 0.55, 0.2)
@export var light_energy := 14.0
## A fire's light reaches this many times its height.
@export var light_reach := 11.0
## No light is cast farther than this from what the camera looks at.
@export var light_view_m := 900.0

## The lights change fires this often, in seconds.
const RESEAT_S := 0.25

var ctx: Map3DContext
var cam: Map3DCameraView
var qual: Map3DQualityView
var houses_layer: Map3DLayerHouses
var walls: Map3DLayerWalls

var __of: Dictionary = {}
var __open: Dictionary[String, Array] = {}  ## each settlement's open fires, once found
var __shown: Array = []
var __stale := false
var __fires: Array[Map3DTownFires.Fire] = []  ## all that burn in the settlements shown
var __flames: MultiMeshInstance3D
var __logs: MultiMeshInstance3D
var __lights: Array[OmniLight3D] = []
var __lit: Array[Map3DTownFires.Fire] = []  ## the fire each light stands on
var __wait := 0.0
var __time := 0.0


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_qual: Map3DQualityView, p_houses: Map3DLayerHouses, p_walls: Map3DLayerWalls) -> void:
	ctx = p_ctx
	cam = p_cam
	qual = p_qual
	houses_layer = p_houses
	walls = p_walls
	if walls != null and not walls.wall_built.is_connected(__on_wall_built):
		walls.wall_built.connect(__on_wall_built)


## Show the fires of `codes` from `houses` (burg code -> its rows).
func show_burgs(codes: Array, houses: Dictionary) -> void:
	if not is_same(__of, houses):
		clear()
		__of = houses
	__shown = codes.duplicate()
	__stale = true


func clear() -> void:
	Map3DPreview.clear_generated(self)
	if houses_layer != null and __flames != null:
		houses_layer.surface_mats.erase(__flames.material_override)
	__open.clear()
	__shown.clear()
	__fires.clear()
	__lights.clear()
	__lit.clear()
	__flames = null
	__logs = null
	__of = {}


## Test seam: every fire of the settlements shown.
func fires() -> Array[Map3DTownFires.Fire]:
	__gather()
	__stale = true
	return __fires


func _process(delta: float) -> void:
	if ctx == null or not visible:
		return
	if __stale:
		__gather()
		__draw()
	var lamps := Map3DDaylight.lamps()
	if __flames != null:
		__flames.visible = lamps > 0.0
	__time += delta
	__wait -= delta
	if __wait <= 0.0:
		__wait = RESEAT_S
		__seat_lights(lamps)
	for k in __lit.size():
		var big := pow(__lit[k].tall / Map3DWallMasonry.TORCH_M, 1.5)
		var t := __time * 7.0 + k * 13.7
		__lights[k].light_energy = light_energy * big * lamps * (0.85 + 0.1 * sin(t) + 0.08 * sin(t * 2.3 + 1.0))


func __on_wall_built(_code: String) -> void:
	__stale = true


func __gather() -> void:
	var ground := ctx.clear_ground.find(ctx, qual.road_step())
	__stale = ground == null  # the open fires wait for it; the walls' do not
	__fires.clear()
	for code: String in __shown:
		if ground != null and not __open.has(code):
			__open[code] = Map3DTownFires.in_the_open(__of.get(code, []), String((ctx.repo.burgs.get(code, {}) as Dictionary).get("group", "")),
				ctx.repo.map3d_houses, ctx.height_at, ground.clear)
		__fires.append_array(__open.get(code, []))
		if walls != null:
			__fires.append_array(walls.fires_of(code))


func __draw() -> void:
	if __flames == null:
		var quad := QuadMesh.new()
		var mat := flame.duplicate() as ShaderMaterial
		__flames = __instances(quad, mat, true)
		__logs = __instances(Map3DTownFires.logs(), wood, false)
		if houses_layer != null:
			for k: String in houses_layer.weather:
				mat.set_shader_parameter(k, houses_layer.weather[k])
			houses_layer.surface_mats.append(mat)
	var open := __fires.filter(func(f: Map3DTownFires.Fire) -> bool: return f.open)
	__flames.multimesh.instance_count = __fires.size()
	for i in __fires.size():
		var f := __fires[i]
		__flames.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * f.tall), f.at))
		__flames.multimesh.set_instance_custom_data(i, Color(fposmod(f.at.x * 0.137 + f.at.z * 0.071, 1.0), 0.0, 0.0))
	__logs.multimesh.instance_count = open.size()
	for i in open.size():
		var f: Map3DTownFires.Fire = open[i]
		__logs.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, f.at.x).scaled(Vector3.ONE * f.tall), f.at - Vector3.UP * 0.5))


func __instances(mesh: Mesh, mat: Material, custom: bool) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.use_custom_data = custom
	node.multimesh.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


## Stand the lights on the fires nearest what the camera looks at.
func __seat_lights(lamps: float) -> void:
	__lit.clear()
	if lamps > 0.0 and cam.distance < light_view_m * 2.0:
		var eye := cam.target
		for f in __fires:
			if Vector2(f.at.x, f.at.z).distance_to(eye) < light_view_m:
				__lit.append(f)
		__lit.sort_custom(func(a: Map3DTownFires.Fire, b: Map3DTownFires.Fire) -> bool:
			return Vector2(a.at.x, a.at.z).distance_squared_to(eye) < Vector2(b.at.x, b.at.z).distance_squared_to(eye))
		__lit.resize(mini(__lit.size(), int(Map3DQuality.num(qual.q(), "fire_lights"))))
	while __lights.size() < __lit.size():
		var light := OmniLight3D.new()
		light.light_color = light_color
		light.omni_attenuation = 1.4
		light.light_specular = 0.2
		add_child(light)
		__lights.append(light)
	for k in __lights.size():
		__lights[k].visible = k < __lit.size()
		if k < __lit.size():
			__lights[k].position = __lit[k].at + Vector3.UP * __lit[k].tall * 0.6
			__lights[k].omni_range = __lit[k].tall * light_reach
