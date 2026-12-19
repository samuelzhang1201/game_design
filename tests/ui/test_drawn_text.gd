extends GutTest
## A view draws text only through DrawText (I18N.md §8), so the language guard
## reads every drawn string: no `draw_string`, `draw_string_outline`,
## `draw_multiline_string`, `draw_char` or a font's own draw anywhere else
## under scripts/. A comment may name them.

const ROOT := "res://scripts"
const HELPER := "res://scripts/common/draw/draw_text.gd"


static func _scripts_under(dir: String, out: PackedStringArray) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in DirAccess.get_directories_at(dir):
		_scripts_under(dir + "/" + sub, out)


func test_only_draw_text_draws_text() -> void:
	var paths := PackedStringArray()
	_scripts_under(ROOT, paths)
	assert_gt(paths.size(), 300, "the scripts are found")
	var draw := RegEx.create_from_string("\\bdraw_(multiline_)?(string|char)(_outline)?\\s*\\(")
	var found: Array = []
	for path in paths:
		if path == HELPER:
			continue
		var n := 0
		for line: String in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			var hash_at := line.find("#")
			var code := line if hash_at < 0 else line.substr(0, hash_at)
			if draw.search(code) != null:
				found.append("%s:%d  %s" % [path.trim_prefix("res://"), n, line.strip_edges()])
	assert_eq(found, [], "draw text through DrawText (line, halo, glyph, on_item, note)")


func test_it_hears_what_is_drawn_while_it_listens() -> void:
	DrawText.heard.clear()
	DrawText.listening = true
	DrawText.note("a word")
	DrawText.listening = false
	DrawText.note("unheard")
	assert_eq(DrawText.heard.keys(), ["a word"])
	DrawText.heard.clear()
