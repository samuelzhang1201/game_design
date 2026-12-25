extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Policies := preload("res://tools/balance/chapter0_policies.gd")
## Explicit opt-in: the balance statements of the hungry year
## (docs/design/PROLOGUE_ACTS.md §3.4), held to Act I played on the real day
## loop with no map orders (beria, seed 44), each beat answered by a policy
## (tools/balance/chapter0_policies.gd). Five policies, each played once for the file:
## together they reach all four endings. tools/balance/chapter0_balance.gd prints the
## wider sweep the bond's lines were set from.

const SEED := 44
## first: the bond kept on the road of the burned mills; gentle: kept, the
## compromise; ledger: kept, the book shown; costliest and aggressive: the
## two ways §3.4 says the bond must fail.
const PLAYED := ["first", "costliest", "aggressive", "gentle", "ledger"]

var __runs: Dictionary = {}
var lines: Dictionary = {}
## The unrest line of a king who burned the mills, whose contentment is not read.
var iron_unrest := 0.0


func before_all() -> void:
	lines = __bond_lines(SuiteData.repo())
	for rule: BranchRule in SuiteData.repo().chapter_branches["c0_br_ending"]:
		var req := rule.requires
		if "flag=c0_path_suppress" in req:
			iron_unrest = float(req.get_slice("unrest<", 1).get_slice("&", 0))


## The run of `policy`, played the first time a test asks for it, so its time
## falls in a test and GUT's report counts it (tools/suite_times.py).
func __run(policy: String) -> Dictionary:
	if not __runs.has(policy):
		__runs[policy] = Policies.new(SuiteData.repo()).play(policy, SEED)
	return __runs[policy]


## The bond's four lines, read from the last rule of c0_br_ending that names
## them: {treasury, grain, unrest, content}.
func __bond_lines(data: DataRepository) -> Dictionary:
	var out := {}
	for rule: BranchRule in data.chapter_branches["c0_br_ending"]:
		var req := rule.requires
		for pair: Array in [["treasury>", "treasury"], ["grain>", "grain"], ["unrest<", "unrest"],
				["peasant_contentment>", "content"]]:
			var at := req.find(String(pair[0]))
			if at >= 0:
				out[pair[1]] = float(req.substr(at + String(pair[0]).length()).split("&")[0])
	return out


## Which of the four figures this run fails, in the bond's order.
func __failed(run: Dictionary) -> Array:
	var at: Dictionary = run["at_12"]
	var iron: bool = String((run["picked"] as Dictionary).get("c0_02", "")) == "suppress"
	var out: Array = []
	if float(at["treasury"]) <= float(lines["treasury"]):
		out.append("purse")
	if float(at["grain"]) <= float(lines["grain"]):
		out.append("stores")
	if float(at["unrest"]) >= (iron_unrest if iron else float(lines["unrest"])):
		out.append("peace")
	if not iron and float(at["content"]) <= float(lines["content"]):
		out.append("people")
	return out


func test_every_policy_plays_through_to_an_ending() -> void:
	assert_eq(lines.size(), 4, "the bond names four lines")
	assert_gt(iron_unrest, float(lines["unrest"]), "the iron bond bears more unrest")
	for p: String in PLAYED:
		var run := __run(p)
		assert_eq(String(run["error"]), "", p)
		assert_ne(String(run["ending"]), "", p + " reaches an ending")
		assert_false((run["at_12"] as Dictionary).is_empty(), p + " saw the reckoning")


func test_at_the_hungry_gap_the_valleys_relief_is_a_third_of_the_stores() -> void:
	for p: String in PLAYED:
		var stores := float((__run(p)["at_07"] as Dictionary).get("grain", INF))
		assert_lte(stores, 3.0 * 6000.0, "%s: C0-07 opens on %d" % [p, stores])


func test_the_most_expensive_answers_miss_the_purse() -> void:
	assert_has(__failed(__run("costliest")), "purse", str(__run("costliest")["at_12"]))
	for p: String in ["first", "gentle", "ledger"]:
		assert_false("purse" in __failed(__run(p)), "%s keeps the purse: %s" % [p, __run(p)["at_12"]])


func test_the_most_aggressive_answers_miss_the_peace_or_the_people() -> void:
	var failed := __failed(__run("aggressive"))
	assert_true("peace" in failed or "people" in failed, str(__run("aggressive")["at_12"]))


## The king who sent the relief and built nothing misses the stores by less than
## one mill's share; the one who shut them misses by more than every mill's.
func test_the_kings_own_mills_tip_the_stores_but_never_save_a_shut_granary() -> void:
	var data := SuiteData.repo()
	var line := float(lines["grain"])
	var lent := __run("costliest")
	assert_eq(String((lent["picked"] as Dictionary)["c0_07"]), "lend")
	var stores := float((lent["at_12"] as Dictionary)["grain"])
	assert_lte(stores, line)
	assert_gt(stores + data.bal("harvest_work_grain"), line)
	assert_lte(float((__run("aggressive")["at_12"] as Dictionary)["grain"]) + data.bal("harvest_works_cap"), line)


## The aggressive king shuts the stores at the hungry gap; the lean year's
## own toll raises unrest before the harvest, apart from any choice's line.
func test_a_king_who_refuses_relief_sees_the_hunger_itself() -> void:
	assert_eq(String((__run("aggressive")["picked"] as Dictionary).get("c0_07", "")), "refuse")
	assert_gt(float(__run("aggressive")["hunger_unrest"]), 0.0)


## C0-07's answer is a law, and it is in force in the valley while the corn still
## stands: its courier arrives before the harvest beat, whatever the answer.
func test_the_hungry_gaps_law_reaches_the_valley_before_the_harvest() -> void:
	var answers := {}
	for p: String in PLAYED:
		var run := __run(p)
		answers[String((run["picked"] as Dictionary)["c0_07"])] = p
		assert_gt(int(run["told_07"]), 0, p + ": the courier arrived")
		assert_lt(int(run["told_07"]), int(run["harvest"]), p)
	assert_gt(answers.size(), 1, "more than one answer was played: %s" % answers)


## Among them c0_13: a rich, calm, well fed reign that shows the ledger (`ledger`) reaches it.
func test_all_four_endings_are_reached() -> void:
	var families := {}
	for p: String in PLAYED:
		families[String(__run(p)["ending"]).substr(0, 5)] = p
	for e: String in ["c0_13", "c0_14", "c0_15", "c0_16"]:
		assert_true(families.has(e), "%s reached by none of %s" % [e, PLAYED])


## Waiting gains nothing: the first matter or the bond itself, left unanswered for three months,
## never keeps a bond that the same answers given in time would break. The famine comes with the
## reign, and the figures are those of the reckoning's own month.
func test_a_king_who_lets_the_council_wait_keeps_no_bond_he_would_have_broken() -> void:
	var player := Policies.new(SuiteData.repo())
	for held: String in ["c0_01", "c0_06"]:
		var late := player.play("costliest", SEED, held, 3)
		assert_eq(String(late["error"]), "", held)
		assert_gt(int(late["day"]), int(__run("costliest")["day"]), held + " was left waiting")
		assert_true(String(late["ending"]).begins_with("c0_16"), "%s held: %s at %s" % [held, late["ending"], late["at_12"]])
		assert_gt(float(late["hunger_unrest"]), 0.0, held + ": the hunger did not wait")
