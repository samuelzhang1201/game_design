extends SessionTest
## ManorPalette: the manor colours the MANORS theme
## wears on the 3D map's ground tint.


func before_each() -> void:
	session.run(&"start_campaign", [42])


func _land_cells() -> Array:
	var out: Array = []
	for id: int in session.kernel.data.cells:
		if not MapTerrain.is_water(session.kernel.data.cells[id]):
			out.append(id)
	out.sort()
	return out


func _water_cell() -> int:
	for id: int in session.kernel.data.cells:
		if MapTerrain.is_water(session.kernel.data.cells[id]):
			return id
	return -1


## The kingdom holding a cell's province now.
func _holder(id: int) -> String:
	var province := MapManors.province_of(session.kernel.data, id, session.kernel.state)
	return "" if province == "" else MapOwnership.owner_of(session.kernel.data, session.kernel.state, province)


func test_water_wears_nothing() -> void:
	var id := _water_cell()
	assert_false(ManorPalette.colors_of(session.kernel.data, session.kernel.state).has(id))


func test_a_conquest_recolours_the_manor() -> void:
	var mine := session.kernel.data.resolve_realm("player_realm")
	var raider := session.kernel.data.resolve_realm("raider_realm")
	var cell := -1
	for id: int in _land_cells():
		if _holder(id) == mine:
			cell = id
			break
	var before: Color = ManorPalette.colors_of(session.kernel.data, session.kernel.state)[cell]
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st,
		MapManors.province_of(session.kernel.data, cell, st), raider, "test: a raid"))
	assert_eq(_holder(cell), raider)
	assert_ne(ManorPalette.colors_of(session.kernel.data, session.kernel.state)[cell], before,
		"the crown's manor under the raiders reads foreign")


func test_each_land_cell_wears_its_houses_colour_in_its_province() -> void:
	var repo := session.kernel.data
	var st := session.kernel.state
	var colors := ManorPalette.colors_of(repo, st)
	assert_eq(colors.size(), _land_cells().size())
	for id: int in _land_cells():
		assert_eq(colors[id], ManorPalette.house_color(repo, st, MapManors.owner_of(repo, st, id), MapManors.province_of(repo, id, st)))

