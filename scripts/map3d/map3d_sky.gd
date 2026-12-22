@tool
class_name Map3DSky
extends WorldEnvironment
## The 3D map's sky, light and grade (scenes/map3d/map3d_world.tscn's
## Environment: the look is edited in the editor). The
## look itself — the procedural sky's colours, the ambient light, the
## tonemap, SSAO / SSIL / glow and their strengths, the colour grade and its
## warm curve, the fog's colour and aerial haze — is the Environment
## resource, scenes/map3d/world_environment.tres; its ssao / ssil / glow
## switches are the look's own, and a graphics tier can only take them away.
## What follows the camera is here: the haze is DEPTH fog clear to
## `fog_depth_begin` camera distances and thickest at `fog_depth_end` of
## them, so the target stands clear and only the land toward the horizon
## fades, the same share at every zoom; SSAO's radius is
## `ssao_radius_per_view` of the distance (a valley at 25 km is kilometres
## wide).

@export_group("By the hour")
## The ambient light and the haze by day, with the sun low, and by night: the colour, and
## in ambient_energy x day, y low sun, z night.
@export var ambient_day := Color(0.74, 0.84, 1.0)
@export var ambient_low := Color(0.84, 0.74, 0.86)
@export var ambient_night := Color(0.4, 0.54, 0.95)
@export var ambient_energy := Vector3(0.42, 0.55, 0.62)
@export var haze_day := Color(0.6, 0.7, 0.88)
@export var haze_low := Color(0.93, 0.68, 0.5)
@export var haze_night := Color(0.05, 0.08, 0.16)
## How much colour the eye keeps, x day, y low sun, z night: by moonlight, little.
@export var saturation := Vector3(1.08, 1.04, 0.5)
## What a thing that gives off colour of its own (water, far roads, clouds) keeps of it.
@export var own_low := Color(0.86, 0.7, 0.6)
@export var own_night := Color(0.13, 0.19, 0.31)

@export_group("Haze by distance")
## 0 keeps the resource's own fog.
@export var fog_depth_begin := 1.1
@export var fog_depth_end := 4.0
@export var fog_depth_curve := 1.0
@export var fog_depth_density := 0.5
## Up close there is little air between the eye and the far edge of the view:
## the haze's density is `fog_near_share` of itself at the nearest zoom,
## rising to all of it by a camera `fog_near_full_m` away (0: the same at
## every zoom).
@export var fog_near_share := 1.0
@export var fog_near_full_m := 0.0

@export_group("Far blur")
## The far land softens like a lens's depth of field (the node's
## camera_attributes, a CameraAttributesPractical with far blur on): sharp to
## `dof_far_begin` camera distances, fully soft `dof_far_ramp` more beyond
## (0 leaves the resource's own distances).
@export var dof_far_begin := 0.0
@export var dof_far_ramp := 2.0

@export_group("Occlusion")
## 0 keeps the resource's fixed SSAO radius.
@export var ssao_radius_per_view := 0.03
## Godot fades SSAO out from 50 to 300 m by default, which on a map seen
## from kilometres away kept its cost and threw its look away.
@export var ssao_fade_from_m := 400000.0
@export var ssao_fade_to_m := 600000.0

## The resource's own effect switches, as authored (taken before a view makes
## its copy, so a tier taking one away never loses the author's choice).
var authored := {}


func _ready() -> void:
	remember()


## Note the authored switches (again after the environment is replaced).
func remember() -> void:
	if environment != null:
		authored = {"ssao": environment.ssao_enabled, "ssil": environment.ssil_enabled,
			"glow": environment.glow_enabled}


## Whether the author switched `effect` on (ssao, ssil, glow).
func wants(effect: String) -> bool:
	return bool(authored.get(effect, true))


## Light the land as with the sun `up` degrees over the horizon (under 0: down).
func stand(up: float) -> void:
	if environment == null:
		return
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = of_hour(up, ambient_day, ambient_low, ambient_night)
	environment.ambient_light_energy = of_hour(up, Color(ambient_energy.x, 0, 0), Color(ambient_energy.y, 0, 0),
		Color(ambient_energy.z, 0, 0)).r
	environment.fog_light_color = of_hour(up, haze_day, haze_low, haze_night)
	environment.adjustment_saturation = of_hour(up, Color(saturation.x, 0, 0), Color(saturation.y, 0, 0),
		Color(saturation.z, 0, 0)).r
	environment.background_energy_multiplier = own_light(up).get_luminance()


## The share of its own colour a self-lit surface keeps with the sun `up` degrees high.
func own_light(up: float) -> Color:
	return of_hour(up, Color.WHITE, own_low, own_night)


## How brightly the towns' windows burn, 0 by day .. 1 by night.
static func lamps(up: float) -> float:
	return 1.0 - smoothstep(-6.0, 7.0, up)


## `day`, `low` and `night` mixed for a sun `up` degrees high.
static func of_hour(up: float, day: Color, low: Color, night: Color) -> Color:
	return night.lerp(low.lerp(day, smoothstep(6.0, 26.0, up)), smoothstep(-14.0, 5.0, up))


## The haze and SSAO radius for a camera `distance_m` away.
func follow(distance_m: float) -> void:
	if environment == null or distance_m <= 0.0:
		return
	if fog_depth_begin > 0.0:
		environment.fog_mode = Environment.FOG_MODE_DEPTH
		environment.fog_depth_begin = fog_depth_begin * distance_m
		environment.fog_depth_end = fog_depth_end * distance_m
		environment.fog_depth_curve = fog_depth_curve
		environment.fog_density = fog_depth_density * near_share(distance_m)
	var cam := camera_attributes as CameraAttributesPractical
	if cam != null and dof_far_begin > 0.0:
		cam.dof_blur_far_distance = dof_far_begin * distance_m
		cam.dof_blur_far_transition = dof_far_ramp * distance_m
	if ssao_radius_per_view > 0.0:
		environment.ssao_radius = ssao_radius_per_view * distance_m


## The share of the haze's density kept at a camera `distance_m` away.
func near_share(distance_m: float) -> float:
	if fog_near_full_m <= 0.0:
		return 1.0
	return lerpf(fog_near_share, 1.0, smoothstep(0.0, fog_near_full_m, distance_m))
