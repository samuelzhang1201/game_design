class_name WarIndexChart
extends RefCounted
## The graticule index:
## the continent drawn on parchment (its coast inked, the
## sea washed and lined), every war_sheet_deg cell ruled faint, the land's
## framed in rubric; a click on a land cell lays its
## sheet (after the war marker is tossed onto it). Pure: an Image and a pick
## (the letters and numbers are Label3Ds, WarRoomWall). The chart and the wall map
## are painted when the room first opens, from the pack and its balance alone: they
## show no border and nothing of a campaign, so no conquest makes them stale. A
## background thread may paint them (WarPictures): what lies in the kernel's caches
## (`ruling_of`) and the relief bitmap (WarRoomTable.relief_of) are handed in.


## The chart's lines, pack px: the graticule's columns and rows, and the cells
## that have a sheet.
class Ruling extends RefCounted:
	var columns := PackedFloat32Array()
	var rows := PackedFloat32Array()
	var cells: Array[Rect2] = []


static func ruling_of(repo: DataRepository) -> Ruling:
	var out := Ruling.new()
	var deg := repo.bal("war_sheet_deg")
	var g := MapCoords.grid_size(repo, deg)
	for col in g.x + 1:
		out.columns.append(MapCoords.cell_rect(repo, Vector2i(col, 0), deg).position.x)
	for row in g.y + 1:
		out.rows.append(MapCoords.cell_rect(repo, Vector2i(0, row), deg).position.y)
	for s: Dictionary in WarSheets.series(repo):
		out.cells.append(s["cell"])
	return out


static func image(repo: DataRepository, relief: Image, ruling: Ruling, px: int) -> Image:
	var w := float(repo.map_info.get("width", "1"))
	var h := float(repo.map_info.get("height", "1"))
	var ih := int(round(float(px) * h / w))
	var pal: Dictionary = repo.war_palette
	var paper: Color = pal.get("parchment", pal["paper"])
	var img := _parchment(repo, relief, px, ih, paper, pal.get("parchment_age", pal["paper_age"]))
	var k := float(px) / w
	var faint: Color = pal["ink_faint"]
	for at in ruling.columns:
		_blend_rect(img, Rect2i(clampi(int(at * k), 0, px - 1), 0, 1, ih), faint)
	for at in ruling.rows:
		_blend_rect(img, Rect2i(0, clampi(int(at * k), 0, ih - 1), px, 1), faint)
	var rubric: Color = pal["rubric"]
	rubric.a = repo.bal("war_chart_frame_alpha")   # the cells stay second to the coast
	for r in ruling.cells:
		var a := Vector2i(r.position * k).clamp(Vector2i.ZERO, Vector2i(px - 1, ih - 1))
		var b := (Vector2i(r.end * k) - Vector2i(1, 1)).clamp(Vector2i.ZERO, Vector2i(px - 1, ih - 1))
		_blend_rect(img, Rect2i(a.x, a.y, b.x - a.x + 1, 1), rubric)
		_blend_rect(img, Rect2i(a.x, b.y, b.x - a.x + 1, 1), rubric)
		_blend_rect(img, Rect2i(a.x, a.y + 1, 1, b.y - a.y - 1), rubric)
		_blend_rect(img, Rect2i(b.x, a.y + 1, 1, b.y - a.y - 1), rubric)
	img.generate_mipmaps()
	return img


## The WALL MAP: the same continent
## on parchment with no cells, `px` across, filling a sheet of `aspect` (w / h)
## — a pack of another shape is centred on the parchment, never stretched.
static func wall_image(repo: DataRepository, relief: Image, px: int, aspect: float) -> Image:
	var w := float(repo.map_info.get("width", "1"))
	var h := float(repo.map_info.get("height", "1"))
	var pal: Dictionary = repo.war_palette
	var paper: Color = pal.get("parchment", pal["paper"])
	var age: Color = pal.get("parchment_age", pal["paper_age"])
	var ch := maxi(1, int(round(float(px) / aspect)))
	var mw := px
	var mh := int(round(float(px) * h / w))
	if mh > ch:   # a taller pack: fit its height
		mh = ch
		mw = int(round(float(ch) * w / h))
	var map := _parchment(repo, relief, mw, mh, paper, age)
	if mw != px or mh != ch:
		@warning_ignore("integer_division")
		var at := Vector2i((px - mw) / 2, (ch - mh) / 2)
		var covered := mh if mw == px else 0   # rows the map hides from edge to edge
		var sheet := _parchment(repo, relief, px, ch, paper, age, at.y, at.y + covered)
		sheet.blit_rect(map, Rect2i(Vector2i.ZERO, map.get_size()), at)
		map = sheet
	_burn_rim(map, pal["ink"], int(repo.bal("war_wall_map_rim_px")), repo.bal("war_wall_map_rim_alpha"))
	map.generate_mipmaps()
	return map


