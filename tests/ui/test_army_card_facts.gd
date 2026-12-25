extends SessionTest
## An army's card says everything the kernel tells it: each fact as a named row under one of
## the card's headings (data/screens/ui/fact_card_sections.csv), or named as left out
## (MapDetailPanel.ARMY_FACTS_AN_ICON_SAYS).


## A regiment of the crown that forages, has lost men and changes its stance tomorrow, its card.
func _own_card() -> FactCard.Army:
	session.run(&"start_campaign", [42])
	var data := session.kernel.data
	var state := session.kernel.state
	var codes: Array = state.regiments.keys()
	codes.sort()
	var code := ""
	for c: String in codes:
		var row := Units.row(data, c, state)
		if row != null and not row.is_naval and row.kingdom_code == data.resolve_realm("player_realm"):
			code = c
			break
	assert_ne(code, "", "a land regiment of the crown")
	var stances: Array = data.battle_stances.keys()
	stances.erase(BattleSystem.stance_of(state, code))
	session.fixture(func(st: GameState) -> void:
		var e := Regiment.edit_of(st, code)
		e.provisions.forage = "law"
		e.desertion.deserters = 37
		e.stance_next = stances[0])
	return MapRegiments.army_card(data, code, session.kernel.state)


## A column of another realm last seen two days ago, its card (the ghost's).
func _ghost_card() -> FactCard.Army:
	var data := session.kernel.data
	var state := session.kernel.state
	var codes: Array = state.army_roster.keys()
	codes.sort()
	var foe := ""
	for c: String in codes:
		if Units.row(data, c, state).kingdom_code != data.resolve_realm("player_realm"):
			foe = c
			break
	assert_ne(foe, "", "a column of another realm")
	session.fixture(func(st: GameState) -> void:
		st.sightings[foe] = Sighting.from_dict({"kind": "unit", "code": foe, "x_m": 1000, "y_m": 1000,
			"day": st.absolute_day() - 2, "source": "seen", "men": 500}))
	return MapRegiments.army_card(data, Sighting.GHOST_CODE + foe, session.kernel.state)


## Every fact of `card` is a row on the panel, placed by the sections table, or left out by name.
func _assert_told(card: FactCard.Army) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var panel := MapDetailPanel.create()
	add_child_autofree(panel)
	await wait_process_frames(1)
	panel.show_card(card)
	await wait_process_frames(1)
	var placed: Array = []
	for sec: Dictionary in data.fact_card_sections:
		if (sec["cards"] as Array).has("army"):
			placed.append_array(sec["fields"])
	var texts: Array = panel.fields().find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	var told := 0
	for f in card.facts:
		if f.code in MapDetailPanel.ARMY_FACTS_AN_ICON_SAYS:
			continue
		var key := f.code if f.code != "" else Msg.key_of(f.label)
		assert_true(key in placed, key + " stands under a heading")
		assert_has(texts, Words.text(data, state, f.text), key + " is on the card")
		var name := Words.text(data, state, f.label) if not Msg.is_blank(f.label) \
			else Words.say(data, state, "card.field." + f.code)
		assert_has(texts, name, key + " is named")
		told += 1
	assert_gt(told, 0)


func test_a_regiment_of_the_crown_says_its_stance_and_its_conduct() -> void:
	var card := _own_card()
	assert_not_null(card.fact("battle_stance"), "the kernel tells a stance")
	assert_eq(card.facts.filter(func(f: FactCard.Fact) -> bool: return f.code == "").size(), 2,
		"that it forages, and who has deserted")
	await _assert_told(card)


func test_an_enemy_out_of_sight_says_when_and_where_he_was_last_seen() -> void:
	_own_card()
	var card := _ghost_card()
	assert_not_null(card.fact("sighted"))
	assert_not_null(card.fact("last_known_near"))
	await _assert_told(card)
