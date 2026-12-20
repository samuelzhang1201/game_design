@tool
class_name Map3DLayerUnits
extends Node3D
## Admitted regiments: one animated GLB per configured fit group (at most ten).
## Each figure has its own AnimationPlayer; the view hides them in symbol mode.
## Fixed miniature world size, facing, seating and hit boxes belong to Map3DUnits.
## Uses Map3DContext; only the view may read the session (a test scans).

@export var preview := false: set = set_preview  ## the regiments from the pack alone

const GARRISON := "GARRISON"
const STANDBY := "STANDBY"
const MARCH := "MARCH"

## Figure spacing, × a figure's footprint.
@export var formation_gap := 1.6
@export var figure_footprint_gap := 1.6  ## legacy serialized setting: no effect
## Degrees a second a piece turns (instant turning read as a glitch).
@export var turn_deg_per_s := 220.0
## How far behind a held line its camp is pitched, in the model's own metres
## past the line's half depth (spec 2026-10-11-war-room-front-line-design §3).
@export var camp_back_m := 6.0
## Camp facilities relative to the regiment figure scale.
@export var camp_size_ratio := 0.45
## The scouting fan of a marching crown unit (Map3DUnitScout): the polar grid's
## rings and spokes, its metres over the ground, and how far the piece moves
## (metres) or turns (degrees) before the fan is draped afresh.
@export var scout_rings := 6
@export var scout_spokes := 24
@export var scout_lift_m := 4.0
@export var scout_redrape_m := 150.0
@export var scout_redrape_deg := 3.0
@export var national_standard: PackedScene
@export var realm_flags: ArtTable
@export var battle_refusal_flag: PackedScene
@export var battle_herald: PackedScene
@export var battle_signal_height_ratio := 1.0
@export var battle_signal_gap := 1.5
const BattleGroupsView := preload("res://scripts/map3d/map3d_battle_groups.gd")
var _battle := Map3DBattleSignals.new()
var _scouts := Map3DUnitScout.new()  ## the fans of the marching crown units
var _camps := Map3DUnitCamps.new()  ## the camps pitched behind held lines
var _sound := Map3DUnitSound.new()  ## the marching pieces' loops
## How solid a GHOST's figures stand (spec 2026-10-10-player-sight-and-ghosts),
## 1 opaque — see-through as a courier's fading piece (Map3DCourierRide.apply).
@export_range(0.0, 1.0) var ghost_alpha := 0.35

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier the camps' road clearance is sampled at (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
## How the map shows itself (Map3DView's): symbols far out.
var mode := Map3DDisplayMode.new()
## Whether the pieces show; Map3DView sets it from set_military.
var shown := false
## The parts, each owning its state: the pieces and the drawn set, where each
## stands and turns, what it plays; the front ranks' duels.
var _build := Map3DUnitBuild.new()
var _walk := Map3DUnitWalk.new()
var _act := Map3DUnitAction.new()
var _duels := Map3DDuelDriver.new()  ## the front ranks' duels (spec 2026-11-16 infantry duels)
## code -> the piece's box on screen, design px. What a click hits.
var _rects: Dictionary = {}
var _unboxed: Dictionary = {}  ## the battle pieces whose boxes are owed (screen_rects)
var _placed_size := Vector2.ZERO  ## the view's size the pieces were placed for
var _selected: Array = []  ## the selected codes: their pieces glow (Map3DUnitGlow)
var _moves := 0


func _init() -> void:
	_build.parent = self
	_build.walk = _walk
	_build.duels = _duels
	_build.piece_ready.connect(_sync_action)
	_build.dropped.connect(_forget)


func apply_snapshot(snapshot: Dictionary) -> void:
	_camps.apply_snapshot(snapshot)
	refresh()

func apply_battle_snapshot(snapshot: Dictionary) -> void:
	_battle.apply_snapshot(snapshot)
	for code: String in _build.live:
		_sync_action(code)
	_sync_battle_signals()


## The ground its marching feet sound on.
func hear(ground: Map3DDustGround) -> void: _sound.ground = ground


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	if not cam.camera_moved.is_connected(_on_camera_moved):
		cam.camera_moved.connect(_on_camera_moved)


## Shown or hidden (built on the first showing, then only hidden).
func set_shown(on: bool) -> void:
	shown = on
	visible = on
	if on: refresh()
	else:  # hidden: nothing to click, nothing heard
		_rects.clear()
		_unboxed.clear()
		_sound.silence()
		_scouts.clear()
		for piece: Dictionary in _build.pieces.values(): Map3DUnits.show_piece(piece, false)


