class_name Map3DGeometry
extends RefCounted
## The 3D map's pure maths (no nodes, tested headless): pack px <-> world
## metres, and the camera rig — a target on the ground, a distance, a yaw
## and a pitch that tilts from oblique up close to near top-down far out,
## the way a campaign map reads. World axes: pack x is +X, pack y (south) is
## +Z, up is +Y; yaw 0 looks north.
##
## `world` is the scene's metadata written by tools/map3d/build_terrain.gd:
## {m_per_px, pack_origin: [x, z], pack_px: [w, h]}.


## World XZ (metres) of a pack pixel.
static func pack_to_world(world: Dictionary, px: Vector2) -> Vector2:
	var o: Array = world["pack_origin"]
	return Vector2(float(o[0]), float(o[1])) + px * float(world["m_per_px"])


## Pack pixel of a world XZ.
static func world_to_pack(world: Dictionary, xz: Vector2) -> Vector2:
	var o: Array = world["pack_origin"]
	return (xz - Vector2(float(o[0]), float(o[1]))) / float(world["m_per_px"])


## Every world XZ of a dictionary as its pack pixel, keyed the same. The WAR
## ROOM's pieces stand where the 3D map DRAWS each regiment:
## Map3DView.unit_pack_positions steps the units layer at no time passed
## first, so a view put away under the room answers where it WILL draw each
## piece the moment it is shown again at this share of the day.
static func world_to_pack_all(world: Dictionary, xz_by_key: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in xz_by_key:
		out[k] = world_to_pack(world, xz_by_key[k])
	return out


## The pack's whole canvas in world XZ.
static func world_bounds(world: Dictionary) -> Rect2:
	var p: Array = world["pack_px"]
	return Rect2(pack_to_world(world, Vector2.ZERO),
		Vector2(float(p[0]), float(p[1])) * float(world["m_per_px"]))


## The rig's target kept on the map.
static func clamp_target(xz: Vector2, bounds: Rect2) -> Vector2:
	return Vector2(clampf(xz.x, bounds.position.x, bounds.end.x),
		clampf(xz.y, bounds.position.y, bounds.end.y))


## The distance after `steps` wheel notches (negative is in), each a factor.
static func zoomed(distance: float, steps: int, factor: float, min_d: float, max_d: float) -> float:
	return clampf(distance * pow(factor, steps), min_d, max_d)


## The distance times a gesture's `factor`, clamped (a pinch is not a notch).
static func zoomed_by(distance: float, factor: float, min_d: float, max_d: float) -> float:
	return clampf(distance * factor, min_d, max_d)


## The rig's new target when the distance goes from `old_d` to `new_d` and
## the ground point `anchor` (the one under the pointer) must stay put: the
## view scales about the anchor, so every offset from it scales by new/old.
static func zoom_about(target: Vector2, anchor: Vector2, old_d: float, new_d: float) -> Vector2:
	if old_d <= 0.0:
		return target
	return anchor + (target - anchor) * (new_d / old_d)


## The tilt at a distance: `near_deg` at min_d, `far_deg` at max_d, on a log
## scale so every wheel notch turns the view by the same amount.
static func pitch_for(distance: float, min_d: float, max_d: float, near_deg: float, far_deg: float) -> float:
	var t := 0.0
	if max_d > min_d:
		t = clampf(log(distance / min_d) / log(max_d / min_d), 0.0, 1.0)
	return lerpf(near_deg, far_deg, t)


## The larger of `a` and `b`, one passing into the other without a bend while they are less than `band` apart.
static func smooth_max(a: float, b: float, band: float) -> float:
	var near := maxf(band - absf(a - b), 0.0) / maxf(band, 0.001)
	return maxf(a, b) + near * near * band * 0.25


## The camera's transform: `distance` back from the target along the view,
## turned by `yaw_deg` about +Y and tilted by `pitch_deg` (negative looks down).
static func pose(target: Vector3, distance: float, yaw_deg: float, pitch_deg: float) -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Basis(Vector3.RIGHT, deg_to_rad(pitch_deg))
	return Transform3D(basis, target + basis.z * distance)


## Ground metres under one screen pixel at the target, for a view `fov_deg`
## tall over `view_height_px`.
static func metres_per_pixel(distance: float, fov_deg: float, view_height_px: float) -> float:
	return 2.0 * distance * tan(deg_to_rad(fov_deg) * 0.5) / maxf(view_height_px, 1.0)


## The circle round `points`: the middle of their bounds (x, y) and the farthest of them from it (z).
static func circle_round(points: Array[Vector2]) -> Vector3:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for p in points:
		bounds = bounds.expand(p)
	var middle := bounds.get_center()
	var reach := 0.0
	for p in points:
		reach = maxf(reach, middle.distance_to(p))
	return Vector3(middle.x, middle.y, reach)


## How far the camera stands for a circle on the ground of `radius` metres round its target to fill
## `share` of the shorter side of a view `fov_deg` tall, whatever the yaw.
static func distance_to_frame(radius: float, fov_deg: float, view_size: Vector2, share: float) -> float:
	var across := minf(1.0, view_size.x / maxf(view_size.y, 1.0))
	return radius / maxf(tan(deg_to_rad(fov_deg) * 0.5) * across * share, 0.001)


## The farthest the camera may sit while its SCALE BAR still reads at or
## under `max_units` of the pack's own measure. The bar lands on MapGeometry.nice_step's 1-2-5 ladder,
## so a cap of 150 km prints as 100 km: the distance returned is the one just
## under the next rung (200). INF when there is nothing to measure, so a
## caller can min() it with its own ceiling.
static func distance_for_scale(max_units: float, units_per_metre: float, bar_max_px: float,
		fov_deg: float, view_height_px: float) -> float:
	if max_units <= 0.0 or units_per_metre <= 0.0 or bar_max_px <= 0.0:
		return INF
	return distance_for_span(rung_above(max_units) * 0.999, units_per_metre, bar_max_px,
		fov_deg, view_height_px)


## The camera distance at which `bar_max_px` of screen spans `units` of the
## pack's own measure — the scale bar's full run.
static func distance_for_span(units: float, units_per_metre: float, bar_max_px: float,
		fov_deg: float, view_height_px: float) -> float:
	return units / bar_max_px / units_per_metre * maxf(view_height_px, 1.0) \
		/ (2.0 * tan(deg_to_rad(fov_deg) * 0.5))


## How a zoom is named: by the SCALE BAR, not the height — the camera distance at which the bar's full run
## (map_scale_bar_max_px) spans `units` of the pack's measure, so the bar
## reads the 1-2-5 rung at or under it (25 -> "20 km"; 50 -> "50 km").
static func distance_for_bar(repo: DataRepository, meta: Dictionary, units: float,
		view_height_px: float) -> float:
	return distance_for_span(units, map_units_per_metre(repo.map_info, meta),
		repo.bal("map_scale_bar_max_px"), repo.bal("map3d_fov_deg"), view_height_px)


## The smallest 1-2-5 rung strictly above `v` (150 -> 200, 200 -> 500).
static func rung_above(v: float) -> float:
	if v <= 0.0:
		return 0.0
	var base: float = pow(10.0, floor(log(v) / log(10.0)))
	for step: float in [1.0, 2.0, 5.0, 10.0]:
		if base * step > v:
			return base * step
	return base * 10.0


## The farthest the rig may actually sit: `zoom_max_m`, or nearer still if
## the scale bar cap binds (Map3DCameraRig.max_distance's own maths, pulled
## out pure so anything that needs the reachable ceiling — the settlement
## dot's near threshold included — can compute it without a rig). Before a
## view has a size (view_height_px <= 1) there is no bar to read, so only
## the flat ceiling applies.
static func zoom_ceiling_m(zoom_max_m: float, max_units: float, units_per_metre: float,
		bar_max_px: float, fov_deg: float, view_height_px: float) -> float:
	if view_height_px <= 1.0:
		return zoom_max_m
	return minf(zoom_max_m, distance_for_scale(max_units, units_per_metre, bar_max_px,
		fov_deg, view_height_px))


## A value counted DOWN `share` of the way from `ceiling` toward `bottom`:
## share 0 returns `ceiling`, 1 returns `bottom`. Pure and generic on purpose,
## so its name cannot be mistaken for settlement_dot_min_view_m below, which is
## the one settlement-specific reader.
static func threshold_from_share(ceiling: float, bottom: float, share: float) -> float:
	return ceiling - share * (ceiling - bottom)


## The settlement dot's near threshold in world metres: the farthest
## map3d_dot_min_view_share of the RIGHT-NOW reachable range
## (zoom_ceiling_m, which depends on `meta` and the view's own height
## through the scale bar cap) counted down toward map3d_zoom_min_m. The one
## place this is computed — Map3DCameraView.settlement_rects() and
## Map3DLayerSettlements (build and apply_scale, the latter because a resize
## changes the ceiling) all call this, rather than each other.
static func settlement_dot_min_view_m(repo: DataRepository, meta: Dictionary,
		view_height_px: float) -> float:
	var ceiling := zoom_ceiling_m(repo.bal("map3d_zoom_max_m"), repo.bal("map3d_zoom_max_scale"),
		map_units_per_metre(repo.map_info, meta), repo.bal("map_scale_bar_max_px"),
		repo.bal("map3d_fov_deg"), view_height_px)
	return threshold_from_share(ceiling, repo.bal("map3d_zoom_min_m"),
		repo.bal("map3d_dot_min_view_share"))


## How far the target moves when the mouse drags the ground by `screen_delta`:
## the ground follows the mouse, so the target moves the other way.
static func pan_delta(screen_delta: Vector2, m_per_px: float, yaw_deg: float) -> Vector2:
	var yaw := deg_to_rad(yaw_deg)
	var right := Vector2(cos(yaw), -sin(yaw))
	var forward := Vector2(-sin(yaw), -cos(yaw))
	return (-right * screen_delta.x + forward * screen_delta.y) * m_per_px


## Where a ray from `origin` along `dir` meets the ground `height_fn(xz)`,
## or null when it looks up. The ground is found by meeting the plane at the
## height under the last guess, again and again: it settles wherever the
## ground is less steep than the ray, which a campaign camera always is.
static func ground_hit(origin: Vector3, dir: Vector3, height_fn: Callable,
		iterations: int = 12) -> Variant:
	if dir.y >= -0.0001:
		return null
	var h: float = height_fn.call(Vector2(origin.x, origin.z))
	var p := origin
	for i in iterations:
		var t := (h - origin.y) / dir.y
		if t < 0.0:
			t = 0.0
		p = origin + dir * t
		h = height_fn.call(Vector2(p.x, p.z))
	return Vector3(p.x, h, p.z)


## The polyline with points added so no segment is longer than `step`; the
## original points are kept, each long segment cut into equal pieces.
static func resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	if pts.size() < 2 or step <= 0.0:
		return pts
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var n := maxi(1, ceili(a.distance_to(b) / step))
		for k in range(1, n):
			out.append(a.lerp(b, float(k) / float(n)))
		out.append(b)
	return out


## The yaw `t` (0..1) of the way home to north from `from_deg`, the short
## way round, smoothstepped so it starts and lands gently.
static func ease_yaw(from_deg: float, t: float) -> float:
	var start := wrapf(from_deg, -180.0, 180.0)
	if t <= 0.0:
		return from_deg
	return start * (1.0 - smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0)))


