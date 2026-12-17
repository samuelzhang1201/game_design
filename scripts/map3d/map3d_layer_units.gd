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
## Seconds a clip blends into the next.
@export var blend_s := 0.3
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
var _settle := Map3DUnitSettle.new()  ## a halt into GARRISON held to the next footfall
## How solid a GHOST's figures stand (spec 2026-10-10-player-sight-and-ghosts),
## 1 opaque — see-through as a courier's fading piece (Map3DCourierRide.apply).
@export_range(0.0, 1.0) var ghost_alpha := 0.35

var ctx: Map3DContext
## Whether the pieces show; Map3DView sets it from set_military.
var shown := false
## code -> {node, anims, height_m, half_w_m, extent, figures, ...} — model metres.
var _pieces: Dictionary = {}
## code -> the piece's box on screen, design px. What a click hits.
var _rects: Dictionary = {}
var _unboxed: Dictionary = {}  ## the battle pieces whose boxes are owed (screen_rects)
var _placed_size := Vector2.ZERO  ## the view's size the pieces were placed for
var _selected: Array = []  ## the selected codes: their pieces glow (Map3DUnitGlow)
## code -> {heading, trail}: the way it last ADVANCED (Map3DUnits.track).
var _track: Dictionary = {}
var _want_yaw: Dictionary = {}  ## code -> the yaw it turns toward
var _yaw: Dictionary = {}  ## code -> the yaw it is at
var _shown_xz: Dictionary = {}  ## code -> where it is DRAWN, world XZ (step)
var _days: Dictionary = {}  ## code -> {key, from, to, s0}: its day's march (Map3DUnits.along_day)
var _moves := 0
var _roster_was: Array = []  ## the state the drawn set was last cut for (_roster_key)
var _live: Array = []  ## the codes drawn, in roster order
var _same_state := false  ## the drawn set was last cut from the state it was cut from before
var _leaving: Array = []  ## men of units drawn no more, walking off a battlefield (Map3DRally.leave)
var _duels := Map3DDuelDriver.new()  ## the front ranks' duels (spec 2026-11-16 infantry duels)

func apply_snapshot(snapshot: Dictionary) -> void:
	_camps.apply_snapshot(snapshot)
	refresh()

func apply_battle_snapshot(snapshot: Dictionary) -> void:
	_battle.apply_snapshot(snapshot)
	for code: String in _live:
		_sync_action(code)
	_sync_battle_signals()


## The ground its marching feet sound on.
func hear(ground: Map3DDustGround) -> void: _sound.ground = ground


func bind(p_ctx: Map3DContext) -> void:
	ctx = p_ctx
	if not ctx.camera_moved.is_connected(_on_camera_moved):
		ctx.camera_moved.connect(_on_camera_moved)


## Shown or hidden (built on the first showing, then only hidden).
func set_shown(on: bool) -> void:
	shown = on
	visible = on
	if on: refresh()
	else:  # hidden: nothing to click, nothing heard
		_rects.clear(); _unboxed.clear(); _sound.silence(); _scouts.clear()
		for piece: Dictionary in _pieces.values(): Map3DUnits.show_piece(piece, false)


func set_preview(on: bool) -> void:
	preview = on
	if not Engine.is_editor_hint() or not is_inside_tree(): return
	if on:
		preview_build(Map3DPreview.context_for(self))
	else:
		_pieces.clear()
		Map3DPreview.clear_generated(self)
	Map3DPreview.sync_viewport(self)


func preview_build(p_ctx: Map3DContext) -> void:
	bind(p_ctx)
	Map3DPreview.prepare(self, p_ctx)
	if p_ctx.meta.is_empty(): return
	shown = true
	visible = true
	refresh()


## The camera moved: no piece does, only where it lies on screen. The drawn set is `step`'s to re-cut.
func _on_camera_moved() -> void:
	if not _placeable(): return
	if _roster_was.is_empty() or _placed_size != ctx.view_size:  # a piece's size is the view's
		refresh()
		return
	for code: String in _live: _box(code, _pieces[code])


## Whether pieces can be placed: shown, bound, and in the tree (a view handed between screens is not: the title's).
func _placeable() -> bool: return ctx != null and shown and ctx.camera != null and is_inside_tree()


