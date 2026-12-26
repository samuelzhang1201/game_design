class_name Map3DLayerFires
extends Node3D
## The towns' fires (node World/Fires), fed by its sibling Houses layer with the settlements it
## shows: bonfires on their open ground (Map3DTownFires) and the torches and baskets of their
## walls (Map3DLayerWalls). By day the wood lies there; the flames come up with the towns' lamps
## at dusk, each in its own time. Every flame is an instance of one MultiMesh in the exported
## material. Those of the nearest settlements also cast light, one each, and a settlement beyond
## them lies in one broad glow (graphics_quality.csv `fire_lights`); the armies' fires
## (Map3DUnitFires) share that number. The few nearest the camera throw shadows (Map3DFireShadows).
## Finding the fires and drawing them is a work of the frame's share (FrameShare); until the last is
## found those known before burn. A town the crown walls looks for its open fires again, inside the line
## of its new wall. Never reaches for the session.

## Fires on the settlements' open ground are found, said once for all the settlements shown: the grass
## keeps off them (Map3DLayerSward), and lays its tiles again for it.
signal opened(fires: Array[Map3DTownFires.Fire])

@export var flame: ShaderMaterial
@export var wood: ShaderMaterial

@export_group("Light")
@export var light_color := Color(1.0, 0.55, 0.2)
@export var light_energy := 24.0
## A torch's light reaches this far, in metres; a taller fire's farther by the root of its height.
@export var light_reach := 56.0
## No light is cast farther than this from what the camera looks at.
@export var light_view_m := 6000.0
## A settlement none of whose fires casts a light of its own lies in one broad glow: how bright on
## its ground, how high over its fires it hangs and how far it reaches, as shares of its size.
@export var glow_energy := 0.6
@export var glow_height := 0.3
@export var glow_reach := 1.5
## An army's fire, large as its men are: its light's reach in its own heights, and
## how tall it is when it shines as one of the town's torches does.
@export var carried_reach := 20.0
@export var carried_as_torch_m := 2.8

## The lights change fires this often, in seconds.
const RESEAT_S := 0.25
## The shadow maps of all the fires together, a side in pixels, while any throws one.
const SHADOWS_PX := 4096
## The ground stands on render layers of its own (the second is Terrain3D's mouse layer): it takes
## the fires' shadows and throws none, so that it is not drawn into six more maps a fire.
const GROUND_LAYER := 1 << 19
const GROUND_LAYERS := GROUND_LAYER | 1 << 31
## How a light falls off: with the distance to this power.
const FALL := 1.2
## How a taller fire of a town shines brighter: with its height to this power. Its light hangs so
## high over the flame's foot, in heights: over an open fire higher, or the ground is only grazed.
const GROWTH := 1.0
const HANGS := 0.8
const HANGS_OPEN := 1.3

var ctx: Map3DContext
var cam: Map3DCameraView
var qual: Map3DQualityView
var houses_layer: Map3DLayerHouses
var walls: Map3DLayerWalls
## The armies' fires (Map3DLayerUnits.fires), null without units: they share the lights.
var armies: Map3DUnitFires

var __of: Dictionary = {}
var __open: Dictionary[String, Array] = {}  ## each settlement's open fires, once found
var __lined: Dictionary[String, bool] = {}  ## the towns whose open fires keep inside the crown's new wall
var __shown: Array = []
var __unfound: Array[String] = []  ## the settlements shown whose open fires are still to find, the next one last
var __found: Array[Map3DTownFires.Fire] = []  ## the open fires found and not yet said (opened)
var __stale := false  ## the fires shown are to be gathered and drawn again
## What the player waits for, after the houses the fires burn among.
var __making := FrameWork.new(FrameWork.For.NOW, __make_step)
var __fires: Array[Map3DTownFires.Fire] = []  ## all that burn in the settlements shown
var __flames: MultiMeshInstance3D
var __piles: Dictionary[bool, MultiMeshInstance3D] = {}  ## the wood of the small fires and of the great
var __lights: Array[OmniLight3D] = []
var __towns: Array[Town] = []  ## the settlements shown that have fires
var __lit: Array[Seat] = []  ## where each light stands
var __shadows := Map3DFireShadows.new()
var __wait := 0.0
var __time := 0.0


