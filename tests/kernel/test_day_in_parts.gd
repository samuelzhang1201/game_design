extends GutTest
## A day run in parts (TickEngine.resolve_day's `parts`, KERNEL_INTERFACE.md §5): it
## ends as the same day run whole, and no command meets half of it.

const Corpus := preload("res://tests/state_corpus.gd")
const SuiteData := preload("res://tests/suite_data.gd")


## A view reads between the parts; what a read keeps must not change the day.
func _look(repo: DataRepository, s: GameState) -> void:
	RealmEconomy.realm(repo, s)
	Sighting.seen_foes(repo, s)
	MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), s)


func _run_day(engine: TickEngine, s: GameState, repo: DataRepository) -> int:
	var parts := 0
	while true:
		var out := engine.resolve_day(s, false, 1)
		parts += 1
		if out["status"] == "complete":
			return parts
		if out["status"] == "blocked":
			engine.resolve_decision(s, String(out["decision"]["token"]), String(out["decision"]["choices"][0]))
		elif out["status"] != "running":
			fail_test("the day stopped: %s" % out)
			return parts
		_look(repo, s)
	return parts


func test_a_day_in_parts_ends_as_the_day_run_whole() -> void:
	for name: String in ["opening", "day20", "battle"]:
		var repo := Corpus.repo_for(name)
		var whole := Corpus.build(name)
		var parted := Corpus.build(name)
		var a := TickEngine.new(repo)
		var b := TickEngine.new(repo)
		for i in 12:   # day20 closes its month on the way
			var out := a.resolve_day(whole)
			while out["status"] == "blocked":
				a.resolve_decision(whole, String(out["decision"]["token"]), String(out["decision"]["choices"][0]))
				out = a.resolve_day(whole)
			assert_gt(_run_day(b, parted, repo), DayResolution.PHASES.size(), "a phase or a substep a part")
		assert_eq(SaveLoad.state_hash(parted), SaveLoad.state_hash(whole), name)


func test_a_part_fights_one_battle_at_most_and_none_beside_the_march() -> void:
	var repo := Corpus.repo_for("battle")
	var s := Corpus.build("battle")
	assert_false(s.battles.is_empty())
	var engine := TickEngine.new(repo)
	var fought := 0
	while true:
		var before: Array = s.day_resolution.get("processed_battle_ids", []).duplicate()
		var marched := String(s.day_resolution.get("battle_step", "")) == "fighting"
		var out := engine.resolve_day(s, false, 1)
		var now := (s.day_resolution.get("processed_battle_ids", []) as Array).size()
		if now > before.size():
			assert_eq(now, before.size() + 1, "one battle")
			assert_true(marched, "the march and its contacts were a part before")
			fought += 1
		if out["status"] == "blocked":
			engine.resolve_decision(s, String(out["decision"]["token"]), String(out["decision"]["choices"][0]))
		elif out["status"] != "running":
			break
	assert_gt(fought, 0, "a battle was fought")


func test_a_command_runs_after_the_rest_of_the_day() -> void:
	var k := Kernel.new(SuiteData.repo())
	k.campaign_maker = SuiteData.campaign
	k.post(&"start_campaign", [7])
	k.step()
	k.drain_outbox()
	var day := k.state.absolute_day()
	var revision := k.revision
	k.post(&"advance_day", [1])
	k.step()
	assert_eq(k.drain_outbox().back()["reply"], {"status": "running"})
	assert_eq(k.revision, revision, "half a day is no new revision")
	var seen := []
	k.post(&"fixture", [func(s: GameState) -> void: seen.append([s.absolute_day(), s.day_resolution])])
	k.step()
	assert_eq(seen, [[day + 1, {}]], "the command found the next day, whole")
	k.drain_outbox()
	k.post(&"advance_day", [1])
	k.step()
	var reply: Dictionary = k.drain_outbox().back()["reply"]
	assert_eq([reply["status"], reply["ended"]], ["complete", day], "the clock still hears of the day")
	assert_eq(k.state.absolute_day(), day + 1, "and no other day began")
