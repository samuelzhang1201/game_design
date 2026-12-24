@tool
class_name Map3DView
extends Map3DOrderView
## The 3D map's one entry (docs/architecture/MAP3D.md). It loads the world,
## wires its parts — each given only the owners it reads — takes the screen's
## feed, steps the parts each frame in a fixed order (`_process`), sends the
## picks out as signals and takes the commands the screens and the flow give
## it. It hands out no part.

## What the player selected, null when nothing is selected any more: its card opens in the left column.
signal object_selected(target: MapTarget)
## The kingdom under the pointer, "" off the land: the screens put that
## country's card in the left column.
signal country_hovered(kingdom_code: String)
## Right-click on the king: his order menu.
signal king_menu_requested(at: Vector2)

## The view's own authored scene (the tree, flags and anchors live there).
const VIEW_SCENE := "res://scenes/map3d/world_map_3d.tscn"
const NOTICE_TEXT := "The 3D map has not been built for this map.\nRun tools/map3d (see tools/map3d/README.md)."

## The 3D nodes and their preview switches belong to the authored Map3DWorld scene.
var _repo: DataRepository
var _scene_path := ""
@onready var _viewport: SubViewport = $Viewport
## The map's 3D world (scenes/map3d/map3d_world.tscn): every layer, the rig, the sky and the sun.
@onready var _world: Map3DWorld = $Viewport/World
@onready var _world_slot: Node3D = $Viewport/World/WorldSlot
@onready var _rig: Map3DCameraRig = $Viewport/World/CameraRig
@onready var _sea: Map3DLayerSea = $Viewport/World/Sea
@onready var _rivers: Map3DLayerRivers = $Viewport/World/Rivers
@onready var _lines: Map3DLayerLines = $Viewport/World/Lines
@onready var _clouds: Map3DLayerClouds = $Viewport/World/Clouds
@onready var _markers: Map3DLayerSettlements = $Viewport/World/Markers
@onready var _houses: Map3DLayerHouses = $Viewport/World/Houses
@onready var _trees: Map3DLayerTrees = $Viewport/World/Trees
@onready var _units: Map3DLayerUnits = $Viewport/World/Units
@onready var _king: Map3DKing = $Viewport/World/King
@onready var _dust: Map3DLayerDust = $Viewport/World/Dust
@onready var _couriers: Map3DLayerCouriers = $Viewport/World/Couriers
@onready var _sky: Map3DSky = $Viewport/World/Environment
@onready var _sun: Map3DSun = $Viewport/World/Sun
@onready var _display: TextureRect = $Display
@onready var _notice: Label = $Notice
## The HUD waits hidden until a world loads; _load binds and shows it.
@onready var _hud: Map3DHud = $Hud
## The hover's name beside the cursor; Map3DPicker fills it.
@onready var _tooltip: Label = $Tooltip
## The built world under WorldSlot (Map3DWorldCache's), null until loaded.
var _built: Node3D
var _ctx: Map3DContext
var _roads := Map3DLayerRoads.new()
var _borders := Map3DLayerBorders.new()
## Made before _ready: a theme or a clear_hover may come before the first load.
var _themes := Map3DLayerThemes.new()
var _weather := Map3DLayerWeather.new()
var _picker := Map3DPicker.new()
var _selection := Map3DSelection.new()
var _supply := Map3DSupplyLines.new()
var _input := Map3DInput.new()
## How the map shows itself: the regiments, symbols or figures, the theme.
var _mode := Map3DDisplayMode.new()
## The map's own hour (Map3DDaylight), made with the world.
var daylight: Map3DDaylight
## The graphics tier worn (Map3DQualityView): the parts whose look follows it get it at bind.
var _qual: Map3DQualityView
## DEV MODE: every realm's regiments, set from the pause menu (the context's once loaded).
var _dev := false
var _battle_snapshot: Dictionary = {}
var _snapshot: Dictionary = {}
var _meta: Dictionary = {}
var _loaded := false
var _tried := false
var _step := 0  # the load's steps taken (load_step)
var _hovered := false
var _border_clock := 0.0
## The graphics tier worn ("" until the first load resolves one), overrides over it.
var _tier := ""
var _overrides: Dictionary = {}

## Where `map_id`'s built world SCENE lives, scenes/map3d/worlds/<id>.tscn
## (DataRepository.map3d_scene_of); its data is the pack's map3d_dir
## (Map3DWorldLoader.data_dir).
static func scene_path_for(map_id: String) -> String:
	return DataRepository.map3d_scene_of(map_id)

