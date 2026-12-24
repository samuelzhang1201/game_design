class_name Map3DHudBadges
extends Map3DHudPiece
## MANORS' output badges on the 3D map's HUD (ManorBadges), over the kingdom names.

var _drawn := 0
## badges()' cut and the pose it was cut for (see there).
var _cache: Array = []
var _key: Array = []


## The working manors (MapEconomy.manors) before the camera whose settlement
## passes the town LOD rule (MapObjects.min_burg_pop_for_scale) at the scale it is SEEN at (screen px
## per pack px at its own distance), in design px, biggest producer first;
## a badge that would overlap a bigger one is left off. [] off the theme.
func badges() -> Array:
	if not bound() or src.mode.theme != "manors":
		return []
	# Asked twice a frame while the pointer moves under MANORS — the HUD's draw
	# and Map3DPicker.pick_at — so it is cut once per camera pose, exactly as
	# Map3DHudLandmarks.marks() is. Same key shape:
	# the pose, the view's size, the render scale, the layer's own switch and
	# the date (the ledger's output moves with the month).
	var st := src.game.state()
	var key := [cam.camera.global_transform, cam.view_size, cam.viewport_px_scale(),
		src.mode.theme, st.tick if st != null else 0, st.day if st != null else 0]
	if key == _key:
		return _cache
	_cache = _cut()
	_key = key
	return _cache


func _cut() -> Array:
	var repo := ctx.repo
	var camera := cam.camera
	var s := cam.viewport_px_scale()
	var m_per_pack := float(ctx.meta.get("m_per_px", 50.0))
	var fov := repo.bal("map3d_fov_deg")
	var h := maxf(cam.view_size.y, 1.0)
	var eye := camera.global_position
	var frame := Rect2(Vector2.ZERO, cam.view_size).grow(repo.bal("map_manor_badge_px") * 2.0)
	var all := MapEconomy.manors(repo)
	var out: Array = []
	for id: int in _open_manors():
		var m: Dictionary = all[id]
		var ground := ctx.cell_ground(id)
		if camera.is_position_behind(ground):
			continue
		var center := camera.unproject_position(ground) / s
		if not frame.has_point(center):
			continue
		var seen := m_per_pack / Map3DGeometry.metres_per_pixel(eye.distance_to(ground), fov, h)
		var min_pop := MapObjects.min_burg_pop_for_scale(repo, seen)
		var burg := ""
		for code: String in m["burgs"]:
			if MapObjects.burg_visible(repo.burgs[code], min_pop):
				burg = code
				break
		if burg == "":
			continue
		var badge := ManorBadge.new()
		badge.cell = id
		badge.burg = burg
		badge.good = String(m["good"])
		badge.units = float(m["units"])
		badge.center = center
		out.append(badge)
	out.sort_custom(func(a: ManorBadge, b: ManorBadge) -> bool:
		if a.units == b.units:
			return a.cell < b.cell
		return a.units > b.units)
	var target_scale := m_per_pack / cam.metres_per_pixel()
	return ManorBadges.place(repo, out, target_scale >= repo.bal("map_manor_label_min_scale"))


## The working manors that may wear a badge: a badge is a true output figure, so
## only land the crown sees in full has one (Intel.level). No move of the camera
## changes that: asked once a kernel revision, not once a pose.
func _open_manors() -> Array:
	return src.game.per_revision(&"badge_manors_dev" if Intel.dev_all else &"badge_manors", func() -> Array:
		var repo := ctx.repo
		var state := src.game.state()
		return MapEconomy.manors(repo).keys().filter(func(id: int) -> bool:
			return Intel.level(repo, state, MapTarget.manor(id)) == "full"))


func drawn_count() -> int:
	return _drawn


func _draw() -> void:
	if not bound():
		return
	var list := badges()
	_drawn = list.size()
	ManorBadges.draw(self, ctx.repo, list)