## The pack's measure per world metre: world metres back to pack px (meta m_per_px) times
## map_info.csv distance_scale; 0.001 (km) when either is missing.
static func map_units_per_metre(map_info: Dictionary, meta: Dictionary) -> float:
	var per_px := float(map_info.get("distance_scale", "0"))
	var m_per_px := float(meta.get("m_per_px", 0.0))
	return per_px / m_per_px if per_px > 0.0 and m_per_px > 0.0 else 0.001


## map_info.csv distance_unit, or "km" when the measure falls back.
static func map_unit(map_info: Dictionary, meta: Dictionary) -> String:
	if float(map_info.get("distance_scale", "0")) <= 0.0 or float(meta.get("m_per_px", 0.0)) <= 0.0:
		return "km"
	return String(map_info.get("distance_unit", ""))


## A height-gated layer (LOD) is drawn within `hide_m` of
## camera distance; once hidden it shows again only `margin_m` under that.
static func lod_shown(was_shown: bool, distance: float, hide_m: float, margin_m: float) -> bool:
	return distance <= hide_m if was_shown else distance < hide_m - margin_m


## A place's rank in 0..1 for an EVEN thinning (the woods' graphics tier): a
## 4x4 ordered dither over `cell_m` squares — ranks under d keep d of them.
static func thin_rank(x: float, z: float, cell_m: float) -> float:
	const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
	var ix := posmod(floori(x / maxf(cell_m, 1.0)), 4)
	var iz := posmod(floori(z / maxf(cell_m, 1.0)), 4)
	return (float(BAYER[iz * 4 + ix]) + 0.5) / 16.0


## Writes `t` into a MultiMesh's buffer from float `at`: its twelve floats, the 3x4
## transform row by row, as MultiMesh.buffer takes them. The buffer must reach that far.
static func write_transform(buffer: PackedFloat32Array, at: int, t: Transform3D) -> void:
	var x := t.basis.x
	var y := t.basis.y
	var z := t.basis.z
	buffer[at] = x.x
	buffer[at + 1] = y.x
	buffer[at + 2] = z.x
	buffer[at + 3] = t.origin.x
	buffer[at + 4] = x.y
	buffer[at + 5] = y.y
	buffer[at + 6] = z.y
	buffer[at + 7] = t.origin.y
	buffer[at + 8] = x.z
	buffer[at + 9] = y.z
	buffer[at + 10] = z.z
	buffer[at + 11] = t.origin.z
