extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## WarIndexChart.wall_image:
## the pack's continent on parchment for the north wall, its aspect the
## quad's, its rim burnt darker than its middle.


func test_the_picture_takes_the_quads_aspect() -> void:
	var img := _wall(SuiteData.repo(), 2.5)
	assert_eq(img.get_width(), 256)
	assert_eq(img.get_height(), 102, "256 / 2.5, rounded")


func test_the_rim_is_darker_than_the_middle() -> void:
	var img := _wall(SuiteData.repo(), 2.5)
	var mid := img.get_pixel(128, 51).get_luminance()
	for p: Vector2i in [Vector2i(0, 0), Vector2i(128, 0), Vector2i(255, 101), Vector2i(0, 51)]:
		assert_lt(img.get_pixel(p.x, p.y).get_luminance(), mid, "the rim at %s" % p)


func test_the_rim_fades_out_within_its_reach() -> void:
	var repo := SuiteData.repo()
	var reach := int(repo.bal("war_wall_map_rim_px"))
	var img := _wall(repo, 2.5)
	var inside := img.get_pixel(128, reach + 12).get_luminance()
	var rim := img.get_pixel(128, 0).get_luminance()
	assert_gt(inside, rim, "a pixel past the rim's reach is lighter than the edge")


## The painter looks most pixels up by their blotch step and leaves out the rows the
## map covers. The picture is what mixing every pixel of the sheet and the map gives,
## byte for byte: with strips above and below the map (2.5), and at its sides (4.0).
func test_the_picture_is_every_pixel_mixed() -> void:
	var repo := SuiteData.repo()
	repo.balance["war_wall_map_rim_alpha"] = 0.0   # the rim is laid over the finished picture
	var ratio := float(repo.map_info["width"]) / float(repo.map_info["height"])
	for aspect: float in [2.5, 4.0]:
		var size := Vector2i(256, roundi(256.0 / aspect))
		var map := Vector2i(256, roundi(256.0 / ratio))
		if map.y > size.y:
			map = Vector2i(roundi(float(size.y) * ratio), size.y)
		var want := _mixed(repo, size)
		want.blit_rect(_mixed(repo, map), Rect2i(Vector2i.ZERO, map), (size - map) / 2)
		var img := _wall(repo, aspect)
		img.clear_mipmaps()
		assert_eq(img.get_size(), size)
		assert_true(img.get_data() == want.get_data(), "aspect %s: the same bytes" % aspect)


func test_without_a_relief_bitmap_the_sheet_is_bare_parchment() -> void:
	var repo := SuiteData.repo()
	repo.relief_path = ""
	repo.balance["war_wall_map_rim_alpha"] = 0.0
	repo.balance["war_parchment_mottle"] = 0.0
	var img := _wall(repo, 2.5)
	var paper: Color = repo.war_palette["parchment"]
	for p: Vector2i in [Vector2i(128, 51), Vector2i(60, 40), Vector2i(200, 60)]:
		assert_eq(img.get_pixelv(p).to_html(false), paper.to_html(false), "no sea and no land at %s" % p)


## The parchment ground of `size`, each pixel mixed from its blotch, its place in the
## sheet and the land under it, with nothing looked up.
func _mixed(repo: DataRepository, size: Vector2i) -> Image:
	var pal: Dictionary = repo.war_palette
	var paper: Color = pal["parchment"]
	var age: Color = pal["parchment_age"]
	var sea: Color = pal["sea_ink"]
	var noise := FastNoiseLite.new()
	noise.seed = 1201
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 4
	noise.frequency = repo.bal("war_chart_blotch_freq") / float(size.x)
	var blotch := noise.get_image(size.x, size.y)
	var land := _land(repo)
	land.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	var near := _spread(land, repo.bal("war_chart_water_near_px"))
	var far := _spread(land, repo.bal("war_chart_water_far_px"))
	var out := PackedByteArray()
	for y in size.y:
		for x in size.x:
			var c := paper.lerp(age, smoothstep(0.45, 0.85, float(blotch.get_pixel(x, y).r8) / 255.0) * repo.bal("war_parchment_mottle"))
			var edge := maxf(absf(float(x) / float(size.x) - 0.5), absf(float(y) / float(size.y) - 0.5)) * 2.0
			c = c.lerp(age, smoothstep(0.85, 1.0, edge) * 0.6)
			var v := float(land.get_pixel(x, y).r8)
			var on_land := v / 255.0
			c = c.lerp(sea, (1.0 - on_land) * repo.bal("war_chart_sea_wash"))
			c = c.lerp(paper.lightened(repo.bal("war_chart_land_lift")), on_land * 0.6)
			var line := maxf(_line(near.get_pixel(x, y).r8), _line(far.get_pixel(x, y).r8) * 0.7)
			c = c.lerp(sea, line * repo.bal("war_chart_water_line_alpha") * (1.0 - on_land))
			var coast := 1.0 - clampf(absf(v - 128.0) / 110.0, 0.0, 1.0)
			c = c.lerp((pal["ink"] as Color).darkened(0.3), coast * repo.bal("war_chart_coast_alpha"))
			out.append_array([c.r8, c.g8, c.b8, 255])
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, out)


## The pack's land, white above the waterline and black at it and below.
func _land(repo: DataRepository) -> Image:
	var relief := (load(repo.relief_path) as Texture2D).get_image()
	relief.clear_mipmaps()
	relief.convert(Image.FORMAT_L8)
	var bytes := relief.get_data()
	var waterline := repo.bal("elevation_sea_level") * 255.0 / 100.0
	for i in bytes.size():
		bytes[i] = 255 if float(bytes[i]) > waterline else 0
	return Image.create_from_data(relief.get_width(), relief.get_height(), false, Image.FORMAT_L8, bytes)


func _spread(land: Image, reach: float) -> Image:
	var out := land.duplicate() as Image
	out.resize(maxi(1, int(land.get_width() / reach)), maxi(1, int(land.get_height() / reach)), Image.INTERPOLATE_BILINEAR)
	out.resize(land.get_width(), land.get_height(), Image.INTERPOLATE_CUBIC)
	return out


func _line(v: int) -> float:
	return 1.0 - clampf(absf(float(v) - 64.0) / 18.0, 0.0, 1.0)


func _wall(repo: DataRepository, aspect: float) -> Image:
	return WarIndexChart.wall_image(repo, WarRoomTable.relief_of(repo), 256, aspect)
