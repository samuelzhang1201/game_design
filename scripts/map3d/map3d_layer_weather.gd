class_name Map3DLayerWeather
extends RefCounted
## The weather's LOOK on the 3D map: the
## Map3DWeatherField of this spell and the next handed to the patched Terrain3D
## shader (Map3DGroundTint's weather_* uniforms) and turned from one to the
## other over the spell's last `blend_days` by the day's progress,
## like the sun. Presentation only: it reads Weather, never writes a thing.
## The clouds and the falling rain and snow read the same field from here.

var ctx: Map3DContext
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The camera the precipitation it builds follows (Map3DCameraView), given at bind.
var cam: Map3DCameraView
var field: Map3DWeatherField
## How the weather is drawn (scenes/map3d/weather_look.tres, edited in the
## inspector).
var look := Map3DWeatherLook.shared()
## The terrain material carrying the patch (null without one: the fixture).
var _mat: Resource
## A tool's forced sky ("" = the real weather): every province wears it, or
## with several kinds joined by commas, one of them each (by a hash of its code).
var override := ""
var _key: Array = []
var _spell := -1
var _now: Map3DWeatherField.Drawn  # null before the first
var _next: Map3DWeatherField.Drawn
var _tex: Dictionary = {}  # ground_now, ground_next, fall_now, fall_next
var _blend := 0.0
var _key_changed := false
var _turns := 0
var _maps := 0
## The next spell's field, built on a worker (~13 ms, too long for one frame).
var _job: FrameJob
## The maps still to be handed to the graphics card, slots of `_tex`, one a step.
var _owed: Array[String] = []
var _upload := FrameWork.new(FrameWork.For.DAY, _upload_next, true)


## The next spell's field on its way. It holds no layer, so one let go meanwhile is still freed.
class __NextField extends FrameLabour:
	var __field: Map3DWeatherField
	var __repo: DataRepository
	var __kinds: Dictionary[String, String]

	func _init(p_field: Map3DWeatherField, repo: DataRepository, kinds: Dictionary[String, String]) -> void:
		__field = p_field
		__repo = repo
		__kinds = kinds

	func work() -> Map3DWeatherField.Drawn: return __field.build_kinds(__repo, __kinds)


## The falling rain and snow (the scene's World/Precip), stepped with the
## field, and the houses, whose roofs take the snow.
var precip: Map3DLayerPrecip
var houses: Map3DLayerHouses


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, tint_material: Resource, p_precip: Map3DLayerPrecip = null,
		p_houses: Map3DLayerHouses = null) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	_mat = tint_material
	precip = p_precip
	houses = p_houses
	if on():
		field = Map3DWeatherField.new(ctx.repo, look)
	if precip != null:
		precip.build(ctx, cam, game, self)


## A graphics tier's share of the falling drops.
func apply_quality(row: GraphicsTier) -> void:
	if precip != null:
		precip.apply_quality(row)


## Every weather uniform on the terrain material. Terrain3D rebuilds its
## material after a load and drops what it did not know then, so step() puts
## them back whenever weather_on reads other than 1.
func _apply_uniforms() -> void:
	if _mat == null or _tex.is_empty():
		return
	var uniforms := ground_uniforms()
	for key: String in uniforms:
		_mat.call("set_shader_param", key, uniforms[key])


## The weather as the ground wears it, by uniform: its maps, its look, its blend now ({} before
## the first field) — what stands on the ground takes the same (Map3DLayerSward).
func ground_uniforms() -> Dictionary:
	if _tex.is_empty():
		return {}
	var out := {"weather_on": 1.0, "weather_blend": _blend, "weather_step_px": float(field.step_px),
		"weather_now": _tex["ground_now"], "weather_next": _tex["ground_next"],
		# raw sRGB, turned linear in the shader (the heat stops' way)
		"weather_mud_color": look.mud_color, "weather_snow_color": look.snow_color,
		"weather_wet_color": look.wet_color, "weather_haze_color": look.haze_color}
	var floats := look.ground_floats()
	for key: String in floats:
		out["weather_" + key] = floats[key]
	return out