func set_preview(on: bool) -> void:
	preview = on
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if on:
		preview_build(Map3DPreview.context_for(self))
	else:
		_build.pieces.clear()
		Map3DPreview.clear_generated(self)
	Map3DPreview.sync_viewport(self)


func preview_build(p_ctx: Map3DContext) -> void:
	bind(p_ctx, p_ctx.cam, p_ctx.game)
	Map3DPreview.prepare(self, p_ctx)
	if p_ctx.meta.is_empty():
		return
	shown = true
	visible = true
	refresh()


## The camera moved: no piece does, only where it lies on screen. The drawn set is `step`'s to re-cut.
func _on_camera_moved() -> void:
	if not _placeable():
		return
	if _build.roster_was.is_empty() or _placed_size != cam.view_size:  # a piece's size is the view's
		refresh()
		return
	for code: String in _build.live: _box(code, _build.pieces[code])


## Whether pieces can be placed: shown, bound, and in the tree (a view handed between screens is not: the title's).
func _placeable() -> bool: return ctx != null and shown and cam.camera != null and is_inside_tree()


## Every piece placed (never turned by the camera); the drawn SET re-cut only when the state it reads moved.
func refresh() -> void:
	if not _placeable():
		return
	# the layer's look (its exports, edited on the node) for the pieces it builds
	_build.formation_gap = formation_gap
	_build.ghost_alpha = ghost_alpha
	_build.realm_flags = realm_flags
	_build.national_standard = national_standard
	_build.recut(ctx, game)
	_placed_size = cam.view_size
	_rects.clear()
	_unboxed.clear()
	for code: String in _build.live: _place(code, _build.pieces[code])


## A freed piece: its held halt, its fan, its box and where it stood are forgotten.
func _forget(code: String, piece: Dictionary) -> void:
	_act.settle.cancel(code, piece)
	_scouts.drop(code)
	_rects.erase(code)
	_unboxed.erase(code)
	_walk.forget(code)


## Stand one piece: a battle's figures where its groups stand, a marching
## piece seated where it is drawn (Map3DUnitWalk.seat); then its box and glow.
func _place(code: String, piece: Dictionary) -> void:
	if piece.get("layout", "") == "physical_groups":
		piece.merge({"gap": formation_gap, "centre": Map3DUnitWalk.target_xz(ctx, game, Units.row(ctx.repo, code, game.state()))}, true)  # the block's spacing (stand_xz)
		BattleGroupsView.place(ctx, cam, piece, _walk.position_of(code), figure_footprint_gap, _selected.has(code))
		_walk.face_front(code, piece)
		_box(code, piece)
		return
	_walk.seat(ctx, cam, game, code, piece)
	_box(code, piece)
	Map3DUnitGlow.place(ctx.repo, ctx.height_at, piece, _selected.has(code), float(piece["camp_scale"]))


## Where a placed piece lies on screen: hidden behind the camera, its clips frozen off the view's
## edge (its scouting fan and its sound are not). A battle's figures are boxed when asked for.
func _box(code: String, piece: Dictionary) -> void:
	_rects.erase(code)
	if piece.get("layout", "") == "physical_groups":
		_unboxed[code] = true
		return
	var ground: Vector3 = piece["ground"]
	if cam.camera.is_position_behind(ground):
		show_piece(piece, false)
		return
	var k := float(piece["camp_scale"])
	var box := Map3DUnits.screen_box(cam.camera, ground, float(piece["height_m"]) * k,
		float(piece["half_w_m"]) * k, cam.viewport_px_scale())
	show_piece(piece, true, Rect2(Vector2.ZERO, cam.view_size).grow(ctx.repo.bal("map_army_pick_px")).intersects(box))
	_rects[code] = box


## Per FRAME: draw every piece where the day's share has it on its march
## (Map3DUnitWalk), turned the way it last advanced; true when one moved (the HUD redraws).
func step(delta: float) -> bool:
	if ctx == null or not shown:
		return false
	if Map3DUnitBuild.roster_key(ctx, game) != _build.roster_was:
		refresh()  # a day turned or a unit came or went: the drawn set follows with the camera still
	var repo := ctx.repo
	var moved := false
	var pieces := _build.pieces
	for code: String in pieces:
		if not _walk.has_position(code) or code.begins_with(Sighting.GHOST_CODE):
			continue  # a ghost stands where it was last known
		if pieces[code].get("layout", "") == "physical_groups":
			if BattleGroupsView.tick(pieces[code], delta):  # its figures walk to their battle points
				_place(code, pieces[code])
				moved = moved or bool(pieces[code].get("easing", false))
			_sync_action(code)
			continue
		if _walk.step_piece(ctx, game, code, pieces[code], delta, _place):
			moved = true
		_sync_action(code)
		_walk.turn_piece(ctx, game, code, pieces[code], delta, turn_deg_per_s, _place)
	# Stage progress changes even when every soldier and the camera stand still.
	for code: String in pieces:
		var piece: Dictionary = pieces[code]
		var node: Node3D = piece["node"]
		_camps.sync(self, ctx, game, qual.road_step(), code, piece, _walk.position_of(code),
			_walk.yaw_of(code), float(piece.get("camp_scale", node.basis.get_scale().x)) * camp_size_ratio, camp_back_m)
	_camps.prune(pieces); _sound.sync(repo, cam.camera, pieces, delta)  # the march's sound
	_act.settle.step(self, delta)  # held halts drop into their guard on the footfall
	_sync_scouts()
	_build.step_leaving(ctx, delta)
	_sync_battle_signals(); _duels.step(ctx, cam, game, pieces, delta, _place)  # the duels, after the actions are synced
	if moved:
		_moves += 1
	return moved


