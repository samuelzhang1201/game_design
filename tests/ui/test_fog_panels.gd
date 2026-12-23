extends SessionTest
## No panel shows a true figure about land the crown does not control. A
## BarChart draws its rows on its own canvas (draw_string), never as
## Label/Button nodes or a tooltip_text property, and a Tree's cells live in
## TreeItems, which are not Nodes at all — so a naive Node-tree text walk
## never sees either widget's real numbers and the leak test could never
## fail. So this file also reads BarChart.rows directly (both a row's
## rendered "text" and its raw "value", in case the text itself is a
## RealmDashboard-style compaction like "1.2k" rather than the true figure)
## and walks the Manor Master's Tree the way its own test does
## (get_first_child/get_next), collecting every column's text and tooltip.

func before_each() -> void:
	session.run(&"start_campaign", [42])
	Intel.dev_all = false


func after_each() -> void:
	Intel.dev_all = false


func _all_text(n: Node) -> String:
	var out := ""
	if n is Label:
		out += " " + (n as Label).text
	if n is Button:
		out += " " + (n as Button).text
	if "tooltip_text" in n:
		out += " " + String(n.get("tooltip_text"))
	for c in n.get_children():
		out += _all_text(c)
	return out


## Every string any BarChart under `root` carries in its rows: the row's own
## drawn "text" and str(int(value)) of its raw number — whichever the panel
## actually uses, a plain Label (covered by _all_text) or a BarChart
## (covered here), the true figure is caught either way.
func _chart_texts(root: Node) -> Array:
	var out: Array = []
	if root is BarChart:
		for row: Dictionary in (root as BarChart).rows:
			out.append(String(row.get("text", "")))
			out.append(str(int(float(row.get("value", 0.0)))))
	for c in root.get_children():
		out.append_array(_chart_texts(c))
	return out


## Every cell's text and tooltip in a Tree, walked the same way
## tests/ui/test_manor_master_panel.gd walks it — a TreeItem is not a Node,
## so no amount of get_children() recursion from the panel ever reaches it.
func _tree_texts(tree: Tree, columns: int) -> Array:
	var out: Array = []
	var root := tree.get_root()
	var item := root.get_first_child() if root != null else null
	while item != null:
		for col in range(columns):
			out.append(item.get_text(col))
			out.append(item.get_tooltip_text(col))
		item = item.get_next()
	return out


func test_the_neighbours_are_not_counted_for_you() -> void:
	var p := MilitaryPanel.create()
	add_child_autofree(p)
	p.refresh()
	await wait_process_frames(1)
	var text := _all_text(p) + " " + " ".join(_chart_texts(p))
	var realm := session.kernel.data.resolve_realm("player_realm")
	for code: String in String(session.kernel.data.kingdoms[realm].get("neighbor_codes", "")).split("|", false):
		var total := 0
		for u: String in session.kernel.data.world_table("military", "unit_types"):
			var v: Variant = WorldLedger.value_of(session.kernel.data, session.kernel.state, "military.kingdoms.%s.%s" % [code, u])
			total += int(float(v)) if v != null else 0
		if total >= 100:
			assert_false(text.contains(str(total)) or text.contains(Intel.num(total)), code)


func test_the_manor_master_shows_no_foreign_figures() -> void:
	var p := ManorMasterPanel.create()
	add_child_autofree(p)
	p.set_scope(true)
	p.refresh()
	await wait_process_frames(1)
	var text := _all_text(p) + " " + " ".join(_tree_texts(p.table(), ManorMasterPanel.COLUMNS.size()))
	var realm := session.kernel.data.resolve_realm("player_realm")
	var ids := session.kernel.data.manors.keys()
	ids.sort()
	var checked := 0
	for id: int in ids:
		if MapOwnership.owner_of(session.kernel.data, session.kernel.state, MapManors.province_of(session.kernel.data, id, session.kernel.state)) == realm:
			continue
		var people := int(RealmEconomy.line_of(session.kernel.data, session.kernel.state, id)["people"])
		if people >= 1000:
			assert_false(text.contains(str(people)) or text.contains(Intel.num(people)), str(id))
			checked += 1
		if checked >= 5:
			break