## The falling weather (rainfall, snowfall, gust) by uniform, as the woods wear it: its
## maps, where they lie, and the blend now ({} before the first field). The woods lean
## harder in rain and a storm (tree_card.gdshaderinc).
func fall_uniforms() -> Dictionary:
	if _tex.is_empty():
		return {}
	var origin: Array = ctx.meta.get("pack_origin", [0.0, 0.0])
	return {"fall_on": 1.0, "fall_now": _tex["fall_now"], "fall_next": _tex["fall_next"], "fall_blend": _blend,
		"pack_origin": Vector2(float(origin[0]), float(origin[1])), "m_per_px": float(ctx.meta.get("m_per_px", 50.0)),
		"step_px": float(field.step_px)}


## Counts up each time ground_uniforms() has changed.
func turns() -> int:
	return _turns


## Counts up each time the maps are other textures than before, so that who wears them binds them
## again. A spell that turns fills the same textures anew, which needs no binding: a map bound to a
## material makes the renderer take up again every instance that wears it.
func maps() -> int:
	return _maps


## Whether the weather is drawn at all (balance map3d_weather_look).
func on() -> bool:
	return ctx != null and ctx.repo.bal("map3d_weather_look") > 0.0


## Every province under `kind` ("" gives the real weather back) — for tools.
func set_override(kind: String) -> void:
	override = kind
	_key = []


## Brings the fields up to the day and the blend up to the moment; a field is
## built only when a spell turns (the next one's becomes this one's).
func step() -> void:
	if not on() or field == null:
		return
	var st := game.state()
	if st == null:
		return
	var b := Map3DWeatherField.blend_of(ctx.repo, st.absolute_day(), game.day_share(), look)
	var now_spell := b.spell
	var key := [ctx.repo.map_id, st.rng.seed_value() if st.rng != null else 0, override,
		game.per_revision(&"weather_land", func() -> int: return st.manor_province.hash())]
	if key != _key or now_spell != _spell:
		var kinds := override.split(",", false)
		var pick_kind := Callable() if kinds.is_empty() else func(p: String) -> String:
			return kinds[posmod(p.hash(), kinds.size())]
		finish_next()  # nothing re-indexes the field under a worker, and the next maps are whole
		if key == _key and now_spell == _spell + 1 and _next != null:
			# The spell turned as spells do: the next field is this one, and the one after it is
			# built on a worker. Until it lands the next slot wears this spell's images; the blend
			# toward it starts only at the spell's end.
			_now = _next
			_next = Map3DWeatherField.Drawn.new()
			_next.ground = _now.ground
			_next.fall = _now.fall
			_next.kinds = field.kinds_for(ctx.repo, st, now_spell + 1, pick_kind)
			_hand_over(["ground_now", "fall_now"])
			_start_next(_next.kinds)
		else:
			_now = field.build(ctx.repo, st, now_spell, pick_kind)
			_next = field.build(ctx.repo, st, now_spell + 1, pick_kind)
			_lay_maps()
			_key_changed = true
		_key = key
		_spell = now_spell
	if b.turned > 0.0:
		finish_next()  # the blend needs it now
	# while this spell's maps are on their way it is shown by the slot that has them, the next one's
	var shown := 1.0 if _owed.has("ground_now") or _owed.has("fall_now") else b.turned
	var laid := _key_changed
	var turned := not is_equal_approx(_blend, shown) or laid
	_key_changed = false
	_blend = shown
	_turns += int(turned)
	if houses != null and turned:
		houses.weather = _house_weather()
		# as the blend moves, only the blend: a map set on a material makes the renderer take
		# up again every instance that wears it, all the houses in every frame of a turning day
		var news := houses.weather if laid else {"weather_blend": _blend}
		for mat: ShaderMaterial in houses.surface_mats:
			for k: String in news:
				mat.set_shader_parameter(k, news[k])
	if precip != null:
		precip.step()
	if _mat != null:
		# Terrain3D's saved uniforms avoid a render-server readback each frame.
		var lit: Variant = (_mat.get("_shader_parameters") as Dictionary).get("weather_on")
		if not (lit is float and is_equal_approx(lit, 1.0)):
			_apply_uniforms()
		_mat.call("set_shader_param", "weather_blend", _blend)


