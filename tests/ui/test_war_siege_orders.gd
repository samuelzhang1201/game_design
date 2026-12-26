extends SessionTest
const CrownSiege := preload("res://tests/crown_siege.gd")
## The siege's block on the docked folio (WarSiegeOrders): shown for a unit before an enemy town, its
## figures sent as the men's division, a figure set but not sent kept while the days go by.

var siege: CrownSiege
var panel: WarFolioPanel


func before_each() -> void:
	siege = CrownSiege.new("walls", session.kernel.data)
	siege.besiege([siege.near, siege.far])
	siege.until_open()
	session.run(&"adopt_state", [siege.state])
	panel = load("res://scenes/war_room/war_folio.tscn").instantiate()
	panel.size = Vector2(1000, 640)
	add_child_autofree(panel)


func _block() -> WarSiegeOrders:
	return panel.get_node("%SiegeOrders") as WarSiegeOrders


func _spin(tactic: String) -> SpinBox:
	for row in _block().get_node("%Works").get_children():
		if row.get_meta("tactic", "") == tactic:
			return row.get_node("Men") as SpinBox
	return null


func test_the_block_stands_only_for_a_unit_of_the_siege() -> void:
	panel.open_for(siege.near)
	assert_true(_block().visible)
	assert_string_contains((_block().get_node("%SiegeTitle") as Label).text, siege.repo.burg_label(siege.town))
	assert_true((_block().get_node("%Storm") as Button).disabled, "no way in yet")
	var other: String = siege.state.regiments.keys().filter(func(code: String) -> bool: return not code in [siege.near, siege.far])[0]
	panel.open_for(other)
	assert_false(_block().visible)


func test_the_figures_are_sent_as_the_division() -> void:
	panel.open_for(siege.near)
	_spin("blockade").value = 300
	_spin("ladders").value = 200
	panel.refresh()
	assert_eq(int(_spin("ladders").value), 200, "kept while it is not sent")
	(_block().get_node("%Divide") as Button).pressed.emit()
	await wait_process_frames(3)
	assert_eq(Siege.at_town(session.kernel.state, siege.town).alloc["ladders"], 200)
	assert_eq(Siege.at_town(session.kernel.state, siege.town).alloc["blockade"], 300)


func test_too_many_men_cannot_be_sent() -> void:
	panel.open_for(siege.near)
	_spin("ladders").value = 200
	assert_true((_block().get_node("%Divide") as Button).disabled, "all of them blockade already")
	assert_ne((_block().get_node("%SiegeQuote") as Label).text, "")
