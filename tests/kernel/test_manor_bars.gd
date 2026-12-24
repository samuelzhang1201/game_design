extends GutTest
## ManorBars: what the MANORS bars show.
const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()
	Intel.dev_all = false


func after_each() -> void:
	Intel.dev_all = false


## A manor of a province the crown does not control.
func _foreign_manor(s: GameState) -> int:
	var mine: Array = MapManors.controlled_provinces(repo, s)
	for prov: String in repo.world_table("political", "provinces"):
		if prov in mine:
			continue
		var cells := MapManors.manors_of_province(repo, prov, s)
		if not cells.is_empty():
			return int(cells[0])
	return -1


## What `bar` shows, to compare two of them.
func _shown(bar: ManorBar) -> Array:
	if bar == null:
		return []
	return [bar.cell, bar.estimate, bar.people.lo, bar.people.hi,
		[bar.worth.lo, bar.worth.hi] if bar.worth != null else []]


func test_every_manor_of_a_controlled_province_shows_exactly() -> void:
	var s := SuiteData.campaign(repo, 7)
	var rows := ManorBars.rows(repo, s)
	var want: Array = []
	for prov: String in MapManors.controlled_provinces(repo, s):
		want.append_array(MapManors.manors_of_province(repo, prov, s))
	assert_eq(rows.size(), want.size(), "one row a manor of the crown's own land, no other")
	for bar in rows:
		assert_has(want, bar.cell)
		assert_false(bar.estimate)
		var line := RealmEconomy.line_of(repo, s, bar.cell)
		assert_eq([bar.people.lo, bar.people.hi], [int(line["people"]), int(line["people"])])
		assert_eq(bar.worth.lo, bar.worth.hi, "exact")
		assert_eq(bar.worth.middle(), int(line["tax"]) + int(line["strategic"]) + int(line["civil"]),
			"wealth is the month's tax and goods in gold")


func test_a_foreign_manor_shows_only_after_a_credible_report_on_it() -> void:
	var s := SuiteData.campaign(repo, 7)
	var cell := _foreign_manor(s)
	assert_gt(cell, -1)
	var cells_of := func() -> Array:
		return ManorBars.rows(repo, s).map(func(bar: ManorBar) -> int: return bar.cell)
	assert_does_not_have(cells_of.call(), cell, "unscouted: nothing")
	var at := Vector2.ZERO
	var subj := MapTarget.manor(cell, MapManors.code_of(repo, cell)).placed(at)
	MissiveLog.add(repo, s, MissiveLog.make("spy", "rumour", 1, subj, "rumour",
		[MissiveLog.span("people", "People", 900, 1500)]))
	assert_does_not_have(cells_of.call(), cell, "a rumour is not scouting it clearly")
	MissiveLog.add(repo, s, MissiveLog.make("spy", "credible", 2, subj, "report",
		[MissiveLog.span("people", "People", 1000, 1400), MissiveLog.span("worth", "Worth", 40, 60)]))
	var bar: ManorBar = null
	for one in ManorBars.rows(repo, s):
		if one.cell == cell:
			bar = one
	assert_not_null(bar, "a credible report shows it")
	assert_true(bar.estimate, "as an estimate")
	assert_eq(bar.people.middle(), 1200, "its middle")
	assert_eq([bar.people.lo, bar.people.hi], [1000, 1400])
	assert_eq(bar.worth.middle(), 50)
	assert_eq(ManorBars.most_people([bar]), 1400, "the scale counts an estimate's high end")


## The hover asks for one manor's row alone; it must read what the bars show.
func test_one_manors_row_is_the_row_the_bars_show() -> void:
	var s := SuiteData.campaign(repo, 7)
	var foreign := _foreign_manor(s)
	assert_null(ManorBars.row_of(repo, s, foreign), "unscouted: nothing")
	var subj := MapTarget.manor(foreign, MapManors.code_of(repo, foreign)).placed(Vector2.ZERO)
	for people: int in [900, 1000]:  # two letters: the newer one counts
		MissiveLog.add(repo, s, MissiveLog.make("spy", "credible", 2, subj, "report",
			[MissiveLog.span("people", "People", people, 1400)]))
	for dev: bool in [false, true]:
		Intel.dev_all = dev
		var shown: Dictionary = {}
		for bar in ManorBars.rows(repo, s):
			shown[bar.cell] = _shown(bar)
		assert_has(shown, foreign)
		var wrong: Array = repo.manors.keys().filter(func(cell: int) -> bool:
			return _shown(ManorBars.row_of(repo, s, cell)) != shown.get(cell, []))
		assert_eq(wrong, [], "every manor, shown or not (DEV MODE: %s)" % dev)
	assert_null(ManorBars.row_of(repo, null, foreign))
	assert_null(ManorBars.row_of(repo, s, -1), "no manor there")


func test_a_spy_report_on_a_manor_carries_its_worth() -> void:
	var s := SuiteData.campaign(repo, 7)
	var cell := _foreign_manor(s)
	var at := MapTerrain.cell_center(repo, repo.cells[cell])
	var rep := SpySystem.report(repo, s, at, 1000, 0)
	var keys: Array = (rep["facts"] as Array).map(func(f: Dictionary) -> String: return String(f["key"]))
	assert_has(keys, "worth")