## A settlement's fires taken together: their middle, and the farthest of them from it. Or a unit's
## one light, `carried` about.
class Town:
	var carried: Map3DUnitFires.Light
	var fires: Array[Map3DTownFires.Fire] = []
	var middle := Vector3.ZERO
	var size := 0.0


class Seat:
	var at := Vector3.ZERO
	var reach := 0.0
	var energy := 0.0
	var carried: Node3D  ## it goes where this goes, `lift` over it
	var lift := 0.0
	var ground := ""  ## a fire burning on the ground, which may throw shadows: its name


	func _init(p_at: Vector3, p_reach: float, p_energy: float) -> void:
		at = p_at
		reach = p_reach
		energy = p_energy


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_qual: Map3DQualityView, p_houses: Map3DLayerHouses, p_walls: Map3DLayerWalls) -> void:
	ctx = p_ctx
	cam = p_cam
	qual = p_qual
	houses_layer = p_houses
	walls = p_walls
	__making.from_next = true
	__making.distance = ctx.repo.bal("map3d_house_view_m")
	if walls != null and not walls.wall_built.is_connected(__on_wall_built):
		walls.wall_built.connect(__on_wall_built)


## Show the fires of `codes` from `houses` (burg code -> its rows).
func show_burgs(codes: Array, houses: Dictionary) -> void:
	if not is_same(__of, houses):
		clear()
		__of = houses
	__shown = codes.duplicate()
	__unfound.assign(__shown.filter(func(code: String) -> bool: return not __open.has(code)))
	__unfound.reverse()
	__stale = true


func clear() -> void:
	Map3DPreview.clear_generated(self)
	if houses_layer != null and __flames != null:
		houses_layer.surface_mats.erase(__flames.material_override)
	__making.drop()
	__stale = false
	__open.clear()
	__lined.clear()
	__shown.clear()
	__unfound.clear()
	__found.clear()
	__fires.clear()
	__towns.clear()
	__lights.clear()
	__lit.clear()
	__flames = null
	__piles.clear()
	__of = {}


## What can be done now of finding and drawing them is, at once: for the map's load, which nobody sees.
## It makes the wood's meshes and sends for the clear ground, which both take long the first time.
func finish() -> void:
	if __due():
		FrameShare.soon(null, __making)
		__making.finish()


## Test seam: every fire of the settlements shown, all found and drawn at once.
func fires() -> Array[Map3DTownFires.Fire]:
	finish()
	return __fires


## Test seam: whether fires are still being found or drawn.
func is_making() -> bool:
	return __making.pending


func _process(delta: float) -> void:
	if ctx == null or not visible:
		__making.drop()
		return
	if __due():
		FrameShare.soon(ctx.share, __making)
	else:
		__making.drop()
	var lamps := Map3DDaylight.lamps()
	if __flames != null:
		__flames.visible = lamps > 0.0
	__time += delta
	__wait -= delta
	if __wait <= 0.0:
		__wait = RESEAT_S
		__seat_lights(lamps)
	__shadows.step(delta)
	var atlas := SHADOWS_PX if __shadows.any() else 0
	if get_viewport().positional_shadow_atlas_size != atlas:
		get_viewport().positional_shadow_atlas_size = atlas
	for k in __lit.size():
		var shadow := __shadows.of(__lit[k].ground)
		__lights[k].shadow_enabled = shadow > 0.0
		__lights[k].shadow_opacity = shadow
		if __lit[k].carried != null and is_instance_valid(__lit[k].carried):
			__lights[k].global_position = __lit[k].carried.global_position + Vector3.UP * __lit[k].lift
		var t := __time * 7.0 + k * 13.7
		__lights[k].light_energy = __lit[k].energy * lamps * (0.85 + 0.1 * sin(t) + 0.08 * sin(t * 2.3 + 1.0))