## Whether `map_id`'s 3D world has been built (tools/map3d; git-ignored).
static func has_scene(map_id: String) -> bool: return ResourceLoader.exists(scene_path_for(map_id))

## Test seam: substitute an empty fixture world; "" uses the pack build.
static var world_override := ""
## A view of `repo`'s map, instanced from VIEW_SCENE; `scene_path` is a test seam.
static func create(repo: DataRepository, scene_path: String = "") -> Map3DView:
	var v := (load(VIEW_SCENE) as PackedScene).instantiate() as Map3DView
	v.name = "Map3DView"
	v._repo = repo
	v._scene_path = scene_path if scene_path != "" else (world_override if world_override != "" else scene_path_for(repo.map_id))
	return v

## What the view's screen hands in (a view reads no session): Map3DFeed.
var __feed := Map3DFeed.new()


## Feed the view (MapScreen.feed_from, the title) before its world loads; after,
## this sets the context's fields too.
func feed(state_fn: Callable, clock_fn := Callable(), day_fn := Callable(), revision_fn := Callable(),
		settling_fn := Callable()) -> Map3DView:
	__feed.take(state_fn, clock_fn, day_fn, revision_fn, settling_fn)
	if _ctx != null:
		__feed.apply(_ctx)
	return self

func _ready() -> void:
	Map3DPreview.bind_display(_display, _viewport)  # the editor keeps the scene's own
	if Engine.is_editor_hint(): return  # there the layers' `preview` switches do all the rest
	_notice.text = NOTICE_TEXT  # the scene's text is a preview; this is the one source
	_tooltip.add_theme_stylebox_override("normal", UiPalette.chip_style())
	_tooltip.add_theme_font_size_override("font_size", 16)
	_tooltip.add_theme_color_override("font_color", UiPalette.TEXT_SOFT)
	_picker.tooltip = _tooltip
	_picker.kingdom_changed.connect(func(code: String) -> void: country_hovered.emit(code))
	_selection.object_selected.connect(func(target: MapTarget) -> void: object_selected.emit(target))
	_selection.army_menu_requested.connect(func(code: String, at: Vector2) -> void: army_menu_requested.emit(code, at))
	_selection.king_menu_requested.connect(func(at: Vector2) -> void: king_menu_requested.emit(at))
	_selection.route_clicked.connect(func(code: String, at: Vector2) -> void: route_clicked.emit(code, at))
	_selection.ground_clicked.connect(func(px: Vector2, at: Vector2) -> void: ground_clicked.emit(px, at))
	_selection.ground_menu_requested.connect(func(px: Vector2, at: Vector2) -> void: ground_menu_requested.emit(px, at))
	_selection.battle_clicked.connect(look_at_battle)
	_selection.lit_changed.connect(_relight)
	_hud.armies().stack_toggled.connect(_relight)
	for part: Object in [_units, _themes, $Viewport/World/Sward]:
		part.set("mode", _mode)
	_input.route.bent.connect(func(wps: PackedVector2Array) -> void: route_bent.emit(wps))
	aim.code_changed.connect(func() -> void: if _loaded: _hud.refresh())  # the aim's ruler goes, the committed route shows
	aim.supply_changed.connect(func() -> void: if _loaded: _supply.redraw_pick())
	mouse_entered.connect(func() -> void: _hovered = true)
	mouse_exited.connect(func() -> void:
		_hovered = false
		_picker.clear_hover())
	resized.connect(_fit_viewport)
	_fit_viewport()
	set_process(false)

## Window pixels per design px: the canvas_items stretch's scale, 1 headless.
func _window_scale() -> float:
	if not is_inside_tree():
		return 1.0
	return maxf(get_viewport().get_final_transform().get_scale().x, 1.0)

## SubViewport px per design px: the window's scale (× the tier's once loaded).
func _render_scale() -> float: return _ctx.cam.viewport_px_scale() if _ctx != null else _window_scale()

## The SubViewport at the view's size in WINDOW px, one texel per real pixel.
func _fit_viewport() -> void:
	if _viewport == null:
		return
	var s := _render_scale()
	_viewport.size = Vector2i(maxi(1, int(size.x * s)), maxi(1, int(size.y * s)))
	if _ctx != null:
		_ctx.cam.view_size = size
	if _loaded:  # a shorter view reads a longer scale bar: take the new ceiling
		_rig.place(_ctx.cam.target, _ctx.cam.distance, _ctx.cam.yaw)
	_update_line_scale()

