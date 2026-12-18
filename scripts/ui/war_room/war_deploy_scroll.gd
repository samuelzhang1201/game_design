class_name WarDeployScroll
extends Control
## The council's resolutions (右下角新增一个deploy按钮（做成
## 机密卷轴密封的动画），点击后，代表本次war room会议决议将会以信使的形式发出去给各个
## 部队; spec 2026-10-02-war-room-v2 §3.3). A rolled scroll in the room's
## bottom-right corner, grey with nothing pencilled. Unrolled, it lists the
## drafts — regiment → where, days, gold, and why a line would be refused
## (session.review_drafts) — with the total. Seal and send drips the wax,
## presses the crown's own arms into it, rolls the scroll and flies it off
## (EnvelopeFlight); then every draft runs ONCE as its real order
## (session.deploy_drafts). Not yet rolls it away and keeps the drafts. It works
## on a running clock too: only planning a march needs the clock stopped.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal sealed(result: Dictionary)
signal withdrawn

var _phase := ""   # "", "wax", "press", "roll", "fly"
var _t := 0.0
var _seal_tex: Texture2D   # the crown's own arms, pressed into the wax (read at seal: the room is built before any reign)
var _sealing_state: GameState = null   # the reign whose drafts this seal will send
var _flight: EnvelopeFlight = null
## Its look is scenes/war_room/war_deploy_scroll.tscn (the
## look lives in the editor): the rolled scroll's corner, the resolutions'
## paper (resolutions_paper.tres, under the paper theme so its lines write in
## the paper's ink — the DeployText / DeployBad kinds), the title, Seal and
## send (Primary) and Not yet; what it draws itself reads the exports below.

## The photographed wax seal (library U-60), the wax itself.
@export var wax: Texture2D = preload("res://assets/2D/ui/war_table/council_seal.png")
## The photographed rolled scroll on the button (library U-61, GameArt.WAR_TOOL_ART
## "scroll"): the table's own object, drawn with its shadow; the table without
## it draws the vector scroll below.
@export var rolled_key := "scroll"
## How much of the button the photographed scroll fills (its finials must
## clear the table's edge and the window's).
@export var rolled_fit := 0.85
## The rolled scroll greyed while nothing is pencilled: its saturation and value.
@export var idle_sat := 0.3
@export var idle_value := 0.7
## The rolled scroll's soft shadow, the first of three steps down-right, px.
@export var shadow_px := 4.0
## The seal's wax radius, how far above the resolutions' foot it is pressed,
## and how dark the crown's arms are pressed into it.
@export var wax_px := 32.0
@export var wax_y_px := 78.0
@export var arms_ink := 0.45


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b := button()
	b.draw.connect(_draw_rolled)
	b.pressed.connect(unroll)
	(%Dim as ColorRect).gui_input.connect(func(e: InputEvent) -> void:
		var m := e as InputEventMouseButton
		if m != null and m.pressed:
			withdraw())
	if not UiPalette.war_table():
		_dress_leather()
	(%Seal as Button).pressed.connect(seal)
	(%NotYet as Button).pressed.connect(withdraw)
	(%SealLayer as Control).draw.connect(_draw_seal)
	refresh()


## The leather (ui_war_table 0): the resolutions are a dark window in the
## game's own ink, not paper.
func _dress_leather() -> void:
	var review: PanelContainer = %Review
	review.add_theme_stylebox_override("panel", UiPalette.panel_style(UiPalette.BORDER_GOLD, 2, 24, "window"))
	review.theme = null


func button() -> Button:
	return %ScrollButton


func review_open() -> bool:
	return (%Review as Control).visible


func sealing() -> bool:
	return _phase != ""


func refresh() -> void:
	button().disabled = session.kernel.state == null or not WarDrafts.any(session.kernel.state) or sealing()
	button().tooltip_text = Words.say(session.kernel.data, session.kernel.state, "ui.war.deploy.resolutions") if not button().disabled \
		else Words.say(session.kernel.data, session.kernel.state, "ui.war.deploy.nothing_pencilled")
	button().queue_redraw()


