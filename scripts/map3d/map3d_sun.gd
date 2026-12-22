@tool
class_name Map3DSun
extends DirectionalLight3D
## The 3D map's sun and moon, one light (scenes/map3d/map3d_world.tscn's Sun: the look is
## edited in the editor, not in balance.csv). By day it is the sun, up in the east at
## `rise_h`, highest in the south, down in the west at `set_h`; by night the moon crosses
## the other way round the clock. Each is out as the other takes over, so the light turns
## about unseen. Its shadow look (blur, biases, splits) is the light's own, set on the
## node; its shadow reach follows the camera's distance. The hour is Map3DDaylight's.
## Drag `preview_hour` in the editor to stand it at that hour.

@export_group("Day")
@export var rise_h := 5.0
@export var set_h := 20.0
## How high the sun stands at noon, degrees.
@export var noon_deg := 50.0
## The light's strength, its glint on water and its shadows' opacity.
@export var day_energy := 2.0
@export var day_specular := 0.6
@export var day_shadow_opacity := 0.92
@export var day_color := Color(1.0, 0.96, 0.89)
## The sun's colour on the horizon, turning to `day_color` by `low_deg` up.
@export var low_color := Color(1.0, 0.62, 0.38)
@export var low_deg := 26.0

@export_group("Night")
@export var moon_deg := 46.0
@export var moon_energy := 0.95
@export var moon_specular := 0.8
@export var moon_shadow_opacity := 0.75
@export var moon_color := Color(0.62, 0.74, 1.0)

@export_group("Both")
## No light stands lower than this, or one hill's shadow would cover a province.
@export var least_deg := 13.0

@export_group("Shadow reach")
## The shadows reach this many camera distances, never under `shadow_min_m`
## nor past `shadow_max_m` (or the graphics tier's own reach).
@export var shadow_per_view := 3.0
@export var shadow_min_m := 2000.0
@export var shadow_max_m := 60000.0

@export_group("Editor")
## Stand the light at this hour in the editor (below 0: leave it).
@export_range(-1.0, 24.0, 0.1) var preview_hour := -1.0:
	set(v):
		preview_hour = v
		if Engine.is_editor_hint() and v >= 0.0 and is_inside_tree():
			stand(v)


func _ready() -> void:
	light_energy = day_energy
	light_specular = day_specular
	shadow_opacity = day_shadow_opacity


## How high the sun stands at `hour`, degrees: under 0 it is down.
func height_deg(hour: float) -> float:
	var h := fposmod(hour, 24.0)
	if h >= rise_h and h <= set_h:
		return noon_deg * sin(PI * (h - rise_h) / (set_h - rise_h))
	return -noon_deg * sin(PI * __night_share(h))


## Whether the light is the sun's at `hour`, not the moon's.
func is_sun(hour: float) -> bool:
	return height_deg(hour) > 0.0


## Vector2(pitch, yaw) in degrees of the light at `hour`: a yaw of 90 lights from the
## east, 0 from the south (+Z), -90 from the west.
func angles(hour: float) -> Vector2:
	var h := fposmod(hour, 24.0)
	if is_sun(h):
		return Vector2(-maxf(height_deg(h), least_deg), lerpf(100.0, -100.0, (h - rise_h) / (set_h - rise_h)))
	var n := __night_share(h)
	return Vector2(-maxf(moon_deg * sin(PI * n), least_deg), lerpf(75.0, -75.0, n))


## Turn the light to where it stands at `hour`, and give it that hour's strength and colour.
func stand(hour: float) -> void:
	var a := angles(hour)
	rotation_degrees = Vector3(a.x, a.y, 0.0)
	var up := height_deg(hour)
	if up > 0.0:
		var strength := smoothstep(0.0, least_deg, up)
		light_energy = day_energy * strength
		light_specular = day_specular
		light_color = low_color.lerp(day_color, smoothstep(0.0, low_deg, up))
		shadow_opacity = day_shadow_opacity
	else:
		light_energy = moon_energy * smoothstep(0.0, least_deg, moon_deg * sin(PI * __night_share(fposmod(hour, 24.0))))
		light_specular = moon_specular
		light_color = moon_color
		shadow_opacity = moon_shadow_opacity


## The shadows' reach for a camera `distance_m` away, under the graphics
## tier's own reach (`tier_max_m`, 0 for none).
func follow(distance_m: float, tier_max_m: float) -> void:
	if shadow_per_view <= 0.0 or distance_m <= 0.0:
		return
	var top := tier_max_m if tier_max_m > 0.0 else shadow_max_m
	directional_shadow_max_distance = clampf(shadow_per_view * distance_m, minf(shadow_min_m, top), top)


## How much of the night is over at hour `h`, 0 at sunset .. 1 at sunrise.
func __night_share(h: float) -> float:
	return fposmod(h - set_h, 24.0) / (24.0 - set_h + rise_h)
