class_name LedgerOrderMenu
extends PopupMenu
## The LEDGER's right-click orders: one row per
## data/ledger/ledger_actions.csv row, its gold cost written beside it. PopupMenu
## hides BEFORE it emits id_pressed, so the node and rows are kept past the
## hide and replaced only by the next open.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal chosen(node_id: String, order: LedgerOrder)

var _node := ""
var _rows: Array[LedgerOrder] = []


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	id_pressed.connect(func(id: int) -> void:
		if id >= 0 and id < _rows.size():
			chosen.emit(_node, _rows[id]))


func open_for(node_id: String, rows: Array[LedgerOrder], at: Vector2) -> void:
	_node = node_id
	_rows = rows
	clear()
	for i in rows.size():
		var order := rows[i]
		add_item(Words.text(session.kernel.data, session.kernel.state, Ledger.line_of(session.kernel.data, session.kernel.state, order, node_id)), i)
		var hint := Words.text(session.kernel.data, session.kernel.state, Ledger.hint_of(session.kernel.data, session.kernel.state, order, node_id))
		if hint != "":
			set_item_tooltip(i, hint)
	popup_on_parent(Rect2i(Vector2i(at.round()), Vector2i(1, 1)))
