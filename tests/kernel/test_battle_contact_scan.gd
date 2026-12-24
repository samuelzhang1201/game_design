extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The contact scan runs once per tactical substep of every day, over every
## crown unit against every foe: it must not pay the town check per pair.


func test_a_quiet_scan_reads_far_less_than_a_town_check_per_pair() -> void:
	var repo := SuiteData.counting(SuiteData.repo())
	var state := SuiteData.campaign(repo, 11)
	assert_gt(state.foes.size(), 0, "the campaign raises the hosts")
	BattleContacts.detect_contacts(repo, state)   # warm the grids and the roster
	assert_eq(state.battles.size(), 0, "nobody is in contact as the reign opens")
	var mine: Array = state.regiments.keys()
	var theirs: Array = state.foes.keys()
	repo.asked = 0
	for f: String in theirs:
		for p: String in mine:
			BattleContacts.town_contact(repo, state, ArmyGround.garrison_town(repo, state, p), f)
	var per_pair := repo.asked
	repo.asked = 0
	BattleContacts.detect_contacts(repo, state)
	var scan := repo.asked
	gut.p("%d pairs: a scan reads %d balance values, a town check per pair %d" % [mine.size() * theirs.size(), scan, per_pair])
	assert_gt(scan, 0, "the scan's reads are counted")
	assert_lt(scan * 3, per_pair, "a scan reads %d values, a town check per pair %d" % [scan, per_pair])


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
	Regiment.edit_of(state, own).x_m = 1000
	Regiment.edit_of(state, own).y_m = 2000
	Regiment.edit_of(state, own).facing_deg = 90
	Personnel.replace(repo, state, own, 200)
	for foe: String in state.foes:
		Regiment.edit_of(state, foe).x_m = 1000
		Regiment.edit_of(state, foe).y_m = 4000
		Regiment.edit_of(state, foe).facing_deg = 270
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


## How many contacts five more scans draw up. A contact drawn up and declined notes its foe on
## the crown's unit (`contact_declined`, which no refusal reads), so a note torn off before a
## scan is back after it only if the contact was drawn up in between.
func _drawn_up(repo: DataRepository, state: GameState, own: String, forget: bool) -> int:
	var drawn := 0
	for i: int in 5:
		if forget:
			state.contact_refused.clear()
		Regiment.edit_of(state, own).tie_part().unset("contact_declined")
		BattleContacts.detect_contacts(repo, state)
		drawn += (state.regiments[own].tie_read().contact_declined as Dictionary).size()
	return drawn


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
	# the same scans with the memory wiped before each: every refusal retried
	var plain := GameState.from_dict(state.to_dict())
	for i: int in 5:
		plain.contact_refused.clear()
		BattleContacts.detect_contacts(repo, plain)
	var again: Array = []
	for i: int in 5:
		BattleContacts.detect(repo, state, again)
	assert_eq(again, [], "a remembered refusal tells nothing new")
	assert_eq(state.to_dict(), plain.to_dict(), "and leaves the very state the retries leave")
	assert_eq(_drawn_up(repo, plain, String(f.own), true), 5 * state.foes.size(), "with the memory wiped, every scan draws every contact up")
	assert_eq(_drawn_up(repo, state, String(f.own), false), 0, "a remembered refusal is not drawn up again")
	# the ground opens: what the refusals read has changed, so the contact is drawn up again
	MarchPath.use(repo, _grid(repo, true))
	BattleContacts.detect_contacts(repo, state)
	assert_eq(state.battles.size(), 1, "a refusal is forgotten once its ground changes")
	MarchPath.forget()