func moves() -> int: return _moves  ## bumped each frame a piece moves
func show_piece(piece: Dictionary, on: bool, animate := true) -> void: Map3DUnits.show_piece(piece, on, animate)

## Where each piece is DRAWN, {code: world XZ} — where its road ahead starts.
func shown_positions() -> Dictionary: return _walk.shown_positions()
## Where each regiment is drawn, world XZ: its symbol far out, else its piece.
func drawn_positions() -> Dictionary: return symbol_positions() if mode.symbols else shown_positions()


## Strategic routes use the live admitted anchor while models are hidden.
func symbol_positions() -> Dictionary:
	if ctx == null:
		return {}
	var positions: Dictionary = {}
	for reg: Dictionary in game.regiments():
		positions[String(reg["regiment_code"])] = ctx.to_world(ArmyRoute.position_of(ctx.repo, game.state(), reg))
	return positions


## The selected units: each one's piece glows on the ground under it.
func set_selected(codes: Array) -> void:
	_selected = codes.duplicate()
	refresh()


func has_piece(code: String) -> bool: return _build.pieces.has(code)  ## a fleet has none: its counter
func built_piece(code: String) -> Dictionary: return _build.pieces.get(code, {})  ## its piece ({} none)

## The pieces' boxes on screen, {code: Rect2} in design px — what a click on
## the SOLDIER hits (Map3DPicker), before the province under him.
## A battle's are cut here, once however often its figures were placed since.
func screen_rects() -> Dictionary:
	for code: String in _unboxed:
		var box := BattleGroupsView.boxes(ctx, cam, _build.pieces[code])
		if box.has_area(): _rects[code] = box
	_unboxed.clear()
	return _rects


## How many pieces are standing (tests, bench).
func drawn_count() -> int:
	return _build.pieces.values().filter(func(p: Dictionary) -> bool: return (p["node"] as Node3D).visible).size()


## Put a regiment's figures into an action by name (Map3DUnitAction.play).
func play(code: String, action: String) -> void:
	if _build.pieces.has(code):
		Map3DUnitAction.play(ctx.repo, code, _build.pieces[code], action)


## The piece's clip from its situations (Map3DUnitAction.sync).
func _sync_action(code: String) -> void:
	var piece: Dictionary = _build.pieces[code]
	_act.sync(ctx, game, code, piece, piece.get("layout", "") != "physical_groups" and _walk.walking(ctx, game, code),
		_battle.action_of(code))


## The fans (Map3DUnitScout.wanted), where the pieces are drawn, turned as they are drawn.
func _sync_scouts() -> void:
	_scouts.sync(self, ctx.height_at, ctx.repo, ctx.meta, Map3DUnitScout.wanted(ctx.repo, game.state(), _build.pieces, _walk.shown_positions(), _walk.yaws()),
		scout_rings, scout_spokes, scout_lift_m, scout_redrape_m, scout_redrape_deg)


## The codes whose scouting fan stands (tests).
func scout_codes() -> Array: return _scouts.codes()


func _sync_battle_signals() -> void:
	if ctx == null:
		return
	_battle.follow(_build.pieces, {"refusal": battle_refusal_flag, "herald": battle_herald},
		battle_signal_height_ratio, battle_signal_gap, ctx.repo, ctx.height_at)


## Actual instantiated group nodes for the developer capture, visible real units only.
func group_geometry() -> Dictionary:
	screen_rects()  # the figures' boxes, if they are owed
	var out: Dictionary = {}
	for code: String in _build.pieces:
		var piece: Dictionary = _build.pieces[code]
		if piece.get("layout", "") == "physical_groups" and (piece["node"] as Node3D).visible \
				and BattleGroupsView.sample(ctx, game, code)["mode"] == "groups":
			out[code] = BattleGroupsView.evidence(piece)
	return out