## Every piece placed (never turned by the camera); the drawn SET re-cut only when the state it reads moved.
func refresh() -> void:
	if not _placeable(): return
	var key := _roster_key()
	if key != _roster_was:
		_same_state = not _roster_was.is_empty() and _roster_was[0] == key[0]  # a loaded state walks nobody in
		_roster_was = key
		_roster()
	_placed_size = ctx.view_size
	_rects.clear(); _unboxed.clear()
	for code: String in _live: _place(code, _pieces[code])


## What the drawn set reads: the state, its day, its regiments (orders, stances, fronts), foes, sightings, DEV MODE.
func _roster_key() -> Array:
	var st := ctx.state()
	# Native hashes detect same-day edits without repeating public admission once per unit per frame.
	return [st, st.absolute_day(), st.regiments.hash(), st.foes.hash(), st.sightings.hash(),
		st.army_roster.hash(), st.military_rosters.hash(), UnitRoster.revision_of(st.military_rosters), st.military_cohorts.hash(), st.battles.hash(),
		st.province_owner.hash(), st.manor_owner.hash(), st.ai_hosts.hash(), ctx.repo.bal("battle_group_size"), ctx.dev] \
		if st != null else [null, ctx.dev]


## The pieces to draw: every regiment the context gives, then the ghosts; the rest freed.
func _roster() -> void:
	var live: Dictionary = {}
	for reg: Dictionary in ctx.regiments():
		var code := String(reg["regiment_code"])
		var piece := _piece_of(code)
		if piece.is_empty():
			continue
		Map3DUnitDress.sync(ctx.repo, piece, reg, realm_flags, national_standard)  # standard, tunics
		live[code] = true
		if not _shown_xz.has(code):
			_shown_xz[code] = _target_xz(reg)
	# the GHOSTS (Map3DContext.ghosts): where the crown last knew a foe, its unit's
	# piece (a host's: its first column's) at full strength, see-through, standing still
	for g: Dictionary in ctx.ghosts():
		var key := Sighting.GHOST_CODE + String(g["key"])
		if not _pieces.has(key) and not _build(key, Units.row(ctx.repo, Sighting.model_unit(
				ctx.state(), g), ctx.state()), Map3DFormation.tier_of(ctx.repo, 1000)).is_empty():
			Map3DCourierRide.apply(_pieces[key], ghost_alpha)
			play(key, STANDBY)
		if _pieces.has(key):
			live[key] = true
			_shown_xz[key] = ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(int(g["x_m"]), int(g["y_m"]))))
	for code: String in _pieces.keys():  # no longer drawn: FREED, not hidden (hidden ones piled up, perf P0 2026-10-11)
		if not live.has(code): _part(code)
	_live = live.keys()


## Where the KERNEL has a regiment today, world XZ.
func _target_xz(reg: Dictionary) -> Vector2:
	return ctx.to_world(ArmyRoute.position_of(ctx.repo, ctx.state(), reg))


## Stand one piece where it is SHOWN, at the camera's scale, facing its way,
## SEATED on its footprint (Map3DUnits.seat; 2026-09-24: 斜面上兵人的一部分会被地图盖住).
func _place(code: String, piece: Dictionary) -> void:
	if piece.get("layout", "") == "physical_groups":
		piece.merge({"gap": formation_gap, "centre": _target_xz(Units.row(ctx.repo, code, ctx.state()))}, true)  # the block's spacing (stand_xz)
		BattleGroupsView.place(ctx, piece, _shown_xz[code], figure_footprint_gap, _selected.has(code))
		_yaw[code] = Map3DUnits.facing_yaw(WarFront.facing_vector(piece["facing_deg"]))
		_box(code, piece)
		return
	var repo := ctx.repo
	var xz: Vector2 = _shown_xz[code]
	var ref_m := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), ctx.view_size.y)
	var k := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.view_size.y, ref_m,
		float(piece["height_m"]), piece["size"])
	piece["camp_scale"] = k
	var heading := Map3DUnitRig.heading_for(repo, ctx.state(), code, _track.get(code, {}))
	_want_yaw[code] = Map3DUnits.facing_yaw(heading, piece.get("stand_deg", 0.0))
	_yaw[code] = _yaw.get(code, _want_yaw[code])
	var yaw := float(_yaw[code])
	if piece.get("seat_key", []) != [xz, yaw, k]:  # a pan moves none of it: seated once per stand
		piece["seat_key"] = [xz, yaw, k]
		Map3DUnitRig.seat(repo, ctx.height_at, piece, xz, yaw, k)
		Map3DRally.lay(repo, piece, ctx.height_at)
	_box(code, piece)
	Map3DUnitGlow.place(repo, ctx.height_at, piece, _selected.has(code), k)


