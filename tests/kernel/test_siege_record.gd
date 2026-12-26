extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## The siege record: one saved record per besieged town in GameState.sieges,
## the hosts' minds keeping only siege_id, and an old save's mind figures
## converted once.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


## A crown town whose burg features are walled (or not), in code order.
func _crown_town(walled: bool) -> String:
	var mine := repo.resolve_realm("player_realm")
	var codes: Array = repo.burgs.keys()
	codes.sort()
	for t: String in codes:
		var prov := repo.burgs[t].province_code
		if MapOwnership.owner_of(repo, null, prov) == mine and TownWalls.is_fortified(repo, null, t) == walled:
			return t
	return ""


func _sit(s: GameState, host: String, town: String, mode: String = "SIEGE") -> void:
	var mind: HostMind = s.ai_hosts[host]
	mind.mode = mode
	mind.target_kind = "town"
	mind.target_id = town


func _two_hosts(s: GameState, town: String) -> Array:
	var main := Play.host(repo, "main")
	var reserve := Play.host(repo, "reserve")
	_sit(s, main, town)
	_sit(s, reserve, town)
	return [main, reserve]


func test_first_record_is_s1_and_one_per_town() -> void:
	var s := SuiteData.campaign(repo, 7)
	var town := _crown_town(true)
	assert_ne(town, "", "the pack has a walled crown town")
	var hs := _two_hosts(s, town)
	SiegeOpening.ensure_for(repo, s, hs[1])
	SiegeOpening.ensure_for(repo, s, hs[0])
	assert_eq(Siege.of_town(s, town), "s1")
	assert_eq(s.siege_next_id, 1)
	assert_eq(s.sieges.size(), 1, "one record a town")
	var rec: Siege = s.sieges["s1"]
	var sorted := hs.duplicate()
	sorted.sort()
	assert_eq(rec.hosts, sorted, "hosts in code order")
	assert_eq(rec.integrity, 1000)
	assert_eq(rec.days, 0)
	assert_eq(rec.task_id, "")
	assert_eq(rec.attacker, repo.resolve_realm("raider_realm"))
	assert_eq(rec.defender, repo.resolve_realm("player_realm"))
	assert_eq(String(s.ai_hosts[hs[0]].siege_id), "s1")


func test_open_town_has_no_integrity() -> void:
	var s := SuiteData.campaign(repo, 7)
	var town := _crown_town(false)
	assert_ne(town, "", "the pack has an open crown town")
	var main := Play.host(repo, "main")
	_sit(s, main, town)
	assert_eq(SiegeOpening.ensure_for(repo, s, main).integrity, 0)


func test_other_host_gets_no_record() -> void:
	var s := SuiteData.campaign(repo, 7)
	assert_null(SiegeOpening.ensure_for(repo, s, Play.host(repo, "main")), "a host not besieging keeps none")
	assert_true(s.sieges.is_empty())


func test_leave_resets_only_when_empty() -> void:
	var s := SuiteData.campaign(repo, 7)
	var hs := _two_hosts(s, _crown_town(true))
	SiegeOpening.ensure_for(repo, s, hs[0])
	var rec := SiegeOpening.ensure_for(repo, s, hs[1])
	rec.set_ladders(300)
	rec.touch()
	rec.days = 5
	rec.arm_assault(true)
	rec.owe_assault(true)
	rec.mark_starved()
	Siege.leave(s, hs[0])
	assert_eq(rec.ladders, 300, "a host is left: the figures stay with the town")
	assert_eq(rec.hosts, [hs[1]])
	Siege.leave(s, hs[1])
	for f: String in ["ladders", "days"]:
		assert_eq(int(rec.get(f)), 0, f + " resets once no host is left")
	for f: String in ["assault", "assault_due", "starved"]:
		assert_false(bool(rec.get(f)), f + " resets once no host is left")
	assert_eq(String(s.ai_hosts[hs[1]].siege_id), "s1", "the mind keeps its id until the end is told")


func test_drop_erases_when_no_mind_names_it() -> void:
	var s := SuiteData.campaign(repo, 7)
	var town := _crown_town(true)
	var hs := _two_hosts(s, town)
	for h: String in hs:
		SiegeOpening.ensure_for(repo, s, h)
	for h: String in hs:
		Siege.leave(s, h)
	Siege.drop(s, hs[0])
	assert_eq(s.sieges.size(), 1, "the other mind still names it")
	Siege.drop(s, hs[1])
	assert_true(s.sieges.is_empty())
	assert_false(s.ai_hosts[hs[0]].holds("siege_id"))
	SiegeOpening.ensure_for(repo, s, hs[0])
	assert_eq(Siege.of_town(s, town), "s2", "a new siege opens a fresh id")


