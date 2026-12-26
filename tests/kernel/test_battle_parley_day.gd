extends GutTest
## The parley in the day (docs/design/BATTLE_PARLEY.md §2): the day transaction stops on
## it once both lines stand formed, answers it through resolve_decision, keeps it across a
## save, a merge keeps the duel, and an unattended run answers it as the commander would.
const SuiteData := preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

const DAYS := 8


## A stand-off contact battle with the king beside the crown's line (his reach
## takes in the line it deploys to).
func _field() -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	repo.balance["king_battle_reach_m"] = 10000
	var s := Scenario.contact(repo, 10)
	var at := Units.at_m(repo, s, String(Play.land_regiments(repo, 400)[0]))
	s.king_state.x_m = at.x
	s.king_state.y_m = at.y
	return {"repo": repo, "state": s, "engine": TickEngine.new(repo)}


## Days played, every face-off going on, until a day blocks on a parley; that blocked
## reply, or the last reply when none came within DAYS.
func _to_parley(engine: TickEngine, s: GameState) -> TickEngine.Day:
	var out: TickEngine.Day = null
	for i: int in DAYS:
		out = engine.resolve_day(s)
		while out.status == "blocked" and out.decision["kind"] == "encounter":
			engine.resolve_decision(s, String(out.decision["token"]), "continue")
			out = engine.resolve_day(s)
		if out.status == "blocked":
			return out
	return out


func test_the_day_stops_on_the_parley_once_lines_stand() -> void:
	var f := _field()
	var s: GameState = f.state
	var engine: TickEngine = f.engine
	var out := _to_parley(engine, s)
	assert_eq(out.status, "blocked")
	if out.status != "blocked":
		return
	var decision: Dictionary = out.decision
	assert_eq(decision["kind"], "parley")
	var battle := Battle.by_id(s, int(decision["battle_id"]))
	for code: String in battle.att.units + battle.def.units:
		assert_true((battle.ground.formed_day as Dictionary).has(code), "%s stands formed" % code)
	assert_eq(battle.rounds, 0, "no round before the parley")
	assert_eq(s.day_resolution.pending_decision, decision)
	assert_eq(engine.resolve_decision(s, String(decision["token"]), "nonsense").status, "invalid")
	var choice := "pass" if "pass" in decision["choices"] else "refuse"
	assert_eq(engine.resolve_decision(s, String(decision["token"]), choice).status, "accepted")
	assert_eq(engine.resolve_decision(s, String(decision["token"]), choice).status, "duplicate")
	var done := engine.resolve_day(s)
	assert_eq(done.decision.get("step"), "rite", "the king's own step comes last")
	while done.status == "blocked" and done.decision.get("step") != decision["step"]:
		var other: Dictionary = done.decision
		var answer: String = "pass" if other["kind"] == "parley" else Play.unattended_choice(f.repo, s, other)
		if answer == "":
			answer = BattleEvents.commander_choice(f.repo, s, s.battle_events[String(other["token"])])
		engine.resolve_decision(s, String(other["token"]), answer)
		done = engine.resolve_day(s)
	assert_eq(done.status, "complete", "the answered parley lets the day finish")
	assert_true(BattleParley.offer(f.repo, s, int(decision["battle_id"])).status == "none", "the next day offers nothing")
	var next := Play.day(engine, s, true)
	assert_ne(String(next.decision.get("kind", "")), "parley", "the next day does not stop on a parley")


func test_an_absent_kings_commander_answers_and_the_day_tells_it() -> void:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	var told: Array = []
	for i: int in DAYS:
		var out := Play.day(engine, s, true)
		assert_eq(out.status, "complete", "day %d never stops on the parley" % s.absolute_day())
		if out.status != "complete":
			return
		told.append_array(out.journal.battles.filter(func(e: Dictionary) -> bool:
			return String(e.get("kind", "")) == "duel"))
	var battle: Battle = s.battles[0] if not s.battles.is_empty() else {}
	assert_not_null(battle.talk.rites, "the commander answered the parley")
	if battle.talk.rites == null:
		return
	var duel := battle.talk.rites.duel
	var news := BattleParley.is_news(duel)
	assert_eq(told.size(), 1 if news else 0, "the day's battles tell a challenge once")
	if news and told.size() == 1:
		assert_eq(String(told[0]["token"]), battle.talk.rites.token)
		assert_eq(String(told[0]["winner"]), String(duel["winner"]))
		assert_eq(String(told[0].get("crown_side", "")), BattleParley.crown_side(s, battle), "the report's line knows the crown's side")


