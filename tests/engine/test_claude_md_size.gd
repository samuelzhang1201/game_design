extends GutTest
## The root CLAUDE.md is read on every model call, so it stays short and holds the
## design and its invariants; the design itself lives in docs/design/, which it names.

const ROOT := "res://CLAUDE.md"
const ROOT_MAX_CHARS := 20000

func test_root_guide_stays_short() -> void:
	var n := FileAccess.get_file_as_string(ROOT).length()
	assert_gt(n, 0, "CLAUDE.md is missing")
	assert_lt(n, ROOT_MAX_CHARS, "CLAUDE.md is %d chars: move detail into docs/design/" % n)

func test_each_design_document_the_root_names_exists() -> void:
	var re := RegEx.create_from_string("`(docs/design/[A-Za-z0-9_]+\\.md)`")
	var named := re.search_all(FileAccess.get_file_as_string(ROOT))
	assert_gt(named.size(), 5, "the root's list of design documents is gone")
	for m in named:
		assert_true(FileAccess.file_exists("res://" + m.get_string(1)), "%s is named by CLAUDE.md but missing" % m.get_string(1))
