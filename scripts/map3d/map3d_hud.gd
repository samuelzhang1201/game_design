class_name Map3DHud
extends Control
## The 3D map's furniture: the scale bar bottom-right —
## ScaleBar, in the pack's own measure
## (the world is BUILT at 50 m per pack px, but it reads as the
## pack's distance_scale says — Map3DGeometry.map_units_per_metre)
## — and the compass top-left: CompassLayer's oak wheel turning while
## time runs, under a north needle that turns with the
## view. Mouse-transparent; Map3DInput takes a click on compass_rect() as
## the turn-north. Redrawn on every camera move (Map3DCameraView.camera_moved).
##
## A pale halo (`halo_color`) under the scale bar's strokes/label and the needle's
## shadow/N, so both read over bright ground (snow, sea); a soft dark vignette behind the wheel so map
## symbols at a busy zoom (24 km) don't tangle with its spokes; a drop
## shadow and a small rotating "N" so the needle reads as sitting over the
## wheel rather than pasted flat on it. The HUD's look is edited on its
## nodes in the inspector.

## One child per job, in PAINT ORDER — a CanvasItem
## child draws over its earlier siblings: the kingdom names, then
## HEIGHTS' landmarks and legend, MANORS' bars and badges, a battle's strength bars, MILITARY's counters,
## the battles' marks, the couriers, the wheel's backdrop, the scale bar, the MARCH aim's ruler, the wheel
## (CompassLayer) and last its needle. Every piece reads the context the view
## binds — never the session — and draws nothing until bound.
const PIECES := ["Labels", "Landmarks", "HeatLegend", "ManorBars", "Badges", "Strength", "Armies", "Battles",
	"Couriers", "Backdrop", "ScaleBar", "Ruler"]

## The pale halo under the scale bar, the needle's shadow, the landmarks and
## the legend, so they read on snow and sea alike (#F3EEDF); its alpha is the
## scale bar's and the needle's (0 turns their halo off).
@export var halo_color := Color(0.9529412, 0.93333334, 0.8745098, 0.7)

var ctx: Map3DContext
var src: Map3DHudSources
## The camera the HUD redraws with (src.cam).
var cam: Map3DCameraView
## Redraws per second at most (graphics_quality hud_hz; 0 = on every move).
var hz := 0.0
## Test seam: how many times the HUD has redrawn.
var redraws := 0
var _dirty := false
## Seconds since the last throttled redraw (INF: none yet, or unthrottled).
var _since := INF
var _compass: CompassLayer
var _needle: Map3DHudNeedle


func _ready() -> void:
	name = "Hud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for piece_name: String in PIECES:
		if get_node_or_null(piece_name) == null:
			var p := _make_piece(piece_name)
			if p == null:
				continue
			p.name = piece_name
			add_child(p)
	_compass = get_node_or_null("Compass") as CompassLayer
	if _compass == null:
		_compass = CompassLayer.new()
		_compass.name = "Compass"
		add_child(_compass)
	_compass.box = compass_rect
	_compass.setup()
	_needle = get_node_or_null("Needle") as Map3DHudNeedle
	if _needle == null:
		_needle = Map3DHudNeedle.new()
		_needle.name = "Needle"
		add_child(_needle)
	_needle.hud = self
	# The paint order holds however the children came (authored or made
	# here): an authored Compass or Needle never ends up under a piece.
	var order: Array = PIECES + ["Compass", "Needle"]
	for i in order.size():
		var n := get_node_or_null(String(order[i]))
		if n != null:
			move_child(n, i)


static func _make_piece(piece_name: String) -> Map3DHudPiece:
	match piece_name:
		"Labels":
			return Map3DHudLabels.new()
		"Landmarks":
			return Map3DHudLandmarks.new()
		"HeatLegend":
			return Map3DHudHeatLegend.new()
		"ManorBars":
			return Map3DHudManorBars.new()
		"Badges":
			return Map3DHudBadges.new()
		"Strength":
			return Map3DHudStrength.new()
		"Armies":
			return Map3DHudArmies.new()
		"Battles":
			return Map3DHudBattles.new()
		"Couriers":
			return Map3DHudCouriers.new()
		"Backdrop":
			return Map3DHudBackdrop.new()
		"ScaleBar":
			return Map3DHudScaleBar.new()
		"Ruler":
			return Map3DHudRuler.new()
	push_error("Map3DHud: no piece named " + piece_name)
	return null


## Hand every piece the context and the parts it reads; the HUD redraws on
## every camera move from here on.
func bind(p_ctx: Map3DContext, p_src: Map3DHudSources) -> void:
	ctx = p_ctx
	src = p_src
	cam = p_src.cam
	if _compass != null:  # it turns with this map's clock: none in a preview
		_compass.data = ctx.repo
		_compass.speed_fn = src.game.clock_speed
	for c: Node in get_children():
		if c is Map3DHudPiece:
			(c as Map3DHudPiece).bind(ctx, src)
	if _needle != null:
		_needle.hud = self
	reword()
	if not cam.camera_moved.is_connected(refresh):
		cam.camera_moved.connect(refresh)
	refresh()