## A hung map is darkest at its rim (handled, smoked, damp): `reach` px of
## ink laid on every edge, strongest at the edge and fading inward.
static func _burn_rim(img: Image, ink: Color, reach: int, alpha: float) -> void:
	var w := img.get_width()
	var h := img.get_height()
	for k in reach:
		var t := 1.0 - float(k) / float(reach)
		var c := Color(ink.r, ink.g, ink.b, alpha * t * t)
		_blend_rect(img, Rect2i(0, k, w, 1), c)
		_blend_rect(img, Rect2i(0, h - 1 - k, w, 1), c)
		_blend_rect(img, Rect2i(k, 0, 1, h), c)
		_blend_rect(img, Rect2i(w - 1 - k, 0, 1, h), c)


## The chart's ground: parchment blotched toward its aged colour and darker at
## the rim, the sea washed in sea ink with two water lines following the
## shore, the coast inked — the land read from the pack's relief bitmap at its
## waterline. Without the bitmap, the bare parchment.
## Most pixels are open land or open sea off the rim, one colour a blotch step: those
## are looked up, and only the rim and the shore are mixed pixel by pixel.
## Rows `skip_from` to `skip_to` (excluded) stay blank, for a caller that covers them.
static func _parchment(repo: DataRepository, relief: Image, px: int, ih: int, paper: Color, age: Color,
		skip_from := 0, skip_to := 0) -> Image:
	var pal: Dictionary = repo.war_palette
	var sea_ink: Color = pal["sea_ink"]
	var coast_ink := (pal["ink"] as Color).darkened(0.3)
	var lit := paper.lightened(repo.bal("war_chart_land_lift"))
	var noise := FastNoiseLite.new()
	noise.seed = 1201
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 4
	noise.frequency = repo.bal("war_chart_blotch_freq") / float(px)
	var blotch := noise.get_image(px, ih).get_data()   # L8, normalised
	# the land mask at the bitmap's own size, shrunk to the chart smoothly
	# (an even, antialiased coast), then blurred at two reaches for the
	# shore's two water lines; no bitmap is a sea with no wash
	var mask := _land_mask(repo, relief)
	var wash := repo.bal("war_chart_sea_wash") if mask != null else 0.0
	if mask == null:
		mask = Image.create(px, ih, false, Image.FORMAT_L8)
	mask.resize(px, ih, Image.INTERPOLATE_LANCZOS)
	var land := mask.get_data()
	var near := _blurred(mask, repo.bal("war_chart_water_near_px"))
	var far := _blurred(mask, repo.bal("war_chart_water_far_px"))
	var line_a := repo.bal("war_chart_water_line_alpha")
	var coast_a := repo.bal("war_chart_coast_alpha")
	var mottle := repo.bal("war_parchment_mottle")
	# by blotch step: the bare parchment, and the finished open sea and open land
	var bare := PackedColorArray()
	var open_sea := PackedInt32Array()
	var open_land := PackedInt32Array()
	# by a blurred mask's value: how strongly a water line runs there, where the mask crosses its middle
	var line := PackedFloat32Array()
	for v in 256:
		var c := paper.lerp(age, smoothstep(0.45, 0.85, float(v) / 255.0) * mottle)
		bare.append(c)
		open_sea.append(c.lerp(sea_ink, wash).to_abgr32())
		open_land.append(c.lerp(lit, 0.6).to_abgr32())
		line.append(1.0 - clampf(absf(float(v) - 64.0) / 18.0, 0.0, 1.0))
	var rim_x := _rim_shares(px)
	var rim_y := _rim_shares(ih)
	var out := PackedInt32Array()   # RGBA8, a pixel an int
	out.resize(px * ih)
	for y in ih:
		if y >= skip_from and y < skip_to:
			continue
		var i := y * px - 1
		var rim_row := rim_y[y]
		for x in px:
			i += 1
			var v := land[i]
			var rim := maxf(rim_x[x], rim_row)
			if v == 255:
				out[i] = open_land[blotch[i]] if rim == 0.0 else bare[blotch[i]].lerp(age, rim).lerp(lit, 0.6).to_abgr32()
				continue
			var water := maxf(line[near[i]], line[far[i]] * 0.7)
			if v == 0 and water == 0.0:
				out[i] = open_sea[blotch[i]] if rim == 0.0 else bare[blotch[i]].lerp(age, rim).lerp(sea_ink, wash).to_abgr32()
				continue
			var on_land := float(v) / 255.0
			var c := bare[blotch[i]].lerp(age, rim).lerp(sea_ink, (1.0 - on_land) * wash).lerp(lit, on_land * 0.6)
			c = c.lerp(sea_ink, water * line_a * (1.0 - on_land))   # the water lines, offshore only
			var coast := 1.0 - clampf(absf(float(v) - 128.0) / 110.0, 0.0, 1.0)
			out[i] = c.lerp(coast_ink, coast * coast_a).to_abgr32()
	return Image.create_from_data(px, ih, false, Image.FORMAT_RGBA8, out.to_byte_array())


