extends RefCounted
## Measures what stands on the screen, in design px, for tools/screens/screen_sizes.gd: text cut off or
## running over its neighbour, controls outside the window, cut by the box that holds them, too
## small to press or lying under something else, and lists that do not scroll to their end.

const SLACK := 1.5  ## px a rounding may leave
const DRAWN := 4.0  ## px a drawn line may pass its box: the room for a descender
const PRESS := 16.0  ## the least side of a button
const OVERLAP := Vector2(3.0, 4.0)  ## how deep two texts must lie in each other
## The map's own lettering: names that lie where the land does, edge of the screen or not.
const MAP_LETTERS := ["Labels", "Landmarks", "Armies", "Badges", "ManorBars", "Ruler", "Couriers"]
const CRAWL := "CrawlLabel"  ## the news, which runs through its box

var __root: Control
var __win: Rect2
var out: Array[String] = []  ## what was found: "KIND  node  detail"


func _init(root: Control) -> void:
	__root = root


## Everything visible now. `drawn` is DrawText.places, heard in the frames before.
func look(drawn: Dictionary) -> Array[String]:
	out.clear()
	__win = __root.get_viewport().get_visible_rect()
	var texts: Array = []  # [overlay, node, ink rect, text]
	for n: Node in __root.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or c.get_viewport() != __root.get_viewport() or __alpha(c) < 0.05:
			continue
		if c is ScrollContainer:
			__scrolls(c as ScrollContainer)
		var text := __text(c)
		var button := c as BaseButton
		var spoken := text.strip_edges() != ""
		if not spoken and button == null and not (c is LineEdit or c is Tree or c is ItemList):
			continue
		var rect := __place(c, Rect2(Vector2.ZERO, c.size))
		var clip := __clip(c)
		var ink := rect
		if spoken:
			ink = __place(c, __ink(c, text))
			__cut(c, text)
		var seen: Rect2 = clip[0]
		var whole := ink if spoken and button == null else rect
		if not clip[1] and not seen.intersects(whole) and __win.encloses(seen):
			__say("GONE", c, "'%s' %s outside its box %s" % [text.left(50), whole, seen])
			continue
		if not clip[1] and not c.name == CRAWL:   # nothing can bring it in
			if not __in(__win, whole):
				__say("OUT", c, "'%s' %s of the window %s" % [text.left(50), whole, __win.size])
			elif not __in(seen, whole):
				__say("CLIPPED", c, "'%s' %s by %s" % [text.left(50), whole, seen])
		if button != null and not button.disabled and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			if minf(rect.size.x, rect.size.y) < PRESS:
				__say("SMALL", c, "'%s' %s" % [text.left(50), rect.size])
			if seen.intersection(__win).grow(-1.0).has_point(rect.get_center()):
				__covered(c, rect.get_center(), text)
		if spoken:
			var shown := ink.intersection(seen).intersection(__win)
			if shown.size.x > 1.0 and shown.size.y > 1.0:
				texts.append([__overlay(c), c, shown, text])
	for text: String in drawn:
		var ci: Variant = drawn[text][0]
		if not is_instance_valid(ci) or not (ci as CanvasItem).is_visible_in_tree() or (ci as CanvasItem).get_viewport() != __root.get_viewport():
			continue
		if String((ci as Node).name) in MAP_LETTERS or text.strip_edges() == "":
			continue
		var at := (ci as CanvasItem).get_global_transform_with_canvas() * (drawn[text][1] as Rect2)
		var clip := __clip(ci)
		if not clip[1] and not __in(__win, at):
			__say("OUT", ci, "drawn '%s' %s" % [text.left(50), at])
		elif ci is Control and not clip[1] and not __in(__place(ci, Rect2(Vector2.ZERO, (ci as Control).size)).grow(DRAWN), at):
			__say("CUT", ci, "drawn '%s' %s runs out of its %s" % [text.left(50), at, __place(ci, Rect2(Vector2.ZERO, (ci as Control).size))])
		var shown := at.intersection(clip[0])
		if shown.has_area():
			texts.append([__overlay(ci), ci, shown, text])
	__overlaps(texts)
	return out