## A foreign manor a spy reported on: its rent is the letter's estimate, in words, and the
## whole table still stands.
func test_the_manor_master_words_a_spys_estimate_of_the_rent() -> void:
	var repo := session.kernel.data
	var realm := repo.resolve_realm("player_realm")
	var p := ManorMasterPanel.create()
	add_child_autofree(p)
	p.set_scope(true)
	var cell := -1
	for row: Dictionary in p.rows():
		if MapOwnership.owner_of(repo, session.kernel.state, MapManors.province_of(repo, int(row["cell"]), session.kernel.state)) != realm:
			cell = int(row["cell"])
			break
	assert_gt(cell, -1, "a foreign manor is listed")
	var listed := p.rows().size()
	session.fixture(func(s: GameState) -> void: MissiveLog.add(repo, s, MissiveLog.make("spy", "credible", 1,
		MissiveLog.subject("manor", MapManors.code_of(repo, cell), cell, MapTerrain.cell_center(repo, repo.cells[cell])),
		"Spy report", [MissiveLog.span("tax", "Tax", 2100, 5900)])))
	p.refresh()
	assert_eq(p.rows().size(), listed, "every row is there")
	var seen: Array = p.rows().filter(func(r: Dictionary) -> bool: return int(r["cell"]) == cell)
	assert_eq(str(seen[0]["rent"]) if not seen.is_empty() else "", "≈ 2,100–5,900", "the letter's estimate")


## A spy's count is the headcount within
## spy_radius_km of ONE point — never a kingdom's strength. The kingdom's
## row keeps its common-talk magnitude, and the newest sighting inside it is
## a line of its own beneath, saying where and when it was seen.
func test_a_spy_sighting_is_listed_beneath_its_kingdom_not_as_its_strength() -> void:
	var repo := session.kernel.data
	var state := session.kernel.state
	var realm := repo.resolve_realm("player_realm")
	var neighbour := String(repo.kingdoms[realm].get("neighbor_codes", "")).split("|", false)[0]
	var provs := MapOwnership.provinces_of(repo, state, neighbour)
	var cell := -1
	for p: String in provs:
		var cells := MapManors.manors_of_province(repo, p, state)
		if not cells.is_empty():
			cell = int(cells[0])
			break
	assert_gt(cell, -1, "the neighbour holds a manor")
	var at := MapTerrain.cell_center(repo, repo.cells[cell])
	MissiveLog.add(repo, state, MissiveLog.make("spy", "credible", 40,
		MissiveLog.subject("manor", MapManors.code_of(repo, cell), cell, at), "Spy report",
		[MissiveLog.span("troops_foreign", "Foreign troops nearby", 1200, 1600)]))
	var p := MilitaryPanel.create()
	add_child_autofree(p)
	p.refresh()
	await wait_process_frames(1)
	var label := String(repo.kingdoms[neighbour]["label"])
	var rows: Array[String] = []
	for c in p.neighbours_chart().get_children():
		rows.append((c as Label).text)
	var at_row := -1
	for i in rows.size():
		if rows[i].begins_with(label + " — "):
			at_row = i
	assert_gt(at_row, -1, "the kingdom has its row")
	assert_string_contains(rows[at_row], "(common talk)", "its strength stays common talk")
	assert_false(rows[at_row].contains("1,200"), "a local count is not the kingdom's strength")
	assert_true(at_row + 1 < rows.size(), "a sighting line follows")
	var want := "≈ 1,200–1,600 foreign troops seen near %s (spy · %s)" % [
		Words.text(repo, state, Intel.place_label(repo, state, at)), Words.text(repo, state, Calendar.date_of_day(40))]
	assert_eq(rows[at_row + 1], want)
