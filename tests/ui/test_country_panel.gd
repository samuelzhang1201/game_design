extends SessionTest
## The country card: the realm's temper — unrest, legitimacy, the army's drill
## and the church — is on the player's own country's card; a foreign card does
## not show it.

func test_the_players_own_card_carries_the_realms_temper() -> void:
	session.run(&"start_campaign", [42])
	var panel := CountryPanel.create()
	add_child_autofree(panel)
	await wait_process_frames(1)
	var mine := session.kernel.data.resolve_realm("player_realm")
	panel.show_country(mine)
	for key in CountryPanel.REALM_METRICS:
		assert_eq(panel.realm_metric_text(key), str(int(session.kernel.state.metrics[key])), key)
	session.fixture(func(s: GameState) -> void: s.metrics["unrest"] = 37.0)
	session.fixture()
	assert_eq(panel.realm_metric_text("unrest"), "37", "it follows the live metric")
	var foreign := ""
	for code: String in session.kernel.data.kingdoms:
		if code != mine:
			foreign = code
			break
	panel.show_country(foreign)
	assert_eq(panel.realm_metric_text("unrest"), "", "a foreign court's temper is not shown")


func __words_of(panel: CountryPanel) -> Array:
	return [panel.title_label().text] + panel.rows().get_children().map(func(l: Label) -> String: return l.text)


## A card in a closed column is written when the column opens, with the country hovered by then.
func test_a_card_nobody_sees_is_written_when_it_is_seen() -> void:
	session.run(&"start_campaign", [42])
	var column := VBoxContainer.new()
	add_child_autofree(column)
	var panel := CountryPanel.attach(column)
	var codes: Array = session.kernel.data.kingdoms.keys()
	column.hide()
	panel.show_country(codes[0])
	panel.show_country(codes[1])
	assert_eq(panel.rows().get_child_count(), 0, "nothing is written for nobody")
	assert_eq(panel.shown_country(), codes[1])
	column.show()
	assert_eq(panel.title_label().text, String(session.kernel.data.kingdoms[codes[1]]["label"]))
	assert_gt(panel.rows().get_child_count(), 0)


## The cursor goes to and fro over a border: each country's card is the one a fresh card would be,
## and one returned to after a change of the realm tells the change.
func test_a_country_returned_to_reads_as_a_new_card_would() -> void:
	session.run(&"start_campaign", [42])
	var panel := CountryPanel.create()
	add_child_autofree(panel)
	var codes: Array = session.kernel.data.kingdoms.keys()
	for code: String in codes + ["", codes[0], "", codes[0], codes[1]]:
		panel.show_country(code)
		assert_eq(panel.visible, code != "")
		if code == "":
			continue
		var fresh := CountryPanel.create()
		add_child_autofree(fresh)
		fresh.show_country(code)
		assert_eq(__words_of(panel), __words_of(fresh), code)
	var before := __words_of(panel)
	panel.show_country("")
	session.fixture(func(st: GameState) -> void: st.grievance[codes[1]] = 7)
	panel.show_country(codes[1])
	assert_ne(__words_of(panel), before, "the grievance stored meanwhile is on the card")


## The card's court line in English, "" when it has none.
func __court_line(panel: CountryPanel, code: String) -> String:
	panel.show_country(code)
	for row: Label in panel.rows().get_children():
		if row.text.begins_with("Court: "):
			return row.text
	return ""


func __court_size(code: String) -> int:
	return session.kernel.data.roles.filter(func(r: Dictionary) -> bool: return String(r.get("kingdom", "")) == code).size()


## The card names the ruler and the holders of the great offices and counts the
## others, so it fits on the screen. A holder from the roster is named and counted once.
func test_the_court_line_names_the_ruler_and_the_great_offices_and_counts_the_rest() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.council["admiral"] = "char_captain_hale")
	var panel := CountryPanel.create()
	add_child_autofree(panel)
	var state := session.kernel.state
	var mine := session.kernel.data.resolve_realm("player_realm")
	var names: Array = [(state.characters["you"] as Character).display_name]
	for seat: String in state.council:
		names.append((state.characters[state.council[seat]] as Character).display_name)
	assert_has(names, "Captain Hale Fenwick")
	# of the roster, the king and Hale are named; the founding ministers are not on it
	assert_eq(__court_line(panel, mine), "Court: %s, and %d more" % [", ".join(names), __court_size(mine) - 2])


## A court with no ruler or great office to name shows its first few names.
func test_a_court_without_a_ruler_names_a_few_and_counts_the_rest() -> void:
	session.run(&"start_campaign", [42])
	var panel := CountryPanel.create()
	add_child_autofree(panel)
	var march := session.kernel.data.resolve_realm("march_realm")
	var shown := int(session.kernel.data.bal("country_card_court_names"))
	var names: Array = []
	for role: Dictionary in session.kernel.data.roles:
		if String(role.get("kingdom", "")) == march and names.size() < shown:
			names.append(String(role["display_name"]))
	assert_eq(__court_line(panel, march), "Court: %s, and %d more" % [", ".join(names), __court_size(march) - shown])
