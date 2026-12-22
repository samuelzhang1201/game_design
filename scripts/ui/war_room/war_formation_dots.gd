class_name WarFormationDots
extends Control
## The folio's formation diagram: one ink
## dot per figure of the regiment's strength tier (data/army/army_formations.csv),
## the front marked above the first rank.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session


func _enter_tree() -> void:
	session = Session.of(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		queue_redraw()   # its word in the language chosen


func _draw() -> void:
	if not has_meta("figures") or session.kernel.data == null:
		return
	var n := int(get_meta("figures"))
	var gap := session.kernel.data.bal("war_formation_dot_gap_px")
	var radius := session.kernel.data.bal("war_formation_dot_r_px")
	var ink: Color = session.kernel.data.war_palette["ink"]
	var rubric: Color = session.kernel.data.war_palette["rubric"]
	for row: Dictionary in session.kernel.data.army_formations:
		if int(row["figures"]) != n:
			continue
		var top := INF
		for s: Vector2 in deployment_slots():
			var at := size * 0.5 + s * gap   # slots: x to the right, z toward the rear (down the page)
			draw_circle(at, radius, ink)
			top = minf(top, at.y)
		var font := UiPalette.role_font("header")
		var px := int(session.kernel.data.bal("war_formation_label_px"))
		var word := Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.front")
		var w := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		DrawText.line(self, font, Vector2((size.x - w) * 0.5, top - session.kernel.data.bal("war_formation_label_gap_px")),
			word, HORIZONTAL_ALIGNMENT_LEFT, -1, px, rubric)
		return

func deployment_slots() -> Array:
	var n := int(get_meta("figures", 0))
	if session.kernel.data != null:
		for row: Dictionary in session.kernel.data.army_formations:
			if int(row["figures"]) == n:
				return row["slots"]
	return []
