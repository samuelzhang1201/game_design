extends GutTest
## The parley's duel (docs/design/BATTLE_PARLEY.md §5.2, §5.4): the offer, the king's or
## the commander's answer, the two draws, the loser's fate and what it costs.
const SuiteData := preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

const HOST := "host_test"


## A formed contact battle (the crown "def", the foe "att"), one named commander a side,
## or two on the crown's side with `second`. The foe belongs to HOST.
func _battle(second := false) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	var s := Scenario.contact(repo, 10)
	BattleContacts.detect_contacts(repo, s)
	var b: Battle = s.battles[0]
	if second:
		# a second crown line beside the first, with its own named commander
		var code := String(Play.land_regiments(repo, 400)[2])
		var first: Regiment = s.regiments[String(b.def.units[0])]
		Play.place(repo, s, code, Vector2i(first.x_m, first.y_m), ArmySystem.ORDER_STANDBY)
		b.def.units.append(code)
	var formed := {}
	for side: String in ["att", "def"]:
		for code: String in b.side(side).units:
			formed[code] = s.absolute_day()
	b.ground.formed_day = formed
	for code: String in b.att.units:
		Regiment.edit_of(s, code).host = HOST
	s.ai_hosts[HOST] = HostMind.from_dict({})
	var f := {"repo": repo, "state": s, "battle": b, "crown": BattleParley.champions(repo, s, b, "def"),
		"foe": BattleParley.champions(repo, s, b, "att")[0]}
	# plain men: no traits, even skills, a cautious foe who never calls
	for id: String in f.crown + [f.foe]:
		_arm(s, id, 10, 50)
		(s.characters[id] as Character).traits = []
	(s.characters[f.foe] as Character).attributes["temper"] = 0
	(s.characters[f.foe] as Character).attributes["boldness"] = 0
	return f


func _arm(s: GameState, id: String, martial: int, bold: int) -> void:
	var c: Character = s.characters[id]
	c.skills["sk_martial"] = martial
	c.attributes["boldness"] = bold
	c.attributes["health"] = 50


func _king_on_field(f: Dictionary) -> void:
	var at := Units.at_m(f.repo, f.state, String(f.battle.def.units[0]))
	f.state.king_state.x_m = at.x
	f.state.king_state.y_m = at.y


## The foe calls: bold, hot and the better lance.
func _foe_calls(f: Dictionary) -> void:
	var c: Character = f.state.characters[f.foe]
	c.skills["sk_martial"] = 20
	c.attributes["boldness"] = 90
	c.attributes["temper"] = 90


## Fix the winner: the crown's odds held at `odds` whatever the men.
func _odds(f: Dictionary, odds: int) -> void:
	f.repo.balance["duel_odds_min_permille"] = odds
	f.repo.balance["duel_odds_max_permille"] = odds


func _cohort(f: Dictionary, code: String) -> MilitaryCohort:
	return f.state.military_cohorts[(f.state.military_rosters[code] as UnitRoster).commander_cohort_id]


func _opinion(f: Dictionary, id: String) -> int:
	return (f.state.characters[id] as Character).opinion


func test_offer_blocks_once_and_survives_a_save() -> void:
	var f := _battle()
	_king_on_field(f)
	var rng: Dictionary = f.state.rng.to_dict()
	var first := BattleParley.offer(f.repo, f.state, int(f.battle["id"]))
	assert_eq(first.status, "blocked")
	var decision: Dictionary = first.decision
	assert_eq(decision.token, "parley:%d:%d" % [int(f.battle["id"]), f.state.absolute_day()])
	assert_eq(decision.kind, "parley")
	assert_eq(decision.step, "duel")
	assert_eq(decision.called, "")
	assert_eq(decision.choices, ["champion:" + String(f.crown[0]), "pass"])
	assert_eq(f.battle.talk.rites.pending.to_dict(), decision)
	assert_eq(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision, decision)
	var restored := Scenario.roundtrip(f.state)
	assert_eq(BattleParley.offer(f.repo, restored, int(f.battle["id"])).decision, decision)
	assert_eq(f.state.rng.to_dict(), rng, "an offer draws nothing")
	assert_eq(restored.rng.to_dict(), rng)


