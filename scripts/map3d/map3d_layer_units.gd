@tool
class_name Map3DLayerUnits
extends Node3D
## Admitted regiments: one animated GLB per configured fit group (at most ten);
## in a battle, the unit's block (Map3DBattleGroups).
## Each figure has its own AnimationPlayer; the view hides them in symbol mode.
## Fixed miniature world size, facing, seating and hit boxes belong to Map3DUnits.
## Uses Map3DContext; never reads the session (a test scans).

@export var preview := false: set = set_preview  ## the regiments from the pack alone

const GARRISON := "GARRISON"
const STANDBY := "STANDBY"
const MARCH := "MARCH"
## The tables of sounds and effects the figures' first step reads.
const ART: Array[String] = [GameArt.UNIT_SOUNDS, GameArt.UNIT_SETTLE_SOUNDS, GameArt.UNIT_IMPACT_SOUNDS,
	GameArt.VOLLEY_SOUNDS, GameArt.PARLEY_SOUNDS, GameArt.IMPACT_BURSTS]

## Figure spacing, × a figure's footprint.
@export var formation_gap := 1.6
@export var figure_footprint_gap := 1.6  ## legacy serialized setting: no effect
## Degrees a second a piece turns (instant turning read as a glitch).
@export var turn_deg_per_s := 220.0
## How far behind a held line its camp is pitched, in the model's own metres
## past the line's half depth.
@export var camp_back_m := 6.0
## Camp facilities relative to the regiment figure scale.
@export var camp_size_ratio := 0.45
## The scouting fan of a marching crown unit (Map3DUnitScout): the polar grid's
## rings and spokes, and its metres over the ground.
@export var scout_rings := 6
@export var scout_spokes := 24
@export var scout_lift_m := 4.0
@export var national_standard: PackedScene
@export var realm_flags: ArtTable
@export var battle_refusal_flag: PackedScene
@export var battle_herald: PackedScene
@export var battle_signal_height_ratio := 1.0
@export var battle_signal_gap := 1.5
const BattleGroupsView := preload("res://scripts/map3d/map3d_battle_groups.gd")
var _battle := Map3DBattleSignals.new()
var _scouts := Map3DUnitScout.new()  ## the fans of the marching crown units
var fires := Map3DUnitFires.new()  ## the torches and campfires by night; the Fires layer casts their light
var _camps := Map3DUnitCamps.new()  ## the camps pitched behind held lines
var _sound := Map3DUnitSound.new()  ## the marching pieces' loops
## How solid a GHOST's figures stand,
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
## Hidden, with the camera so near that a zoom in would soon show the pieces: they follow the state all the same.
var soon := false
## The pieces' following of a moved state, first the cut of who is drawn, then a piece a step: the
## [state, revision] they follow, and whether the cut is still to be made for it.
var __recut := FrameWork.new(FrameWork.For.DAY, __recut_step)
var __follow := FrameWork.new(FrameWork.For.DAY, __follow_step)
var __followed: Array = []
var __cut_due := false
## The parts, each owning its state: the pieces and the drawn set, where each
## stands and turns, what it plays; the front ranks' duels.
var _build := Map3DUnitBuild.new()
var _walk := Map3DUnitWalk.new()
var _act := Map3DUnitAction.new()
var _duels := Map3DDuelDriver.new()  ## the front ranks' duels
## code -> the piece's box on screen, design px. What a click hits.
var _poses := Map3DPoses.new()  ## how often each figure is posed
var _rects: Dictionary = {}
var _unboxed: Dictionary = {}  ## the battle pieces whose boxes are owed (screen_rects)
var _placed_size := Vector2.ZERO  ## the view's size the pieces were placed for
## The pieces that stand with nothing left to do, {code: true}: `step` passes them by until the
## kernel's state moves (`_rest_of`) and their turn for it comes, they are placed anew or they come
## into view.
var _resting: Dictionary = {}
var _rest_of: Array = []  ## the [state, revision] _resting holds for
var _selected: Array = []  ## the selected codes: their pieces glow (Map3DUnitGlow)
var _moves := 0
var __stands := 0  ## stands()
var __fought := false  ## whether a piece stood in a battle at the last step
var __fans_of: Array = []  ## what the scouting fans were last cut from
var _marks: Map3DTacticMarks  ## a tactic's places, laid while the player points at it
var duel_show := Map3DDuelShow.new()  ## the champions' duel before a battle; Map3DInput hands it a click
var envoy_show := Map3DEnvoyShow.new()  ## the envoys who meet between the lines before it
var rite_show := Map3DRiteShow.new()  ## what the king does for his men before it; Map3DKing plays his own part