## Unroll the resolutions: a line a draft, a refused one in the bad ink with
## its reason, the total under them.
func unroll() -> void:
	if sealing() or session.kernel.state == null or not WarDrafts.any(session.kernel.state):
		return
	var r: Dictionary = session.kernel.query(&"review_drafts")
	var lines: VBoxContainer = %Lines
	for c in lines.get_children():
		lines.remove_child(c)
		c.queue_free()
	for l: Dictionary in r["lines"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var lab := Label.new()   # who and where, wrapping
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fig := Label.new()   # days and gold, right-aligned, never wrapped
		fig.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var days := int(l["days"])
		lab.text = line_words(session.kernel.data, session.kernel.state, l)
		if Words.refuses(l["refusal"]):
			lab.text += "\n" + Words.text(session.kernel.data, session.kernel.state, l["refusal"])   # no price: it cannot run
			lab.theme_type_variation = &"DeployBad"
		else:
			var price: Array = [Msg.make("ui.war.deploy.gold", {"gold": WarRoom.group(int(l["gold"]))})]
			if days > 0:
				price.push_front(Msg.make("words.days", {"n": days}))
			fig.text = Words.say(session.kernel.data, session.kernel.state, "words.list", {"parts": price})
			lab.theme_type_variation = &"DeployText"
		fig.theme_type_variation = &"DeployText"
		row.add_child(lab)
		row.add_child(fig)
		lines.add_child(row)
	(%Total as Label).text = Words.say(session.kernel.data, session.kernel.state, "ui.war.deploy.total", {"gold": WarRoom.group(int(r["total"]))})
	var review: Control = %Review
	review.scale = Vector2.ONE
	review.modulate.a = 1.0
	(%Dim as Control).visible = true
	review.visible = true


## A review line's words (WarDrafts.review gives the raw line): who, where
## to, its supply point (ruling 15) and a front's hold (front-line §1).
static func line_words(data: DataRepository, state: GameState, l: Dictionary) -> String:
	var who := String(Units.row(data, String(l["code"]), state).get("label", l["code"]))
	var text := Words.say(data, state, "ui.war.deploy.march", {"who": who, "place": Intel.place_label(data, state, l["dest_px"])}) \
		if String(l["order"]) == WarDrafts.MARCH else Words.say(data, state, "ui.war.deploy.halt", {"who": who})
	var town := String(l.get("supply_town", ""))
	if town != "":
		text += Words.say(data, state, "ui.war.deploy.supplied_from", {"town": town})
	if int(l.get("hold_facing", -1)) >= 0:
		text += Words.say(data, state, "ui.war.deploy.then_hold", {"facing": WarFront.compass_words(int(l["hold_facing"]))})
	return text


## Each line's words (its order, or its refusal), in code order.
func line_labels() -> Array:
	return (%Lines as Node).get_children().map(func(row: Node) -> Node: return row.get_child(0))


func total_text() -> String:
	return (%Total as Label).text


## Not yet: roll it away, the drafts kept.
func withdraw() -> void:
	if sealing() or not review_open():
		return
	_put_away()
	withdrawn.emit()


## Seal and send: the wax, the press, the roll, the flight, then the orders —
## once, however often it is pressed.
func seal() -> void:
	if sealing() or not review_open():
		return
	_phase = "wax"
	_t = 0.0
	_sealing_state = session.kernel.state
	_seal_tex = HouseArms.texture_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state))
	(%Seal as Button).disabled = true
	(%NotYet as Button).disabled = true
	refresh()


func seal_texture() -> Texture2D:
	return _seal_tex


## Give a seal up wherever it has got to (the room closed under it, an event,
## a load): the drafts stay, nothing is sent, the scroll is put away.
func cancel() -> void:
	if _flight != null and is_instance_valid(_flight):
		_flight.queue_free()
	_flight = null
	_phase = ""
	_sealing_state = null
	(%Seal as Button).disabled = false
	(%NotYet as Button).disabled = false
	_put_away()
	refresh()