func __say(kind: String, n: Node, what: String) -> void:
	out.append("%s\t%s\t%s" % [kind, __path(n), what.replace("\n", " / ")])


## The node's path, without the names the engine numbers.
func __path(n: Node) -> String:
	return RegEx.create_from_string("@(\\w+)@\\d+").sub(String(__root.get_path_to(n)), "$1", true)


func __alpha(c: CanvasItem) -> float:
	var a := c.self_modulate.a
	var up: Node = c
	while up is CanvasItem:
		a *= (up as CanvasItem).modulate.a
		up = up.get_parent()
	return a


func __place(c: CanvasItem, r: Rect2) -> Rect2:
	return c.get_global_transform_with_canvas() * r


func __in(outer: Rect2, inner: Rect2) -> bool:
	return outer.grow(SLACK).encloses(inner)


func __overlay(n: Node) -> Node:
	while n.get_parent() != null and n.get_parent() != __root:
		n = n.get_parent()
	return n


## [what the boxes above `c` let through, whether one of them scrolls].
func __clip(c: CanvasItem) -> Array:
	var seen := __win.grow(100000.0)
	var scrolls := false
	var up: Node = c.get_parent()
	while up is CanvasItem and up != __root:
		if up is Control and ((up as Control).clip_contents or up is ScrollContainer):
			seen = seen.intersection(__place(up, Rect2(Vector2.ZERO, (up as Control).size)))
			scrolls = scrolls or up is ScrollContainer
		up = up.get_parent()
	return [seen, scrolls]


func __text(c: Control) -> String:
	if c is Button and c.get_theme_color("font_color").a < 0.05:
		return ""   # a picture that keeps its words for its name
	if c is Label or c is Button or c is LineEdit:
		return String(c.get("text"))
	if c is RichTextLabel:
		return (c as RichTextLabel).get_parsed_text()
	return ""


## Where the letters stand in the control, near enough: a block as wide as its longest line.
func __ink(c: Control, text: String) -> Rect2:
	var box := Rect2(Vector2.ZERO, c.size)
	if c is Label:
		var l := c as Label
		var font := l.label_settings.font if l.label_settings != null and l.label_settings.font != null else l.get_theme_font("font")
		var px := l.label_settings.font_size if l.label_settings != null else l.get_theme_font_size("font_size")
		var shown := text.to_upper() if l.uppercase else text
		var w := font.get_multiline_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var h := l.get_line_count() * l.get_line_height() * 1.0
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			w = minf(w, c.size.x)
		if l.max_lines_visible >= 0 or l.clip_text or l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			w = minf(w, c.size.x)
			h = minf(h, c.size.y)
		var x := 0.0
		match l.horizontal_alignment:
			HORIZONTAL_ALIGNMENT_CENTER: x = (c.size.x - w) * 0.5
			HORIZONTAL_ALIGNMENT_RIGHT: x = c.size.x - w
		var y := 0.0
		match l.vertical_alignment:
			VERTICAL_ALIGNMENT_CENTER: y = (c.size.y - h) * 0.5
			VERTICAL_ALIGNMENT_BOTTOM: y = c.size.y - h
		return Rect2(x, y, w, h)
	if c is Button:
		var pad := c.get_theme_stylebox("normal")
		return box.grow_individual(-pad.get_margin(SIDE_LEFT), 0.0, -pad.get_margin(SIDE_RIGHT), 0.0)
	if c is RichTextLabel and not (c as RichTextLabel).scroll_active:
		return Rect2(Vector2.ZERO, Vector2(c.size.x, (c as RichTextLabel).get_content_height()))
	return box