func _init() -> void:
	_build.parent = self
	_build.walk = _walk
	_build.duels = _duels
	_build.piece_ready.connect(_sync_action)
	_build.dropped.connect(_forget)


func apply_snapshot(snapshot: Map3DSnapshot) -> void:
	_camps.apply_snapshot(snapshot)
	__followed = []  # the next step has every piece placed again

## Map3DView.weigh_tactics.
func weigh(weighed: Dictionary, pointed: Dictionary) -> void:
	if game == null:
		return
	if game.weighed != weighed:
		game.weighed = weighed.duplicate()
		if game.state() != null:   # none between two reigns
			refresh()
	if _marks == null:
		_marks = Map3DTacticMarks.new()
		add_child(_marks)  # no owner: never saved into the authored scene
	_marks.lay(ctx, cam, _build.pieces.get(String(pointed.get("unit", ""))), String(pointed.get("tactic", "")))


## A piece in no battle, before or now, does what it did: `step` gives it what is next once it has its day.
func apply_battle_snapshot(snapshot: BattleMapView) -> void:
	var did := {}
	for code: String in _build.live:
		did[code] = _battle.action_of(code)
	_battle.apply_snapshot(snapshot)
	for code: String in _build.live:
		if _build.pieces[code].in_battle() or did[code] != _battle.action_of(code):
			_resting.erase(code)
			_sync_action(code)
	_sync_battle_signals()
	duel_show.apply(snapshot.duel_shows, _build.pieces)
	envoy_show.apply(snapshot.envoy_shows, _build.pieces)
	rite_show.apply(snapshot.rite_shows, _build.pieces)


## The ground its marching feet sound on.
func hear(ground: Map3DDustGround) -> void: _sound.ground = ground


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	_build.cam = p_cam
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	_scouts.ground_of(ctx.terrain, float(ctx.meta.get("sea_y", 0.0)), scout_lift_m)
	duel_show.bind(ctx, cam, _duels)
	if duel_show.get_parent() == null:
		add_child(duel_show)  # no owner: never saved into the authored scene
	envoy_show.bind(ctx, cam, realm_flags)
	if envoy_show.get_parent() == null:
		add_child(envoy_show)
	rite_show.bind(ctx, cam, realm_flags, turn_deg_per_s)
	if rite_show.get_parent() == null:
		add_child(rite_show)
	if not cam.camera_moved.is_connected(_on_camera_moved):
		cam.camera_moved.connect(_on_camera_moved)
	for table: String in ART:
		GameArt.table(table)  # read with the map, not in the frame that first shows the figures


## Shown or hidden (built on the first showing, then only hidden).
func set_shown(on: bool) -> void:
	shown = on
	visible = on
	stir()
	if on: refresh()
	else:  # hidden: nothing to click, nothing heard
		_rects.clear()
		_unboxed.clear()
		_sound.silence()
		_scouts.clear()
		for piece: Map3DPiece in _build.pieces.values(): Map3DUnits.show_piece(piece, false)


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


## Has the pieces follow the state when it moved. Until they have, they walk on in the day they know.
func __follow_state() -> void:
	var now := [game.state(), game.revision()]
	__cut_due = Map3DUnitBuild.roster_key(ctx, game) != _build.roster_was
	if now[0] == null:
		refresh()  # between two reigns nobody is drawn
		return
	if now == __followed and not __cut_due:
		return
	__followed = now
	__recut.what_for = FrameWork.For.DAY if shown else FrameWork.For.AHEAD
	__follow.what_for = __recut.what_for
	__owe_days()
	if __cut_due:
		FrameShare.soon(ctx.share, __recut)


## The pieces outside a battle want the state's day, one after the other.
func __owe_days() -> void:
	_walk.owe(_build.live.filter(func(code: String) -> bool: return not _build.pieces[code].in_battle()), cam.target)
	if not __cut_due:
		FrameShare.soon(ctx.share, __follow)


