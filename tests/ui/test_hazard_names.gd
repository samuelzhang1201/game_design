extends SessionTest
## A hazard is named in the player's language wherever its name travels: the
## map pack's label is a mirrored cell (I18N.md §4, "Data"), and a `hazard`
## value is worded from it (Words.hazard_name).

var __locale := ""


func before_each() -> void:
	super()
	__locale = TranslationServer.get_locale()
	TranslationServer.set_locale("zh")


func after_each() -> void:
	TranslationServer.set_locale(__locale)
	super()


func test_the_news_that_a_flood_is_over_names_it_in_chinese() -> void:
	session.run(&"start_campaign", [42])
	var said: Array = []
	# the flood is seeded with the reign and lasts three months
	for day in 100:
		var pending: Variant = session.kernel.state.pending_event
		if pending != null:
			session.run(&"apply_event_choice", [pending.choices[0].choice_id])
		var reply: DayReply = session.run(&"advance_day")
		for line: Dictionary in reply.hazards:
			said.append(Words.text(session.kernel.data, session.kernel.state, line))
		if said.has("Thatcham洪水已经过去。"):
			break
	assert_has(said, "Thatcham洪水已经过去。")


func test_every_zone_of_the_pack_has_a_chinese_name() -> void:
	var data := session.kernel.data
	var rows := data.world_table("society", "zones")
	assert_false(rows.is_empty(), "the pack has zones")
	for row: Dictionary in rows.values():
		var label := String(row["label"])
		assert_ne(Words.hazard_name(data, null, label), label, label + " has a Chinese line")


func test_a_name_the_pack_does_not_hold_stands_as_it_is() -> void:
	assert_eq(Words.hazard_name(session.kernel.data, null, "Some Flood"), "Some Flood")
