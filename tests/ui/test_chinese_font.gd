extends GutTest
## BKW Song, the Chinese face behind every Latin one (I18N.md §4, "The Chinese face"):
## it holds every character of the game's texts, stands in the chain of every font
## a screen uses, and moves no line of English.

const REGULAR := "res://assets/fonts/BKWSong-Regular.otf"
const SEMI_BOLD := "res://assets/fonts/BKWSong-SemiBold.otf"
## The Regular as the fonts name it: set on the line beside Latin letters.
const BEHIND := "res://assets/fonts/chinese.tres"
const LICENCE := "res://assets/fonts/OFL_bkwsong.txt"
const THEMES := ["res://assets/2D/ui/theme/game_theme.tres", "res://assets/2D/ui/theme/paper_theme.tres"]
const REBUILD := "rebuild the face: python3 tools/words/build_chinese_font.py <folder of the originals> (I18N.md §4, \"The Chinese face\")"
## The files whose characters tools/words/build_chinese_font.py puts in the face (its TEXTS).
const TABLES := ["res://locale/en.po", "res://locale/zh.po"]
const PROSE := "res://game_story/zh"
const LAST_ASCII := 0x7E
## The middle of a Chinese character over its baseline, in ems (the em box runs from -0.12 to 0.88).
const INK_MIDDLE := 0.38


func test_the_face_holds_every_character_of_the_texts() -> void:
	var used := _text_characters()
	assert_gt(used.size(), 1000, "the texts were read")
	for path: String in [REGULAR, SEMI_BOLD]:
		var face := load(path) as Font
		var missing := ""
		for code: int in used:
			if not face.has_char(code):
				missing += String.chr(code)
		assert_eq(missing, "", "%s lacks characters the translation uses; %s" % [path.get_file(), REBUILD])


func test_every_font_a_screen_uses_falls_back_to_it() -> void:
	for file: String in ResourceLoader.list_directory(UiPalette.ROLE_FONT_DIR):
		_check_chain(load(UiPalette.ROLE_FONT_DIR + file) as Font, file)
	for path: String in THEMES:
		var theme := load(path) as Theme
		for kind: String in theme.get_font_type_list():
			for slot: String in theme.get_font_list(kind):
				_check_chain(theme.get_font(slot, kind), "%s %s/%s" % [path.get_file(), kind, slot])


## A line is as high as the tallest face of its font's chain, whichever face draws it.
func test_it_moves_no_english_line() -> void:
	for file: String in ResourceLoader.list_directory(UiPalette.ROLE_FONT_DIR):
		var font := load(UiPalette.ROLE_FONT_DIR + file) as FontVariation
		var latin := font.duplicate() as FontVariation
		latin.fallbacks = [] as Array[Font]
		for size: int in [12, 16, 20, 22, 27, 40, 64]:
			assert_eq(_line(font, size), _line(latin, size), "%s at %d px" % [file, size])


## A button centres the line's box, so the characters must stand in the middle of it.
func test_chinese_stands_in_the_middle_of_its_line() -> void:
	var server := TextServerManager.get_primary_interface()
	for file: String in ResourceLoader.list_directory(UiPalette.ROLE_FONT_DIR):
		for size: int in [14, 20, 27, 36]:
			var line := TextLine.new()
			line.add_string("颁布", load(UiPalette.ROLE_FONT_DIR + file) as Font, size)
			var lowered: float = server.shaped_text_get_glyphs(line.get_rid())[0]["offset"].y
			var middle := line.get_line_ascent() + lowered - INK_MIDDLE * size
			assert_almost_eq(middle, line.get_size().y / 2.0, 1.0, "%s at %d px" % [file, size])


## The licence reserves the original's name, and goes with every copy.
func test_it_goes_under_its_own_name_with_its_licence() -> void:
	for path: String in [REGULAR, SEMI_BOLD]:
		assert_string_starts_with((load(path) as Font).get_font_name(), "BKW Song")
	assert_true(FileAccess.file_exists(LICENCE), LICENCE)


func _line(font: Font, size: int) -> Array:
	return [font.get_ascent(size), font.get_descent(size), font.get_height(size),
		font.get_underline_position(size), font.get_underline_thickness(size),
		font.get_string_size("The King’s Peace — 1,240 men", HORIZONTAL_ALIGNMENT_LEFT, -1, size)]


func _check_chain(font: Font, what: String) -> void:
	var behind := font.fallbacks
	assert_true(not behind.is_empty() and behind.back() == load(BEHIND), what + " ends in BKW Song")


func _text_characters() -> Array:
	var texts: Array = TABLES.duplicate()
	_collect_prose(PROSE, texts)
	var found := {}
	for path: String in texts:
		for code: int in FileAccess.get_file_as_string(path).to_utf32_buffer().to_int32_array():
			if code > LAST_ASCII:
				found[code] = true
	return found.keys()


func _collect_prose(dir: String, into: Array) -> void:
	for file: String in DirAccess.get_files_at(dir):
		if file.get_extension() == "md":
			into.append(dir.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir):
		_collect_prose(dir.path_join(sub), into)