## Where a placed piece lies on screen: hidden behind the camera, its clips frozen off the view's
## edge (its scouting fan and its sound are not). A battle's figures are boxed when asked for.
func _box(code: String, piece: Dictionary) -> void:
	_rects.erase(code)
	if piece.get("layout", "") == "physical_groups":
		_unboxed[code] = true
		return
	var ground: Vector3 = piece["ground"]
	if ctx.camera.is_position_behind(ground):
		show_piece(piece, false)
		return
	var k := float(piece["camp_scale"])
	var box := Map3DUnits.screen_box(ctx.camera, ground, float(piece["height_m"]) * k,
		float(piece["half_w_m"]) * k, ctx.viewport_px_scale())
	show_piece(piece, true, Rect2(Vector2.ZERO, ctx.view_size).grow(ctx.repo.bal("map_army_pick_px")).intersects(box))
	_rects[code] = box


## Per FRAME: draw every piece where the day's share has it on its march
## (_day_of), turned the way it last advanced; true when one moved (the HUD redraws).
func step(delta: float) -> bool:
	if ctx == null or not shown: return false
	if _roster_key() != _roster_was:
		refresh()  # a day turned or a unit came or went: the drawn set follows with the camera still
	var repo := ctx.repo
	var moved := false
	for code: String in _pieces:
		var node: Node3D = _pieces[code]["node"]
		if not _shown_xz.has(code) or code.begins_with(Sighting.GHOST_CODE):
			continue  # a ghost stands where it was last known
		if _pieces[code].get("layout", "") == "physical_groups":
			if BattleGroupsView.tick(_pieces[code], delta):  # its figures walk to their battle points
				_place(code, _pieces[code])
				moved = moved or bool(_pieces[code].get("easing", false))
			_sync_action(code)
			continue
		var now: Vector2 = _shown_xz[code]
		var day := _day_of(code)
		var want := Map3DUnits.along_day(day, ctx.day_share())
		var walks := Map3DUnits.walking(day, ctx.day_share()) and ctx.clock_speed() > 0
		if now != want:
			_shown_xz[code] = want
			_track[code] = Map3DUnitTurn.track(repo, _pieces[code], _track.get(code, {}), now, want, day, ctx.day_share(), walks)
			_place(code, _pieces[code])
			moved = true
		Map3DUnitRig.keep_pace(repo, _pieces[code], day, ctx.day_share(), ctx.clock_speed(), code, delta)
		Map3DUnitRig.lag(repo, _pieces[code], code, (want - now) / maxf(delta, 0.0001), delta if ctx.clock_speed() > 0 else 0.0, ctx.height_at)
		_sync_action(code)
		# a facing set at the day's end turns the piece without a camera move
		var facing := ArmyRoute.facing_of(ctx.state(), code)
		if facing != Vector2.ZERO:
			_want_yaw[code] = Map3DUnits.facing_yaw(facing, _pieces[code].get("stand_deg", 0.0))
		if node.visible and (float(_yaw.get(code, 0.0)) != float(_want_yaw.get(code, 0.0)) or Map3DUnitTurn.turning(_pieces[code])):
			_yaw[code] = Map3DUnitTurn.turn(repo, _pieces[code], float(_yaw.get(code, 0.0)), float(_want_yaw.get(code, 0.0)), delta, deg_to_rad(turn_deg_per_s), walks or _pieces[code].has("rally"))
			_place(code, _pieces[code])  # re-seated: a long piece turned across a slope meets other ground
		Map3DRally.step(repo, _pieces[code], code, delta, ctx.height_at)  # its men walking out of a battle
	# Stage progress changes even when every soldier and the camera stand still.
	for code: String in _pieces:
		var piece: Dictionary = _pieces[code]
		var node: Node3D = piece["node"]
		_camps.sync(self, ctx, code, piece, _shown_xz.get(code, Vector2.ZERO),
			float(_yaw.get(code, 0.0)), float(piece.get("camp_scale", node.basis.get_scale().x)) * camp_size_ratio, camp_back_m)
	_camps.prune(_pieces); _sound.sync(repo, ctx.camera, _pieces, delta)  # the march's sound
	_settle.step(self, delta)  # held halts drop into their guard on the footfall
	_sync_scouts()
	Map3DRally.step_leaving(repo, _leaving, _pieces, delta if _same_state else INF, ctx.height_at)  # a loaded state keeps none
	_sync_battle_signals(); _duels.step(ctx, _pieces, delta, _place)  # the duels, after the actions are synced
	if moved:
		_moves += 1
	return moved


