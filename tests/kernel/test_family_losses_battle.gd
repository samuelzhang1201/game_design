extends GutTest
## A resolved battle round feeds FamilyLosses once per unit, replay-safe.

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var repo: DataRepository
var state: GameState
var realm: String

func before_each() -> void:
	repo = SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo()))
	# A single front piece makes the authored 100-per-mille casualty tier fully reachable.
	repo.balance["battle_group_size"] = 10000
	repo.balance["family_loss_opinion_dead_cadre"] = -2
	repo.balance["family_loss_opinion_dead_named"] = -2
	state = Scenario.contact(repo, 10)
	# Family casualty arithmetic assumes a melee attacker, not ranged reach.
	for code: String in state.foes:
		var fit := ArmySystem.fit_count(repo, state, code)
		for arm: String in repo.arms:
			Unit.edit_of(state, code).set_men(arm, 0)
		Unit.edit_of(state, code).infantry = fit
	realm = repo.resolve_realm("player_realm")
	BattleContacts.detect_contacts(repo, state)
	state.battles[0].att.order = Battle.Order.new("attack")
	state.battles[0].def.order = Battle.Order.new("hold")
	for entry: Regiment in state.regiments.values() + state.foes.values():
		entry.morale = 80
		entry.supplies = 10000
	var c := Character.new()
	c.id = "h1"
	c.family_name = "Harrow"
	c.kingdom = realm
	c.opinion = 10
	state.characters["h1"] = c

## Make every cohort of the player's unit a Harrow noble cadre (or commoners).
func _make_nobles(noble: bool) -> void:
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if state.regiments.has(String(cohort.unit_code)):
			cohort.identity = "noble" if noble else "commoner"
			cohort.family_name = "Harrow" if noble else ""

func _dead_heads() -> int:
	var receipt: PersonnelReceipt = state.military_events["battle:%d:round:1:personnel" % state.battles[0].id]
	var total := 0
	for move in receipt.moves:
		if move.to == "dead" and state.regiments.has(state.military_cohorts[move.cohort_id].unit_code):
			total += move.count
	return total

func test_round_death_moves_opinion_and_reports_place_and_order() -> void:
	_make_nobles(true)
	BattleSystem.settle_day(repo, state)
	var heads := _dead_heads()
	assert_gt(heads, 0)
	assert_eq((state.characters["h1"] as Character).opinion, 10 - 2 * heads)
	var rows: Array[FamilyLosses.Grief] = state.battles[0].book.family_changes
	assert_gt(rows.size(), 0)
	var reason := Words.text(repo, state, rows[0].reason)
	assert_true(reason.contains(BattleSystem.place_label(repo, state, state.battles[0].town, state.battles[0].at())), reason)
	assert_true(reason.contains("(all-out attack)") or reason.contains("(hold position)"), reason)

func test_same_round_replay_applies_and_appends_nothing_twice() -> void:
	_make_nobles(true)
	BattleSystem.settle_day(repo, state)
	var b: Battle = state.battles[0]
	var opinion := (state.characters["h1"] as Character).opinion
	var rows_before := StateRecord.save_list(b.book.family_changes)
	# Replay the round as a failed-and-retried settlement would: pending kept, round not counted.
	var pending := PendingRound.from_dict({"day": 10, "round": 1, "att": b.att.units.duplicate(), "def": b.def.units.duplicate(),
		"tier": {"tier": "attacker_routed", "attacker_loss_permille": 150, "defender_loss_permille": 30, "wounded_share_permille": 600,
			"attacker_morale": -20, "defender_morale": 5}, "reason": "r", "contexts": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}})
	BattleSystem.settle_family_losses(repo, state, b, pending, 1)
	assert_eq((state.characters["h1"] as Character).opinion, opinion)
	assert_eq(StateRecord.save_list(b.book.family_changes), rows_before)
	var twin := Scenario.roundtrip(state)
	BattleSystem.settle_family_losses(repo, twin, twin.battles[0], pending, 1)
	assert_eq((twin.characters["h1"] as Character).opinion, opinion)
	assert_eq(StateRecord.save_list(twin.battles[0].book.family_changes), rows_before)

func test_commoner_only_round_records_no_row() -> void:
	_make_nobles(false)
	BattleSystem.settle_day(repo, state)
	assert_eq((state.characters["h1"] as Character).opinion, 10)
	assert_eq(state.battles[0].book.family_changes.size(), 0)

func test_receipt_that_moved_nobody_reads_as_no_loss() -> void:
	_make_nobles(true)
	var b: Battle = state.battles[0]
	PersonnelReceipt.file(state, "battle:%d:round:1:personnel" % b.id, {})
	BattleSystem.settle_family_losses(repo, state, b, PendingRound.from_dict({"att": b.att.units, "def": b.def.units, "contexts": {}}), 1)
	assert_eq(b.book.family_changes.size(), 0)