## Whether the pieces can be stood; when they cannot, the next step begins anew.
func __can_follow() -> bool:
	if game.state() == null or cam.camera == null or not is_inside_tree():
		__followed = []
		return false
	return true


## Who is drawn is cut, the battles' blocks with it; the others follow (__follow_step).
func __recut_step() -> bool:
	if not __can_follow():
		return true
	__cut()
	__owe_days()
	if shown:
		for code: String in _build.live:
			if _build.pieces[code].in_battle():
				_place(code, _build.pieces[code])
		BattleGroupsView.set_off_together(ctx.repo, game.state(), _build.pieces)
	return true


## The next piece gets its day and its place. A hidden one gets them too, so that the frame which
## shows it has only to put it on the screen.
func __follow_step() -> bool:
	if not __can_follow():
		return true
	var next := _walk.next_owed()
	var piece: Map3DPiece = _build.pieces.get(next)
	if piece != null and not piece.in_battle():
		if shown:
			_walk.day_of(ctx, cam, game, next, piece)
			_place(next, piece)
		else:
			_walk.ready_ahead(ctx, cam, game, next, piece)
	if next == "":
		_duels.volleys.make_node(_build.pieces)
	return next == ""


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
	__cut()
	_placed_size = cam.view_size
	_rects.clear()
	_unboxed.clear()
	for code: String in _build.live: _place(code, _build.pieces[code])
	BattleGroupsView.set_off_together(ctx.repo, game.state(), _build.pieces)


## The pieces to draw cut anew when the state they read moved; true when it did.
func __cut() -> bool:
	# the layer's look (its exports, edited on the node) for the pieces it builds
	_build.formation_gap = formation_gap
	_build.ghost_alpha = ghost_alpha
	_build.realm_flags = realm_flags
	_build.national_standard = national_standard
	__cut_due = false
	return _build.recut(ctx, game)


## A freed piece: its held halt, its fan, its box and where it stood are forgotten.
func _forget(code: String, piece: Map3DPiece) -> void:
	_act.settle.cancel(code, piece)
	_scouts.drop(code)
	_rects.erase(code)
	_unboxed.erase(code)
	_resting.erase(code)
	_walk.forget(code)
	stir()


## Stand one piece: a battle's figures where its groups stand, a marching
## piece seated where it is drawn (Map3DUnitWalk.seat); then its box and glow.
func _place(code: String, piece: Map3DPiece) -> void:
	_resting.erase(code)
	stir()
	if piece.in_battle():
		var back := MapCoords.facing_vector(piece.battle.lay_deg) * BattleGroupsView.set_back(ctx, cam, piece, _ahead_of(code))
		BattleGroupsView.stand_on(piece, Map3DUnitWalk.target_xz(ctx, game, Units.row(ctx.repo, code, game.state())) - back)
		BattleGroupsView.place(ctx, cam, piece, _walk.position_of(code), _selected.has(code))
		_walk.face_front(code, piece)
		_box(code, piece)
		return
	_walk.seat(ctx, cam, game, code, piece)
	_box(code, piece)
	Map3DUnitGlow.place(ctx.repo, ctx.height_at, piece, _selected.has(code), piece.seat.camp_scale)


## The piece of the friend whose cell lies before `code`'s in its file; null with none.
func _ahead_of(code: String) -> Map3DPiece:
	var battle := Battle.of(game.state(), code)
	var cell := BattleLines.cell_of(battle, code)
	if cell.is_empty() or int(cell["line"]) == BattleCells.FRONT:
		return null
	return _build.pieces.get(BattleLines.holder(battle, Battle.side_of(battle, code), int(cell["line"]) - 1, int(cell["file"])))


