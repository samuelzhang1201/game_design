extends GutTest
## scripts/war_room/ never reaches the session (CLAUDE.md, "Layers").

func test_no_war_room_script_names_the_session() -> void:
	var dir := DirAccess.open("res://scripts/war_room")
	assert_not_null(dir)
	for f: String in dir.get_files():
		if f.ends_with(".gd"):
			assert_eq(SessionTest.session_route("res://scripts/war_room/" + f), PackedStringArray(), f)