func moves() -> int: return _moves  ## bumped each frame a piece moves
func show_piece(piece: Dictionary, on: bool, animate := true) -> void: Map3DUnits.show_piece(piece, on, animate)

## Where each piece is DRAWN, {code: world XZ} — where its road ahead starts.
func shown_positions() -> Dictionary: return _shown_xz


## Strategic routes use the live admitted anchor while models are hidden.
func symbol_positions() -> Dictionary:
	if ctx == null: return {}
	var positions: Dictionary = {}
	for reg: Dictionary in ctx.regiments():
		positions[String(reg["regiment_code"])] = ctx.to_world(ArmyRoute.position_of(ctx.repo, ctx.state(), reg))
	return positions


## The selected units: each one's piece glows on the ground under it.
func set_selected(codes: Array) -> void:
	_selected = codes.duplicate()
	refresh()


func has_piece(code: String) -> bool: return _pieces.has(code)  ## a fleet has none: its counter
func built_piece(code: String) -> Dictionary: return _pieces.get(code, {})  ## its piece ({} none)

## The pieces' boxes on screen, {code: Rect2} in design px — what a click on
## the SOLDIER hits (Map3DPicker), before the province under him.
## A battle's are cut here, once however often its figures were placed since.
func screen_rects() -> Dictionary:
	for code: String in _unboxed:
		var box := BattleGroupsView.boxes(ctx, _pieces[code])
		if box.has_area(): _rects[code] = box
	_unboxed.clear()
	return _rects


## How many pieces are standing (tests, bench).
func drawn_count() -> int:
	return _pieces.values().filter(func(p: Dictionary) -> bool: return (p["node"] as Node3D).visible).size()


## Put a regiment's figures into an action by name; one without it keeps its own.
## An action its model chains (army_art.csv `chains`) plays its clips by turns.
func play(code: String, action: String) -> void:
	if _pieces.has(code):
		_pieces[code]["action"] = action
		var clips: Array = (_pieces[code].get("chains", {}) as Dictionary).get(action, [])
		var chain := {} if clips.is_empty() else {"clips": clips,
			"lo": ctx.repo.bal("map3d_unit_chain_rest_min_s"), "hi": ctx.repo.bal("map3d_unit_chain_rest_max_s")}
		if _pieces[code].get("layout", "") == "physical_groups":
			for group: Dictionary in _pieces[code]["groups"]:
				Map3DUnitRig.play(group["piece"]["anims"], action, blend_s, code + ":" + str(group["slot"]), chain)
		else:
			Map3DUnitRig.play(_pieces[code]["anims"], action, blend_s, code, chain)