func activate() -> void:
	visible = true
	if not _tried:
		_tried = true
		_load()
	_notice.visible = not _loaded
	_fit_viewport()
	_viewport.render_target_update_mode = (SubViewport.UPDATE_ALWAYS if _loaded
		else SubViewport.UPDATE_DISABLED)
	if _loaded:
		refresh_borders()
	_viewport.process_mode = Node.PROCESS_MODE_INHERIT
	set_process(_loaded)

func deactivate() -> void:
	visible = false
	_hovered = false
	_picker.clear_hover()
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewport.process_mode = Node.PROCESS_MODE_DISABLED  # no animation, wind or cloud runs unseen
	set_process(false)

## Put the built world (Map3DWorldCache's kept one when free) under WorldSlot and
## bind the layers to it; a build it cannot open leaves the notice saying why.
func _load() -> void:
	while load_step():
		pass

## The load one heavy step a call (world, houses, the ways, woods, lines, themes, the rest;
## the title opens its map a step a frame), true while steps remain;
## activate() shows it. The SubViewport's processing is off meanwhile.
func load_step() -> bool:
	_tried = true
	_step += 1
	match _step:
		1: return _load_world()
		2: _houses.build()  # warm here (~91 ms), not on the first refresh() mid-play
		3: __find_ways()
		4: _trees.build(_ctx, _ctx.cam, _qual)  # once: fixed chunks, Godot's visibility ranges do the rest
		5: _load_lines()
		6: _themes.lay_ahead()
		7: _load_finish()
	return _step < 7

## The pack's march ground and its couriers' roads, kept once built: the first
## march and the first courier of a reign ride on them, not wait for them.
func __find_ways() -> void:
	MarchPath.of_pack(_repo)
	RoadGraph.courier_of_pack(_repo)

func _load_world() -> bool:
	_viewport.process_mode = Node.PROCESS_MODE_DISABLED  # activate() turns it on
	var got: Variant = Map3DWorldCache.lend(_scene_path)
	if got is String:
		_notice.text = Map3DWorldLoader.notice_text(got, _repo.map_id)
		return false
	_built = got
	_meta = _built.get_meta("map3d_world")
	_ctx = Map3DContext.new(_repo, _meta, _built)
	daylight = Map3DDaylight.new(_repo)
	_ctx.cam.viewport = _viewport
	_ctx.cam.view_size = size
	__feed.apply(_ctx)  # fed by the screen (feed)
	_ctx.cam.window_scale_fn = _window_scale
	_tier = Map3DQuality.resolve_here(GameSettings.path) if _tier == "" else _tier
	_qual = _ctx.qual  # one tier for the context's pixel scale and every part that follows it
	_qual.row = Map3DQuality.merged(_repo, _tier, _overrides)  # the layers read the steps
	_world_slot.add_child(_built)
	_rig.bind(_ctx, _ctx.cam)
	_ctx.game.dev = _dev
	_input.bind(self, aim, _rig, _repo, _selection, _picker, _hud, _units, _ctx.game)
	_markers.bind(_ctx, _ctx.cam)
	_houses.bind(_ctx, _ctx.cam, _ctx.game, _qual)
	_ctx.cam.camera_moved.connect(_sync_unit_mode)
	_units.bind(_ctx, _ctx.cam, _ctx.game, _qual)
	if _houses.fires != null: _houses.fires.share_with(_units.fires)  # the armies' torches and campfires
	_king.bind(_ctx, _ctx.cam, _ctx.game, _units)
	apply_snapshot(_snapshot)
	apply_battle_snapshot(_battle_snapshot)
	_dust.bind(_ctx, _ctx.cam, _ctx.game, _weather, _qual); _units.hear(_dust.ground)  # the dust the columns raise, the ground their feet sound on
	_couriers.bind(_ctx, _ctx.cam, _ctx.game)
	_sync_unit_mode()
	_ctx.settle_ground()
	_markers.build()
	return true

