class_name MissiveReportPopup
extends Control
## A spy's report: centred over the
## map, the spy's painting (hidden until installed) and his
## report; Seal closes it and hands its rect to the envelope flight.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal sealed(from: Rect2)

## The letter it shows.
var _letter: Dictionary = {}


func _enter_tree() -> void:
	session = Session.of(self)


## The dialog's look is scenes/panels/missive_report_popup.tscn (the letter's
## parchment, report_letter.tres; the title face; Seal a Command).
func _ready() -> void:
	%Seal.pressed.connect(func() -> void:
		var r: Rect2 = %Window.get_global_rect()
		visible = false
		sealed.emit(r))


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The report in the current language.
func reword() -> void:
	if visible:
		open(_letter)


## Centres the dialog over `map_rect` (the active screen's map panel, in
## global coordinates) instead of the whole window. The popup itself keeps filling the window — Dim still darkens
## everything — only the CenterContainer that places Window is bound to the
## map panel's own rect; ShellReports calls this right before open().
func center_on(map_rect: Rect2) -> void:
	%Center.anchor_left = 0.0
	%Center.anchor_top = 0.0
	%Center.anchor_right = 0.0
	%Center.anchor_bottom = 0.0
	var local := map_rect.position - global_position
	%Center.position = local
	%Center.size = map_rect.size


func open(m: Dictionary) -> void:
	_letter = m
	%ReportTitle.text = Words.text(session.kernel.data, session.kernel.state, m["title"])
	%ReportMeta.text = "%s · %s" % [Words.text(session.kernel.data, session.kernel.state, Calendar.date_of_day(int(m["day"]))), Words.say(session.kernel.data, session.kernel.state, "ui.missive.column." + String(m["column"]))]
	for c in %ReportFacts.get_children():
		c.queue_free()
	for f: Dictionary in m["facts"]:
		var l := Label.new()
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.text = "%s: %s" % [Words.text(session.kernel.data, session.kernel.state, f["label"]), Words.text(session.kernel.data, session.kernel.state, Intel.text_of(f))]
		%ReportFacts.add_child(l)
	var tex := GameArt.table(GameArt.COURIER_PAINTINGS).of("spy") as Texture2D
	%Painting.texture = tex
	%Painting.visible = tex != null
	visible = true


func seal_button() -> Button:
	return %Seal