## Every fire on open ground found so far, for a layer that comes to listen late.
func open_fires() -> Array[Map3DTownFires.Fire]:
	var out: Array[Map3DTownFires.Fire] = []
	for code: String in __open:
		out.append_array(__open[code])
	return out


func __on_wall_built(code: String) -> void:
	__stale = true
	if not __lined.has(code) and __open.has(code) and not walls.crown_line(code).is_empty():
		__open.erase(code)
		if __shown.has(code):
			__unfound.append(code)


## Whether a step would do anything now. The open fires wait for the houses, and for the clear ground,
## which a worker reads; the walls' fires do not.
func __due() -> bool:
	if __stale:
		return true
	if (__unfound.is_empty() and __found.is_empty()) or (houses_layer != null and houses_layer.is_busy()):
		return false
	return ctx.clear_ground.find(ctx, qual.road_step()) != null


## One step: the fires known are drawn, or those of the next settlement found, in the order they were
## asked for. All that are found are drawn together, once the last is.
func __make_step() -> bool:
	if __stale:
		__stale = false
		__gather()
		__draw()
	else:
		__find_next()
	return not __due()


func __find_next() -> void:
	if not __unfound.is_empty():
		var code: String = __unfound.pop_back()
		var burg: Burg = ctx.repo.burgs.get(code)
		var rows: Array = __of.get(code, [])
		var line := walls.crown_line(code) if walls != null else []
		if not line.is_empty():
			__lined[code] = true
			rows = rows + line
		__open[code] = Map3DTownFires.in_the_open(rows, burg.group if burg != null else "",
			ctx.repo, ctx.height_at, ctx.clear_ground.find(ctx, qual.road_step()).clear, __market(code))
		__found.append_array(__open[code])
	if __unfound.is_empty():
		__stale = true
		if not __found.is_empty():
			opened.emit(__found)
			__found = []


func __gather() -> void:
	__fires.clear()
	__towns.clear()
	for code: String in __shown:
		var town := Town.new()
		town.fires.assign(__open.get(code, []))
		if walls != null:
			town.fires.append_array(walls.fires_of(code))
		if town.fires.is_empty():
			continue
		__fires.append_array(town.fires)
		__towns.append(town)
		for f in town.fires:
			town.middle += f.at / town.fires.size()
		for f in town.fires:
			town.size = maxf(town.size, f.at.distance_to(town.middle))
		town.size = maxf(town.size, 60.0)  # a village's one fire lights its houses


func __market(code: String) -> PackedVector2Array:
	for street: Map3DStreets.Street in ctx.streets().get(code, []):
		if street.rank == Map3DStreets.Rank.MARKET:
			return Map3DStreets.ring(street)
	return PackedVector2Array()


func __draw() -> void:
	if __flames == null:
		var quad := QuadMesh.new()
		var mat := flame.duplicate() as ShaderMaterial
		__flames = __instances(quad, mat, true)
		for great: bool in [false, true]:
			__piles[great] = __instances(Map3DTownFires.pile(great), wood, false)
		if houses_layer != null:
			for k: String in houses_layer.weather:
				mat.set_shader_parameter(k, houses_layer.weather[k])
			houses_layer.surface_mats.append(mat)
	var flames: Array[Transform3D] = []
	var looks: Array[Color] = []  # its own time; 1 for a flame without a halo
	for f in __fires:
		var own := fposmod(f.at.x * 0.137 + f.at.z * 0.071, 1.0)
		flames.append(Transform3D(Basis.from_scale(Vector3.ONE * f.tall), f.at))
		looks.append(Color(own, 0.0, 0.0))
		for tongue in Map3DTownFires.TONGUES if f.open else [] as Array[Vector3]:
			flames.append(Transform3D(Basis.from_scale(Vector3.ONE * f.tall * tongue.z), f.at + Vector3(tongue.x, 0.0, tongue.y) * f.tall))
			looks.append(Color(fposmod(own + tongue.z * 7.0, 1.0), 1.0, 0.0))
	__flames.multimesh.instance_count = flames.size()
	for i in flames.size():
		__flames.multimesh.set_instance_transform(i, flames[i])
		__flames.multimesh.set_instance_custom_data(i, looks[i])
	for great: bool in __piles:
		var open := __fires.filter(func(f: Map3DTownFires.Fire) -> bool: return f.open and f.great == great)
		var piles := __piles[great].multimesh
		piles.instance_count = open.size()
		for i in open.size():
			var f: Map3DTownFires.Fire = open[i]
			piles.set_instance_transform(i, Transform3D(Basis(Vector3.UP, f.at.x).scaled(Vector3.ONE * f.tall), f.at - Vector3.UP * f.foot))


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