func _load_lines() -> void:
	($Viewport/World/Wind as Map3DLayerWind).bind(_ctx, _ctx.cam, _weather)  # the waves and the sway; steps itself
	_sea.build(_ctx, _ctx.cam)
	# The sky and sun are the world scene's, edited in the editor;
	# the environment is this view's own copy of the shared .tres.
	_sky.environment = _sky.environment.duplicate(true)
	_ctx.cam.camera_moved.connect(func() -> void: Map3DEnvironment.follow_camera(_repo, _sky, _sun, _ctx, _ctx.cam, _qual))
	_clouds.build(_ctx, _ctx.cam, _ctx.game, _weather)
	_lines.bind(_ctx, _ctx.cam)
	_roads.bind(_ctx, _lines, _world, _qual)  # the bridges stand under the world's own Bridges
	Map3DLayerBake.build_layers(_ctx, _ctx.cam, _qual, _scene_path, _rivers, _roads)  # baked, or built now
	_borders.bind(_ctx, _ctx.game, _lines, _qual)
	_themes.bind(_ctx, _ctx.game, _lines, _qual)
	_themes.prepare(_scene_path)
	_weather.bind(_ctx, _ctx.cam, _ctx.game, _themes.tint_material(), $Viewport/World/Precip as Map3DLayerPrecip, _houses)
	($Viewport/World/Sward as Map3DLayerSward).build(_ctx, _ctx.cam, _themes, _weather, _qual)  # grass and corn up close; steps itself
	_picker.bind(_ctx, _ctx.cam, _ctx.game, _tooltip, _borders, _hud, _units, _couriers, _king, _mode)
	_selection.bind(_ctx, _ctx.cam, _ctx.game, _lines, _markers, aim, _picker, _hud, _king, _qual)
	_supply.bind(_ctx, _ctx.game, _lines, aim, _units, _qual)

func _load_finish() -> void:
	_loaded = true
	_rig.place(_ctx.home(), _rig.start_distance(), 0.0)
	_update_line_scale()
	_hud.bind(_ctx, Map3DHudSources.new(_mode, _units, _selection, _couriers, aim, _ctx.game, _ctx.cam))  # the HUD redraws itself on every camera move
	_hud.visible = true
	_refresh_theme()  # a theme lit before the first load
	_apply_quality()

## Hand the world to Map3DWorldCache ahead of a queue_free (GameRoot's swap).
func release_world() -> void:
	if _built != null:
		deactivate()
		_loaded = false
		_sync_unit_mode(true)
		_borders.release()
		Map3DWorldCache.give_back(_scene_path, _built)
		_built = null

## The editor NEVER saves a preview: whatever a preview
## switched on goes back before the scene is written — every layer's switch,
## the SubViewport's update mode, the built world and the Display's texture.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _built != null and not Engine.is_editor_hint():
		_borders.release()
		Map3DWorldCache.give_back(_scene_path, _built)
	elif what == NOTIFICATION_EDITOR_PRE_SAVE:
		Map3DPreview.reset(self)

## Whether the world has loaded (activate() loads it).
func is_loaded() -> bool: return _loaded

## Wear a graphics tier (Map3DQuality; `overrides` over single values — the
## bench's --render-scale). All of it applies now but the line, road and river
## steps, which wait for the layers' next build.
func set_quality(tier: String, overrides: Dictionary = {}) -> void:
	_tier = tier
	_overrides = overrides
	_apply_quality()

func quality_tier() -> String: return _tier
func _apply_quality() -> void:
	if not _loaded:
		return
	_qual.row = Map3DQuality.merged(_repo, _tier, _overrides)
	_fit_viewport()  # the SubViewport's pixels, then every px uniform
	Map3DEnvironment.apply_view_quality(_viewport, _sun, _ctx.terrain, _qual.row, _sky)
	Map3DEnvironment.follow_camera(_repo, _sky, _sun, _ctx, _ctx.cam, _qual)
	_clouds.apply_quality(_qual.row)
	_weather.apply_quality(_qual.row)
	_hud.apply_quality(_qual.row)

func context() -> Map3DContext: return _ctx

## Redraw the borders if ownership moved (a worker works them out first), and the theme, names and selection.
func refresh_borders() -> void:
	if not _loaded:
		return
	_refresh_theme()
	if _borders.refresh():
		_hud.refresh()
		_selection.redraw()

## "manors", "heights" or "" (ReignScreen); leaving MANORS forgets the manor.
func set_manor_theme(theme_name: String) -> void:
	_mode.theme = theme_name
	if theme_name != "manors":
		_selection.forget_manor()
	# A theme reads the ground's colour; the woods would hide it.
	if _trees != null:
		_trees.visible = theme_name == ""
	_refresh_theme()

