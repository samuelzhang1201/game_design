extends GutTest
## The WAR TABLE's materials: the vellum every sheet is a window of (PaperStyle),
## the talk box's leather border (ScaledNineSlice, repeat_sides) and the cloth
## bookmarks (RibbonStyle).

const STYLES := "res://assets/2D/ui/war_table/styles/"
const PAPERS := ["map_sheet", "report_paper", "news_slip", "resolutions_paper", "war_slip",
	"battle_slip", "battle_slip_hover"]
const SIZES := [Vector2(1256, 605), Vector2(240, 590), Vector2(420, 32), Vector2(40, 18), Vector2(1700, 605)]


func _paper(key: String) -> PaperStyle:
	return load(STYLES + key + ".tres") as PaperStyle


## The skin is cut, never stretched: a window's shape is its sheet's shape, it lies
## on the picture, and every sheet that fits the picture shows it at one density.
func test_a_sheet_is_an_unstretched_window_of_the_one_skin() -> void:
	var skin: Texture2D = _paper("map_sheet").texture
	for key: String in PAPERS:
		var s := _paper(key)
		assert_eq(s.texture, skin, key + " is a piece of the one skin")
		for size: Vector2 in SIZES:
			var w := s.window(size)
			assert_almost_eq(w.size.x / size.x, w.size.y / size.y, 0.001, "%s at %s is not stretched" % [key, size])
			assert_true(Rect2(Vector2.ZERO, skin.get_size()).grow(0.01).encloses(w), "%s at %s lies on the skin" % [key, size])
		assert_almost_eq(s.window(Vector2(240, 300)).size.x, 240.0 * s.texture_scale, 0.01, key + "'s grain is its natural size")


## The hand-cut edge stays inside its sheet and never crosses itself: a crossed
## outline cannot be filled, and the sheet would not be drawn.
func test_the_cut_edge_can_always_be_filled() -> void:
	for key: String in PAPERS:
		var s := _paper(key).duplicate() as PaperStyle
		s.tilt_deg = 0.0
		for size: Vector2 in SIZES:
			for cut in 12:
				s.seed = cut
				var edge := s.outline(Rect2(Vector2(5, 7), size))
				if Geometry2D.triangulate_polygon(edge).is_empty():
					fail_test("%s at %s, seed %d crosses itself" % [key, size, cut])
					return
				for p in edge:
					if not Rect2(Vector2(5, 7), size).grow(0.01).has_point(p):
						fail_test("%s at %s, seed %d leaves its sheet" % [key, size, cut])
						return
	pass_test("every edge fills")


## The stamped pattern repeats an odd number of times, so that with every other
## piece mirrored both ends still meet their own corner.
func test_the_leather_repeats_its_pattern_instead_of_stretching_it() -> void:
	var box := load(STYLES + "talk_sheet.tres") as ScaledNineSlice
	assert_true(box.repeat_sides)
	var run := box.texture.get_width() - 2.0 * box.source_inset
	for length: float in [60.0, 150.0, 400.0, 874.0, 1600.0]:
		var count := box.side_repeats(length, run)
		assert_eq(count % 2, 1, "an odd count at %d" % length)
		if length > run / box.scale:
			assert_between(length / count * box.scale / run, 0.5, 2.0, "near its own size at %d" % length)
	assert_true(box.fill is PaperStyle, "a vellum page lies in the border")


func test_every_bookmark_is_cloth_with_a_cord() -> void:
	for group: String in ["lens", "people", "church", "realm"]:
		for look: String in ["normal", "pressed", "hover", "hover_pressed"]:
			var s := load(STYLES + "ribbons/%s_%s.tres" % [group, look]) as RibbonStyle
			assert_not_null(s.cloth, "%s %s is cloth" % [group, look])
			assert_eq(s.cloth.get_size(), s.cord.get_size(), "the cord lies on the cloth's own frame")
			assert_gt(s.get_content_margin(SIDE_BOTTOM), s.foot, "the label stands above the pointed foot")