## Builds the next spell's field from `kinds` on a worker.
func _start_next(kinds: Dictionary[String, String]) -> void:
	_job = FrameJob.new(FrameWork.For.DAY, __NextField.new(field, ctx.repo, kinds), _take_next, "map3d weather field")
	FrameShare.soon(ctx.share, _job)


## The next spell's ground field as it stands (a test seam: a headless
## texture cannot be read back).
func next_ground() -> Image:
	return _next.ground if _next != null else null


## Whether the next spell's field is still a worker's job.
func building_next() -> bool:
	return _job != null and _job.pending


## Has the next spell's field (if one is being built) and every map on the ground now.
func finish_next() -> void:
	if building_next():
		_job.finish()
	_upload.finish()


## The worker's field is the next slot.
func _take_next(drawn: Map3DWeatherField.Drawn) -> void:
	_next = drawn
	_hand_over(["ground_next", "fall_next"])


## The houses' share of the weather: the same field, its blend, snow's colour.
func _house_weather() -> Dictionary:
	var origin: Array = ctx.meta.get("pack_origin", [0.0, 0.0])
	return {"weather_now": _tex["ground_now"], "weather_next": _tex["ground_next"], "weather_on": 1.0,
		"weather_blend": _blend, "weather_origin": Vector2(float(origin[0]), float(origin[1])),
		"weather_m_per_px": float(ctx.meta.get("m_per_px", 50.0)), "weather_step_px": float(field.step_px),
		"weather_snow_color": look.snow_color, "weather_roof_snow": look.roof_snow,
		"weather_wet_dark": look.wet_dark}


## Every map laid at once, for a weather that shows no other to hold on to meanwhile.
func _lay_maps() -> void:
	_owed.clear()
	_upload.drop()
	for slot: String in ["ground_now", "ground_next", "fall_now", "fall_next"]:
		_fill(slot)
	_apply_uniforms()


func _hand_over(slots: Array[String]) -> void:
	_owed.append_array(slots)
	FrameShare.soon(ctx.share, _upload)


func _upload_next() -> bool:
	if not _owed.is_empty():
		_fill(_owed.pop_front())
	return _owed.is_empty()


## Puts the field's image in `slot`'s texture, the same one as before where it fits.
func _fill(slot: String) -> void:
	var drawn := _now if slot.ends_with("now") else _next
	var img := drawn.ground if slot.begins_with("ground") else drawn.fall
	var tex: ImageTexture = _tex.get(slot)
	if tex != null and tex.get_size() == Vector2(img.get_size()):
		tex.update(img)
	else:
		_tex[slot] = ImageTexture.create_from_image(img)
		_maps += 1


## The (wet, mud, snow, overcast) at a world XZ point, blended like the ground
## — for the clouds, read on the CPU.
func look_at(xz: Vector2) -> Color:
	if _now == null:
		return Color(0, 0, 0, 0)
	var px := ctx.to_pack(xz)
	return field.sample(_now.ground, px).lerp(field.sample(_next.ground, px), _blend)


## The textures the falling weather samples, and the moment's blend.
func texture(key: String) -> ImageTexture: return _tex.get(key)
func blend() -> float: return _blend
func spell() -> int: return _spell
## Whether rain ("rain") or snow ("snow") falls anywhere in this spell's or
## the next's field.
func falls(kind: String) -> bool:
	for f: Map3DWeatherField.Drawn in [_now, _next]:
		if f == null:
			continue
		for k: String in f.kinds.values():
			var fall := Map3DWeatherField.fall(ctx.repo, k)
			if (fall.x if kind == "rain" else fall.y) > 0.0:
				return true
	return false


## The kind over a province this spell (the field's own reading).
func kind_of(province: String) -> String: return _now.kinds.get(province, Weather.CLEAR) if _now != null else Weather.CLEAR
