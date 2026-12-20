class_name Map3DHudLandmarks
extends Map3DHudPiece
## HEIGHTS' high and low points on the 3D map's HUD (spec
## 2026-09-19-map3d-heights §4), over the kingdom names. Its look is edited
## on the node.

## At/above this camera distance only lod-0 landmarks are marked; at/above
## `lod_mid_view_m` lod 2 is left off.
@export var lod_far_view_m := 60000.0
@export var lod_mid_view_m := 20000.0
## A mark's triangle height and the metres beside it, design px (constant on
## screen).
@export var mark_px := 11.0
@export var font_px := 14

## marks()' cut and the pose it was cut for (see there).
var _cache: Array = []
var _key: Array = []


## The high and low points shown now, in design px, biggest first: those
## whose lod the camera's distance allows, before the camera and on screen,
## none overlapping a settlement dot, a regiment counter, the legend or a
## bigger mark.
## [] off HEIGHTS.
func marks() -> Array:
	if not bound() or not src.mode.heat_on():
		return []
	# ~1.5 ms a call (the settlement dots dominate) and asked up to three
	# times a frame — HUD draw, hover, click — so it is cut once per camera
	# pose (Task 7 bench): the pose, the view's size, whether the counters
	# are shown and the date (regiments) key it.
	var st := src.game.state()
	var key := [cam.camera.global_transform, cam.view_size, cam.viewport_px_scale(),
		src.mode.military, st.tick if st != null else 0, st.day if st != null else 0]
	if key == _key:
		return _cache
	_cache = _cut()
	_key = key
	return _cache


func _cut() -> Array:
	var repo := ctx.repo
	var camera := cam.camera
	var max_lod := 2
	if cam.distance >= lod_far_view_m:
		max_lod = 0
	elif cam.distance >= lod_mid_view_m:
		max_lod = 1
	var s := cam.viewport_px_scale()
	var px := mark_px
	var font := UiPalette.display_font()
	var frame := Rect2(Vector2.ZERO, cam.view_size)
	var taken: Array = cam.settlement_rects()
	var armies := sibling("Armies") as Map3DHudArmies
	if armies != null:
		for a: ArmyMark in armies.markers():
			taken.append(a.rect)
	taken.append_array(hud().armies().unit_rects().values())  # the regiment pieces
	var legend := sibling("HeatLegend") as Map3DHudHeatLegend
	if legend != null:
		taken.append(legend.rect())
	var out: Array = []
	for m: Dictionary in Elevation.landmarks(repo):
		if int(m["lod"]) > max_lod:
			continue
		var ground := ctx.pack_ground(m["pos"])
		if camera.is_position_behind(ground):
			continue
		var p := camera.unproject_position(ground) / s
		if not frame.has_point(p):
			continue
		var text := "%d m" % int(m["metres"])
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x \
			if font != null else 0.0
		var tall := maxf(px, float(font_px))
		var rect := Rect2(p - Vector2(px * 0.5, tall * 0.5), Vector2(px + 4.0 + tw, tall))
		# the whole mark and its height inside the view: a "15" cut by the edge
		# (or under the council tab) reads as a wrong number (Task 7 look pass)
		if not frame.encloses(rect):
			continue
		var clear := true
		for r: Rect2 in taken:
			if r.intersects(rect):
				clear = false
				break
		if not clear:
			continue
		taken.append(rect)
		var mark := Map3DLandmarkMark.new()
		mark.cell = int(m["cell"])
		mark.kind = String(m["kind"])
		mark.pos = p
		mark.rect = rect
		mark.text = text
		out.append(mark)
	return out


## A triangle up (high) or down (low) on a pale halo, the height beside it.
func _draw() -> void:
	if not bound():
		return
	var list := marks()
	if list.is_empty():
		return
	var repo := ctx.repo
	var px := mark_px
	var font := UiPalette.display_font()
	var halo := Color((get_parent() as Map3DHud).halo_color, 1.0)
	var text_ink := MapPalette.named(repo, "landmark_text")
	var high_ink := MapPalette.named(repo, "landmark_high")
	var low_ink := MapPalette.named(repo, "landmark_low")
	for mk: Map3DLandmarkMark in list:
		var p := mk.pos
		var h := px * 0.5
		var high := mk.kind == "high"
		var tri := PackedVector2Array([p + Vector2(0, -h), p + Vector2(h, h), p + Vector2(-h, h)]) \
			if high else PackedVector2Array([p + Vector2(0, h), p + Vector2(-h, -h), p + Vector2(h, -h)])
		draw_colored_polygon(tri, high_ink if high else low_ink)
		draw_polyline(tri + PackedVector2Array([tri[0]]), halo, 1.5, true)
		if font != null:
			var at := p + Vector2(h + 3.0, font_px * 0.35)
			DrawText.halo(self, font, at, mk.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				font_px, 3, halo)
			DrawText.line(self, font, at, mk.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				font_px, text_ink)