func _refresh_theme() -> void:
	if _loaded:
		_themes.refresh()
		_hud.refresh()

## The lines' and rings' screen-px values in WINDOW px — on load, resize.
func _update_line_scale() -> void:
	if _repo == null or not _loaded:
		return
	_lines.apply_scale()
	_markers.apply_scale()
	_rivers.apply_scale()

func _gui_input(event: InputEvent) -> void:
	if not Engine.is_editor_hint() and _loaded and _input.handle(event):
		accept_event()

## The rig's ease, the border poll, the clouds, the hover, and WASD / arrows.
func _process(delta: float) -> void:
	if Engine.is_editor_hint(): return
	if _loaded:
		_rig.step(delta)
	# half a day's changes are not drawn: while a day settles its last hours run on from what
	# each part already knows of it (Map3DGameView.settling), and the parts below `live` wait
	var live := _loaded and not _ctx.game.settling()
	_border_clock += delta
	if live and (_border_clock >= _repo.bal("map3d_border_refresh_s") or _borders.ready()):
		_border_clock = 0.0
		refresh_borders()
	if _loaded:
		_clouds.step(delta)
		_king.step(delta)
		if _units.step(delta): _hud.refresh()  # the routes and the glow follow walking pieces
		if _couriers.step(delta): _hud.refresh()  # the couriers' roads and counters follow them
		var st: GameState = _ctx.game.state() if live else null
		daylight.step(delta, _ctx.game.clock_speed(), st.absolute_day() - 1.0 + _ctx.game.day_share() if st != null else -1.0, _sun)
		daylight.show(_sun, _sky)
	if live:
		_weather.step()
		_dust.step()  # behind the pieces, the dust they raise
		_supply.step(delta)  # the flowing lines, to the pieces as drawn
	_picker.step()
	if not _hovered:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if _input.key_pan(delta):
		_picker.repick()  # the ground moved under a still pointer

## The selection changed: the pieces' glow and the HUD follow it.
func _relight() -> void:
	if _loaded:
		_selection.light(_units)
		_hud.refresh()

## Near the ground the regiments are figures, far out symbols (Map3DUnits.symbol_mode).
func _sync_unit_mode(force: bool = false) -> void:
	if _ctx == null: return
	var enter := Map3DGeometry.distance_for_bar(_repo, _meta, _repo.bal("map3d_unit_symbol_enter_scale"), _ctx.cam.view_size.y)
	var leave := Map3DGeometry.distance_for_bar(_repo, _meta, _repo.bal("map3d_unit_symbol_leave_scale"), _ctx.cam.view_size.y)
	var next := Map3DUnits.symbol_mode(_mode.symbols, _ctx.cam.distance, enter, leave)
	var changed := next != _mode.symbols
	_mode.symbols = next
	if _units.shown != (_mode.military and not next): _units.set_shown(_mode.military and not next)
	_hud.apply_military_mode(next, _mode.military and _loaded, changed or force)

## Toggle the military presentation together.
func set_military(on: bool) -> void:
	_mode.military = on
	if not on and selected_army() != "":
		_selection.clear()
	if _loaded:
		_sync_unit_mode(true)

## Where the WAR ROOM's pieces stand: each regiment as drawn, pack px.
func unit_pack_positions() -> Dictionary:
	if _loaded: _units.step(0.0)
	return Map3DGeometry.world_to_pack_all(_meta, _units.drawn_positions() if _loaded else {})

## DEV MODE (the pause menu's switch): every realm's regiments.
func set_dev_mode(on: bool) -> void:
	_dev = on
	if _loaded:
		_ctx.game.dev = on
		_units.refresh()
		_hud.refresh()

## The tactics the player weighs in the stand-off, unit -> tactic: its men stand in it; `pointed`, {unit, tactic},
## lays its places on the ground instead.
func weigh_tactics(weighed: Dictionary, pointed := {}) -> void: if _loaded: _units.weigh(weighed, pointed)
func select_armies(codes: Array) -> void: if _loaded: _selection.select_armies(codes)  # an army's card
func select_object(picked: MapTarget) -> void: if _loaded: _selection.select(picked)  # the Manor Master
func pick_at(pos: Vector2) -> MapTarget: return _picker.pick_at(pos) if _loaded else null
## A click's pick shown to the far symbols first: true when it opened a stack of them (Map3DHudArmies).
func opens_stack(picked: MapTarget) -> bool: return _loaded and _hud.armies().opens_stack(picked)
## The king's order menu's "observe": the camera follows him.
func observe_king() -> void: if _king != null: _king.observe()