## The piece for a regiment, built on first sight; {} for an arm with no model (a fleet).
func _piece_of(code: String) -> Dictionary:
	var reg := Units.row(ctx.repo, code, ctx.state())
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1": return {}
	var sampled: Dictionary = BattleGroupsView.sample(ctx, code)
	if sampled.is_empty(): sampled = {"mode": "fallback"}
	if sampled["mode"] == "invalid":
		if _pieces.has(code): _drop(code)
		return {}
	if sampled["mode"] == "groups":
		if _pieces.get(code, {}).get("layout", "") != "physical_groups":
			var starts := BattleGroupsView.starts_of(_pieces.get(code, {})) if _same_state else []  # read before the block is dropped
			if _pieces.has(code): _drop(code)
			var built := BattleGroupsView.build(ctx.repo, reg, sampled, starts)
			add_child(built["node"])
			_pieces[code] = built
		elif _pieces[code].get("sample_key", []) != sampled["key"]:
			BattleGroupsView.sync(ctx.repo, reg, _pieces[code], sampled, _duels if _same_state else null)  # a loss falls in the duel
		_shown_xz[code] = _target_xz(reg)
		_sync_action(code)
		return _pieces[code]
	var left: Array = []  # out of its battle: where its men stood, and the unit still where it was drawn
	if _pieces.get(code, {}).get("layout", "") == "physical_groups":
		if ArmySystem.fit_count(ctx.repo, ctx.state(), code) == 0:
			_part(code)
			return {}
		var fought: Vector2 = _shown_xz.get(code, _target_xz(reg))
		left = Map3DRally.starts_of(_pieces[code]) if _same_state else []
		_drop(code)
		if not left.is_empty(): _shown_xz[code] = fought
	var layout := Map3DFormation.layout_of(ctx.repo, ctx.state(), code)
	var tier := Map3DFormation.fit_tier(ctx.repo, ArmySystem.fit_count(ctx.repo, ctx.state(), code), layout)
	if int(tier.figures) == 0:
		if _pieces.has(code): _drop(code)
		return {}
	if int(_pieces.get(code, {}).get("figures", -1)) == (tier["slots"] as Array).size() \
			and String(_pieces.get(code, {}).get("layout", "")) == layout:
		_sync_action(code)
		return _pieces[code]
	if _pieces.has(code):  # its strength crossed a tier or it formed a line: built anew
		(_pieces[code]["node"] as Node3D).queue_free()
		_pieces.erase(code)
	if _build(code, reg, tier, layout).is_empty(): return {}
	Map3DRally.begin(_pieces[code], left)
	_sync_action(code)
	return _pieces[code]


## Frees the piece of a unit drawn no more: out of a battle its men leave the field first (Map3DRally.leave).
func _part(code: String) -> void:
	if _same_state and _pieces[code].get("layout", "") == "physical_groups" and (_pieces[code]["node"] as Node3D).visible:
		var held := Units.record(ctx.state(), code)
		Map3DRally.leave(self, _leaving, _pieces[code], code, held.is_empty() or not bool(held.get("captured", false))
			and ArmySystem.fit_count(ctx.repo, ctx.state(), code) == 0, ctx.repo, _duels)
	_drop(code)

func _drop(code: String) -> void:  ## frees `code`'s piece, forgets all kept about it; rebuilt if it returns
	_settle.cancel(code, _pieces[code])
	if _same_state: Map3DRally.keep_fallen(_pieces[code]["node"], self)
	(_pieces[code]["node"] as Node3D).queue_free()
	_scouts.drop(code)
	for kept: Dictionary in [_pieces, _rects, _unboxed, _shown_xz, _track, _want_yaw, _yaw, _days]: kept.erase(code)

## Builds the piece of `reg` in formation `tier` as `_pieces[key]`; {} when its
## arm has no model.
func _build(key: String, reg: Dictionary, tier: Dictionary, layout := Map3DFormation.BLOCK) -> Dictionary:
	var built := Map3DFormation.of_regiment(ctx.repo, reg, tier, formation_gap, layout)
	if built.is_empty(): return {}
	(built["node"] as Node3D).name = key.replace(":", "_")
	add_child(built["node"])  # no owner: never saved into the authored scene
	_pieces[key] = built
	return built


