extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const SourceCode := preload("res://tests/source_code.gd")
## Map3DTreeMesh and Map3DTreeCards: the woods' clumps, built from
## numbers alone — the same (kind, variant) is always the same mesh or layout.


func _verts(m: ArrayMesh) -> PackedVector3Array:
	return m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func test_every_kind_builds_at_both_levels() -> void:
	for kind in [Map3DTreeMesh.BROADLEAF, Map3DTreeMesh.CONIFER, Map3DTreeMesh.LONE]:
		for lod in 2:
			assert_gt(_verts(Map3DTreeMesh.clump(kind, lod, 0)).size(), 0, "kind %d lod %d" % [kind, lod])


func test_a_clump_is_the_same_every_time() -> void:
	var a := _verts(Map3DTreeMesh.clump(Map3DTreeMesh.BROADLEAF, 0, 1))
	var b := _verts(Map3DTreeMesh.clump(Map3DTreeMesh.BROADLEAF, 0, 1))
	assert_eq(a, b)
	assert_ne(a, _verts(Map3DTreeMesh.clump(Map3DTreeMesh.BROADLEAF, 0, 0)), "variants differ")


func test_the_far_clump_is_much_cheaper() -> void:
	for kind in [Map3DTreeMesh.BROADLEAF, Map3DTreeMesh.CONIFER]:
		var near := _verts(Map3DTreeMesh.clump(kind, 0, 0)).size()
		var far := _verts(Map3DTreeMesh.clump(kind, 1, 0)).size()
		assert_lt(far * 3, near, "kind %d: %d far vs %d near" % [kind, far, near])


func test_a_crown_is_lit_on_top_and_dark_beneath() -> void:
	var arrays := Map3DTreeMesh.clump(Map3DTreeMesh.BROADLEAF, 0, 0).surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var hi := 0
	var lo := 0
	for i in verts.size():
		if verts[i].y > verts[hi].y:
			hi = i
		if cols[i] != Map3DTreeMesh.TRUNK and verts[i].y < verts[lo].y:
			lo = i
	assert_gt(cols[hi].get_luminance(), cols[lo].get_luminance())