func screen_pos_of_px(pack_px: Vector2) -> Variant: return _input.route.screen_of(pack_px) if _loaded else null  # the march confirm keeps off the route
func selected_army() -> String: return "" if _selection.armies().is_empty() else _selection.armies()[0]
func selected_armies() -> Array: return _selection.armies() if _loaded else []
func clear_selection() -> void: _selection.clear()

func look_at_pack(pack_px: Vector2, at_distance: float = -1.0, aside_px := Vector2.ZERO) -> void:
	if _loaded:
		_rig.place(_ctx.to_world(pack_px), at_distance if at_distance > 0.0 else _ctx.cam.distance, _ctx.cam.yaw)
		_rig.pan_by(aside_px)  # shown that far from the view's middle, clear of a window over it

## The camera turned to battle `id` so that every unit in it the crown sees stands within
## `map3d_battle_frame_share` of the view, both lines and the ground between; the yaw is the player's.
func look_at_battle(id: int) -> void:
	var field: Dictionary = _hud.battles().field(id) if _loaded else {}
	if field.is_empty():
		return
	_units.step(0.0)
	var drawn := _units.drawn_positions()
	var at: Array[Vector2] = [_ctx.to_world(field["at_pack"])]
	for code: String in field["units"]:
		if drawn.has(code):
			at.append(drawn[code])
	var round_them := Map3DGeometry.circle_round(at)
	_rig.place(Vector2(round_them.x, round_them.y), Map3DGeometry.distance_to_frame(round_them.z + Map3DBattleGroups.lane_m(_ctx),
		_repo.bal("map3d_fov_deg"), _ctx.cam.view_size, _repo.bal("map3d_battle_frame_share")), _ctx.cam.yaw)

func look_at_home(at_distance: float) -> void: if _loaded: _rig.place(_ctx.home(), at_distance, _ctx.cam.yaw)

## The camera of a picture (the title's living map, the opening's shots): looking at world XZ `target_xz`
## from `distance_m`, turned `yaw_deg`; with `tilt_deg` it is held at that tilt instead of the distance's.
func place_camera(target_xz: Vector2, distance_m: float, yaw_deg: float, tilt_deg := NAN) -> void:
	if _loaded: _rig.place(target_xz, distance_m, yaw_deg, tilt_deg)

## The weather a picture is drawn under, whatever the state's is: every province under `kind`
## (a kind of weather.csv), a look only; "" gives the real weather back.
func hold_weather(kind: String) -> void:
	_weather.set_override(kind)

## Layers the bench can switch off to price them.
func layer_names() -> PackedStringArray:
	var out := PackedStringArray()
	if _loaded:
		out.append_array(["Markers", "Units", "Houses", "Farms", "Walls", "Fires", "Trees", "Sward", "Lines", "Clouds", "Precip", "Dust"])
		out.append_array(["Rivers"] if _rivers.mesh != null else [])
		out.append_array(["Sea"] if _sea.has_water() else [])
	out.append_array(["Shadows", "Hud"] if _loaded else [])
	return out

func set_layer_visible(layer: String, on: bool) -> void:
	match layer:
		"Shadows":
			_sun.shadow_enabled = on
		"Sea":
			_sea.visible = on
		"Hud":
			_hud.visible = on
		_:
			(_world.get_node(layer) as Node3D).visible = on


## Copied presentation data from the UI bridge, safe before a world loads.
func apply_snapshot(snapshot: Dictionary) -> void:
	_snapshot = snapshot
	if _ctx != null:
		_king.apply_snapshot(snapshot)
		_units.apply_snapshot(snapshot)

## The informed projection's map fields (`map_units`, `battle_signals`, `duel_shows`, `envoy_shows`, `fields`), copied, for the battle pieces and marks.
func apply_battle_snapshot(snapshot: Dictionary) -> void:
	_battle_snapshot = snapshot.duplicate(true)
	if _units != null:
		_units.apply_battle_snapshot(_battle_snapshot)
	if _hud != null:
		_hud.battles().set_fields(_battle_snapshot.get("fields", []))