## Where a placed piece lies on screen: hidden behind the camera, its clips frozen off the view's
## edge (its scouting fan and its sound are not). A battle's figures are boxed when asked for.
func _box(code: String, piece: Map3DPiece) -> void:
	_rects.erase(code)
	if piece.in_battle():
		_unboxed[code] = true
		return
	var ground := piece.seat.ground
	if cam.camera.is_position_behind(ground) or _inside(piece):
		if piece.build.node.visible:
			stir()
		show_piece(piece, false)
		return
	if not piece.build.node.visible:
		_resting.erase(code)  # a hidden piece did not turn
		stir()
	var k := piece.seat.camp_scale
	var box := Map3DUnits.screen_box(cam.camera, ground, piece.build.height_m * k,
		piece.build.half_w_m * k, cam.viewport_px_scale())
	show_piece(piece, true, Rect2(Vector2.ZERO, cam.view_size).grow(ctx.repo.bal("map_army_pick_px")).intersects(box))
	_rects[code] = box


## Whether the camera is so near `piece`, or its commander, that it would look out of his body.
## The piece it looks at is always drawn.
func _inside(piece: Map3DPiece) -> bool:
	var high := piece.build.height_m * piece.seat.camp_scale
	if Vector2(piece.seat.ground.x, piece.seat.ground.z).distance_to(cam.target) < high * 0.5:
		return false
	var eye := cam.camera.global_position - Vector3.UP * high * 0.5
	var rider := Map3DCommanderRider.of_piece(piece)
	var near := eye.distance_to(piece.seat.ground)
	if rider != null:
		near = minf(near, eye.distance_to(rider.global_position))
	return near < high * ctx.repo.bal("map3d_piece_near")


## Per FRAME: draw every piece where the day's share has it on its march
## (Map3DUnitWalk), turned the way it last advanced; true when one moved (the HUD redraws).
func step(delta: float) -> bool:
	if ctx == null:
		return false
	_build.warm()
	var found := _walk.find_ground(ctx, cam, game, _build.pieces, qual.road_step())
	if found != "" and _placeable(): _place(found, _build.pieces[found])
	if not shown:
		if soon and not game.settling():
			__follow_state()
		return false
	if not game.settling():
		__follow_state()  # a day turned or a unit came or went: the drawn set follows with the camera still
	var settling := game.settling() or __cut_due  # the pieces end their day's march; what they do next waits
	var repo := ctx.repo
	var moved := false
	var pieces := _build.pieces
	var now := [game.state(), game.revision()]
	if now != _rest_of or now[1] < 0:  # with no kernel behind the state nothing says when it moves
		_rest_of = now
		for code: String in _resting.keys():
			if not _walk.owes(code):   # one that waits for its day stands on until `_place` gives it
				_resting.erase(code)
	# with nobody in a battle, and nobody afoot, the parts below that have nothing to follow are not asked
	var war := game.state() != null and not game.state().battles.is_empty()
	if war or __fought:
		Map3DBattleRides.step(ctx, cam, game, pieces)  # who of the horse rides out today, before their blocks are placed
	__fought = false
	var afoot := false
	for code: String in pieces:
		if _resting.has(code):
			continue
		if not _walk.has_position(code) or code.begins_with(Sighting.GHOST_CODE):
			continue  # a ghost stands where it was last known
		var piece: Map3DPiece = pieces[code]
		afoot = true
		if piece.in_battle():
			__fought = true
			if BattleGroupsView.tick(piece, delta):  # its figures walk to their battle points
				_place(code, piece)
				moved = moved or piece.battle.easing
			if piece.battle.ride != null:
				BattleGroupsView.ride_on(ctx, cam, piece, game.clock_speed())
				_box(code, piece)
				moved = true
			if not settling: _sync_action(code)
			continue
		var played := piece.clip.action
		if _walk.step_piece(ctx, cam, game, code, pieces[code], delta, _place):
			moved = true
		var owed := _walk.owes(code)  # still in the day before: what he does next waits too
		if not settling and not owed: _sync_action(code)
		_walk.turn_piece(ctx, game, code, pieces[code], delta, turn_deg_per_s, _place)
		if not settling and not owed and piece.clip.action == played and _walk.at_rest(code, piece): _resting[code] = true
	# Stage progress changes even when every soldier and the camera stand still.
	for code: String in pieces:
		if _resting.has(code) and not _camps.camps.has(code):
			continue
		var piece: Map3DPiece = pieces[code]
		var k := piece.seat.camp_scale if piece.seat.camp_scale > 0.0 else piece.build.node.basis.get_scale().x
		_camps.sync(self, ctx, game, qual.road_step(), code, piece, _walk.position_of(code),
			_walk.yaw_of(code), k * camp_size_ratio * (1.0 if piece.in_battle() else 1.0 / repo.bal("map3d_piece_size")), camp_back_m)
	_camps.prune(pieces)
	fires.step(self, pieces, _walk, delta)
	if afoot:
		stir()
	if afoot or _sound.heard():
		_sound.sync(repo, cam.camera, pieces, delta)  # the march's sound
	_act.settle.step(self, delta)  # held halts drop into their guard on the footfall
	_sync_scouts()
	_build.step_leaving(ctx, delta)
	_sync_battle_signals()
	if war or __fought or not _duels.idle():
		_duels.step(ctx, cam, game, pieces, delta)  # the duels, after the actions are synced
	_poses.step(repo, cam, pieces, delta)
	if moved:
		_moves += 1
	return moved