func test_a_called_offer_lists_refuse() -> void:
	var f := _battle()
	_king_on_field(f)
	_foe_calls(f)
	var decision: Dictionary = BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision
	assert_eq(decision.called, f.foe)
	assert_eq(decision.choices, ["champion:" + String(f.crown[0]), "refuse"])


func test_a_fight_takes_exactly_two_draws_and_replays() -> void:
	var f := _battle()
	_king_on_field(f)
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 80  # he accepts any call
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var expect := Rng.from_dict(f.state.rng.to_dict())
	var w := expect.randi_range(0, 999)
	var roll := expect.randi_range(0, 999)
	var fate := "unhorsed" if roll < 400 else "wounded" if roll < 750 else "captured" if roll < 900 else "killed"
	var odds := BattleParley.odds_permille(f.repo, f.state.characters[f.crown[0]], f.state.characters[f.foe])
	var result := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0]))
	assert_eq(result.status, "accepted")
	var duel := result.duel
	assert_eq(duel.called_by, "def")
	assert_eq(duel.crown, f.crown[0])
	assert_eq(duel.enemy, f.foe)
	assert_eq(duel.crown_code, f.battle.def.units[0])
	assert_eq(duel.enemy_code, f.battle.att.units[0])
	assert_eq(duel.refused_by, "")
	assert_eq(duel.winner, "def" if w < odds else "att")
	assert_eq(duel.passes, 1 + w % 3)
	assert_eq(duel.fate, fate)
	assert_eq(f.state.rng.to_dict(), expect.to_dict(), "a fight is exactly two draws")
	assert_null(f.battle.talk.rites.pending)
	assert_eq(Rows.of(f.battle.talk.rites.duel), Rows.of(duel))
	assert_eq(f.battle.talk.rites.day, f.state.absolute_day())
	assert_eq(int(f.state.ai_hosts[HOST].parley_after_day), f.state.absolute_day() + 10)
	var noted: Array = f.battle.book.report_events.filter(func(e: Dictionary) -> bool: return e.kind == "duel")
	assert_eq(noted.size(), 1)
	var saved: Dictionary = f.state.to_dict()
	var again := BattleParley.choose(f.repo, f.state, token, "pass")
	assert_eq(again.status, "duplicate")
	assert_eq(Rows.of(again.duel), Rows.of(duel))
	assert_eq(f.state.to_dict(), saved, "a duplicate answer changes nothing")
	assert_eq(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).status, "complete")
	assert_eq(BattleParley.choose(f.repo, f.state, "parley:999:1", "pass").status, "stale")


func test_the_winner_gains_morale_and_prestige() -> void:
	var f := _battle()
	_king_on_field(f)
	_odds(f, 1000)
	f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "unhorsed", "weight": 1})] as Array[DuelFate]
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 80
	var crown_code := String(f.battle.def.units[0])
	var foe_code := String(f.battle.att.units[0])
	Regiment.edit_of(f.state, crown_code).morale = 95
	var prestige := int((f.state.characters[f.crown[0]] as Character).attributes.get("prestige", 50))
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_eq(duel.winner, "def")
	assert_eq(duel.fate, "unhorsed")
	assert_eq(f.state.regiments[crown_code].morale, 100, "held at 100")
	assert_eq(f.state.foes[foe_code].morale, 60)
	assert_eq(int((f.state.characters[f.crown[0]] as Character).attributes["prestige"]), prestige + 8)
	var kinds: Array = duel.effects.map(func(e: Dictionary) -> String: return "%s %s %d" % [e.kind, e.who, int(e.delta)])
	assert_has(kinds, "morale %s 5" % crown_code)
	assert_has(kinds, "morale %s -10" % foe_code)
	assert_has(kinds, "prestige %s -8" % f.foe)
	for e: Dictionary in duel.effects:
		assert_true(Msg.is_message(e.reason), "every effect carries its reason")
	assert_eq(_cohort(f, foe_code).count_of("fit"), 1, "unhorsed is no wound")


func test_story_cast_only_wounded() -> void:
	var f := _battle()
	_king_on_field(f)
	_odds(f, 0)
	f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "killed", "weight": 1})] as Array[DuelFate]
	f.repo.commissions[f.crown[0]].story_cast = true
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 80
	var cohort_id := (f.state.military_rosters[String(f.battle.def.units[0])] as UnitRoster).commander_cohort_id
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_eq(duel.winner, "att")
	assert_eq(duel.fate, "wounded")
	var cohort: MilitaryCohort = f.state.military_cohorts[cohort_id]
	assert_eq(cohort.count_of("wounded"), 1)
	assert_eq(cohort.count_of("dead"), 0)
	assert_eq(f.battle.book.family_changes.size(), 0, "no house mourns a wound")


