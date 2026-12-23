class_name BattlePanel
extends Control
## A battle's question (BattleEvents): its picture, its scene and the authored choices, each with its
## cost and why it is refused. It stands until one is chosen.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal decision_selected(token: String, choice: String)
## The view as it was handed over, its messages not yet worded.
var _handed: Dictionary = {}
var _decision: Dictionary = {}

func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	for index: int in %Choices.get_child_count():
		get_node("%%Choice%d" % (index + 1)).pressed.connect(_choose.bind(index))

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open question in the current language.
func reword() -> void:
	if visible:
		show_view(_handed)

func show_view(view: Dictionary) -> void:
	_handed = view
	# the battle view holds messages: worded once here
	_decision = Words.worded(session.kernel.data, session.kernel.state, view.get("decision", {}))
	%Title.text = String(_decision.get("title", Words.say(session.kernel.data, session.kernel.state, "ui.battle.decision")))
	%Summary.text = String(_decision.get("scene", ""))
	var path := GameArt.path(GameArt.BATTLE_EVENTS, String(_decision.get("art_key", "")))
	%Illustration.texture = load(path) if path != "" else null
	for index: int in %Choices.get_child_count():
		var button: Button = get_node("%%Choice%d" % (index + 1))
		var options: Array = _decision.get("options", [])
		button.get_parent().visible = index < options.size()
		if index >= options.size(): continue
		var row: Dictionary = options[index]
		var gold := int(row.get("gold", 0))
		button.text = Words.text(session.kernel.data, session.kernel.state, row["label"]) if gold == 0 \
			else Words.say(session.kernel.data, session.kernel.state, "ui.battle.choice_gold", {"choice": row["label"], "gold": gold})
		var detail: Label = get_node("%%ChoiceDetails%d" % (index + 1))
		detail.text = Words.text(session.kernel.data, session.kernel.state, row.get("effects_text", ""))
		var why := Words.text(session.kernel.data, session.kernel.state, row.get("reason", ""))
		button.disabled = why != "" or not bool(row.get("legal", true))
		if why != "": detail.text += "\n" + why
	%Status.text = ""
	show()

func _choose(index: int) -> void:
	var options: Array = _decision.get("options", [])
	if index < options.size() and bool(options[index].get("legal", true)) and not Words.refuses(options[index].get("reason", "")):
		decision_selected.emit(String(_decision["token"]), String(options[index]["id"]))

func show_result(result: Dictionary) -> void:
	%Status.text = Words.text(session.kernel.data, session.kernel.state, result.get("reason", result.get("error", Words.say(session.kernel.data, session.kernel.state, "ui.battle.order_issued"))))