func __cut(c: Control, text: String) -> void:
	if c is Label:
		var l := c as Label
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			if l.get_visible_line_count() < l.get_line_count() and l.visible_characters < 0:
				__say("CUT", c, "%d of %d lines '%s'%s" % [l.get_visible_line_count(), l.get_line_count(), text.left(60), __tip(c, text)])
		elif l.clip_text or l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			var font := l.label_settings.font if l.label_settings != null and l.label_settings.font != null else l.get_theme_font("font")
			var px := l.label_settings.font_size if l.label_settings != null else l.get_theme_font_size("font_size")
			var w := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			if w > c.size.x + SLACK:
				__say("CUT", c, "%d px in %d '%s'%s" % [w, c.size.x, text.left(60), __tip(c, text)])
	elif c is Button:
		var b := c as Button
		if b.clip_text or b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			var need := b.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x \
				+ b.get_theme_stylebox("normal").get_minimum_size().x + __icon(b)
			if need > c.size.x + SLACK and b.autowrap_mode == TextServer.AUTOWRAP_OFF:
				__say("CUT", c, "%d px in %d '%s'%s" % [need, c.size.x, text.left(60), __tip(c, text)])
	elif c is RichTextLabel:
		var r := c as RichTextLabel
		if not r.scroll_active and r.get_content_height() > c.size.y + SLACK and r.visible_characters < 0:
			__say("CUT", c, "%d px high in %d '%s'" % [r.get_content_height(), c.size.y, text.left(60)])


## The width a button's icon takes, no wider than its theme lets it.
func __icon(b: Button) -> float:
	if b.icon == null or b.expand_icon:
		return 0.0
	var most := b.get_theme_constant("icon_max_width")
	return float(mini(b.icon.get_width(), most) if most > 0 else b.icon.get_width()) + b.get_theme_constant("h_separation")


func __tip(c: Control, text: String) -> String:
	return " (whole in its tooltip)" if c.tooltip_text.contains(text) else ""


## A list whose end the wheel cannot reach, or whose own box is partly off the screen.
func __scrolls(s: ScrollContainer) -> void:
	var box := __place(s, Rect2(Vector2.ZERO, s.size))
	var clip: Array = __clip(s)
	if not clip[1] and not __in(__win.intersection(clip[0]), box):
		__say("LIST", s, "its box %s is partly outside %s" % [box, __win.intersection(clip[0])])
	for child: Node in s.get_children():
		var c := child as Control
		if c == null or not c.visible or c is ScrollBar:
			continue
		if c.size.y > s.size.y + SLACK and s.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			__say("LIST", s, "%d px high in %d and no scroll" % [c.size.y, s.size.y])
		if c.size.x > s.size.x + SLACK and s.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			__say("LIST", s, "%d px wide in %d and no scroll" % [c.size.x, s.size.x])
		if s.size.y < 40.0 and c.size.y > s.size.y + SLACK:
			__say("LIST", s, "%d px high shown through %d" % [c.size.y, s.size.y])


## What the pointer finds at the middle of a button, when it is not the button.
func __covered(c: Control, at: Vector2, text: String) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	__root.get_viewport().push_input(e, true)
	var top := __root.get_viewport().gui_get_hovered_control()
	# what lies over the whole screen covers it by right, and so does another overlay
	if top != null and __in(__place(top, Rect2(Vector2.ZERO, top.size)), __win):
		return
	if top != null and top != c and not c.is_ancestor_of(top) and __overlay(top) == __overlay(c):
		__say("COVERED", c, "'%s' by %s" % [text.left(40), __path(top)])


func __overlaps(texts: Array) -> void:
	for i in texts.size():
		for j in range(i + 1, texts.size()):
			if texts[i][0] != texts[j][0]:
				continue
			var a: Node = texts[i][1]
			var b: Node = texts[j][1]
			if a == b and a is Control and not __text(a).is_empty():
				continue
			var both := (texts[i][2] as Rect2).intersection(texts[j][2])
			if both.size.x > OVERLAP.x and both.size.y > OVERLAP.y and not __hidden(a, b, both) and not __hidden(b, a, both):
				__say("OVERLAP", a, "'%s' with %s '%s' by %s" % [String(texts[i][3]).left(40), __path(b), String(texts[j][3]).left(40), both.size])


## Whether `lower`'s text at `at` lies under a sheet that `upper` stands on.
func __hidden(lower: Node, upper: Node, at: Rect2) -> bool:
	if not upper.is_greater_than(lower):
		return false
	var up := upper
	while up != null and up != __root and not up.is_ancestor_of(lower):
		if (up is Panel or up is PanelContainer or up is ColorRect or up is TextureRect or up is NinePatchRect) and __place(up, Rect2(Vector2.ZERO, (up as Control).size)).encloses(at):
			return true
		up = up.get_parent()
	return false