func test_round_trip() -> void:
	var s := SuiteData.campaign(repo, 7)
	var main := Play.host(repo, "main")
	_sit(s, main, _crown_town(true))
	var rec := SiegeOpening.ensure_for(repo, s, main)
	rec.set_ladders(412)
	rec.touch()
	rec.days = 9
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.to_dict()["sieges"], s.to_dict()["sieges"])
	assert_eq(back.siege_next_id, s.siege_next_id)
	assert_eq(typeof(GameState.decode_values(back.to_dict()["sieges"])["s1"]["days"]), TYPE_INT)
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))


func test_absent_keys_load_empty() -> void:
	var s := SuiteData.campaign(repo, 7)
	var d := s.to_dict()
	d.erase("sieges")
	d.erase("siege_next_id")
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(d)))
	assert_true(back.sieges.is_empty())
	assert_eq(back.siege_next_id, 0)


## --- an old save's minds --------------------------------------------------------

func test_old_mind_converts_once() -> void:
	var s := SuiteData.campaign(repo, 7)
	var main := Play.host(repo, "main")
	var town := _crown_town(true)
	_sit(s, main, town)
	var mind: HostMind = s.ai_hosts[main]
	mind.extra["siege_progress"] = 250
	mind.extra["siege_days"] = 4
	mind.extra["siege_town"] = town
	mind.extra["assault"] = 1
	mind.extra["starved"] = 1
	SiegeOpening.migrate(repo, s)
	var rec := SiegeSystem.record_of(s, main)
	assert_eq([rec.days, rec.assault, rec.assault_due, rec.starved, rec.integrity],
		[4, false, true, true, 750])
	for k: String in Siege.LEGACY:
		assert_false(s.ai_hosts[main].extra.has(k), k + " leaves the mind")
	assert_eq(s.military_migration.siege_record.minds, 1)
	var hash := SaveLoad.state_hash(s)
	SiegeOpening.migrate(repo, s)
	assert_eq(SaveLoad.state_hash(s), hash, "a second run changes nothing")


## A record of a save from before had a figure by which the town gave way: it is read past.
func test_an_older_records_progress_is_dropped() -> void:
	var row := Siege.opened("t", "a", "d", 3, true).to_dict()
	var older := row.duplicate()
	older["progress"] = 412
	assert_eq(Siege.from_dict(older).to_dict(), row)


func test_reserve_and_main_minds_merge() -> void:
	var s := SuiteData.campaign(repo, 7)
	var hs := _two_hosts(s, _crown_town(true))
	s.ai_hosts[hs[0]].extra["siege_progress"] = 100
	s.ai_hosts[hs[0]].extra["siege_days"] = 2
	s.ai_hosts[hs[1]].extra["siege_progress"] = 180
	s.ai_hosts[hs[1]].extra["siege_days"] = 3
	SiegeOpening.migrate(repo, s)
	assert_eq(s.sieges.size(), 1, "one record for the town")
	var rec := SiegeSystem.record_of(s, hs[0])
	assert_eq([rec.integrity, rec.days], [820, 3], "the most done of each")
	assert_eq(String(s.ai_hosts[hs[1]].siege_id), String(s.ai_hosts[hs[0]].siege_id))


func test_stray_keys_no_record() -> void:
	var s := SuiteData.campaign(repo, 7)
	var main := Play.host(repo, "main")
	s.ai_hosts[main].mode = "ADVANCE"
	s.ai_hosts[main].extra["assault"] = 0
	SiegeOpening.migrate(repo, s)
	assert_false(s.ai_hosts[main].extra.has("assault"))
	assert_true(s.sieges.is_empty())
	assert_null(s.military_migration.siege_record, "nothing converted, nothing logged")


func test_pending_lift_kept() -> void:
	var s := SuiteData.campaign(repo, 7)
	var main := Play.host(repo, "main")
	var town := _crown_town(true)
	_sit(s, main, town, "RETREAT")
	s.ai_hosts[main].extra["siege_town"] = town
	SiegeOpening.migrate(repo, s)
	var rec := SiegeSystem.record_of(s, main)
	assert_eq(rec.town, town)
	assert_eq(rec.hosts, [], "no host in it")
	var ev := HostSieges.settle_day(repo, s)
	var lifted := ev.filter(func(e: Dictionary) -> bool:
		return String(e.get("kind", "")) == "siege_lifted" and String(e["town"]) == town)
	assert_eq(lifted.size(), 1, "the lift is told once")
	assert_true(s.sieges.is_empty())
