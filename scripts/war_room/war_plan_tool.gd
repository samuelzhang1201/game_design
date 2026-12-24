class_name WarPlanTool
extends RefCounted
## The staff's tools in the player's hand: the SIDE chosen (red theirs, blue
## ours; "" none yet — nothing draws until one is) and the kind of mark in hand
## ("" the hand); a drag drawn freehand in pack px, sampled every
## war_plan_sample_px of pointer travel and smoothed on release to
## war_plan_points_max points (Shift: straight); a ring drawn as a compass; a
## stroke or its handle picked on the screen; the session's undo. Pure: the
## view routes the pointer here and hands what is drawn to the screen, which
## writes it.

## Where a stroke's ink goes: its points in pack px, a ring's centre and its radius.
class Shape extends RefCounted:
	var pts := PackedVector2Array()
	var r := 0.0   # 0 for any but a ring

	func _init(p_pts: PackedVector2Array, p_r := 0.0) -> void:
		pts = p_pts
		r = p_r

	static func of(repo: DataRepository, stroke: WarPlans.Stroke) -> Shape:
		return Shape.new(stroke.points_px(repo), stroke.radius_px(repo))


## A drag let go: the stroke to write.
class Drawn extends RefCounted:
	var kind := ""
	var colour := ""
	var shape: Shape
	var samples := PackedVector2Array()   # the raw drag, pack px (an order's fit)
	var of := ""                          # the host a red arrow is drawn for, "" none
	var codes: Array[String] = []         # our regiments a blue front posts along it

	## The same arrow for the host `id`, from its own `spot` (pack px; null keeps the drag's start).
	func for_host(id: String, spot: Variant) -> Drawn:
		var d := Drawn.new()
		d.kind = kind
		d.colour = colour
		d.samples = samples
		d.of = id
		d.shape = Shape.new(shape.pts.duplicate(), shape.r)
		if spot != null:
			d.shape.pts[0] = spot
		return d


## What a screen point picks: a stroke by its line or rim (`handle` LINE), or a handle of the chosen one.
class Hit extends RefCounted:
	const LINE := -1
	var id := ""
	var handle := LINE

	func _init(p_id: String, p_handle := LINE) -> void:
		id = p_id
		handle = p_handle


## One step of the undo: the plans as they stood, or the drafts of some regiments.
class Step extends RefCounted:
	var plans: WarPlans = null                       # null: a step of drafts
	var drafts: Dictionary[String, WarDraft] = {}    # each regiment's draft to put back, null for none
	var expect: Dictionary[String, WarDraft] = {}    # as the step left them: it is put back only while they stand so
	var stale := false                               # it no longer holds and was dropped: nothing to put back

	static func of_plans(p_plans: WarPlans) -> Step:
		var s := Step.new()
		s.plans = p_plans
		return s

	static func of_drafts(p_drafts: Dictionary[String, WarDraft], p_expect: Dictionary[String, WarDraft]) -> Step:
		var s := Step.new()
		s.drafts = p_drafts
		s.expect = p_expect
		return s

	static func dropped() -> Step:
		var s := Step.new()
		s.stale = true
		return s


## A stroke as it lies on the screen.
class Laid extends RefCounted:
	var id: String
	var stroke: WarPlans.Stroke
	var ctrl: PackedVector2Array   # its control points, a ring's centre
	var r: float                   # a ring's radius, 0 for any other

	func _init(p_id: String, p_stroke: WarPlans.Stroke, p_ctrl: PackedVector2Array, p_r: float) -> void:
		id = p_id
		stroke = p_stroke
		ctrl = p_ctrl
		r = p_r

	func is_ring(repo: DataRepository) -> bool:
		return String((repo.war_plan_kinds.get(stroke.kind, {}) as Dictionary).get("gesture", "")) == "ring"

	## Its handles: its control points; a ring its centre and a point on its rim.
	func handles(repo: DataRepository) -> PackedVector2Array:
		return PackedVector2Array([ctrl[0], ctrl[0] + Vector2(r, 0.0)]) if is_ring(repo) else ctrl

	func distance_to(repo: DataRepository, at: Vector2) -> float:
		return WarPlanGeometry.ring_hit(ctrl[0], r, at) if is_ring(repo) \
			else WarPlanGeometry.hit(WarPlanGeometry.curve(ctrl, 4.0), at)


const HAND := "hand"
const SIDES := ["red", "blue"]

var side := ""
var kind := ""
var drawing := false
var _last := {"red": "front", "blue": "front"}   # each side's kind last in hand
var _samples := PackedVector2Array()   # pack px
var _screen := PackedVector2Array()    # the same samples on the screen
var _repo: DataRepository
var _undo: Array[Step] = []
var _redo: Array[Step] = []
var _owner := 0


func _init(repo: DataRepository) -> void:
	_repo = repo


## A side and a kind are in hand: a left press draws.
func in_hand() -> bool:
	return side != "" and kind != ""


## The colour what is drawn now takes (its side's).
var stick: String:
	get:
		return side if in_hand() else HAND


func _gesture(k: String) -> String:
	return String((_repo.war_plan_kinds.get(k, {}) as Dictionary).get("gesture", "path"))


## Takes kind `k` on side `sd`; false when either is unknown.
func pick(sd: String, k: String) -> bool:
	if not sd in SIDES or not _repo.war_plan_kinds.has(k):
		return false
	side = sd
	kind = k
	_last[sd] = k
	drawing = false
	return true


## Takes kind `k` on the side chosen; false with no side yet.
func pick_kind(k: String) -> bool:
	return pick(side, k) if side != "" else false


