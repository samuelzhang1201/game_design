extends GutTest
## The kernel's queues (docs/architecture/KERNEL_INTERFACE.md §2): a write is
## a command that runs only when the kernel is stepped, in the order posted,
## and comes back under its own id; events go out before the reply of the
## command that raised them; a write from outside between two steps breaks
## the seal.

const SuiteData := preload("res://tests/suite_data.gd")

var k: Kernel


func before_each() -> void:
	k = Kernel.new(SuiteData.repo())
	k.campaign_maker = SuiteData.campaign


func _start() -> void:
	k.post(&"start_campaign", [44])
	k.step()
	k.drain_outbox()


func test_nothing_runs_until_the_step_and_ids_count_up() -> void:
	var a := k.post(&"start_campaign", [44])
	var b := k.post(&"move_to", ["nowhere"])
	assert_eq([a, b], [1, 2])
	assert_null(k.state, "posted, not run")
	assert_true(k.has_pending())
	k.step()
	assert_false(k.has_pending())
	var replies := k.drain_outbox().filter(func(m: Dictionary) -> bool: return int(m["id"]) != 0)
	assert_eq(replies.map(func(m: Dictionary) -> int: return int(m["id"])), [1, 2], "in the order posted")
	assert_eq(replies[0]["reply"], Kernel.Result.OK)
	assert_false(replies[1]["reply"], "an unknown place is refused")
	assert_eq(k.drain_outbox(), [], "drained means empty")


func test_events_go_out_before_their_commands_reply() -> void:
	k.post(&"start_campaign", [44])
	k.step()
	var out := k.drain_outbox()
	assert_eq(String(out[0]["kind"]), "reign_began")
	assert_eq(int(out[0]["id"]), 0)
	assert_eq(String(out[0]["payload"]), "new")
	assert_eq(String(out[-1]["kind"]), "start_campaign")


func test_revision_moves_with_a_change_and_not_with_a_refusal_or_a_plan() -> void:
	_start()
	var r := k.revision
	k.post(&"move_to", ["nowhere"])
	k.step()
	assert_eq(k.revision, r, "a refused write changes nothing")
	k.post(&"fixture", [func(s: GameState) -> void: s.metrics["treasury"] = 5.0])
	k.step()
	assert_eq(k.revision, r + 1)
	assert_eq(float(k.state.metrics["treasury"]), 5.0, "a fixture writes inside the step")


func test_queries_change_nothing() -> void:
	_start()
	var before := k.state.to_dict().hash()
	var asked := {&"order_cost": [ActionRequest.make("GOODS_BUY", {"pool": "civil", "gold": 500})]}
	for kind: StringName in k.query_kinds():
		k.query(kind, asked.get(kind, []))
	assert_eq(k.state.to_dict().hash(), before)


func test_a_write_from_outside_between_steps_breaks_the_seal() -> void:
	_start()
	k.state.metrics["treasury"] = 1.0   # the forbidden write, on purpose
	assert_true(Kernel.check_writes, "the seal is on in the test suite")
	assert_true(k.seal_broken(), "the seal sees the write")


func test_a_start_takes_the_campaign_already_shown() -> void:
	var made := [0]
	k.campaign_maker = func(data: DataRepository, seed_value: int) -> GameState:
		made[0] += 1
		return SuiteData.campaign(data, seed_value)
	var shown := k.preview_campaign(44)
	assert_same(k.preview_campaign(44), shown, "made once, however often it is looked at")
	_start()
	assert_same(k.state, shown)
	assert_eq(made[0], 1)
	assert_eq(SaveLoad.state_hash(k.state), SaveLoad.state_hash(SuiteData.campaign(k.data, 44)))
	_start()
	assert_not_same(k.state, shown, "a second start does not begin on a reign already played")
	k.preview_campaign(7)
	_start()
	assert_eq(SaveLoad.state_hash(k.state), SaveLoad.state_hash(SuiteData.campaign(k.data, 44)), "one of another seed is not taken")


func test_a_preview_outlasts_a_restart_and_no_other_reign() -> void:
	_start()
	var shown := k.preview_campaign(44)
	k.post(&"restart")
	k.step()
	assert_same(k.preview_campaign(44), shown, "the title makes it before the restart runs")
	k.post(&"adopt_state", [SuiteData.campaign(k.data, 7)])
	k.step()
	assert_not_same(k.preview_campaign(44), shown)
