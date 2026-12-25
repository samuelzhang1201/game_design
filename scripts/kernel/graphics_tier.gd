class_name GraphicsTier
extends RefCounted
## How much of itself the 3D map and the war room draw on a machine of one strength: a row of
## data/screens/ui/graphics_quality.csv (Map3DQuality picks it). One no table gives leaves each part
## as its scene has it.

var tier := ""   ## low, medium, high or ultra; "" for one no table gives
var render_scale := 1.0   ## of the window's pixels
var max_px_scale := 0.0   ## the most pixels a design px, 0 for no end
var msaa := 0   ## samples, 0 for none
var far_msaa := -1   ## past map3d_close_effects_m; -1: as near
var screen_aa := 0   ## 0 none, 1 FXAA, 2 SMAA
var far_screen_aa := -1   ## as far_msaa
var aniso := 16   ## the textures' anisotropic filter, 1 to 16
var sun_shadows := true
var shadow_splits := 4   ## the sun's: 4, 2, else one map
var shadow_max_m := 0.0   ## 0: what the sun has
var shadow_atlas_px := 0   ## 0: what is set
var cloud_shadows := true
var clouds := 1   ## the most over the whole map
var terrain_mesh_size := 0   ## Terrain3D's; 0: what the terrain has
var terrain_mesh_lods := 0
var line_step_mul := 1.0   ## times the balance's steps along a border, a road, a river
var road_step_mul := 1.0
var river_step_mul := 1.0
var hud_hz := 0.0   ## redraws a second at most, 0 on every move
var bench_budget_ms := 0.0   ## the frame the bench holds it to (tools/map3d/bench.gd)
var bench_size := ""   ## at this many pixels, "1920x1080"
var house_budget := 1   ## the most houses at once
var ssao := true
var far_ssao := true   ## whether it stays on out there
var ssao_quality := 2   ## RenderingServer's, 0 to 4
var ssil := true
var glow := true
var haze := true
var weather_particles := 1.0   ## the share of the drops
var tree_density := 1.0   ## the share of the woods
var march_dust_feet := 1.0   ## the share of the column's feet that raise dust
var ground_grain := 1.0   ## 0 leaves the ground its pictures
var fire_lights := 1   ## the fires that light the ground
var fire_shadows := 0   ## of those, the ones that throw shadows
var war_candle_shadows := 1   ## the war room's candles that throw one
var war_candle_shadow_cube := false   ## by a cube map
var war_sun_shadows := true
var war_fog := false


static func of(line: CsvLine) -> GraphicsTier:
	var out := GraphicsTier.new()
	out.tier = line.text("tier")
	out.render_scale = line.number("render_scale")
	out.max_px_scale = line.number("max_px_scale")
	out.msaa = line.whole("msaa")
	out.screen_aa = line.whole("screen_aa")
	out.aniso = line.whole("aniso")
	out.sun_shadows = line.flag("sun_shadows")
	out.shadow_splits = line.whole("shadow_splits")
	out.shadow_max_m = line.number("shadow_max_m")
	out.shadow_atlas_px = line.whole("shadow_atlas_px")
	out.cloud_shadows = line.flag("cloud_shadows")
	out.clouds = line.whole("clouds")
	out.terrain_mesh_size = line.whole("terrain_mesh_size")
	out.terrain_mesh_lods = line.whole("terrain_mesh_lods")
	out.line_step_mul = line.number("line_step_mul")
	out.road_step_mul = line.number("road_step_mul")
	out.river_step_mul = line.number("river_step_mul")
	out.hud_hz = line.number("hud_hz")
	out.bench_budget_ms = line.number("bench_budget_ms")
	out.bench_size = line.text("bench_size")
	out.house_budget = line.whole("house_budget")
	out.ssao = line.flag("ssao")
	out.ssao_quality = line.whole("ssao_quality")
	out.ssil = line.flag("ssil")
	out.glow = line.flag("glow")
	out.haze = line.flag("haze")
	out.weather_particles = line.number("weather_particles")
	out.tree_density = line.number("tree_density")
	out.march_dust_feet = line.number("march_dust_feet")
	out.ground_grain = line.number("ground_grain")
	out.fire_lights = line.whole("fire_lights")
	out.fire_shadows = line.whole("fire_shadows")
	out.war_candle_shadows = line.whole("war_candle_shadows")
	out.war_candle_shadow_cube = line.flag("war_candle_shadow_cube")
	out.war_sun_shadows = line.flag("war_sun_shadows")
	out.war_fog = line.flag("war_fog")
	# Blank: out there as near.
	if line.text("far_msaa") != "":
		out.far_msaa = line.whole("far_msaa")
	if line.text("far_screen_aa") != "":
		out.far_screen_aa = line.whole("far_screen_aa")
	if line.text("far_ssao") != "":
		out.far_ssao = line.flag("far_ssao")
	return out


## MSAA's samples, `far` past map3d_close_effects_m (Map3DCloseEffects).
func msaa_at(far: bool) -> int:
	return far_msaa if far and far_msaa >= 0 else msaa


func screen_aa_at(far: bool) -> int:
	return far_screen_aa if far and far_screen_aa >= 0 else screen_aa


func ssao_at(far: bool) -> bool:
	return ssao and (far_ssao or not far)


## This tier with some values changed, by column; itself when none is. A value may be text (a
## bench's argument).
func changed(values: Dictionary) -> GraphicsTier:
	if values.is_empty():
		return self
	var out := GraphicsTier.new()
	var now := columns()
	for column: String in now:
		var held: Variant = now[column]
		var given: Variant = values.get(column, held)
		if given is String and not held is String:
			var number := float(String(given))
			given = number > 0.0 if held is bool else (int(number) if held is int else number)
		out.set(column, given)
	return out


## column -> its value.
func columns() -> Dictionary[String, Variant]:
	var out: Dictionary[String, Variant] = {}
	for property: Dictionary in get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[String(property["name"])] = get(String(property["name"]))
	return out