## A row's crayon: that side lit with NOTHING in hand — the side's select
## stick (a click selects, a drag on open table boxes that side's pieces).
## The hand (no slot of its own): nothing in hand and no
## side lit (a drag pans) — also what the lit crayon, clicked again, drops to.
func pick_stick(s: String, lit := false) -> void:
	if s == HAND or (lit and s == side and kind == ""):
		put_down()
		side = ""
		return
	if not s in SIDES:
		return
	put_down()
	side = s


## Tab: the other side, the same kind in hand (`fallback` when the same
## cannot be used there); with nothing in hand, that side's last kind.
func switch_side(fallback := "") -> void:
	var to := "blue" if side != "blue" else "red"
	pick(to, fallback if fallback != "" else (kind if kind != "" else last_kind(to)))


## The kind last in hand on a side.
func last_kind(sd: String) -> String:
	return String(_last.get(sd, "front"))


## Esc or the hand: nothing in hand (the side stays lit).
func put_down() -> void:
	kind = ""
	drawing = false
	_samples.clear()
	_screen.clear()


## A drag ended without a stroke (a click): the kind stays in hand.
func cancel() -> void:
	drawing = false
	_samples.clear()
	_screen.clear()


func press(pack_px: Vector2, screen_px: Vector2) -> void:
	if not in_hand() or pack_px.x < 0.0:
		return
	drawing = true
	_samples = PackedVector2Array([pack_px])
	_screen = PackedVector2Array([screen_px])


func move(pack_px: Vector2, screen_px: Vector2) -> void:
	if not drawing or pack_px.x < 0.0:
		return
	if _gesture(kind) == "ring":
		_samples.resize(1)
		_screen.resize(1)
		_samples.append(pack_px)
		_screen.append(screen_px)
		return
	if screen_px.distance_to(_screen[_screen.size() - 1]) >= _repo.bal("war_plan_sample_px"):
		_samples.append(pack_px)
		_screen.append(screen_px)


## The drag's points so far, pack px (a ring: its centre and the pointer).
func preview() -> PackedVector2Array:
	return _samples


## The drag let go: what to draw, or null
## for a drag shorter than war_plan_min_len_px on the screen. `px_per_pack`:
## screen px a pack px now (the smoothing's tolerance is the screen's).
func release(pack_px: Vector2, screen_px: Vector2, shift: bool, px_per_pack: float) -> Drawn:
	if not drawing:
		return null
	drawing = false
	if pack_px.x >= 0.0:
		_samples.append(pack_px)
		_screen.append(screen_px)
	var travel := 0.0
	for i in range(1, _screen.size()):
		travel = maxf(travel, _screen[0].distance_to(_screen[i]))
	var samples := _samples
	_samples = PackedVector2Array()
	_screen = PackedVector2Array()
	if travel < _repo.bal("war_plan_min_len_px") or samples.size() < 2:
		return null
	var out := Drawn.new()
	out.kind = kind
	out.colour = side
	out.samples = samples
	if _gesture(kind) == "ring":
		out.shape = Shape.new(PackedVector2Array([samples[0]]), samples[0].distance_to(samples[samples.size() - 1]))
	elif shift:
		out.shape = Shape.new(PackedVector2Array([samples[0], samples[samples.size() - 1]]))
	else:
		var tol := _repo.bal("war_plan_simplify_px") / maxf(px_per_pack, 0.0001)
		out.shape = Shape.new(WarPlanGeometry.simplify(samples, tol, int(_repo.bal("war_plan_points_max"))))
	return out


## What a screen point picks among `strokes`: the chosen stroke's handle first (a ring's: 0 its centre, 1 its rim
## east of it), then the nearest line or rim within `radius`; null for none.
static func hit(repo: DataRepository, strokes: Array[Laid], at: Vector2, chosen: String, radius: float) -> Hit:
	for laid in strokes:
		if laid.id != chosen:
			continue
		var handles := laid.handles(repo)
		for i in handles.size():
			if handles[i].distance_to(at) <= radius:
				return Hit.new(chosen, i)
	var best: Hit = null
	var best_d := radius
	for laid in strokes:
		var d := laid.distance_to(repo, at)
		if d <= best_d:
			best_d = d
			best = Hit.new(laid.id)
	return best


## Before an edit: the plans as they were (the caller's own clone).
func remember(before: WarPlans) -> void:
	_push(Step.of_plans(before))


## A drawn march or halt pencilled: each regiment's draft as it was (null =
## none) and as it was left (`after`), so the step is put back only while the
## drafts are still as it left them.
func remember_drafts(before: Dictionary[String, WarDraft], after: Dictionary[String, WarDraft]) -> void:
	_push(Step.of_drafts(before, after))


func _push(entry: Step) -> void:
	_undo.append(entry)
	while _undo.size() > int(_repo.bal("war_plan_undo_max")):
		_undo.pop_front()
	_redo.clear()


## The stacks belong to one game: a different state (a new campaign, a load)
## empties them.
func own(state_id: int) -> void:
	if state_id != _owner:
		_owner = state_id
		_undo.clear()
		_redo.clear()


## The step to put back; null when there is
## nothing to undo. `now_of(step)` gives the present counterpart, kept for redo.
## `holds(step)`, when given, says whether the step still applies: one that
## does not is dropped and a `stale` one returned (the next is not tried).
func undo(now_of: Callable, holds := Callable()) -> Step:
	return _step(_undo, _redo, now_of, holds)


func redo(now_of: Callable, holds := Callable()) -> Step:
	return _step(_redo, _undo, now_of, holds)


func _step(from: Array[Step], to: Array[Step], now_of: Callable, holds: Callable) -> Step:
	if from.is_empty():
		return null
	var e: Step = from.pop_back()
	if holds.is_valid() and not bool(holds.call(e)):
		return Step.dropped()
	to.append(now_of.call(e))
	return e
