extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var engine: TickEngine
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	engine = TickEngine.new(data)
	s = SuiteData.campaign(data, 42)
	engine.advance(s)

func _promise(code: String, due: int) -> void:
	s.promises.append(RoyalPromise.new("char_marshal", code, s.tick, due))

func test_kept_when_action_executes_before_due() -> void:
	_promise("LEVY_RAISE", s.tick + 4)
	var before: int = s.characters["char_marshal"].opinion
	var outcome := engine.actions.execute(ActionRequest.make("LEVY_RAISE"), s)
	assert_eq(s.promises[0].status, RoyalPromise.KEPT)
	# The outcome narrates it: `effects` carries the kept promise, for the
	# promise-kept suffix helpers (conversation_scene.gd / court_screen.gd)
	# to pick up.
	var narrated := false
	for e in outcome.under("promise"):
		if int(e.delta) == 15 and "a promise kept:" in Words.text(data, s, e.reason):
			narrated = true
	assert_true(narrated, "kept-promise outcome should carry a narratable 'promise' effect")
	# +15 kept, minus whatever ideology drift the levy itself causes — assert the log entry
	var found := false
	for e in s.characters["char_marshal"].opinion_log:
		if Msg.key_of(e["reason"]) == "opinion.reason.promise_kept" and int(e["delta"]) == 15:
			found = true
	assert_true(found)
	assert_gt(s.characters["char_marshal"].opinion, before)


func test_targeted_promise_needs_matching_target() -> void:
	_promise("CHARACTER_REWARD", s.tick + 4)
	engine.actions.execute(ActionRequest.make("CHARACTER_REWARD", {"mode": "gold"}, "char_steward"), s)
	assert_eq(s.promises[0].status, RoyalPromise.OPEN)  # rewarded the wrong person
	engine.advance(s)  # advance tick to clear cooldown
	engine.advance(s)  # clear cooldown (set to tick+2 at tick 1, so clear at tick 3)
	engine.actions.execute(ActionRequest.make("CHARACTER_REWARD", {"mode": "gold"}, "char_marshal"), s)
	assert_eq(s.promises[0].status, RoyalPromise.KEPT)

func test_broken_when_due_passes() -> void:
	_promise("LEVY_RAISE", s.tick + 1)
	var before: int = s.characters["char_marshal"].opinion
	engine.advance(s)   # tick == due: still open
	assert_eq(s.promises[0].status, RoyalPromise.OPEN)
	var r2 := engine.advance(s)   # past due -> broken
	assert_eq(s.promises[0].status, RoyalPromise.BROKEN)
	assert_eq(s.characters["char_marshal"].opinion, before + int(data.bal("promise_broken_opinion")))
	assert_true("grudge" in s.characters["char_marshal"].flags)
	assert_eq(r2.promise_events.size(), 1)
	assert_eq(r2.promise_events[0].status, RoyalPromise.BROKEN)

## An older save's promise is the same promise: it is still kept by the order it names.
func test_an_older_saves_promise_can_still_be_kept() -> void:
	var d := s.to_dict()
	d["promises"] = [{"character_id": "char_marshal", "promise_code": "LEVY_RAISE", "made_tick": "i1",
		"tick_due": "i5", "status": "open"}]
	var old := GameState.from_dict(d)
	assert_eq(old.promises[0].to_dict(), RoyalPromise.new("char_marshal", "LEVY_RAISE", 1, 5).to_dict())
	engine.actions.execute(ActionRequest.make("LEVY_RAISE"), old)
	assert_eq(old.promises[0].status, RoyalPromise.KEPT)

func test_flags_survive_round_trip() -> void:
	s.characters["char_marshal"].flags.append("grudge")
	var s2 := GameState.from_dict(s.to_dict())
	assert_true("grudge" in s2.characters["char_marshal"].flags)
	assert_eq(SaveLoad.state_hash(s2), SaveLoad.state_hash(s))
