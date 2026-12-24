class_name WarPlanInput
extends RefCounted
## The left button for the room's PLANS and its SELECTION. What is in hand is a
## SIDE (red theirs, blue ours) and a kind: a press-drag-release draws
## (WarPlanTool). The ARROW of a side is drawn only for a SELECTION of that side
## — ours: the selected regiments, and the stroke is their march's route
## (`order_drawn`); theirs: a supposed piece or an intel hint, the arrow drawn
## for it (`of`). The piece slot asks for the Place form; the scraper removes
## what it lands on (its side's, and ink); with the hand a supposed piece is
## carried by a drag (a click chooses and selects it), a stroke's handle reshapes
## it, its line moves it, a front's facing handle turns its teeth; a click on an
## intel hint selects it; Shift-click adds to the selection; with a side's row
## lit and nothing in hand a drag on open table boxes that side's pieces (Shift:
## adds them). Crown pieces are clicked through the view (`WarRoomPointer`),
## which hands them here. The live stroke is WarPlanHud's. It only says what was
## done; the screen writes it. Never reaches the session.

signal drawn(stroke: WarPlanTool.Drawn)
signal order_drawn(codes: Array, samples: PackedVector2Array, tol: float)   # pack px, the smoothing's tolerance
signal piece_moved(id: String, to_px: Vector2, facing_deg: int)
signal stroke_reshaped(id: String, shape: WarPlanTool.Shape)
signal stroke_shifted(id: String, offset: Vector2)
signal stroke_faced(id: String, flip: int)
signal chosen(id: String)                              # a supposed piece or a stroke; "" none
signal scraped(id: String)
signal piece_requested(pack_px: Vector2, screen_px: Vector2)
signal refused(why: Dictionary)                        # a press that cannot draw: the news says why
signal tool_changed
signal selection_changed

const PIECE := "piece"
const SCRAPE := "scrape"


## The hand's press: a drag once it has gone war_rake_min_px, else a click.
class Drag extends RefCounted:
	var from := Vector2.ZERO   # screen px
	var moved := false
	var shift := false


## A box dragged on open table.
class Box extends Drag:
	var to := Vector2.ZERO   # screen px
	var side := ""           # whose pieces it takes, "" ours first, else theirs
	var choose := ""         # the stroke pressed, which a click chooses; "" none

	func rect() -> Rect2:
		return Rect2(from, Vector2.ZERO).expand(to)


## Something of the plans carried: a supposed piece, a stroke by its line or by a
## handle, or a front's facing arrow.
class Carry extends Drag:
	enum What { PIECE, LINE, HANDLE, FACING }
	var what := What.PIECE
	var id := ""
	var handle := WarPlanTool.Hit.LINE
	var from_pack := Vector2.ZERO
	var to_pack := Vector2.ZERO
	var facing := 0   # a piece's, whole degrees

	func _init(p_what: What, p_id: String, at: Vector2, pack: Vector2) -> void:
		what = p_what
		id = p_id
		from = at
		from_pack = pack
		to_pack = pack

	func offset() -> Vector2:
		return to_pack - from_pack

	## Whether a stroke's ink goes with it.
	func has_ink() -> bool:
		return what in [What.LINE, What.HANDLE]


## Strokes just let go, drawn live until the plan layer shows them.
class Ghost extends RefCounted:
	var strokes: Array[WarPlans.Stroke] = []
	var sheet := ""
	var key := 0   # WarPlanInk.cache_key of the plans that hold them

var tool: WarPlanTool
var action := ""        # PIECE or SCRAPE in hand, else ""
var chosen_id := ""
## The selection: its side ("" none) and its members — our regiments' codes
## (blue), or supposed pieces' and intel hints' ids (red).
var sel_side := ""
var sel: Array = []
var _view: WarRoomView
var _repo: DataRepository
var _hud: WarPlanHud
var _drag: Drag = null
var _click_from := Vector2.ZERO
var _click_shift := false
var _click_far := 0.0   # the farthest the stick has gone from its press (a click stays under war_rake_min_px)
var _pending_choose := ""   # an unchosen stroke pressed with the hand: a click chooses it, a drag pans
var _pending_from := Vector2.ZERO
var _order := false     # the stroke being drawn is the selection's march
var _ghost: Ghost = null