## A piece's day's march (Map3DUnits.day_march), remade when its row, the day or the couriers turn.
func _day_of(code: String) -> Dictionary:
	var st := ctx.state()
	var key := [st.regiments.get(code, {}), st.absolute_day(), st.next_courier_id, st.couriers.size()] if st != null else []
	if not _days.has(code) or _days[code]["key"] != key:
		var here := _target_xz(Units.row(ctx.repo, code, ctx.state()))
		_days[code] = Map3DUnits.day_march(ctx.repo, st, code, ctx.meta, here, _shown_xz.get(code, here), ctx.day_share())
		_days[code]["key"] = key.duplicate(true)
	return _days[code]


## The action follows the ORDER: MARCH while the clock runs and it walks;
## a held stance's standing clip (DEFEND, front-line §2); GARRISON under that
## order; else STANDBY (the start, on arrival, ready on a stopped clock).
func _sync_action(code: String) -> void:
	var walking: bool = _pieces[code].get("layout", "") != "physical_groups" and _days.has(code) and Map3DUnits.walking(_days[code], ctx.day_share()) and ctx.clock_speed() > 0
	var st := ctx.state()
	var order := ArmyRoute.order_of(ctx.repo, st, code) if st != null else ArmySystem.ORDER_STANDBY
	var row: Dictionary = ctx.repo.battle_stances.get(BattleSystem.stance_of(st, code), {}) if st != null else {}
	var action := _battle.action_for(code, Map3DUnitRig.action_for(walking or bool(_pieces[code].get("easing", false)), order, row))
	var piece: Dictionary = _pieces[code]
	if String(piece.get("action", "")) == action:
		_settle.cancel(code, piece)  # marching on: a held halt is dropped
	elif piece.get("layout", "") == "physical_groups" or not _settle.holds(ctx.repo, code, piece, action):  # a halt into GARRISON waits for the footfall
		play(code, action)  # each figure's clip looked up only on a change


## The fans: one for each crown unit with a piece that is marching with men
## (`Sighting.scout_shape` says which; a foe, a ghost, a fleet has none), at
## where the piece is drawn, turned as it is drawn.
func _sync_scouts() -> void:
	var wanted: Dictionary = {}
	var st := ctx.state()
	if st != null:
		for code: String in _pieces:
			if code.begins_with(Sighting.GHOST_CODE) or not _shown_xz.has(code) \
					or not (_pieces[code]["node"] as Node3D).visible:
				continue
			var shape := Sighting.scout_shape(ctx.repo, st, code)
			if shape.is_empty():
				continue
			wanted[code] = {"at": _shown_xz[code], "yaw": float(_yaw.get(code, 0.0)),
				"r_m": shape["r_m"], "arc_deg": shape["arc_deg"]}
	_scouts.sync(self, ctx.height_at, ctx.repo, ctx.meta, wanted,
		scout_rings, scout_spokes, scout_lift_m, scout_redrape_m, scout_redrape_deg)


## The codes whose scouting fan stands (tests).
func scout_codes() -> Array: return _scouts.codes()


func _sync_battle_signals() -> void:
	if ctx == null: return
	var unchanged := _pieces.duplicate()
	var resized := false
	for code: String in _pieces:
		var piece: Dictionary = _pieces[code]
		if piece.get("layout", "") != "physical_groups":
			continue
		var dimensions := [piece["height_m"], piece["extent"]]
		if piece.get("signal_dimensions", dimensions) != dimensions:
			unchanged.erase(code)
			resized = true
		piece["signal_dimensions"] = dimensions
	if resized:
		_battle.sync(unchanged, {"refusal": battle_refusal_flag, "herald": battle_herald},
			battle_signal_height_ratio, battle_signal_gap, ctx.repo, ctx.height_at)
	_battle.sync(_pieces, {"refusal": battle_refusal_flag, "herald": battle_herald},
		battle_signal_height_ratio, battle_signal_gap, ctx.repo, ctx.height_at)


## Actual instantiated group nodes for the developer capture, visible real units only.
func group_geometry() -> Dictionary:
	screen_rects()  # the figures' boxes, if they are owed
	var out: Dictionary = {}
	for code: String in _pieces:
		var piece: Dictionary = _pieces[code]
		if piece.get("layout", "") == "physical_groups" and (piece["node"] as Node3D).visible \
				and BattleGroupsView.sample(ctx, code)["mode"] == "groups":
			out[code] = BattleGroupsView.evidence(piece)
	return out