func _process(delta: float) -> void:
	if _phase == "" or _phase == "fly":
		return
	_t += delta
	var need := session.kernel.data.bal("war_deploy_%s_s" % _phase)
	var k := clampf(_t / maxf(need, 0.001), 0.0, 1.0)
	var review: Control = %Review
	if _phase == "roll":
		review.pivot_offset = review.size * 0.5
		review.scale = Vector2(1.0, lerpf(1.0, session.kernel.data.bal("war_deploy_rolled_share"), k))
	(%SealLayer as Control).queue_redraw()
	if k < 1.0:
		return
	_t = 0.0
	match _phase:
		"wax":
			_phase = "press"
		"press":
			_phase = "roll"
		"roll":
			_phase = "fly"
			_fly()


func _fly() -> void:
	var review: Control = %Review
	var from := Rect2(review.global_position + review.size * Vector2(0.0, 0.5) * (1.0 - review.scale.y),
		review.size * review.scale)
	var to := Rect2(Vector2(get_global_rect().end.x + 80.0, from.position.y), from.size * 0.2)
	_put_away()
	_flight = EnvelopeFlight.fly(self, from, to, true, session.kernel.data)
	_flight.landed.connect(_send)


func _send() -> void:
	_flight = null
	if _phase != "fly" or session.kernel.state == null or session.kernel.state != _sealing_state:
		cancel()   # another reign took the table while the envelope flew: it sends nothing of its own
		return
	var result: Dictionary = await session.ask(&"deploy_drafts")
	_phase = ""
	_sealing_state = null
	(%Seal as Button).disabled = false
	(%NotYet as Button).disabled = false
	refresh()
	var n := (result["sent"] as Array).size()
	var held := (result["refused"] as Dictionary).size()
	var news := Words.say(session.kernel.data, session.kernel.state, "ui.war.deploy.sealed", {"n": n})
	if held > 0:
		news += Words.say(session.kernel.data, session.kernel.state, "ui.war.deploy.held", {"n": held})
	session.publish_news(news)
	sealed.emit(result)


func _put_away() -> void:
	(%Review as Control).visible = false
	(%Dim as Control).visible = false
	(%Review as Control).scale = Vector2.ONE


## The rolled scroll on the button: vellum between two rollers, tied with a
## red ribbon under a wax seal, with a soft shadow down-right; greyed OPAQUE
## (desaturated, darkened) when nothing is pencilled — never by alpha.
func _draw_rolled() -> void:
	var b := button()
	var r := Rect2(Vector2.ZERO, b.size)
	var idle := b.disabled
	var lift := 0.06 if b.is_hovered() and not idle else 0.0
	var art := GameArt.table(GameArt.WAR_TOOL_ART).of(rolled_key) as Texture2D
	if art != null:
		_draw_rolled_art(b, r, art, idle, lift)
		return
	var roller := r.size.y * 0.24
	var body := Rect2(r.position + Vector2(roller * 0.6, r.size.y * 0.2),
		Vector2(r.size.x - roller * 1.2, r.size.y * 0.58))
	var sh := shadow_px
	for i: int in 3:   # a soft shadow down-right, the war table's one light
		var o := sh * float(i + 1)
		b.draw_rect(Rect2(body.position + Vector2(o, o) * 0.6, body.size + Vector2(roller * 0.4, 0)),
			Color(0, 0, 0, [0.18, 0.10, 0.05][i]))
	var edge := WarScrollReveal.ROLLER_WOOD.darkened(0.45)
	b.draw_rect(body, UiPalette.table_color("paper", Color("e9dcc0")).lightened(lift))
	b.draw_rect(Rect2(body.position + Vector2(0, body.size.y * 0.72), Vector2(body.size.x, body.size.y * 0.28)),
		Color(0.40, 0.31, 0.18, 0.30))
	b.draw_rect(body, edge, false, 1.0, true)
	for x: float in [body.position.x - roller * 0.5, body.end.x - roller * 0.5]:
		var c := Rect2(Vector2(x, r.position.y + r.size.y * 0.12), Vector2(roller, r.size.y * 0.74))
		var shades: Array[Color] = [WarScrollReveal.ROLLER_WOOD.lightened(0.22), WarScrollReveal.ROLLER_WOOD,
			WarScrollReveal.ROLLER_WOOD.darkened(0.3)]
		for j: int in 3:   # three bands, lit to dark across: a round roller
			b.draw_rect(Rect2(c.position + Vector2(c.size.x * j / 3.0, 0), Vector2(c.size.x / 3.0 + 0.5, c.size.y)),
				shades[j].lightened(lift))
		b.draw_rect(Rect2(c.position, Vector2(c.size.x, c.size.y * 0.14)), WarScrollReveal.ROLLER_CAP)
		b.draw_rect(Rect2(c.position + Vector2(0, c.size.y * 0.86), Vector2(c.size.x, c.size.y * 0.14)), WarScrollReveal.ROLLER_CAP)
		b.draw_rect(c, edge, false, 1.0, true)
	# Nothing pencilled: only the ribbon and the seal grey (taste: never wash
	# the whole object, never grey it by alpha).
	var grey := func(c: Color) -> Color:
		return Color.from_hsv(c.h, c.s * idle_sat,
			c.v * idle_value, c.a) if idle else c
	var mid := body.get_center()
	b.draw_rect(Rect2(Vector2(mid.x - 3.0, body.position.y), Vector2(6.0, body.size.y)),
		grey.call(UiPalette.table_color("wax_mid", Color("7a1c17"))))
	var seal_r := body.size.y * 0.42
	if wax != null:
		b.draw_texture_rect(wax, Rect2(mid - Vector2(seal_r, seal_r), Vector2(seal_r, seal_r) * 2.0), false,
			grey.call(Color.WHITE) if not idle else Color(0.62, 0.6, 0.6))
	else:
		b.draw_circle(mid, seal_r, grey.call(UiPalette.table_color("wax_light", Color("a63a2f"))), true, -1.0, true)


