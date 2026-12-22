class_name TitleRealm
extends Control
## THE TITLE'S LIVING REALM: behind the title menu, the live 3D map of the player's own seat —
## the reign the player is about to take, as Start would begin it (a preview
## GameState of the same seed, never session.kernel.state) — the camera drifting slowly
## round the home province, the sun turning, the clouds and the wind moving.
## No HUD, no picking: it is a picture. Start sweeps the camera down to the
## game's own opening view (`sweep`) so the reign opens where the title left it;
## Continue the Chronicle sweeps the same way, to the loaded reign's home.
## Every number is screens/ui/balance.csv ui_title_*; with no built world it is not made
## (TitleRealm.available) and the menu keeps its painted page.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal swept
## The map is built and showing (its load ran a step a frame).
signal opened

var view: Map3DView
var preview: GameState
## The pack the map is of: a save of another swaps the pack under the title.
var _map_id := ""
var _yaw := 0.0
var _day := 0.0
var _distance := 0.0
var _sweep_t := -1.0
var _sweep_from := Vector3.ZERO  # distance, yaw, day share at the sweep's start
var _view_filter := Control.MOUSE_FILTER_STOP
var _centre := Vector2.ZERO   # where the camera looks; the sweep carries it home
var _sweep_home := Vector2.ZERO  # the sweep's start and end centres
var _sweep_to := Vector2.ZERO
var _open := false

func _enter_tree() -> void:
	session = Session.of(self)


## Whether the title can show the realm: the war table on, the 3D map on and
## the pack's world built.
static func available(data: DataRepository) -> bool:
	return UiPalette.war_table() and data.bal("map3d_default") > 0.0 \
		and Map3DView.has_scene(data.map_id) \
		and float(data.balance.get("ui_title_living", 1.0)) > 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if preview == null:
		preview = session.kernel.campaign_maker.call(session.kernel.data, int(session.kernel.data.bal("ui_title_seed")))
	_map_id = session.kernel.data.map_id
	view = Map3DView.create(session.kernel.data).feed(func() -> GameState: return preview,   # whose reign the map draws
		func() -> int: return session.clock.speed, func() -> float: return session.clock.day_progress)
	_view_filter = view.mouse_filter
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(view)

## Whether the map is built and showing (a sweep needs it).
func is_open() -> bool:
	return _open

## The map's load a step a frame (Map3DView.load_step: the
## title never stalls for the whole of it), then shown as a picture.
func _open_step() -> void:
	if view.load_step():
		return
	view.activate()
	_open = true
	var ctx := view.context()
	if ctx == null:
		return  # the world would not open: the notice says why, the page shows
	# a picture, not a map: no HUD, the clouds and wind running, the day ours
	view.get_node("Hud").visible = false
	ctx.game.clock_fn = func() -> int: return 1
	ctx.game.day_fn = func() -> float: return _day
	_day = session.kernel.data.bal("ui_title_day_share")
	_distance = session.kernel.data.bal("ui_title_distance_m")
	_yaw = session.kernel.data.bal("ui_title_yaw_deg")
	_centre = ctx.home()
	_place()
	opened.emit()

func _process(delta: float) -> void:
	if view != null and not _open:
		_open_step()
		return
	var ctx := view.context() if view != null else null
	if ctx == null:
		return
	if _sweep_t >= 0.0:
		_step_sweep(delta)
		return
	_yaw += session.kernel.data.bal("ui_title_drift_deg_per_s") * delta
	_day = fposmod(_day + session.kernel.data.bal("ui_title_day_per_s") * delta, 1.0)
	_place()

func _place() -> void:
	view.context()
	(view.get_node("Viewport/World/CameraRig") as Map3DCameraRig).place(_centre, _distance, _yaw)

## Start: down from the title's height to the game's opening view (its scale
## bar's distance, north up), over ui_title_sweep_s; `swept` when it lands.
## `to` is the reign the game opens on — a loaded save (Continue the
## Chronicle), whose home the camera is carried to; null is the preview's own.
func sweep(to: GameState = null) -> void:
	var ctx := view.context() if view != null and _open else null
	if ctx == null:
		swept.emit.call_deferred()
		return
	_sweep_from = Vector3(_distance, wrapf(_yaw, -180.0, 180.0), _day)
	_sweep_home = _centre
	_sweep_to = ctx.home(to)
	_sweep_t = 0.0

func _step_sweep(delta: float) -> void:
	_sweep_t = minf(_sweep_t + delta / maxf(session.kernel.data.bal("ui_title_sweep_s"), 0.01), 1.0)
	var k := _sweep_t * _sweep_t * (3.0 - 2.0 * _sweep_t)  # smoothstep
	var rig := view.get_node("Viewport/World/CameraRig") as Map3DCameraRig
	_distance = lerpf(_sweep_from.x, rig.start_distance(), k)
	_yaw = lerpf(_sweep_from.y, 0.0, k)
	_centre = _sweep_home.lerp(_sweep_to, k)
	_place()
	if _sweep_t >= 1.0:
		_sweep_t = -2.0
		swept.emit()

## Give the view to the game (Session.handed_map, taken by the first screen's
## MapScreen.attach), so the map the title showed IS the map laid on the table,
## not a second one built from nothing (~2.5 s of the screen swap): out of the
## title, made a map again — the live reign's
## state and clock, its HUD, its picking. A map still being made is finished here:
## the first screen needs one now, and a second world beside it would cost its
## load again and ~1 GB. Nothing when the world would not open; one of another
## pack than the reign's goes at once, so its world is not held beside the new one.
func hand_over() -> void:
	if view != null and _map_id != session.kernel.data.map_id:
		view.free()
		view = null
	while view != null and not _open:
		_open_step()
	var ctx := view.context() if view != null else null
	if ctx == null:
		return
	set_process(false)
	remove_child(view)
	MapScreen.feed_from(view, session)   # the live reign's state and clock
	view.get_node("Hud").visible = true
	view.mouse_filter = _view_filter
	session.handed_map = view
	view = null

## The view `s`'s title handed over, once (null when it handed none).
static func take_handed(s: Session) -> Map3DView:
	var v := s.handed_map
	s.handed_map = null
	return v

## The place the title shows, for its caption: the home province's capital
## town and the house that holds it.
func caption() -> Dictionary:
	return caption_of(session.kernel.data, preview)

static func caption_of(data: DataRepository, reign: GameState) -> Dictionary:
	var code := MapManors.home_province(data, reign)
	var p: Dictionary = data.provinces.get(code, {})
	var town := String(p.get("label", code))
	var capital := String(p.get("capital_burg", ""))
	if capital != "" and data.burgs.has(capital):
		town = String(data.burgs[capital]["label"])
	return {"place": town, "house": MapManors.crown(reign),
		"season": Calendar.season_name(reign.tick if reign != null else 0)}
