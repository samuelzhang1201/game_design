class_name TitleRealm
extends Control
## THE TITLE'S LIVING REALM: behind the title menu, the live 3D map of the player's own seat —
## the reign the player is about to take, which Start then begins
## (Kernel.preview_campaign) — the camera drifting slowly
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
var _distance := 0.0
var _sweep_t := -1.0
var _sweep_from := Vector2.ZERO  # distance, yaw at the sweep's start
var _view_filter := Control.MOUSE_FILTER_STOP
var _centre := Vector2.ZERO   # where the camera looks; the sweep carries it home
var _sweep_home := Vector2.ZERO  # the sweep's start and end centres
var _sweep_to := Vector2.ZERO
var _open := false
var _lent := false   # lent to a picture (lend): the realm leaves the map alone meanwhile

func _enter_tree() -> void:
	session = Session.of(self)


## Whether the title can show the realm: the 3D map on and
## the pack's world built.
static func available(data: DataRepository) -> bool:
	return data.bal("map3d_default") > 0.0 \
		and Map3DView.has_scene(data.map_id) \
		and float(data.balance.get("ui_title_living", 1.0)) > 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if preview == null:
		preview = session.kernel.preview_campaign(int(session.kernel.data.bal("ui_title_seed")))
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
	__feed_picture()
	view.daylight.picture = true
	Map3DDaylight.set_hour(session.kernel.data.bal("ui_title_hour"))
	_distance = session.kernel.data.bal("ui_title_distance_m")
	_yaw = session.kernel.data.bal("ui_title_yaw_deg")
	_centre = ctx.home()
	_place()
	opened.emit()

## The reign the title shows on a clock that runs, so the clouds and the wind move, at the
## start of a day that never passes.
func __feed_picture() -> void:
	view.feed(func() -> GameState: return preview, func() -> int: return 1, func() -> float: return 0.0)

func _process(delta: float) -> void:
	if view != null and not _open:
		_open_step()
		return
	var ctx := view.context() if view != null else null
	if ctx == null or _lent:
		return
	if _sweep_t >= 0.0:
		_step_sweep(delta)
		return
	_yaw += session.kernel.data.bal("ui_title_drift_deg_per_s") * delta
	_place()

func _place() -> void:
	view.context()
	(view.get_node("Viewport/World/CameraRig") as Map3DCameraRig).place(_centre, _distance, _yaw)

## The map lent to a picture that plays before the reign is laid (the opening's shots on the
## map): the borrower feeds it and places its camera, and the realm leaves it alone until
## `take_back`. Null when no map is open.
func lend() -> Map3DView:
	if view == null or not _open or view.context() == null:
		return null
	_lent = true
	return view

## The lent map the title's again: its own reign, its camera where it stood.
func take_back() -> void:
	if not _lent:
		return
	_lent = false
	__feed_picture()
	_place()

## Start: down from the title's height to the game's opening view (its scale
## bar's distance, north up), over ui_title_sweep_s; `swept` when it lands.
## `to` is the reign the game opens on — a loaded save (Continue the
## Chronicle), whose home the camera is carried to; null is the preview's own.
func sweep(to: GameState = null) -> void:
	var ctx := view.context() if view != null and _open else null
	if ctx == null:
		swept.emit.call_deferred()
		return
	_sweep_from = Vector2(_distance, wrapf(_yaw, -180.0, 180.0))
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
	view.daylight.picture = false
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
