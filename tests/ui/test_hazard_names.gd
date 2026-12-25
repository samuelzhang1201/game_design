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


## Take the Throne: the strip tells what lies on the crown's own land, the worst first. What lies
## abroad (the flood at Thatcham) and what does nothing (a fault line, the preaching) is not told.
func test_a_new_reign_tells_what_lies_on_the_crowns_land() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	root.set_process(false)
	await wait_process_frames(2)
	TranslationServer.set_locale("zh")   # the root took the player's own setting
	root.begin_new_reign()
	await wait_until(func() -> bool: return root.current_screen is ConversationScene, 5.0)
	await wait_process_frames(2)
	var told: Array = root.news_ticker().items().filter(func(line: String) -> bool: return "开始" in line)
	var names: Array = ["dearth", "wighamnian_revolters", "botfordan_avalanche"].map(func(id: String) -> String:
		return Words.text(session.kernel.data, session.kernel.state,
			Msg.make("hazard.news.over", {"hazard": session.kernel.state.hazards[id].label})).trim_suffix("已经过去。"))
	assert_eq(told.size(), names.size(), str(told))
	for i in mini(told.size(), names.size()):
		assert_string_starts_with(told[i], names[i])
	session.run(&"restart")


func test_the_marshals_list_of_robbers_names_a_pack_hazard_in_chinese() -> void:
	session.run(&"start_campaign", [42])
	var flood: Array = session.kernel.state.hazards.values().filter(func(h: Hazard) -> bool: return h.kind == "Flood")
	assert_false(flood.is_empty())
	var line := Words.text(session.kernel.data, session.kernel.state,
		Msg.make("letter.marshal.loss_robbed", {"lost": 3, "items": [flood[0].label]}))
	assert_true("洪水" in line, line)
