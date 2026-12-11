extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The contact scan runs once per tactical substep of every day, over every
## crown unit against every foe: it must not pay the town check per pair.


func test_a_quiet_scan_costs_far_less_than_a_town_check_per_pair() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 11)
	assert_gt(state.foes.size(), 0, "the campaign raises the hosts")
	BattleContacts.detect_contacts(repo, state)   # warm the grids and the roster
	assert_eq(state.battles.size(), 0, "nobody is in contact as the reign opens")
	var mine: Array = state.regiments.keys()
	var theirs: Array = state.foes.keys()
	var t0 := Time.get_ticks_usec()
	for f: String in theirs:
		for p: String in mine:
			BattleContacts.town_contact(repo, state, ArmyGround.garrison_town(repo, state, p), f)
	var per_pair := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	BattleContacts.detect_contacts(repo, state)
	var scan := Time.get_ticks_usec() - t0
	assert_lt(scan * 3, per_pair, "scan %d us, a town check per pair %d us" % [scan, per_pair])


const Personnel := preload("res://tests/kernel/personnel_helpers.gd")


## One crown unit with every foe of the campaign stood 2 km off it, on ground where no line can
## be drawn up (10 m cells, only the anchors' own cells open): every contact is declined.
func _crowded() -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := SuiteData.campaign(repo, 9445)
	state.town_seat.clear()
	var codes := state.regiments.keys()
	codes.sort()
	var own := String(codes[0])
	for code: String in codes:   # the one crown unit alone: the scan's own cost is its pairs
		if code != own:
			state.regiments.erase(code)
	state.regiments[own]["x_m"] = 1000
	state.regiments[own]["y_m"] = 2000
	state.regiments[own]["facing_deg"] = 90
	Personnel.replace(repo, state, own, 200)
	for foe: String in state.foes:
		state.foes[foe]["x_m"] = 1000
		state.foes[foe]["y_m"] = 4000
		state.foes[foe]["facing_deg"] = 270
		Personnel.replace(repo, state, foe, 200)
	repo.balance.army_march_grid_px = 1
	MarchPath.use(repo, _grid(repo, false))
	return {"repo": repo, "state": state, "own": own}


func _grid(repo: DataRepository, open: bool) -> MarchPath:
	var cells := PackedByteArray()
	cells.resize(500 * 500)
	cells.fill(0 if open else 255)
	for cell: Vector2i in [Vector2i(100, 200), Vector2i(100, 400), Vector2i(100, 408)]:
		cells[cell.y * 500 + cell.x] = 0
	return MarchPath.build(repo, 500, 500, 10, cells)


## The scan runs every tactical substep: a contact refused once must not be drawn up again
## (a candidate battle, its rows, every overlap check) while nothing it read has changed.
func test_a_refused_contact_is_not_drawn_up_again_until_something_changes() -> void:
	var f := _crowded()
	var repo: DataRepository = f.repo
	var state: GameState = f.state
	var first: Array = []
	BattleContacts.detect(repo, state, first)
	assert_eq(state.battles, [], "no line can be drawn up: nobody fights")
	assert_eq(first.filter(func(e: Dictionary) -> bool: return e.kind == "declined").size(), state.foes.size(),
		"every foe's contact is declined, and told once")
	# the same scans with the memory wiped before each: what the kernel did before
	var plain := GameState.from_dict(state.to_dict())
	var t0 := Time.get_ticks_usec()
	for i: int in 5:
		plain.contact_refused.clear()
		BattleContacts.detect_contacts(repo, plain)
	var retried := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	var again: Array = []
	for i: int in 5:
		BattleContacts.detect(repo, state, again)
	var remembered := Time.get_ticks_usec() - t0
	assert_eq(again, [], "a remembered refusal tells nothing new")
	assert_eq(state.to_dict(), plain.to_dict(), "and leaves the very state the retries leave")
	# priced over a scan with nobody in reach, which both pay alike
	var apart := GameState.from_dict(state.to_dict())
	for foe: String in apart.foes:
		apart.foes[foe]["x_m"] = 500000
	BattleContacts.detect_contacts(repo, apart)
	t0 = Time.get_ticks_usec()
	for i: int in 5:
		BattleContacts.detect_contacts(repo, apart)
	var quiet := Time.get_ticks_usec() - t0
	assert_lt((remembered - quiet) * 3, retried - quiet,
		"5 scans: remembering %d us, retrying %d us, nobody in reach %d us" % [remembered, retried, quiet])
	# the ground opens: what the refusals read has changed, so the contact is drawn up again
	MarchPath.use(repo, _grid(repo, true))
	BattleContacts.detect_contacts(repo, state)
	assert_eq(state.battles.size(), 1, "a refusal is forgotten once its ground changes")
	MarchPath.forget()