## The woods as photo cards (Map3DTreeCards, tree_card.gdshader).
func test_a_card_clump_is_two_triangles_a_crown_and_its_box_holds_the_cards() -> void:
	var m := Map3DTreeCards.mesh(5, 30.0)
	var arrays := m.surface_get_arrays(0)
	var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	assert_eq(corners.size(), 5 * 4)
	assert_eq((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 5 * 6, "two triangles a crown")
	for i in corners.size():
		@warning_ignore("integer_division")
		assert_eq(int(corners[i].z), i / 4, "a corner names its crown")
	# no vertex lies where it is drawn: culling reads the custom box
	assert_eq(m.custom_aabb.size.x, 60.0)


## Godot 4.7 prints a warning for every surface whose shader so much as names a tangent while its
## mesh has none: thousands of lines each time the map loads.
func test_the_cards_have_no_tangents_and_their_shader_names_none() -> void:
	assert_eq(Map3DTreeCards.mesh(5, 30.0).surface_get_format(0) & Mesh.ARRAY_FORMAT_TANGENT, 0)
	var code := SourceCode.of("res://scripts/map3d/tree_card.gdshaderinc")
	for asks: String in ["TANGENT", "BINORMAL", "NORMAL_MAP", "ANISOTROPY"]:
		assert_false(code.contains(asks), asks)


func test_a_species_layout_wears_its_own_row() -> void:
	# data/screens/map3d/map3d_tree_species.csv
	var drawn := 0
	for r: Dictionary in SuiteData.repo().map3d_tree_species:
		if int(r["enabled"]) != 1:
			continue
		drawn += 1
		var cells := Array(String(r["cells"]).split("|", false)).map(func(c: String) -> int: return int(c))
		assert_false(cells.is_empty(), "%s: an enabled species wears atlas cells" % r["name"])
		var one := Map3DTreeCards.layout(r, 0)
		assert_eq(one.centres.size(), int(r["crowns"]), String(r["name"]))
		assert_eq(one.sway, float(r["sway"]), String(r["name"]))
		for i in one.centres.size():
			assert_true(cells.has(one.cells[i]), "%s wears its own cells" % r["name"])
			assert_gt(one.halves[i], 1.0, "a card is a whole plant, metres across")
			assert_gt(one.reach, Vector2(one.centres[i].x, one.centres[i].z).length() + one.halves[i], "its reach holds its cards")
	assert_gt(drawn, 6, "more than a broadleaf, a conifer and a lone tree")


func test_a_species_has_map3d_tree_variants_layouts_that_differ() -> void:
	var repo := SuiteData.repo()
	var row: Dictionary = repo.map3d_tree_species[0]
	var seen := {}
	for v in int(repo.bal("map3d_tree_variants")):
		seen[Map3DTreeCards.layout(row, v).centres] = true
	assert_eq(seen.size(), int(repo.bal("map3d_tree_variants")))
	assert_eq(Map3DTreeCards.layout(row, 0).centres, Map3DTreeCards.layout(row, 0).centres, "the same every time")
	assert_ne(Map3DTreeCards.layout(repo.map3d_tree_species[1], 0).centres, Map3DTreeCards.layout(row, 0).centres,
		"two species never share a layout")


## A wood of one square: clumps of as many crowns share a MultiMesh, whatever their species and
## variant, and each names in its colour's alpha the line of the book its own layout stands on.
func test_clumps_of_as_many_crowns_share_a_multimesh() -> void:
	var repo := SuiteData.repo()
	var drawn: Array = repo.map3d_tree_species.filter(func(r: Dictionary) -> bool: return int(r["enabled"]) == 1)
	var data := PackedFloat32Array()
	for i in 200:
		data.append_array([10.0 + i * 9.0, 0.0, 10.0 + (i * 37) % 1900, 0.0, 1.0, float(drawn[i % drawn.size()]["kind"])])
	var trees := Map3DLayerTrees.new()
	add_child_autofree(trees)
	trees.ctx = Map3DContext.new(repo, {})
	var plan := trees._plan(data, 1.0, true)
	var kinds := {}
	for r: Dictionary in drawn:
		kinds[Vector2i(int(r["crowns"]), int(r["far_m"]))] = true
	var near: Array = (plan["chunks"] as Array).filter(func(one: Array) -> bool: return int(one[2]) == 0)
	assert_eq(near.size(), kinds.size())
	assert_eq(int(plan["count"]), 200)
	var book: Image = ((plan["material"] as ShaderMaterial).get_shader_parameter("layouts") as Texture2D).get_image()
	var stood := 0
	for one: Array in near:
		var mm: MultiMesh = one[0]
		for j in mm.instance_count:
			var line := int(mm.buffer[j * Map3DLayerTrees.BUFFER_STRIDE + 15])
			@warning_ignore("integer_division")
			var species: Dictionary = drawn[line / int(repo.bal("map3d_tree_variants"))]
			var layout := Map3DTreeCards.layout(species, line % int(repo.bal("map3d_tree_variants")))
			assert_eq(layout.centres.size() * 4, mm.mesh.surface_get_array_len(0), "a card for each of its crowns")
			var last := layout.centres.size() - 1
			var texel := book.get_pixel(last * Map3DTreeCards.TEXELS, line)
			assert_almost_eq(Vector3(texel.r, texel.g, texel.b), layout.centres[last], Vector3.ONE * 0.001, "the book holds its layout")
			assert_eq(int(book.get_pixel(last * Map3DTreeCards.TEXELS + 1, line).r), layout.cells[last])
			stood += 1
	assert_eq(stood, 200, "every clump stands once")


func test_a_clump_tint_stays_in_its_species_range() -> void:
	var lo := Color("#a0b0c0")
	var hi := Color("#c0d0e0")
	for i in 50:
		var c := Map3DLayerTrees.tint_of([lo, hi], i * 7919)
		assert_between(c.r, lo.r, hi.r)
		assert_between(c.g, lo.g, hi.g)
		assert_between(c.b, lo.b, hi.b)


## The pack's bake: a walled garden's trees are single trees of the garden's own species, and the
## card of each stays inside the garden's walls at the largest size Map3DLayerTrees draws it
## (the baked scale x map3d_tree_scale x 1 + map3d_tree_size_spread), in every layout.
func test_a_gardens_tree_keeps_its_card_inside_the_walls() -> void:
	var repo := SuiteData.repo()
	var bake := repo.map3d_dir() + "/bake"
	if not FileAccess.file_exists(bake + "/trees.bin") or not FileAccess.file_exists(bake + "/houses.csv"):
		pending("the pack has no build")
		return
	var own: Array = repo.map3d_tree_species.filter(func(r: Dictionary) -> bool: return String(r["habit"]) == "garden")
	assert_eq(own.size(), 1, "one species of habit garden")
	var species: Dictionary = own[0]
	var reach := 0.0  # how far a card of the species reaches from its foot, in its own metres
	for v in int(repo.bal("map3d_tree_variants")):
		var layout := Map3DTreeCards.layout(species, v)
		assert_eq(layout.halves.size(), 1, "one crown")
		reach = maxf(reach, Vector2(layout.centres[0].x, layout.centres[0].z).length() + layout.halves[0])
	var largest := repo.bal("map3d_tree_scale") * (1.0 + repo.bal("map3d_tree_size_spread"))
	var row: Dictionary = repo.map3d_houses["garden"]
	var half := Vector2(float(row["width_m"]), float(row["depth_m"])) * 0.5  # across, and the way it faces
	var gardens: Array = []
	for rows: Array in (Map3DHouses.load_csv(bake + "/houses.csv") as Dictionary).values():
		gardens.append_array(rows.filter(func(h: Dictionary) -> bool: return h["type"] == "garden"))
	assert_gt(gardens.size(), 0)
	var data := FileAccess.get_file_as_bytes(bake + "/trees.bin").to_float32_array()
	var trees := 0
	var out := 0
	var least := INF
	for i in range(0, data.size(), 6):
		if int(data[i + 5]) != int(species["kind"]):
			continue
		trees += 1
		var room := -INF  # inside the garden it stands in: how far the nearest wall is
		for g: Dictionary in gardens:
			var d: Vector2 = (Vector2(data[i], data[i + 2]) - (g["at"] as Vector2)).rotated(deg_to_rad(float(g["yaw_deg"])))
			var in_it := half * float(g["scale"]) - d.abs()
			room = maxf(room, minf(in_it.x, in_it.y))
		least = minf(least, room - reach * data[i + 4] * largest)
		out += 1 if room < reach * data[i + 4] * largest else 0
	assert_gt(trees, gardens.size(), "the gardens have their trees")
	assert_eq(out, 0, "%d of %d garden trees reach past a wall, the worst by %.2f m" % [out, trees, -least])