func test_answer_after_a_load_matches_answer_before() -> void:
	var f := _field()
	var s: GameState = f.state
	var out := _to_parley(f.engine, s)
	assert_eq(out.status, "blocked")
	if out.status != "blocked":
		return
	var decision: Dictionary = out.decision
	var loaded := Scenario.roundtrip(s)
	var again := TickEngine.new(f.repo)
	assert_eq(again.resolve_day(loaded).decision, decision, "the load waits on the same choice")
	var choice := String(decision["choices"][0])
	assert_eq(f.engine.resolve_decision(s, String(decision["token"]), choice).status, "accepted")
	assert_eq(again.resolve_decision(loaded, String(decision["token"]), choice).status, "accepted")
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s), "the answer")
	Play.day(f.engine, s, true)
	Play.day(again, loaded, true)
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s), "the rest of the day")


func test_merged_battle_keeps_its_duel_and_offers_no_second() -> void:
	var repo := SuiteData.with_standoff(SuiteData.flat_ground(SuiteData.loaded()))
	var s := Scenario.two_battles(repo, 10)
	BattleContacts.detect_contacts(repo, s)
	assert_eq(s.battles.size(), 2, "two battles")
	if s.battles.size() != 2:
		return
	var ids: Array = s.battles.map(func(b: Battle) -> int: return b.id)
	ids.sort()
	var survivor := Battle.by_id(s, int(ids[0]))
	var gone := Battle.by_id(s, int(ids[1]))
	var formed := {}
	for code: String in gone.att.units + gone.def.units:
		formed[code] = s.absolute_day()
	gone.ground.formed_day = formed
	var crown := BattleParley.crown_side(s, gone)
	var at := Units.at_m(repo, s, String(gone.side(crown).units[0]))
	s.king_state.x_m = at.x
	s.king_state.y_m = at.y
	var offer := BattleParley.offer(repo, s, gone.id)
	assert_eq(offer.status, "blocked", "the absorbed battle's parley")
	if offer.status != "blocked":
		return
	var choice := String(offer.decision["choices"][0])
	var answer := BattleParley.choose(repo, s, String(offer.decision["token"]), choice)
	assert_eq(answer.status, "accepted")
	assert_eq(BattleParley.choose(repo, s, gone.talk.rites.pending.token, "pass").status, "accepted")
	var rites := gone.talk.rites.clone() as BattleRite
	BattleMerge.fold_battles(repo, s, survivor, gone)
	assert_eq(s.battles.size(), 1)
	assert_eq(Rows.of(survivor.talk.rites), Rows.of(rites), "the merged battle keeps the duel")
	var lines: Array = (survivor.book.report_events as Array).filter(func(e: Dictionary) -> bool:
		return String(e.get("kind", "")) == "duel")
	assert_eq(lines.size(), 1 if BattleParley.is_news(rites.duel) else 0,
		"the report keeps the duel's line")
	var formed_all := {}
	for code: String in survivor.att.units + survivor.def.units:
		formed_all[code] = s.absolute_day()
	survivor.ground.formed_day = formed_all
	s.day += 1
	assert_false(BattleParley.due(repo, s, survivor), "no second parley")
	assert_eq(BattleParley.offer(repo, s, survivor.id).status, "none")


func test_unattended_invasion_runs_through_parleys() -> void:
	var repo := Play.open_on_invasion(SuiteData.loaded())
	repo.balance["battle_standoff_days"] = 1
	var engine := TickEngine.new(repo)
	var s := Play.opened(repo, engine)
	var last := Play.first_appear(repo) + 40
	var parleys := 0
	while s.absolute_day() <= last:
		var out := Play.day(engine, s, true)
		assert_ne(out.status, "blocked", "day %d: %s" % [s.absolute_day(), out.decision])
		if out.status != "complete":
			return
		for battle: Battle in s.battles:
			parleys += 1 if battle.talk.rites != null else 0
	assert_null(s.day_resolution, "no decision waits")
	assert_gt(s.absolute_day(), last, "the run reached its last day")
	gut.p("battle-days with a parley's record: %d" % parleys)
	# the invasion's hosts may meet no field line unordered: the king's own parley, unattended
	var f := _field()
	for i: int in DAYS:
		var out := Play.day(f.engine, f.state, true)
		assert_ne(String(out.decision.get("kind", "")), "parley", "day %d" % f.state.absolute_day())
	assert_true(not f.state.battles.is_empty() and f.state.battles[0].talk.rites != null,
		"the king's parley was answered as the commander would")