## The armies wear the towns' flame and wood, and their fires cast light among the towns'.
func share_with(p_armies: Map3DUnitFires) -> void:
	armies = p_armies
	if flame != null:
		armies.wear(flame, wood)


## Stand the lights on the fires nearest what the camera looks at, and a glow over each settlement
## beyond them; no more of either than the tier allows.
func __seat_lights(lamps: float) -> void:
	__lit.clear()
	var most := qual.q().fire_lights
	if lamps > 0.0 and most > 0:
		var eye := cam.target
		var far := func(p: Vector3) -> float: return Vector2(p.x, p.z).distance_squared_to(eye)
		var near: Array[Town] = __towns.filter(func(t: Town) -> bool: return far.call(t.middle) < light_view_m * light_view_m)
		for light: Map3DUnitFires.Light in armies.lights() if armies != null else []:
			var unit := Town.new()
			unit.carried = light
			unit.middle = light.node.global_position
			if far.call(unit.middle) < light_view_m * light_view_m:
				near.append(unit)
		near.sort_custom(func(a: Town, b: Town) -> bool: return far.call(a.middle) < far.call(b.middle))
		var glows := 0
		for town in near:
			if town.carried != null:
				if __lit.size() < most:
					var fire := town.carried
					var spot := Seat.new(town.middle, fire.tall * carried_reach, light_energy * pow(fire.tall / carried_as_torch_m, FALL) * fire.share)
					spot.carried = fire.node
					spot.lift = fire.tall * fire.lift
					if fire.ground:
						spot.ground = str(fire.node.get_instance_id())
					__lit.append(spot)
			elif __lit.size() - glows + town.fires.size() <= most:
				for f in town.fires:
					var size := f.tall / Map3DWallMasonry.TORCH_M
					var place := Seat.new(f.at + Vector3.UP * f.tall * (HANGS_OPEN if f.open else HANGS), light_reach * sqrt(size), light_energy * pow(size, GROWTH))
					if f.open:
						place.ground = str(f.at)
					__lit.append(place)
			elif glows < most:
				glows += 1
				__lit.append(Seat.new(town.middle + Vector3.UP * town.size * glow_height, town.size * glow_reach, glow_energy * pow(town.size, FALL)))
	var may: Dictionary[String, Vector3] = {}
	for seat in __lit:
		if seat.ground != "":
			may[seat.ground] = seat.at
	__shadows.choose(may, cam.target, cam.distance, qual.q().fire_shadows, ctx.repo.bal("map3d_fire_shadow_m"))
	if ctx.terrain != null and "render_layers" in ctx.terrain and __lights.is_empty():
		ctx.terrain.set("render_layers", GROUND_LAYERS)
	while __lights.size() < __lit.size():
		var light := OmniLight3D.new()
		light.light_color = light_color
		light.omni_attenuation = FALL
		light.light_specular = 0.2
		light.shadow_caster_mask = 0xFFFFF & ~GROUND_LAYER
		light.omni_shadow_mode = OmniLight3D.SHADOW_CUBE  # the ground's large faces bend in the two halves of the cheaper one
		add_child(light)
		__lights.append(light)
	for k in __lights.size():
		__lights[k].visible = k < __lit.size()
		if k < __lit.size():
			__lights[k].position = __lit[k].at
			__lights[k].omni_range = __lit[k].reach
