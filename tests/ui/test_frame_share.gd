extends GutTest
## What is left of a frame, shared out (FrameShare): the order of the works, what a late frame leaves
## out, and the works a background thread does. Every test gives a number of steps, never a time.

const SuiteData := preload("res://tests/suite_data.gd")

var _repo: DataRepository
var _share: FrameShare
var _did: Array[String] = []


func before_each() -> void:
	_did = []
	_repo = SuiteData.loaded()
	_repo.balance["frame_share_ms"] = 6.0
	_share = FrameShare.new(_repo)
	_share.set_process(false)
	_share.steps_a_frame = 1
	add_child_autofree(_share)


## Works out a seven, once `gate`, if there is one, lets it through.
class __Seven extends FrameLabour:
	var __gate: Semaphore

	func _init(gate: Semaphore = null) -> void:
		__gate = gate

	func work() -> int:
		if __gate != null:
			__gate.wait()
		return 7


## A work of `steps` steps that writes its name down at each.
func _work(what: String, what_for: FrameWork.For, steps := 1, uploads := false) -> FrameWork:
	var left := [steps]
	return FrameWork.new(what_for, func() -> bool:
		_did.append(what)
		left[0] -= 1
		return left[0] <= 0, uploads)


func _frames(count: int) -> void:
	for i in count:
		_share.share_out()


func test_what_is_needed_now_comes_before_the_day_and_the_day_before_what_is_made_ahead() -> void:
	FrameShare.soon(_share, _work("ahead", FrameWork.For.AHEAD))
	FrameShare.soon(_share, _work("day", FrameWork.For.DAY, 2))
	var far := _work("far", FrameWork.For.NOW)
	far.distance = 900.0
	FrameShare.soon(_share, far)
	FrameShare.soon(_share, _work("near", FrameWork.For.NOW))
	_frames(6)
	assert_eq(_did, ["near", "far", "day", "day", "ahead"] as Array[String])


func test_a_late_frame_still_does_one_step_of_the_day_and_makes_nothing_ahead() -> void:
	_share.steps_a_frame = 0
	_repo.balance["frame_target_ms"] = 0.0  # every frame is late
	FrameShare.soon(_share, _work("ahead", FrameWork.For.AHEAD))
	FrameShare.soon(_share, _work("day", FrameWork.For.DAY, 2))
	_frames(1)
	assert_eq(_did, ["day"] as Array[String])
	_frames(5)
	assert_eq(_did, ["day", "day"] as Array[String])


func test_a_step_that_would_not_fit_waits_for_the_next_frame() -> void:
	_share.steps_a_frame = 0
	_repo.balance["frame_target_ms"] = 1000000.0
	_repo.balance["frame_share_ms"] = 1000.0
	FrameShare.soon(_share, _work("short", FrameWork.For.DAY))
	var long := _work("long", FrameWork.For.DAY)
	long.took(2000000)
	FrameShare.soon(_share, long)
	_frames(1)
	assert_eq(_did, ["short"] as Array[String])
	_frames(1)
	assert_eq(_did, ["short", "long"] as Array[String], "the first step of a frame is always done")


func test_one_step_a_frame_hands_something_to_the_graphics_card() -> void:
	_share.steps_a_frame = 10
	FrameShare.soon(_share, _work("map", FrameWork.For.DAY, 3, true))
	FrameShare.soon(_share, _work("march", FrameWork.For.DAY, 2))
	_frames(1)
	assert_eq(_did.count("map"), 1)
	assert_eq(_did.count("march"), 2, "what hands nothing over goes on")
	_frames(2)
	assert_eq(_did.count("map"), 3)


func test_what_a_heavy_frame_finds_begins_in_the_next() -> void:
	var late := _work("later", FrameWork.For.NOW)
	late.from_next = true
	FrameShare.soon(_share, late)
	FrameShare.soon(_share, _work("now", FrameWork.For.NOW))
	_frames(1)
	assert_eq(_did, ["now"] as Array[String])
	_frames(1)
	assert_eq(_did, ["now", "later"] as Array[String])
	FrameShare.soon(null, late)
	assert_eq(_did.size(), 3, "who has no share waits for nothing")


func test_without_a_share_the_work_is_done_at_once() -> void:
	FrameShare.soon(null, _work("alone", FrameWork.For.DAY, 3))
	assert_eq(_did.size(), 3)
	_repo.balance["frame_share_ms"] = 0.0
	FrameShare.soon(_share, _work("whole", FrameWork.For.AHEAD, 2))
	assert_eq(_did.count("whole"), 2)


func test_a_work_handed_over_twice_is_done_once_and_can_come_again() -> void:
	var work := _work("day", FrameWork.For.DAY)
	FrameShare.soon(_share, work)
	FrameShare.soon(_share, work)
	_frames(3)
	assert_eq(_did.size(), 1)
	FrameShare.soon(_share, work)
	_frames(1)
	assert_eq(_did.size(), 2)


func test_a_dropped_work_and_one_whose_owner_is_gone_are_not_done() -> void:
	var dropped := _work("dropped", FrameWork.For.NOW)
	FrameShare.soon(_share, dropped)
	dropped.drop()
	var owner := Node.new()
	var orphan := FrameWork.new(FrameWork.For.NOW, owner.is_inside_tree)
	FrameShare.soon(_share, orphan)
	owner.free()
	_frames(2)
	assert_eq(_did, [] as Array[String])
	assert_false(orphan.pending)


func test_what_a_thread_made_is_taken_in_a_frame_after_it_is_done() -> void:
	var gate := Semaphore.new()
	var taken := []
	var job := FrameJob.new(FrameWork.For.NOW, __Seven.new(gate), func(made: int) -> void: taken.append(made))
	FrameShare.soon(_share, job)
	FrameShare.soon(_share, _work("day", FrameWork.For.DAY))
	_frames(1)
	assert_eq(taken, [])
	assert_eq(_did, ["day"] as Array[String], "nothing waits for the thread")
	gate.post()
	while not job.ready():
		OS.delay_msec(1)
	_frames(1)
	assert_eq(taken, [7])
	assert_false(job.pending)


func test_who_cannot_wait_has_the_thread_waited_for() -> void:
	var taken := []
	var job := FrameJob.new(FrameWork.For.AHEAD, __Seven.new(), func(made: int) -> void: taken.append(made))
	FrameShare.soon(_share, job)
	job.finish()
	assert_eq(taken, [7])
	_frames(2)
	assert_eq(taken, [7], "and it is not taken twice")