func setup(view: WarRoomView, repo: DataRepository, hud: WarPlanHud) -> void:
	_view = view
	_repo = repo
	_hud = hud
	tool = WarPlanTool.new(repo)


# --- what is in hand ----------------------------------------------------------

## Why the slot `key` of `side` cannot be used now, "" when it can: an
## arrow wants a selection of its side.
func why_of(side: String, key: String) -> Dictionary:
	if key == "arrow" and (sel_side != side or sel.is_empty()):
		return Msg.make("ui.war.input.select_ours" if side == "blue" else "ui.war.input.select_theirs")
	if key == "arrow" and side == "blue" and sel.all(func(c: Variant) -> bool: return naval(String(c))):
		return Msg.make("ui.war.input.fleets_on_map")
	return Msg.ok()


## True when the regiment `code` is a fleet (the room never marches one).
func naval(code: String) -> bool:
	return String(Units.row(_repo, code, _view.state()).get("is_naval", "0")) == "1"


## The laid sheet's own: drops from the selection every unit of ours not on
## the sheet and every supposed piece or hint not on it.
func keep_on_sheet() -> void:
	if sel.is_empty():
		return
	var here: Array = []
	if sel_side == "blue":
		for q: Dictionary in WarRoom.on_sheet(_repo, _view.state(), _view.laid_sheet(), _view.drawn()):
			here.append(String(q["code"]))
	else:
		here.append_array(_view.state().war_plans.pieces_in(_repo, _view.sheet_rect()).keys())
		for h: Dictionary in hints_on_sheet():
			here.append(String(h["id"]))
	var kept := sel.filter(func(i: Variant) -> bool: return i in here)
	if kept.size() != sel.size():
		select(sel_side, kept)


## Every slot that cannot be used now, in words: {side: {key: why}} (the roll greys them).
func whys() -> Dictionary:
	return Words.worded(_repo, _view.state(), {"red": {"arrow": why_of("red", "arrow")}, "blue": {"arrow": why_of("blue", "arrow")}})


## Kind `k` on `side` (the side chosen when ""): refused (and said) when it
## cannot be used now.
func pick_kind(k: String, side := "") -> void:
	var sd := side if side != "" else tool.side
	if sd == "":
		refused.emit(Msg.make("ui.war.input.choose_side"))
		return
	if not Msg.is_ok(why_of(sd, k)):
		refused.emit(why_of(sd, k))
		return
	action = ""
	tool.pick(sd, k)
	tool_changed.emit()


## A row's crayon (that side's select stick: nothing in hand, its row lit) or
## the hand (no row lit); the lit crayon clicked again drops to the hand.
func pick_stick(s: String) -> void:
	var lit := action == "" and tool.kind == ""
	action = ""
	tool.pick_stick(s, lit)
	tool_changed.emit()
	redraw_live()


## Tab: the other side, the same kind (nothing in hand: that side's last kind); a front when its arrow cannot be used.
func switch_side() -> void:
	action = ""
	var to := "blue" if tool.side != "blue" else "red"
	var k := tool.kind if tool.kind != "" else tool.last_kind(to)
	tool.switch_side("" if Msg.is_ok(why_of(to, k)) else "front")
	tool_changed.emit()


func pick_action(side: String, a: String) -> void:
	tool.put_down()
	if side != "":
		tool.side = side
	action = "" if action == a else a
	tool_changed.emit()


## Esc: the stick or the action laid down; true when anything was in hand.
func put_down() -> bool:
	var held := tool.in_hand() or action != ""
	tool.put_down()
	action = ""
	var carry := _drag as Carry
	if carry != null and carry.moved and carry.has_ink():
		_keep_ghost_of([carry.id])   # back at its place until the layer shows it again
		_view.hide_plan_stroke("")
	_drag = null
	_order = false
	redraw_live()
	if held:
		tool_changed.emit()
	return held


## A stick or an action is in hand (the pan and the hover slip give way).
func busy() -> bool:
	return tool.in_hand() or action != ""


func choose(id: String) -> void:
	if chosen_id == id:
		return
	chosen_id = id
	chosen.emit(id)
	redraw_live()


# --- the selection ---------------------------------------------------------