## A language change words this again: Godot tells every node in the tree.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and ctx != null:
		reword()
		refresh()


## The legend and its tab in the current language; the pieces word themselves as they draw.
func reword() -> void:
	var tab := get_node_or_null("LegendTab") as Button
	if tab != null: tab.text = Words.say(ctx.repo, src.game.state(), "ui.map.legend")
	if __legend() != null: __legend().queue_redraw()


## Redraw every piece, the wheel and the needle (queue_redraw itself cannot
## be overridden — the engine refuses to call a script's override of a
## native CanvasItem method). On every camera move and state change, asked for
## here and done once in _process, after the view has moved its pieces: a drag
## that also steps a battle draws the HUD once a frame, not twice. At most `hz`
## times a second.
func refresh() -> void:
	_dirty = true
	set_process(true)


## Runs while redraws are asked for or their interval is open, and stops on the first frame
## that wants none: what moves every frame is redrawn every frame.
func _process(delta: float) -> void:
	_since += delta
	if hz > 0.0 and _since < 1.0 / hz:
		return
	if _dirty:
		_redraw()
	else:
		set_process(false)


func _redraw() -> void:
	_dirty = false
	redraws += 1
	if hz > 0.0:
		# the interval is counted in _process, which runs until it closes
		_since = 0.0
		set_process(true)
	for c: Node in get_children():
		if c is CanvasItem:
			(c as CanvasItem).queue_redraw()


## A tier's redraw rate (graphics_quality hud_hz), and a redraw at it.
func apply_quality(row: Dictionary) -> void:
	hz = Map3DQuality.num(row, "hud_hz", 0.0)
	refresh()


## The piece named `piece_name` (PIECES), or null.
func piece(piece_name: String) -> Map3DHudPiece:
	return get_node_or_null(piece_name) as Map3DHudPiece

func labels() -> Map3DHudLabels: return get_node_or_null("Labels") as Map3DHudLabels
func landmarks() -> Map3DHudLandmarks: return get_node_or_null("Landmarks") as Map3DHudLandmarks
func heat_legend() -> Map3DHudHeatLegend: return get_node_or_null("HeatLegend") as Map3DHudHeatLegend
func manor_bars() -> Map3DHudManorBars: return get_node_or_null("ManorBars") as Map3DHudManorBars
func badges() -> Map3DHudBadges: return get_node_or_null("Badges") as Map3DHudBadges
func strength() -> Map3DHudStrength: return get_node_or_null("Strength") as Map3DHudStrength
func armies() -> Map3DHudArmies: return get_node_or_null("Armies") as Map3DHudArmies
func battles() -> Map3DHudBattles: return get_node_or_null("Battles") as Map3DHudBattles


func __legend() -> Map3DMilitaryLegend:
	return get_node_or_null("LegendScroll/MilitaryLegend") as Map3DMilitaryLegend


func apply_military_mode(symbols: bool, military: bool, immediate: bool) -> void:
	var legend := __legend()
	if legend != null:
		var shown := symbols and military and legend.symbols != null
		if immediate or legend.visible != shown: legend.apply_mode(symbols, military)
	if not symbols or not military: armies().clear_symbols()
	if immediate: _redraw()  # mode transitions bypass the tier's HUD throttle


## Whether the wheel's art is in (the needle draws a ring without it).
func has_compass_art() -> bool:
	return _compass != null and _compass.has_art()


## {distance, text, width_px} for the largest 1-2-5 distance whose bar fits
## in `max_px` at `units_per_px` (the pack's distance_unit per screen px); {}
## when nothing
## sensible fits.
static func scale_bar_for(units_per_px: float, max_px: float, unit: String) -> Dictionary:
	if units_per_px <= 0.0 or max_px <= 0.0:
		return {}
	var d := MapGeometry.nice_step(max_px * units_per_px)
	if d <= 0.0:
		return {}
	return {"distance": d, "text": ("%s %s" % [ScaleBar.trim_zeros(d), unit]).strip_edges(),
		"width_px": d / units_per_px}


## The needle's turn, clockwise from screen-up, at a view yaw (Map3DGeometry
## .pose: yaw +90 puts north on the right).
static func needle_angle(yaw_deg: float) -> float:
	return deg_to_rad(yaw_deg)


## Top-left, map_compass_size_px a side and map_compass_margin_px off the edges.
func compass_rect() -> Rect2:
	if ctx == null:
		return Rect2()
	var d := ctx.repo.bal(MapPalette.table_key(ctx.repo, ctx.repo.balance, "map_compass_size_px"))
	var m := ctx.repo.bal("map_compass_margin_px")
	return Rect2(Vector2(m, m), Vector2(d, d)) if d > 0.0 else Rect2()


## The halo the scale bar and the needle draw under (alpha 0 turns it off).
func halo() -> Color:
	return halo_color
