extends GutTest
## ChangeLog: what the seven logs share, and the lines of an older save.


static func _line(about: String, kind: String, tick := 1) -> Change.Entry:
	return Change.Entry.of(tick, about, kind, "test")


func test_a_log_keeps_its_newest_lines() -> void:
	var log: Array[Change.Entry] = []
	for tick in 5:
		ChangeLog.add(log, _line("a", "", tick), 3)
	assert_eq(log.map(func(e: Change.Entry) -> int: return e.tick), [2, 3, 4])
	ChangeLog.add(log, _line("a", "", 5))
	assert_eq(log.size(), 4, "with no number named, all of them")


func test_the_last_line_about_a_thing() -> void:
	var log: Array[Change.Entry] = [_line("a", "owner", 1), _line("a", "built", 2), _line("b", "owner", 3)]
	assert_eq(ChangeLog.last(log, "a").tick, 2)
	assert_eq(ChangeLog.last(log, "a", "owner").tick, 1)
	assert_null(ChangeLog.last(log, "c"))
	assert_null(ChangeLog.last(log, "b", "built"))


## One line of each kind, as saves held them when every log had names of its own.
func test_an_older_saves_lines_are_read() -> void:
	var why := {"key": "k", "params": {}}
	var cases := [
		[{"tick": 1, "delta": -8, "reason": why}, {"delta": -8}],
		[{"tick": 1, "attribute": "health", "delta": -3, "reason": why}, {"delta": -3, "about": "health"}],
		[{"tick": 1, "path": "metrics.treasury", "delta": -2.5, "reason": why, "source": "defeat"},
			{"delta": -2.5, "about": "metrics.treasury", "source": "defeat"}],
		[{"tick": 1, "path": "a.b", "delta": 0.0, "value": "war", "reason": why, "source": "order"},
			{"delta": 0.0, "about": "a.b", "to": "war", "source": "order"}],
		[{"tick": 1, "province": "p", "from": "x", "to": "y", "reason": why}, {"delta": 0.0, "about": "p", "from": "x", "to": "y"}],
		[{"axis": "chivalry", "realm": "x", "delta": 5, "reason": why, "from_tier": 0, "to_tier": 1, "tick": 1},
			{"delta": 5, "about": "x.chivalry", "from": "0", "to": "1"}],
		[{"tick": 1, "day": 9, "group": "3", "change": "left", "codes": "u1", "reason": why},
			{"delta": 0.0, "about": "3", "kind": "left", "to": "u1"}],
		[{"tick": 1, "cell": 7, "from": "x", "to": "y", "reason": why},
			{"delta": 0.0, "about": "7", "kind": MapManors.OWNER, "from": "x", "to": "y"}],
		[{"tick": 1, "cell": 7, "annexed_from": "p", "annexed_to": "q", "reason": why},
			{"delta": 0.0, "about": "7", "kind": MapManors.ANNEXED, "from": "p", "to": "q"}],
		[{"tick": 1, "cell": 7, "focus": "fish", "reason": why}, {"delta": 0.0, "about": "7", "kind": MapManors.FOCUS, "to": "fish"}],
		[{"tick": 1, "cell": 7, "building": "mill", "reason": why}, {"delta": 0.0, "about": "7", "kind": MapManors.BUILT, "to": "mill"}],
		[{"tick": 1, "cell": 7, "building": "mill", "begun": 4, "reason": why},
			{"delta": 4, "about": "7", "kind": MapManors.BEGUN, "to": "mill"}],
		[{"tick": 1, "cell": 7, "building": "mill", "rushed": 2, "reason": why},
			{"delta": 2, "about": "7", "kind": MapManors.RUSHED, "to": "mill"}],
		[{"tick": 1, "cell": 7, "building": "mill", "demolished": 15.0, "reason": why},
			{"delta": 15, "about": "7", "kind": MapManors.DEMOLISHED, "to": "mill"}],
	]
	for case: Array in cases:
		var log: Array[Change.Entry] = []
		ChangeLog.read([case[0]], log)
		var want: Dictionary = {"tick": 1, "reason": why}.merged(case[1])
		assert_eq(log[0].to_dict(), want)
		assert_eq(typeof(log[0].to_dict()["delta"]), typeof(want["delta"]), str(want))
		var again: Array[Change.Entry] = []
		ChangeLog.read(StateRecord.save_list(log), again)
		assert_eq(again[0].to_dict(), want, "and read again as it is")


## A copy has its own list; the line in both is the same one, never written again.
func test_a_copy_of_the_state_has_its_own_logs() -> void:
	var state := GameState.new()
	ChangeLog.add(state.world_log, _line("a", ""))
	var copy := state.copy()
	ChangeLog.add(copy.world_log, _line("b", ""))
	assert_eq(state.world_log.size(), 1)
	assert_same(copy.world_log[0], state.world_log[0])
	var one := Character.new()
	one.change_opinion(5, "test", 1)
	var other := one.clone()
	other.change_opinion(5, "test", 2)
	assert_eq([one.opinion_log.size(), other.opinion_log.size()], [1, 2])