## How far each of `n` pixels across the sheet is aged by the rim: nothing over
## the middle, rising to its most at both ends.
static func _rim_shares(n: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in n:
		out.append(smoothstep(0.85, 1.0, absf(float(i) / float(n) - 0.5) * 2.0) * 0.6)
	return out


## The chart's picture with a parchment margin of `margin_px` round the map's
## own image, the letters and numbers printed on it: the map's pixels sit at
## (margin_px, margin_px), the sheet picks (`sheet_at_uv`) stay in the map's UV.
static func image_with_margin(repo: DataRepository, relief: Image, ruling: Ruling, px: int, margin_px: int) -> Image:
	var map := image(repo, relief, ruling, px)
	if margin_px <= 0:
		return map
	map.clear_mipmaps()
	var pal: Dictionary = repo.war_palette
	var paper: Color = pal.get("parchment", pal["paper"])
	var age: Color = pal.get("parchment_age", pal["paper_age"])
	var out := Image.create(px + 2 * margin_px, map.get_height() + 2 * margin_px, false, Image.FORMAT_RGBA8)
	out.fill(paper.lerp(age, 0.35))
	out.blit_rect(map, Rect2i(Vector2i.ZERO, map.get_size()), Vector2i(margin_px, margin_px))
	var faint: Color = pal["ink_faint"]
	var f := Rect2i(margin_px - 1, margin_px - 1, px + 2, map.get_height() + 2)
	_blend_rect(out, Rect2i(f.position.x, f.position.y, f.size.x, 1), faint)
	_blend_rect(out, Rect2i(f.position.x, f.end.y - 1, f.size.x, 1), faint)
	_blend_rect(out, Rect2i(f.position.x, f.position.y + 1, 1, f.size.y - 2), faint)
	_blend_rect(out, Rect2i(f.end.x - 1, f.position.y + 1, 1, f.size.y - 2), faint)
	out.generate_mipmaps()
	return out


## The pack's land at its relief bitmap's own size: 255 above the waterline, 0
## at it and below; null without the bitmap.
static func _land_mask(repo: DataRepository, relief: Image) -> Image:
	if relief == null:
		return null
	var img := relief.duplicate() as Image
	img.clear_mipmaps()   # get_data() must be the one level the loops index
	img.convert(Image.FORMAT_L8)
	# the step between the last byte at the waterline and the first above it, brought
	# to the middle and stretched past both ends of the scale
	var step := (floorf(repo.bal("elevation_sea_level") * 255.0 / 100.0) + 0.5) / 255.0
	img.adjust_bcs(0.5 / step, 100000.0, 1.0)
	return img


## A mask blurred by about `reach` px: shrunk and grown back, so its middle
## value runs a little offshore.
static func _blurred(mask: Image, reach: float) -> PackedByteArray:
	var m := mask.duplicate() as Image
	var w := m.get_width()
	var h := m.get_height()
	var f := maxf(reach, 1.0)
	m.resize(maxi(1, int(float(w) / f)), maxi(1, int(float(h) / f)), Image.INTERPOLATE_BILINEAR)
	m.resize(w, h, Image.INTERPOLATE_CUBIC)
	return m.get_data()


static func _blend_rect(img: Image, r: Rect2i, c: Color) -> void:
	var cut := r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(cut.position.y, cut.end.y):
		for x in range(cut.position.x, cut.end.x):
			img.set_pixel(x, y, img.get_pixel(x, y).blend(c))


## The sheet whose cell holds a chart UV (0..1 across the map), -1 on a sea
## cell or off the map.
static func sheet_at_uv(repo: DataRepository, uv: Vector2) -> int:
	if uv.x < 0.0 or uv.y < 0.0 or uv.x >= 1.0 or uv.y >= 1.0:
		return -1
	var p := uv * Vector2(float(repo.map_info.get("width", "1")), float(repo.map_info.get("height", "1")))
	var at := MapCoords.cell_of(repo, p, repo.bal("war_sheet_deg"))
	for s: Dictionary in WarSheets.series(repo):
		if int(s["col"]) == at.x and int(s["row"]) == at.y:
			return int(s["index"])
	return -1


## A sheet's cell over the map, in chart UV.
static func uv_of_cell(repo: DataRepository, sheet: Dictionary) -> Rect2:
	var size := Vector2(float(repo.map_info.get("width", "1")), float(repo.map_info.get("height", "1")))
	var c: Rect2 = sheet["cell"]
	return Rect2(c.position / size, c.size / size)