## The photographed scroll fitted inside the button (rolled_fit of it), its
## own alpha the shape of a light shadow down-right, lifted a touch under the
## pointer. Never greyed: a filter over a real object reads as dirt, not as
## "nothing pencilled" (critic 2026-10-11) — the button's disabled state and
## its tooltip say that.
func _draw_rolled_art(b: Control, r: Rect2, art: Texture2D, _idle: bool, lift: float) -> void:
	var ts := art.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var k := minf(r.size.x / ts.x, r.size.y / ts.y) * rolled_fit * (1.0 + lift)
	var box := Rect2(r.position + (r.size - ts * k) * 0.5, ts * k)
	for i: int in 3:   # a light shadow down-right, the war table's one light
		var o := shadow_px * float(i + 1) * 0.5
		b.draw_texture_rect(art, Rect2(box.position + Vector2(o, o), box.size), false,
			Color(0, 0, 0, [0.16, 0.09, 0.04][i]))
	b.draw_texture_rect(art, box, false, Color.WHITE)


## The seal being made, over the unrolled resolutions: the wax spreads, then
## the crown's arms are pressed into it.
func _draw_seal() -> void:
	if _phase == "" or _phase == "fly":
		return
	var layer: Control = %SealLayer
	var need := session.kernel.data.bal("war_deploy_%s_s" % _phase)
	var k := clampf(_t / maxf(need, 0.001), 0.0, 1.0) if _phase != "roll" else 1.0
	var at := Vector2(layer.size.x * 0.5, layer.size.y - wax_y_px)
	var r := wax_px * (k if _phase == "wax" else 1.0)
	var box := Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0)
	if wax != null:   # the photographed wax (U-60), its own edge and shadow
		layer.draw_texture_rect(wax, box, false)
	else:
		layer.draw_circle(at, r, UiPalette.table_color("wax_mid", Color("7a1c17")), true, -1.0, true)
	if _phase == "wax" or _seal_tex == null:
		return
	# The crown's arms pressed INTO the wax: the wax red multiplied darker
	# where the arms are, growing in as the matrix comes down.
	var press := k if _phase == "press" else 1.0
	var s := wax_px * 1.05 * lerpf(1.3, 1.0, press)
	var ink := arms_ink
	var tint := Color(0.42, 0.10, 0.08, press * ink)
	layer.draw_texture_rect(_seal_tex, Rect2(at - Vector2(s, s) * 0.5, Vector2(s, s)), false, tint)