func test_killed_noble_costs_his_house() -> void:
	var f := _battle()
	_king_on_field(f)
	_odds(f, 0)
	f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "killed", "weight": 1})] as Array[DuelFate]
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 80
	var code := String(f.battle.def.units[0])
	var cohort_id := (f.state.military_rosters[code] as UnitRoster).commander_cohort_id
	var before := {}
	for id: String in f.state.characters:
		before[id] = _opinion(f, id)
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var shown := BattleParley.fall_price(f.repo, f.state, f.battle, String(f.crown[0]))
	assert_eq(shown.size(), 1, "the window says what his house will feel")
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_eq(duel.fate, "killed")
	assert_eq((f.state.military_cohorts[cohort_id] as MilitaryCohort).count_of("dead"), 1)
	var rows: Array[BattleRecord.Grief] = f.battle.book.family_changes
	assert_false(rows.is_empty(), "his house feels it")
	assert_has(f.battle.book.family_loss_ids, token + ":family")
	var kin := {}
	for row in rows:
		assert_eq(row.family, (f.state.characters[f.crown[0]] as Character).family_name)
		assert_eq(row.reason.params.order, Msg.make("battle.duel.order"))
		kin[row.person] = int(kin.get(row.person, 0)) + row.delta
	# the king chose him: each of his kin takes it a little worse
	for person: String in kin:
		assert_eq(_opinion(f, person), int(before[person]) + int(kin[person]) - 5, person)
		assert_eq(_opinion(f, person) - int(before[person]), -int(shown[0].params.amount), person + ": as the window said")
	var worse: Array = duel.effects.filter(func(e: Dictionary) -> bool:
		return e.kind == "opinion" and e.reason.key == "battle.reason.duel_killed_chosen")
	assert_eq(worse.size(), kin.size())
	assert_eq(duel.effects.filter(func(e: Dictionary) -> bool: return e.kind == "opinion").size(), rows.size() + kin.size())


func test_an_enemy_champions_death_costs_the_king_nothing_more() -> void:
	var f := _battle()
	_king_on_field(f)
	_odds(f, 1000)
	f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "killed", "weight": 1})] as Array[DuelFate]
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 80
	# a kinsman of the foe at the crown's court, so his death is charged to someone
	(f.state.characters["char_marshal"] as Character).family_name = _cohort(f, String(f.battle.att.units[0])).family_name
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_eq(duel.winner, "def")
	assert_eq(duel.fate, "killed")
	assert_false(f.battle.book.family_changes.is_empty(), "his kin at court are charged")
	assert_eq(duel.effects.filter(func(e: Dictionary) -> bool:
		return e.kind == "opinion" and e.reason.key == "battle.reason.duel_killed_chosen"), [])


func test_killed_by_the_commanders_choice_is_no_worse() -> void:
	var f := _battle()
	var at := Units.at_m(f.repo, f.state, String(f.battle.def.units[0]))
	f.state.king_state.x_m = at.x + 20000
	f.state.king_state.y_m = at.y
	_foe_calls(f)
	_arm(f.state, f.crown[0], 20, 50)
	_odds(f, 0)
	f.repo.balance["duel_accept_odds_permille"] = 0  # he accepts even at these odds
	f.repo.balance["duel_call_odds_permille"] = 0  # and the foe still calls
	f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "killed", "weight": 1})] as Array[DuelFate]
	var duel := BattleParley.offer(f.repo, f.state, int(f.battle["id"])).duel
	assert_eq(duel.fate, "killed")
	assert_false(f.battle.book.family_changes.is_empty())
	assert_eq(duel.effects.filter(func(e: Dictionary) -> bool:
		return e.kind == "opinion" and e.reason.key == "battle.reason.duel_killed_chosen"), [])


