class_name KingOrderMenu
extends PopupMenu
## Dynamic royal orders; the scene owns the popup's permanent appearance.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

var _map: Map3DView
var _army: ArmyOrderMenu
var _spy: SpyOrderMenu
var _rows: Array[Dictionary] = []
var _mode := ""
var _pending: Dictionary = {}
var _at := Vector2.ZERO

func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	hide()  # An exclusive popup must not capture input before a royal-menu request.
	id_pressed.connect(_chosen)

func follow(view: Map3DView, army: ArmyOrderMenu, spy: SpyOrderMenu) -> void:
	_map = view
	_army = army
	_spy = spy
	view.king_menu_requested.connect(_open)
	view.ground_clicked.connect(_ground)
	view.ground_menu_requested.connect(func(_point: Vector2, _screen: Vector2) -> void: cancel())
	view.army_menu_requested.connect(func(_code: String, _screen: Vector2) -> void: cancel())
	if army != null:
		army.aiming_changed.connect(func(code: String) -> void:
			if code != "": cancel(false))

func _process(_delta: float) -> void:
	if session.clock.speed > 0 and (_mode != "" or String(_pending.get("action", "")) == "KING_MOVE"):
		cancel()

func _unhandled_input(event: InputEvent) -> void:
	if _mode != "" and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		cancel()
		get_viewport().set_input_as_handled()

func cancel(clear_map: bool = true) -> void:
	if clear_map and _map != null and _mode != "":
		_map.aim.aiming = false
	_mode = ""
	_pending = {}
	hide()

func _open(at: Vector2) -> void:
	if session.kernel.state == null: return
	cancel()
	if _army != null: _army.withdraw_aim()
	if _spy != null: _spy.hide()
	clear()
	_rows.clear()
	_at = at
	_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.travel", {"gold": int(OrderCosts.gold_of(session.kernel.data, "KING_MOVE"))}), {"mode": "move"}, session.clock.speed > 0)
	_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.observe"), {"mode": "observe"})
	_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.issue_orders"), {"mode": "orders"}, session.clock.speed > 0)
	for code: String in session.kernel.state.regiments:
		var reg := Units.row(session.kernel.data, code, session.kernel.state)
		if String(reg.get("is_naval", "0")) == "1": continue
		var params := {"regiment": code}
		if Msg.is_ok(ActionSystem.new(session.kernel.data).validate(ActionRequest.make("KING_FOLLOW", params), session.kernel.state)):
			_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.follow", {"who": String(reg.get("label", code)), "gold": int(OrderCosts.gold_of(session.kernel.data, "KING_FOLLOW"))}), {"action": "KING_FOLLOW", "params": params})
	if String(session.kernel.state.king_state.get("follow_code", "")) != "":
		var here := KingSystem.position(session.kernel.state)
		_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.leave", {"gold": int(OrderCosts.gold_of(session.kernel.data, "KING_MOVE"))}), {"action": "KING_MOVE", "params": {"x_m": here.x, "y_m": here.y, "route_m": [here]}})
	for battle: Dictionary in session.kernel.state.battles:
		var id := int(battle.get("id", -1))
		if KingSystem.present(session.kernel.data, session.kernel.state, id):
			_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.safe_departure", {"gold": int(OrderCosts.gold_of(session.kernel.data, "KING_SAFE_DEPARTURE"))}), {"action": "KING_SAFE_DEPARTURE", "params": {"battle_id": id}})
	_pop(at)

func _row(label: String, row: Dictionary, disabled: bool = false) -> void:
	var id := _rows.size()
	_rows.append(row)
	add_item(label, id)
	set_item_disabled(id, disabled)
	if disabled: set_item_tooltip(id, Words.say(session.kernel.data, session.kernel.state, "ui.map.king.pause_to_choose"))

func _chosen(id: int) -> void:
	if id < 0 or id >= _rows.size(): return
	var row: Dictionary = _rows[id]
	if row.has("confirm"):
		if String(_pending.get("action", "")) == "KING_MOVE" and session.clock.speed > 0:
			cancel()
			return
		var request: Dictionary = _pending.duplicate(true)
		cancel()
		var out: Dictionary = await session.ask(&"try_execute", [ActionRequest.make(String(request["action"]), request["params"])])
		if not bool(out.get("ok", false)): session.publish_news(Words.text(session.kernel.data, session.kernel.state, out["error"]))
	elif row.has("action"):
		# next frame: as this menu closes, the window takes the focus back and shuts any popup then open
		await get_tree().process_frame
		_confirm(row, _at)
	else:
		var row_mode := String(row.get("mode", ""))
		if row_mode == "cancel":
			cancel()
		elif row_mode == "observe":
			# Observation is presentation only.
			_map.observe_king()
		elif session.clock.speed == 0:
			_mode = row_mode
			_map.aim.aiming = true

func _ground(pack_px: Vector2, screen_px: Vector2) -> void:
	if _mode == "" or session.clock.speed > 0: return
	var cur_mode := _mode
	var picked: Dictionary = _map.pick_at(screen_px) if cur_mode == "orders" else {}
	if cur_mode == "orders" and _map.opens_stack(picked): return  # the next click names one of its cards
	_mode = ""
	_map.aim.aiming = false
	if cur_mode == "orders":
		var code := String(picked.get("code", ""))
		if String(picked.get("kind", "")) == "army" and session.kernel.state.regiments.has(code) and _army != null:
			_army.open_for(code, screen_px)
		return
	var dest := ArmyRoute.pack_to_metres(session.kernel.data, pack_px)
	_confirm({"action": "KING_MOVE", "params": {"x_m": dest.x, "y_m": dest.y, "route_m": [dest]}}, screen_px)

func _confirm(row: Dictionary, at: Vector2) -> void:
	_pending = row.duplicate(true)
	_at = at
	clear()
	_rows.clear()
	var action := String(row["action"])
	var why := ActionSystem.new(session.kernel.data).validate(ActionRequest.make(action, row["params"]), session.kernel.state)
	_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.confirm", {"gold": int(OrderCosts.gold_of(session.kernel.data, action))}), {"confirm": true}, Words.refuses(why))
	if Words.refuses(why): set_item_tooltip(0, Words.text(session.kernel.data, session.kernel.state, why))
	_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.king.cancel"), {"mode": "cancel"})
	_pop(at)

func _pop(at: Vector2) -> void:
	popup_on_parent(Rect2i(Vector2i((_map.get_global_rect().position + at).round()), Vector2i.ONE))
