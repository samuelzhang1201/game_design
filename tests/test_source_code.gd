extends GutTest
## The reader the scanning tests share takes the comments out and nothing else.

const SourceCode := preload("res://tests/source_code.gd")


func test_a_scripts_comments_go_and_its_strings_stay() -> void:
	for pair: Array in [
		["var a := 1  # one\n", "var a := 1\n"],
		["## Doc.\n\t# note\nvar a := 1\n", "\n\nvar a := 1\n"],
		["var a := \"#fff\"  # white\n", "var a := \"#fff\"\n"],
		["var a := \"\\\"#\"  # it's\nvar b := '#'\n", "var a := \"\\\"#\"\nvar b := '#'\n"],
		["const S := \"\"\"\n# kept \"too\"\n\"\"\"  # gone\n", "const S := \"\"\"\n# kept \"too\"\n\"\"\"\n"],
		["# don't\nvar a := 1  # \"quoted\n", "\nvar a := 1\n"],
	]:
		assert_eq(SourceCode.strip(pair[0], "gd"), pair[1])


func test_a_shaders_comments_go_and_its_includes_stay() -> void:
	assert_eq(SourceCode.strip("#include \"res://a.gdshaderinc\" // one\n/* two\nlines */\nfloat a;\n", "gdshader"),
		"#include \"res://a.gdshaderinc\"\n\n\nfloat a;\n")


func test_a_file_of_another_kind_comes_as_it_is() -> void:
	assert_eq(SourceCode.strip("# a,b\n", "csv"), "# a,b\n")


## A pattern that gave up on a long file would return it with its comments.
func test_a_long_string_is_passed_over() -> void:
	var text := "const S := \"\"\"" + "a # b\n".repeat(50000) + "\"\"\""
	assert_eq(SourceCode.strip(text + "  # gone", "gd"), text)


func test_every_line_keeps_its_number() -> void:
	for path: String in ["res://tests/source_code.gd", "res://scripts/kernel/tick_engine.gd", "res://scripts/map3d/sward.gdshader"]:
		assert_eq(SourceCode.of(path).count("\n"), FileAccess.get_file_as_string(path).count("\n"), path)