func test_a_call_with_no_one_to_answer_lapses() -> void:
	var f := _battle()
	_king_on_field(f)
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	UnitRoster.edit_of(f.state, String(f.battle.att.units[0])).vacate(Msg.make("test"))
	var rng: Dictionary = f.state.rng.to_dict()
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_true(duel.lapsed)
	assert_eq(duel.winner, "")
	assert_eq(duel.refused_by, "")
	assert_eq(duel.effects, [])
	assert_eq(f.battle.book.report_events.filter(func(e: Dictionary) -> bool: return e.kind == "duel"), [])
	assert_eq(int(f.state.ai_hosts[HOST].parley_after_day), f.state.absolute_day() + 10, "the host was challenged")
	assert_eq(f.state.rng.to_dict(), rng)


func test_refusing_a_caller_who_left_costs_nothing() -> void:
	var f := _battle()
	_king_on_field(f)
	_foe_calls(f)
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	UnitRoster.edit_of(f.state, String(f.battle.att.units[0])).vacate(Msg.make("test"))
	var legitimacy := float(f.state.metrics.legitimacy)
	var code := String(f.battle.def.units[0])
	var morale: int = f.state.regiments[code].morale
	var marshal := _opinion(f, "char_marshal")
	var result := BattleParley.choose(f.repo, f.state, token, "refuse")
	assert_eq(result.status, "accepted")
	assert_true(result.duel.lapsed)
	assert_eq(result.duel.refused_by, "")
	assert_eq(result.duel.effects, [])
	assert_eq(float(f.state.metrics.legitimacy), legitimacy)
	assert_eq(f.state.regiments[code].morale, morale)
	assert_eq(_opinion(f, "char_marshal"), marshal)


func test_a_fate_table_must_weigh_something() -> void:
	assert_ne(DataLoad.duel_fates_error([]), "")
	assert_ne(DataLoad.duel_fates_error([DuelFate.new()]), "")
	assert_eq(DataLoad.duel_fates_error(SuiteData.loaded().duel_fates), "")


func test_captured_goes_to_the_winner_and_killed_without_quarter() -> void:
	var f := _battle()
	_king_on_field(f)
	_odds(f, 0)
	f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "captured", "weight": 1})] as Array[DuelFate]
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 80
	var code := String(f.battle.def.units[0])
	var foe_code := String(f.battle.att.units[0])
	var cohort_id := (f.state.military_rosters[code] as UnitRoster).commander_cohort_id
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_eq(duel.fate, "captured")
	assert_eq((f.state.military_cohorts[cohort_id] as MilitaryCohort).count_of("captured_current"), 1)
	var held: Array = f.state.prisoner_batches.values().filter(func(b: PrisonerBatch) -> bool: return f.crown[0] in b.named_ids)
	assert_eq(held.size(), 1)
	assert_eq(held[0].holder_code, foe_code)

	var g := _battle()
	_king_on_field(g)
	_odds(g, 0)
	g.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": "captured", "weight": 1})] as Array[DuelFate]
	(g.state.characters[g.foe] as Character).attributes["boldness"] = 80
	Regiment.edit_of(g.state, String(g.battle.att.units[0])).received_laws = {"quarter": LawVersion.new("refuse", 0)}
	var their_token := String(BattleParley.offer(g.repo, g.state, int(g.battle["id"])).decision.token)
	assert_eq(BattleParley.choose(g.repo, g.state, their_token, "champion:" + String(g.crown[0])).duel.fate, "killed")
	assert_true(g.state.prisoner_batches.is_empty())


func test_refusal_costs_legitimacy_and_bold_councillors() -> void:
	for tier: int in [0, 2]:
		var f := _battle()
		_king_on_field(f)
		_foe_calls(f)
		var realm: String = f.repo.resolve_realm("player_realm")
		if not f.state.development.has(realm):
			f.state.development[realm] = {}
		f.state.development[realm]["tier_chivalry"] = tier
		var before := float(f.state.metrics.legitimacy)
		var opinions := {}
		for seat: String in f.state.council:
			opinions[f.state.council[seat]] = _opinion(f, f.state.council[seat])
		var code := String(f.battle.def.units[0])
		var morale: int = f.state.regiments[code].morale
		var rng: Dictionary = f.state.rng.to_dict()
		var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
		var duel := BattleParley.choose(f.repo, f.state, token, "refuse").duel
		assert_eq(duel.refused_by, "def")
		assert_eq(duel.called_by, "att")
		assert_eq(duel.winner, "")
		assert_eq(float(f.state.metrics.legitimacy), before - 1 - tier, "tier %d" % tier)
		assert_eq(f.state.regiments[code].morale, morale - 5)
		for id: String in opinions:
			var bold := int((f.state.characters[id] as Character).attributes.get("boldness", 50)) >= 60
			assert_eq(_opinion(f, id), int(opinions[id]) - (3 if bold else 0), id)
		assert_eq(f.state.rng.to_dict(), rng, "a refusal draws nothing")


