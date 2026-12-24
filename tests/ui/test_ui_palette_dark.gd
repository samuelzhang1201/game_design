extends SessionTest
## The dark theme: light ink on dark leather, a gold accent. Pinned as contrast,
## not as hex values, so the tones can be tuned without touching the test.

func test_panels_are_dark_and_ink_is_light() -> void:
	assert_lt(UiPalette.PANEL_BG.get_luminance(), 0.15, "the card is dark")
	assert_lt(UiPalette.BG_SCREEN.get_luminance(), UiPalette.PANEL_BG.get_luminance() + 0.01,
		"the desk is no lighter than the card on it")
	assert_gt(UiPalette.TEXT_SOFT.get_luminance(), 0.75, "body ink is light")
	assert_gt(UiPalette.GOLD.get_luminance() - UiPalette.PANEL_BG.get_luminance(), 0.45,
		"the accent reads on the card")
	assert_gt(UiPalette.TEXT_DIM.get_luminance() - UiPalette.CHIP_BG.get_luminance(), 0.25,
		"even a hint reads on a button")
	for sk in UiPalette.SKILL_COLORS:
		assert_gt(UiPalette.skill_color(sk).get_luminance()
			- UiPalette.PANEL_BG.get_luminance(), 0.3, "%s reads on the card" % sk)

func test_theme_has_no_light_boxes() -> void:
	var theme := UiPalette.build_theme()
	for pair in [["normal", "Button"], ["hover", "Button"], ["pressed", "Button"],
			["normal", "LineEdit"], ["focus", "LineEdit"], ["panel", "TooltipPanel"]]:
		var box := theme.get_stylebox(pair[0], pair[1]) as StyleBoxFlat
		assert_lt(box.bg_color.get_luminance(), 0.2, "%s %s is dark" % pair)
	assert_lt(UiPalette.bar_bg().bg_color.get_luminance(), 0.2, "a bar's trough is dark")

func test_chart_track_is_dark() -> void:
	session.run(&"start_campaign", [42])
	assert_lt(UiPalette.chart_color("track").get_luminance(), 0.2)

## Figures are grouped by thousands.
func test_numbers_are_grouped() -> void:
	assert_eq(UiPalette.format_int(0), "0")
	assert_eq(UiPalette.format_int(999), "999")
	assert_eq(UiPalette.format_int(13272), "13,272")
	assert_eq(UiPalette.format_int(-1234567), "-1,234,567")
	assert_eq(UiPalette.format_delta(1597), "+1,597")
	assert_eq(UiPalette.format_delta(-51), "-51")
