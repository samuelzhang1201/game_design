class_name ScrollFade
extends Control
## The sign that a scroll goes on below: while more of it lies under its foot, its last
## `ui_card_scroll_fade_px` fade into the ground it lies on (UiPalette.card_ground: the leather,
## or the paper a node above names in its `paper_ground`). It stands beside the scroll, not in it,
## under a parent that lies over the card, and is placed each frame.

@export var scroll: ScrollContainer


func _process(_delta: float) -> void:
	var depth := UiPalette.data().bal("ui_card_scroll_fade_px")
	var bar := scroll.get_v_scroll_bar()
	var more := bar.visible and scroll.scroll_vertical < int(bar.max_value - bar.page) - 1
	visible = depth > 0.0 and more and scroll.is_visible_in_tree()
	if not visible:
		return
	# through the parent's own transform, so it lies right on a card drawn at any scale
	var over: Control = get_parent()
	var at: Vector2 = over.get_global_transform().affine_inverse() * scroll.get_global_transform() \
		* Vector2(0.0, scroll.size.y - depth)
	var room := Vector2(scroll.size.x - bar.size.x, depth)
	if position != at or size != room:
		position = at
		size = room
		queue_redraw()


func _draw() -> void:
	var solid := UiPalette.card_ground(self)
	var clear := Color(solid, 0.0)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]),
		PackedColorArray([clear, clear, solid, solid]))
