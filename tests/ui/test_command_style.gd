extends GutTest
## A command is small capitals in title case whatever case it was written in,
## so one screen never shows three rules ("Start Game", "ASK THE COUNCIL",
## "Wave them on").

func test_command_text_is_title_case_from_any_case() -> void:
	assert_eq(UiPalette.command_text("ASK THE COUNCIL"), "Ask the Council")
	assert_eq(UiPalette.command_text("Wave them on"), "Wave Them On")
	assert_eq(UiPalette.command_text("Send a spy"), "Send a Spy")
	assert_eq(UiPalette.command_text("CLOSE"), "Close")

func test_figures_are_grouped_and_units_left_alone() -> void:
	assert_eq(UiPalette.command_text("BUY — 3508 gold"), "Buy — 3,508 Gold")
	assert_eq(UiPalette.command_text("WORK GRAIN FIELDS — 20g"), "Work Grain Fields — 20g")

## A Chinese line has no title case: a name in Latin letters inside it keeps its capital.
func test_a_name_inside_a_chinese_command_keeps_its_capital() -> void:
	assert_eq(UiPalette.command_text("召集Harrow家族"), "召集Harrow家族")
	assert_eq(UiPalette.command_text("召集O-kala家族"), "召集O-kala家族")
	assert_eq(UiPalette.command_text("买下 — 3508 金"), "买下 — 3,508 金")

func test_a_command_button_wears_the_tab_face() -> void:
	var b := Button.new()
	add_child_autofree(b)
	b.text = "LEAVE THE COUNCIL"
	UiPalette.command_button(b, 14)
	assert_eq(b.text, "Leave the Council")
	assert_eq(b.get_theme_font("font"), UiPalette.tab_font())
	assert_eq(b.get_theme_font_size("font_size"), 14)