## Selects `ids` on `side` (Shift: `additive` toggles each in, or out when all
## are in already); another side's selection goes. A side's arrow put down
## when its selection empties.
func select(side: String, ids: Array, additive := false) -> void:
	if not additive or side != sel_side:
		sel = []
	sel_side = side
	if additive and not ids.is_empty() and ids.all(func(i: Variant) -> bool: return i in sel):
		for i: Variant in ids:
			sel.erase(i)
	else:
		for i: Variant in ids:
			if not i in sel:
				sel.append(i)
	if sel.is_empty():
		sel_side = ""
	if tool.kind == "arrow" and not Msg.is_ok(why_of(tool.side, "arrow")):
		tool.put_down()
	if sel_side != "" and not tool.in_hand() and action == "":
		tool.side = sel_side   # the side selected lights its row
	selection_changed.emit()
	tool_changed.emit()
	redraw_live()


func clear_selection() -> bool:
	if sel.is_empty():
		return false
	select("", [])
	return true


# --- the pointer -------------------------------------------------------------

## True when the event was the plans' (the view takes it no further).
func handle(event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		return _press(mb) if mb.pressed else _release(mb)
	var mm := event as InputEventMouseMotion
	if mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
		return _motion(mm)
	return false


func _press(mb: InputEventMouseButton) -> bool:
	var pos := mb.position
	var pack := _view.pack_at(pos)
	_pending_choose = ""
	if _drag != null:   # a drag whose release was lost
		_drag = null
		_view.hide_plan_stroke("")
	if tool.in_hand():
		if pack.x < 0.0:
			return false
		if tool.kind == "arrow" and not Msg.is_ok(why_of(tool.side, "arrow")):
			refused.emit(why_of(tool.side, "arrow"))
			return true
		_click_from = pos
		_click_shift = mb.shift_pressed
		_click_far = 0.0
		_order = tool.kind == "arrow" and tool.side == "blue"
		tool.press(pack, pos)
		redraw_live()
		return true
	if action == PIECE:
		if pack.x < 0.0:
			return false
		piece_requested.emit(pack, pos)
		pick_action(tool.side, PIECE)   # laid down: one piece a pick
		return true
	if _view.piece_under(pos) != "":
		return false   # a crown piece: the view's click (it selects it)
	var radius := _repo.bal("war_pick_px")
	var pid := _view.plan_pieces().pick(_view.camera(), _view.window_scale(), pos, radius)
	var hint := "" if pid != "" else hint_at(pos)
	var hit: WarPlanTool.Hit = null if pid != "" or hint != "" else WarPlanTool.hit(_repo, strokes_on_screen(), pos, chosen_id, radius)
	if action == SCRAPE:
		var gone := pid if pid != "" and tool.side != "blue" else (hit.id if hit != null else "")
		if gone == "" or (gone.begins_with("s") and not _scrapes(gone)):
			return false
		scraped.emit(gone)
		return true
	if pid != "":
		_drag = Carry.new(Carry.What.PIECE, pid, pos, pack)
		_drag.shift = mb.shift_pressed
		return true
	if hint != "":
		select("red", [hint], mb.shift_pressed)
		return true
	var facing := _facing_handle()
	if facing != null and facing.at.distance_to(pos) <= _repo.bal("war_plan_facing_px"):
		_drag = Carry.new(Carry.What.FACING, chosen_id, pos, pack)
		return true
	var unchosen := hit != null and hit.handle == WarPlanTool.Hit.LINE and hit.id != chosen_id
	# a row lit (nothing in hand) or Shift: a drag from open table boxes
	var boxing := (mb.shift_pressed or tool.side != "") and pack.x >= 0.0
	if unchosen and not boxing:
		_pending_choose = hit.id   # only the chosen stroke is carried: the press pans, a click chooses
		_pending_from = pos
		return false
	if hit != null and not unchosen:
		var carry := Carry.new(Carry.What.LINE if hit.handle == WarPlanTool.Hit.LINE else Carry.What.HANDLE, hit.id, pos, pack)
		carry.handle = hit.handle
		_drag = carry
		return true
	if boxing:
		# a click (no drag) chooses the stroke pressed, else is the open table's click
		var box := Box.new()
		box.from = pos
		box.to = pos
		box.shift = mb.shift_pressed
		box.side = tool.side
		box.choose = hit.id if unchosen else ""
		_drag = box
		return true
	if chosen_id != "":
		choose("")
	return false


## The scraper in hand takes its own side's marks and the pen's.
func _scrapes(id: String) -> bool:
	var s: WarPlans.Stroke = _view.state().war_plans.strokes.get(id)
	return tool.side == "" or (s != null and s.colour in [tool.side, "ink"])


func _motion(mm: InputEventMouseMotion) -> bool:
	var pack := _view.pack_at(mm.position)
	if tool.drawing:
		_click_far = maxf(_click_far, mm.position.distance_to(_click_from))
		tool.move(pack, mm.position)
		if _order and pack.x >= 0.0 and not sel.is_empty():
			_view.order_aimed.emit(String(sel[0]), pack, mm.position)
		redraw_live()
		return true
	if _drag == null:
		return false
	if not _drag.moved and mm.position.distance_to(_drag.from) < _repo.bal("war_rake_min_px"):
		return true
	var starts := not _drag.moved
	_drag.moved = true
	if _drag is Box:
		(_drag as Box).to = mm.position
		_view.redraw_marks()
		return true
	var carry := _drag as Carry
	if starts and carry.has_ink():
		_view.hide_plan_stroke(carry.id)   # carried live: the table's own copy goes
	if pack.x < 0.0:
		return true
	carry.to_pack = pack
	if carry.what == Carry.What.PIECE:
		carry.facing = WarPlanPieces.facing_of(carry.offset())
		_view.plan_pieces().follow(carry.id, pack, carry.facing)
	redraw_live()
	return true


func _release(mb: InputEventMouseButton) -> bool:
	if tool.drawing:
		if maxf(_click_far, mb.position.distance_to(_click_from)) < _repo.bal("war_rake_min_px"):
			tool.cancel()
			_order = false
			redraw_live()
			_click_through(mb.position, _click_shift)
			return true
		var pack := _view.pack_at(mb.position)
		var per := px_per_pack(pack if pack.x >= 0.0 else _view.sheet_rect().get_center())
		var dr := tool.release(pack, mb.position, mb.shift_pressed, per)
		var order := _order
		_order = false
		redraw_live()
		if dr == null:
			return true
		if order:
			_view.hover_cleared.emit()
			var marching := sel.filter(func(c: Variant) -> bool: return not naval(String(c)))
			if marching.is_empty():
				return true
			order_drawn.emit(marching, dr.samples if not mb.shift_pressed \
				else PackedVector2Array([dr.samples[0], dr.samples[dr.samples.size() - 1]]), _repo.bal("war_order_fit_px") / maxf(per, 0.0001))
			if _view.aim.aiming:
				tool.put_down()   # the blue arrow is laid down once its march is drawn
				tool_changed.emit()
		else:
			var before: Array = _view.state().war_plans.strokes.keys()
			if dr.kind == "front" and dr.colour == "blue" and not sel.is_empty():
				# a blue front with our regiments chosen posts them along it;
				# fleets alone: the mark only
				var land := sel.filter(func(c: Variant) -> bool: return not naval(String(c)))
				if land.is_empty():
					refused.emit(Msg.make("ui.war.input.fleets_on_map"))
				else:
					dr.codes.assign(land)
			if dr.kind == "arrow" and not sel.is_empty():
				for id: Variant in sel:   # a red arrow for each host selected, drawn from its own spot
					drawn.emit(dr.for_host(String(id), _spot_of(String(id))))
			else:
				drawn.emit(dr)
			_keep_ghost_of(_view.state().war_plans.strokes.keys().filter(
				func(i: Variant) -> bool: return not i in before))
		redraw_live()
		return true
	if _pending_choose != "":
		var pend := _pending_choose
		_pending_choose = ""
		if mb.position.distance_to(_pending_from) < _repo.bal("war_rake_min_px"):
			choose(pend)
			_view.forget_press()
		return false
	if _drag == null:
		return false
	var d := _drag
	_drag = null
	if d is Box:
		_end_box(d, mb.position)
	elif d.moved:
		_end_carry(d)
	else:
		_click_carried(d)
	return true


func _end_box(box: Box, at: Vector2) -> void:
	_view.redraw_marks()
	if box.moved:
		_box(box.rect(), box.side, box.shift)
	elif box.choose != "":
		choose(box.choose)
	elif not box.shift:
		if chosen_id != "":
			choose("")
		_view.click_through(at, false)   # a plain click on open table: the view's pick


func _click_carried(c: Carry) -> void:
	if c.what == Carry.What.FACING:
		stroke_faced.emit(c.id, _flip_of(c.id) ^ 1)
		return
	choose(c.id)
	if c.what == Carry.What.PIECE:
		select("red", [c.id], c.shift)


func _end_carry(c: Carry) -> void:
	var s: WarPlans.Stroke = _view.state().war_plans.strokes.get(c.id)   # null for a piece
	match c.what:
		Carry.What.PIECE:
			piece_moved.emit(c.id, c.to_pack, c.facing)
		Carry.What.LINE:
			stroke_shifted.emit(c.id, c.offset())
			_keep_ghost_of([c.id])
		Carry.What.FACING:
			if s != null:
				stroke_faced.emit(c.id, WarPlans.facing_flip(s.points_px(_repo), [c.to_pack]))
		Carry.What.HANDLE:
			if s != null:
				stroke_reshaped.emit(c.id, _reshaped(s, c.handle, c.to_pack))
				_keep_ghost_of([c.id])
	if c.has_ink():
		_view.hide_plan_stroke("")
	redraw_live()


## The strokes `ids` as the plans now hold them (their own name, dash and
## teeth) stay on the hud until the plan layer has been painted for the plans
## as they are now (one gesture, one key; none held, no ghost).
func _keep_ghost_of(ids: Array) -> void:
	var strokes: Array[WarPlans.Stroke] = []
	for id: Variant in ids:
		var s: WarPlans.Stroke = _view.state().war_plans.strokes.get(String(id))
		if s != null:
			strokes.append(s.clone())
	if strokes.is_empty():
		return
	_ghost = Ghost.new()
	_ghost.strokes = strokes
	_ghost.sheet = _view.sheet_key()
	_ghost.key = WarPlanInk.cache_key(_view.state(), _ghost.sheet)


## A click with a stick in hand: a supposed piece or an intel hint under it is
## chosen and selected, else the view's own pick (our piece, the selection let go).
func _click_through(pos: Vector2, shift: bool) -> void:
	var radius := _repo.bal("war_pick_px")
	var pid := "" if _view.piece_under(pos) != "" else _view.plan_pieces().pick(_view.camera(), _view.window_scale(), pos, radius)
	var hint := "" if pid != "" or _view.piece_under(pos) != "" else hint_at(pos)
	if pid != "":
		choose(pid)
		select("red", [pid], shift)
	elif hint != "":
		select("red", [hint], shift)
	else:
		_view.click_through(pos, shift)


## Where a red selection's member stands (pack px), null when it is gone: a
## supposed piece, or an intel hint.
func _spot_of(id: String) -> Variant:
	var st := _view.state()
	if id.begins_with("h") or id.begins_with("b"):
		var h := WarRoom.hint_of(_repo, st, id)
		return h["at"] if not h.is_empty() else null
	var p: WarPlans.Piece = st.war_plans.pieces.get(id)
	return p.at_px(_repo) if p != null else null


func _flip_of(id: String) -> int:
	var s: WarPlans.Stroke = _view.state().war_plans.strokes.get(id)
	return s.flip if s != null else 0


## A box (screen px) dragged on open table: what lies in it of `side` — "blue"
## our land units (at the spot they are DRAWN), "red" the supposed pieces and
## the intel hints, "" (no row lit, Shift) ours first, else theirs — replaces
## the selection, or with `add` (Shift) joins it when of the same side;
## nothing in it, no change.
func _box(box: Rect2, side := "", add := false) -> void:
	var drawn_at: Dictionary = _view.piece_pack_positions()
	var ours: Array = []
	for q: Dictionary in WarRoom.on_sheet(_repo, _view.state(), _view.laid_sheet(), _view.drawn()):
		if bool(q["naval"]):
			continue
		var code := String(q["code"])
		var at: Variant = _view.screen_pos_of_px(drawn_at.get(code, q["at"]))
		if at != null and box.has_point(at):
			ours.append(code)
	if side != "red" and not ours.is_empty():
		_select_boxed("blue", ours, add)   # a box opens no book: the book is a click's
		return
	if side == "blue":
		return
	var theirs: Array = []
	var supposed := _view.state().war_plans.pieces_in(_repo, _view.sheet_rect())
	for id: String in supposed:
		var at: Variant = _view.screen_pos_of_px(supposed[id].at_px(_repo))
		if at != null and box.has_point(at):
			theirs.append(id)
	for h: Dictionary in hints_on_sheet():
		var at: Variant = _view.screen_pos_of_px(h["at"])
		if at != null and box.has_point(at):
			theirs.append(String(h["id"]))
	if not theirs.is_empty():
		_select_boxed("red", theirs, add)


## The boxed `ids` of `side` as the selection: with `add`, joined to it when it
## is of the same side (never toggled out, as a Shift-click would).
func _select_boxed(side: String, ids: Array, add: bool) -> void:
	var all := sel.duplicate() if add and sel_side == side else []
	for i: Variant in ids:
		if not i in all:
			all.append(i)
	select(side, all, false)


## The box being dragged (screen px), Rect2() when none.
func marquee() -> Rect2:
	var box := _drag as Box
	return box.rect() if box != null and box.moved else Rect2()


## The intel hints on the laid sheet (WarRoom.intel_hints).
func hints_on_sheet() -> Array:
	var st := _view.state()
	if st == null or _view.sheet_index() < 0:
		return []
	var rect := _view.sheet_rect()
	return WarRoom.intel_hints(_repo, st).filter(func(h: Dictionary) -> bool: return rect.has_point(h["at"]))


## The intel hint under a screen point, "" none.
func hint_at(at: Vector2) -> String:
	var best := ""
	var best_d := _repo.bal("war_intel_hint_px")
	for h: Dictionary in hints_on_sheet():
		var p: Variant = _view.screen_pos_of_px(h["at"])
		if p != null and (p as Vector2).distance_to(at) <= best_d:
			best_d = (p as Vector2).distance_to(at)
			best = String(h["id"])
	return best


## The chosen front's facing handle on the screen, pointing where its teeth
## point; null when no front is chosen.
func _facing_handle() -> WarPlanHud.Arrow:
	if not chosen_id.begins_with("s"):
		return null
	var s: WarPlans.Stroke = _view.state().war_plans.strokes.get(chosen_id)
	if s == null or not bool(_repo.war_plan_kinds.get(s.kind, {}).get("teeth", false)):
		return null
	var laid := _on_screen(chosen_id, s, WarPlanTool.Shape.new(s.points_px(_repo)))
	if laid == null:
		return null
	var path := WarPlanGeometry.curve(laid.ctrl, 4.0)
	var half := WarPlanGeometry.cut(path, 0.0, WarPlanGeometry.length(path) * 0.5)
	if half.size() < 2:
		return null
	var at := half[half.size() - 1]
	var dir := WarPlanGeometry.right_of((at - half[half.size() - 2]).normalized()) * (-1.0 if s.flip != 0 else 1.0)
	return WarPlanHud.Arrow.new(at + dir * _repo.bal("war_plan_facing_px") * 0.9, dir)


## A stroke's shape with handle `i` dragged to `to` (pack px): a
## ring's handle 0 is its centre, 1 its radius.
func _reshaped(s: WarPlans.Stroke, i: int, to: Vector2) -> WarPlanTool.Shape:
	var shape := WarPlanTool.Shape.of(_repo, s)
	if String(_repo.war_plan_kinds[s.kind]["gesture"]) == "ring":
		if i == 0:
			shape.pts[0] = to
		else:
			shape.r = shape.pts[0].distance_to(to)
	elif i >= 0 and i < shape.pts.size():
		shape.pts[i] = to
	return shape


# --- on the screen -----------------------------------------------------------

## Screen px a pack px at a pack point now.
func px_per_pack(at: Vector2) -> float:
	var a: Variant = _view.screen_pos_of_px(at)
	var b: Variant = _view.screen_pos_of_px(at + Vector2(1, 0))
	return (b as Vector2).distance_to(a) if a != null and b != null else 1.0


## Screen px a table millimetre at a pack point now.
func px_per_mm(at: Vector2) -> float:
	var rect := _view.sheet_rect()
	return px_per_pack(at) * rect.size.x / (_view.table_width() * 1000.0)


## The laid sheet's strokes on the screen (a stroke with a point behind the
## camera left out).
func strokes_on_screen() -> Array[WarPlanTool.Laid]:
	var out: Array[WarPlanTool.Laid] = []
	var st := _view.state()
	if st == null or _view.sheet_index() < 0:
		return out
	var here := st.war_plans.strokes_in(_repo, _view.sheet_rect())
	for id: String in here:
		var laid := _on_screen(id, here[id], WarPlanTool.Shape.of(_repo, here[id]))
		if laid != null:
			out.append(laid)
	return out


## Stroke `s` laid on the screen by the shape given (its own, or where a drag
## has it); null with a point behind the camera.
func _on_screen(id: String, s: WarPlans.Stroke, shape: WarPlanTool.Shape) -> WarPlanTool.Laid:
	var ctrl := PackedVector2Array()
	for p in shape.pts:
		var at: Variant = _view.screen_pos_of_px(p)
		if at == null:
			return null
		ctrl.append(at)
	return WarPlanTool.Laid.new(id, s, ctrl, shape.r * px_per_pack(shape.pts[0]) if shape.r > 0.0 else 0.0)


## Draws a stroke's live ink by the shape given.
func _add_live(ink: WarPlanInk, s: WarPlans.Stroke, shape: WarPlanTool.Shape) -> void:
	var laid := _on_screen("", s, shape)
	if laid != null:
		ink.add_stroke(s, laid.ctrl, laid.r)


## The live layer: the stroke being drawn, the stroke being dragged, the
## pending march's blue crayon arrow (each regiment's curve as the column
## will walk it — ArmyRoute.curve_px — the lead's with its head), the chosen
## stroke's handles (a front's facing arrow too) and the chosen piece's ring.
func redraw_live() -> void:
	if _hud == null:
		return
	var st := _view.state()
	var mm := px_per_mm(_view.sheet_rect().get_center())
	var ink := WarPlanInk.new(_repo, mm)
	var handles := PackedVector2Array()
	if tool.drawing and tool.preview().size() >= 2:
		var pts := tool.preview()
		var s := WarPlans.Stroke.new()
		s.kind = tool.kind
		s.colour = tool.side
		if String(_repo.war_plan_kinds[tool.kind]["gesture"]) == "ring":
			_add_live(ink, s, WarPlanTool.Shape.new(PackedVector2Array([pts[0]]), pts[0].distance_to(pts[pts.size() - 1])))
		else:
			_add_live(ink, s, WarPlanTool.Shape.new(pts))
	_pending_order(ink)
	if _ghost != null:
		var shown := _view.plan_key_shown()
		if shown == _ghost.key or _view.sheet_key() != _ghost.sheet \
				or (st != null and shown == WarPlanInk.cache_key(st, _view.sheet_key())):   # the plans moved on: the layer is current
			_ghost = null
		else:
			for s in _ghost.strokes:
				_add_live(ink, s, WarPlanTool.Shape.of(_repo, s))
	var carry := _drag as Carry
	if carry != null and carry.moved and carry.has_ink() and st != null:
		var s: WarPlans.Stroke = st.war_plans.strokes.get(carry.id)
		if s != null:
			var shape: WarPlanTool.Shape
			if carry.what == Carry.What.HANDLE:
				shape = _reshaped(s, carry.handle, carry.to_pack)
			else:
				shape = WarPlanTool.Shape.of(_repo, s)
				for i in shape.pts.size():
					shape.pts[i] += carry.offset()
			_add_live(ink, s, shape)
	if chosen_id.begins_with("s") and st != null:
		var s: WarPlans.Stroke = st.war_plans.strokes.get(chosen_id)
		var laid := _on_screen(chosen_id, s, WarPlanTool.Shape.of(_repo, s)) if s != null else null
		if laid != null:
			handles = laid.handles(_repo)
	var facing := _facing_handle()
	var look := WarPlanDraw.at_scale(_repo, mm, _view.lettering(), _view.caps_font())
	var runs: Array = []   # the supply road under the pending march, screen px
	var exit_mark: WarPlanHud.Arrow = null
	if _view.aim.aiming and not _view.rolling():
		var pack := _view.aim.supply_road
		var rect := _view.sheet_rect()
		var clipped := WarPlanGeometry.clip_to_rect(pack, rect)
		# decided in pack px, before any projection: does the first run start AT the town?
		var starts_at_town := not clipped.is_empty() and pack.size() >= 2 \
			and (clipped[0] as PackedVector2Array)[0].distance_to(pack[0]) < 0.001
		for run: PackedVector2Array in clipped:
			var scr := PackedVector2Array()
			for p: Vector2 in run:
				var at: Variant = _view.screen_pos_of_px(p)
				if at != null:
					scr.append(at)
			if scr.size() >= 2:
				runs.append(scr)
		if starts_at_town and not runs.is_empty():
			# it leaves the town's ring — or the plinth of a piece standing there: never drawn over a piece
			var road: PackedVector2Array = runs[0]
			var off := _repo.bal("war_pick_px") * 0.85 if _view.piece_under(road[0]) != "" else _repo.bal("war_supply_lit_px")
			road = WarPlanGeometry.cut(road, off, WarPlanGeometry.length(road))
			if road.size() >= 2:
				runs[0] = road
			else:
				runs.remove_at(0)
		elif not starts_at_town and not runs.is_empty():
			exit_mark = _exit_mark(_view.aim.supply_town, pack[0], runs[0])
	if ink.is_empty() and handles.is_empty() and facing == null and runs.is_empty():
		_hud.clear_live()
		return
	var hr := _repo.bal("war_plan_handle_px")
	_hud.show_live(ink, look, handles, _repo.war_palette["chalk"], hr, facing, _repo.bal("war_plan_facing_px"))
	_hud.show_road(runs, _repo.war_palette["supply_route"], _repo.bal("war_supply_route_px"), _repo.bal("war_supply_route_dash_px"),
			exit_mark, int(_repo.bal("war_supply_exit_font_px")), int(_repo.bal("war_supply_exit_halo_px")),
			_repo.bal("war_supply_exit_halo_alpha"))


## Where the supply road leaves the sheet toward its town: the first run's
## start (the clipped end nearest the town), pointing out along the road's
## direction reversed, with "from TOWN · SHEET".
func _exit_mark(town: String, town_px: Vector2, first: PackedVector2Array) -> WarPlanHud.Arrow:
	var name := String((_repo.burgs.get(town, {}) as Dictionary).get("label", town))
	var sheets := WarSheets.series(_repo)
	var si := WarSheets.sheet_of(_repo, town_px)
	var sheet_id := String((sheets[si] as Dictionary).get("id", "")) if si >= 0 and si < sheets.size() else ""
	var d := first[0] - first[1]
	if d.length() < 0.001:
		return null   # a zero-length first segment has no direction
	return WarPlanHud.Arrow.new(first[0], d.normalized(), Words.say(_repo, null, "ui.war.supply_from", {"name": name, "sheet": sheet_id}))


## The march pending on the confirm (the view's `aim.group`, set by the order
## menu): each regiment's walked curve in blue crayon, the lead's an arrow
## with its head, the others a plain crayon line joining it (WarOrderArrows).
func _pending_order(ink: WarPlanInk) -> void:
	if not _view.aim.aiming or _view.aim.dest.x < 0.0 or _view.aim.code == "" or _view.rolling():
		return
	var group: Dictionary = _view.aim.group
	var codes: Array = group.keys()
	codes.erase(_view.aim.code)
	codes.sort()
	codes.push_front(_view.aim.code)
	var lines: Array[PackedVector2Array] = []
	for code: String in codes:
		var wps: Array = Array(_view.aim.waypoints) if code == _view.aim.code else Array(group[code])
		lines.append(WarOrderArrows.screen_line(_repo, _view, code, _view.position_of(code), wps, _view.aim.dest))
	# the crayon starts at the plinth's edge: a mark on the sheet never lies on a standing piece
	ink.add_march(lines, "blue", _repo.bal("war_pick_px") * 0.85)
