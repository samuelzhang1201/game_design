extends SessionTest
## ManorPalette (owner 2026-09-19): the manor colours the MANORS theme
## wears on the 3D map's ground tint.


func before_each() -> void:
	session.run(&"start_campaign", [42])


func _land_cells() -> Array:
	var out: Array = []
	for id: int in session.data.cells:
		if not MapTerrain.is_water(session.data.cells[id]):
			out.append(id)
	out.sort()
	return out


func _water_cell() -> int:
	for id: int in session.data.cells:
		if MapTerrain.is_water(session.data.cells[id]):
			return id
	return -1


func test_water_wears_nothing() -> void:
	var id := _water_cell()
	assert_eq(ManorPalette.theme_color(session.data, session.state, id, "manors"), Color(0, 0, 0, 0))


func test_a_conquest_recolours_the_manor() -> void:
	var mine := session.data.resolve_realm("player_realm")
	var raider := session.data.resolve_realm("raider_realm")
	var cell := -1
	for id: int in _land_cells():
		if ManorPalette.owner(session.data, session.state, id) == mine:
			cell = id
			break
	var before := ManorPalette.house_color(session.data, session.state, cell)
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.data, st,
		ManorPalette.province(session.data, st, cell), raider, "test: a raid"))
	assert_eq(ManorPalette.owner(session.data, session.state, cell), raider)
	assert_ne(ManorPalette.house_color(session.data, session.state, cell), before,
		"the crown's manor under the raiders reads foreign")


## ECONOMY was folded into MANORS (owner 2026-09-19): one theme, the houses.
func test_the_theme_is_the_house_colour() -> void:
	var repo := session.data
	var id := int(_land_cells()[0])
	assert_eq(ManorPalette.theme_color(repo, session.state, id, "manors"),
		ManorPalette.house_color(repo, session.state, id))
	assert_eq(ManorPalette.theme_color(repo, session.state, id, "economy"), Color(0, 0, 0, 0),
		"no economy theme any more")