func moves() -> int: return _moves  ## bumped each frame a piece moves
## Goes up whenever a piece or its commander may stand elsewhere, or come into sight or go out of it.
## What is worked out from where the men stand holds as long as this and the camera do
## (Map3DLayerTrees' clearing, the scouting fans).
func stands() -> int: return __stands
func stir() -> void: __stands += 1  ## said by what moves: this layer, a commander on his way
func show_piece(piece: Map3DPiece, on: bool, animate := true) -> void: Map3DUnits.show_piece(piece, on, animate)

## Where each piece is DRAWN, {code: world XZ} — where its road ahead starts.
func shown_positions() -> Dictionary: return _walk.shown_positions()
## Where each regiment is drawn, world XZ: its symbol far out, else its piece.
func drawn_positions() -> Dictionary: return symbol_positions() if mode.symbols else shown_positions()


## Strategic routes use the live admitted anchor while models are hidden.
func symbol_positions() -> Dictionary:
	if ctx == null:
		return {}
	var positions: Dictionary = {}
	for reg: Unit in game.regiments():
		positions[reg.regiment_code] = ctx.to_world(Units.position_of(ctx.repo, game.state(), reg))
	return positions


## The selected units: each one's piece glows on the ground under it.
func set_selected(codes: Array) -> void:
	_selected = codes.duplicate()
	refresh()


## The ground `code`'s pitched tents cover, world XZ.
func tents_of(code: String) -> Array[Rect2]: return _camps.covered(code)
func rests(code: String) -> bool: return _resting.has(code)  ## it stands as it stood at the last step
func has_piece(code: String) -> bool: return _build.pieces.has(code)  ## a fleet has none: its counter
func built_piece(code: String) -> Map3DPiece: return _build.pieces.get(code)  ## its piece (null none)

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
	return _build.pieces.values().filter(func(p: Map3DPiece) -> bool: return p.build.node.visible).size()


## Put a regiment's figures into an action by name (Map3DUnitAction.play).
func play(code: String, action: String) -> void:
	_resting.erase(code)
	if _build.pieces.has(code):
		Map3DUnitAction.play(ctx.repo, code, _build.pieces[code], action)


## The piece's clip from its situations (Map3DUnitAction.sync).
func _sync_action(code: String) -> void:
	var piece: Map3DPiece = _build.pieces[code]
	var afoot := _walk.walking(ctx, game, code) or (game.clock_speed() > 0 and not piece.lag.men.is_empty())
	_act.sync(ctx, game, code, piece, not piece.in_battle() and afoot,
		_battle.action_of(code))


## The fans (Map3DUnitScout.wanted), where the pieces are drawn, turned as they are drawn: cut anew
## when somebody stands elsewhere or the realm has changed.
func _sync_scouts() -> void:
	var now := [__stands, game.state(), game.revision(), scout_rings, scout_spokes]
	if now == __fans_of and game.revision() >= 0:
		return
	__fans_of = now
	_scouts.sync(self, ctx.repo, ctx.meta, Map3DUnitScout.wanted(ctx.repo, game.state(), _build.pieces,
		_walk.shown_positions(), _walk.yaws()), scout_rings, scout_spokes)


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
		var piece: Map3DPiece = _build.pieces[code]
		if piece.in_battle() and piece.build.node.visible \
				and BattleGroupsView.sample(ctx, game, code) != null:
			out[code] = BattleGroupsView.evidence(piece)
	return out