func test_enemy_declines_free_in_cooldown() -> void:
	var f := _battle()
	_king_on_field(f)
	var foe_code := String(f.battle.att.units[0])
	var morale: int = f.state.foes[foe_code].morale
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	f.state.ai_hosts[HOST].parley_after_day = f.state.absolute_day() + 5
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
	assert_eq(duel.refused_by, "att")
	assert_eq(f.state.foes[foe_code].morale, morale, "no price in the cooldown")

	var g := _battle()
	_king_on_field(g)
	_arm(g.state, g.crown[0], 30, 50)  # the foe's odds are 100 and he is cautious: he declines
	var their_code := String(g.battle.att.units[0])
	var theirs: int = g.state.foes[their_code].morale
	var their_token := String(BattleParley.offer(g.repo, g.state, int(g.battle["id"])).decision.token)
	assert_eq(BattleParley.choose(g.repo, g.state, their_token, "champion:" + String(g.crown[0])).duel.refused_by, "att")
	assert_eq(g.state.foes[their_code].morale, theirs - 5, "out of it the refuser pays")


func test_sent_to_lose_is_remembered() -> void:
	var f := _battle(true)
	assert_eq(f.crown.size(), 2, "two crown champions")
	_king_on_field(f)
	(f.state.characters[f.foe] as Character).attributes["boldness"] = 50  # the better lance accepts
	var weak := String(f.crown[0])
	var strong := String(f.crown[1])
	_arm(f.state, weak, 0, 50)
	_arm(f.state, strong, 10, 50)
	assert_eq(BattleParley.odds_permille(f.repo, f.state.characters[weak], f.state.characters[f.foe]), 250)
	assert_eq(BattleParley.odds_permille(f.repo, f.state.characters[strong], f.state.characters[f.foe]), 500)
	var before := _opinion(f, weak)
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + weak).duel
	assert_eq(duel.refused_by, "")
	assert_eq(_opinion(f, weak), before - 10, "win or lose, he knows")


func test_chosen_proud_and_wrathful_passed_over() -> void:
	var f := _battle(true)
	_king_on_field(f)
	_foe_calls(f)
	var chosen := String(f.crown[0])
	var other := String(f.crown[1])
	(f.state.characters[chosen] as Character).traits = ["vain"]
	(f.state.characters[other] as Character).traits = ["wrathful"]
	var mine := _opinion(f, chosen)
	var theirs := _opinion(f, other)
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	BattleParley.choose(f.repo, f.state, token, "champion:" + chosen)
	assert_eq(_opinion(f, chosen), mine + 3)
	assert_eq(_opinion(f, other), theirs - 2)


## What the window shows for a man is what sending him charges: each charge's man, amount and
## reason, then what his house will feel if he falls (docs/design/BATTLE_PARLEY.md §8).
func test_the_price_shown_is_the_price_charged() -> void:
	var f := _battle(true)
	_king_on_field(f)
	_foe_calls(f)
	var weak := String(f.crown[0])
	var strong := String(f.crown[1])
	(f.state.characters[f.foe] as Character).skills["sk_martial"] = 40  # odds 580 on the best of the crown: he calls
	_arm(f.state, weak, 0, 50)  # 100 against him: sent to lose
	_arm(f.state, strong, 40, 50)  # 420: the better man who could ride
	(f.state.characters[weak] as Character).traits = ["vain"]
	(f.state.characters[strong] as Character).traits = ["wrathful"]
	var pending: Dictionary = BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision
	assert_eq(String(pending.called), f.foe)
	var charges := BattleParley.passed_over(f.repo, f.state, f.battle, f.foe, weak) \
		+ BattleParley.chosen_regard(f.repo, f.state, f.battle, weak, f.foe)
	var keys := ["battle.reason.duel_passed_over", "battle.reason.duel_sent_to_lose", "battle.reason.duel_chosen"]
	assert_eq(charges.map(func(e: Dictionary) -> String: return Msg.key_of(e.reason)), keys)
	var view := BattlePresentation.decision(f.repo, f.state, pending) as DecisionView.Parley
	assert_eq(view.options[0].choice, "champion:" + weak)
	assert_eq(view.options[0].price, charges.map(func(e: Dictionary) -> Dictionary: return e.price)
		+ BattleParley.fall_price(f.repo, f.state, f.battle, weak), "every charge is shown, then the house's grief")
	var duel := BattleParley.choose(f.repo, f.state, String(pending.token), "champion:" + weak).duel
	var charged: Array = duel.effects.filter(func(e: Dictionary) -> bool: return e.kind == "opinion" and Msg.key_of(e.reason) in keys)
	assert_eq(charged, charges.map(func(e: Dictionary) -> Dictionary:
		return {"kind": "opinion", "who": e.who, "delta": e.delta, "reason": e.reason}), "what was shown is what was charged")


func test_champion_gone_is_invalid_refuse_still_legal() -> void:
	var f := _battle()
	_king_on_field(f)
	_foe_calls(f)
	var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
	UnitRoster.edit_of(f.state, String(f.battle.def.units[0])).vacate(Msg.make("test"))
	var gone := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0]))
	assert_eq(gone.status, "invalid")
	assert_eq(gone.error, Msg.make("battle.duel.champion_gone"))
	assert_eq(BattleParley.fall_price(f.repo, f.state, f.battle, String(f.crown[0])), [], "a man gone from his unit is priced no fall")
	assert_not_null(f.battle.talk.rites.pending, "the choice still waits")
	assert_eq(BattleParley.choose(f.repo, f.state, token, "nonsense").status, "invalid")
	assert_eq(BattleParley.choose(f.repo, f.state, token, "refuse").status, "accepted")


func test_absent_king_commander_decides_without_a_stop() -> void:
	var f := _battle()
	var at := Units.at_m(f.repo, f.state, String(f.battle.def.units[0]))
	f.state.king_state.x_m = at.x + 20000
	f.state.king_state.y_m = at.y
	_foe_calls(f)
	_arm(f.state, f.crown[0], 20, 50)  # an even match: he accepts
	var legitimacy := float(f.state.metrics.legitimacy)
	var result := BattleParley.offer(f.repo, f.state, int(f.battle["id"]))
	assert_eq(result.status, "complete")
	assert_eq(result.decision, {})
	assert_eq(result.duel.crown, f.crown[0])
	assert_eq(result.duel.enemy, f.foe)
	assert_eq(result.duel.called_by, "att")
	assert_ne(result.duel.winner, "")
	assert_null(f.battle.talk.rites.pending)
	assert_eq(float(f.state.metrics.legitimacy), legitimacy, "the king pays nothing for a choice not his")


## A fate that takes the loser from his line leaves his unit one fit man fewer for the fight,
## while the battle remembers that he came to it.
func test_a_fate_takes_the_loser_out_of_the_fit_men() -> void:
	for fate: String in ["killed", "wounded", "captured"]:
		var f := _battle()
		_king_on_field(f)
		_odds(f, 0)
		f.repo.duel_fates = [SuiteData.filled(DuelFate.new(), {"fate": fate, "weight": 1})] as Array[DuelFate]
		(f.state.characters[f.foe] as Character).attributes["boldness"] = 80  # he takes the fight
		var code := String(f.battle.def.units[0])
		var cohort_id := (f.state.military_rosters[code] as UnitRoster).commander_cohort_id
		var fit_before := ArmySystem.fit_count(f.repo, f.state, code)
		var token := String(BattleParley.offer(f.repo, f.state, int(f.battle["id"])).decision.token)
		var duel := BattleParley.choose(f.repo, f.state, token, "champion:" + String(f.crown[0])).duel
		assert_eq(duel.fate, fate)
		assert_eq(ArmySystem.fit_count(f.repo, f.state, code), fit_before - 1, fate + ": the loser leaves his line")
		assert_eq((f.state.military_cohorts[cohort_id] as MilitaryCohort).fit, 0, fate + ": he himself, no other man")
		assert_eq(int(f.battle.book.personnel_entries[cohort_id]["counts"]["fit"]), 1, fate + ": he entered the battle fit")
