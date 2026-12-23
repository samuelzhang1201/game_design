extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## The two waves of the invasion as the pack ships them, and the beat the first
## leaves behind it (docs/design/PROLOGUE_ACTS.md §2, §3.5): the foray takes
## manors only and goes home in time, each wave has its rumour, and W-02's
## variant is read from what the foray did and opens in the same council. The
## foray played day by day with no orders is tests/simulation/test_foray.gd.

const VARIANTS := ["war_02t", "war_02l", "war_02e"]

var repo: DataRepository
var s: GameState
var foray: String


func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 7)
	s.event_state["scheduled"] = []
	foray = Play.host(repo, EnemyAi.ROLE_RAIDER)


## --- helpers ----------------------------------------------------------------

func _at_day(absolute: int) -> void:
	@warning_ignore("integer_division")
	s.tick = 1 + (absolute - 1) / Calendar.DAYS_PER_TICK
	s.day = 1 + (absolute - 1) % Calendar.DAYS_PER_TICK


func _appear(host: String) -> int:
	for h: Dictionary in repo.raid_hosts:
		if String(h["host_code"]) == host:
			return int(h["appear_day"])
	return -1


## The foray on its way home, its columns at `at` (whole metres).
func _homeward(at: Vector2i) -> void:
	s.ai_hosts[foray]["mode"] = EnemyAi.MODE_WITHDRAW
	for c: String in EnemyAi.regiments_of(s, foray):
		Play.place(repo, s, c, at, ArmySystem.ORDER_STANDBY)


## Settles the day with the foray home, and gives the beat it scheduled.
func _beat() -> String:
	_homeward(EnemyAi.home_m(repo, s, foray))
	WarBeats.settle_day(repo, s)
	var due: Array = s.event_state["scheduled"]
	assert_eq(due.size(), 1, "one beat")
	return String(due[0]["event_id"]) if due.size() == 1 else ""


## --- the foray's doctrine -----------------------------------------------------

func test_the_foray_never_has_a_town_among_its_targets() -> void:
	_at_day(_appear(foray))
	EnemyAi.step_day(repo, s)
	var town := ""
	for t: String in TownStores.realm_towns(repo, s):
		town = t
		for c: String in EnemyAi.regiments_of(s, foray):
			Play.place(repo, s, c, Play.town_m(repo, t), ArmySystem.ORDER_STANDBY)
		for cand: Dictionary in EnemyTargets.candidates(repo, s, foray):
			assert_eq(String(cand["kind"]), EnemyAi.KIND_MANOR, "beside " + t)
	assert_ne(town, "", "the crown has towns to leave alone")
	repo.ai_doctrines[EnemyAi.ROLE_RAIDER]["target_kinds"] = [EnemyAi.KIND_TOWN]
	var kinds := EnemyTargets.candidates(repo, s, foray).map(func(c: Dictionary) -> String: return String(c["kind"]))
	assert_has(kinds, EnemyAi.KIND_TOWN, "the column is what keeps the town out")
	assert_does_not_have(kinds, EnemyAi.KIND_MANOR)


func test_the_foray_turns_home_when_its_days_are_done() -> void:
	var leaves := _appear(foray) + int(repo.ai_doctrines[EnemyAi.ROLE_RAIDER]["leave_after_days"])
	_at_day(_appear(foray))
	EnemyAi.step_day(repo, s)
	_at_day(leaves - 1)
	EnemyAi.step_day(repo, s)
	assert_eq(String(s.ai_hosts[foray]["mode"]), EnemyAi.MODE_ADVANCE, "the day before: still out")
	_at_day(leaves)
	EnemyAi.step_day(repo, s)
	assert_eq(String(s.ai_hosts[foray]["mode"]), EnemyAi.MODE_WITHDRAW)
	var main := Play.host(repo, EnemyAi.ROLE_MAIN)
	_at_day(_appear(main))
	EnemyAi.step_day(repo, s)
	_at_day(_appear(main) + leaves)
	assert_false(EnemyAi.step_day(repo, s).any(func(e: Dictionary) -> bool:
		return String(e["host"]) == main and String(e.get("why", "")).contains("days over the border")),
		"a doctrine with 0 days never leaves on that account")


## --- a rumour a wave ------------------------------------------------------------

func test_each_wave_has_one_rumour_and_one_ghost() -> void:
	var lead := int(repo.bal("raid_rumour_lead_days"))
	var main := Play.host(repo, EnemyAi.ROLE_MAIN)
	var heard := {}
	for day in range(1, _appear(main) + lead * 2):
		_at_day(day)
		var host := EnemyAi.rumoured_host(repo, s)
		if host != "":
			heard[day] = host
	assert_eq(heard, {_appear(foray) - lead: foray, _appear(main) - lead: main})
	for day: int in heard:
		_at_day(day)
		var letters := EnemyAi.warnings(repo, s)
		assert_eq(letters.size(), 1)
		assert_eq(String(letters[0]["kind"]), "rumour")
		Sighting.update(repo, s)
		assert_true(s.sightings.has(Sighting.HOST_KEY + String(heard[day])), "the rumour's ghost, day %d" % day)


## --- the foray's beat -------------------------------------------------------------

func test_the_beat_waits_until_the_foray_has_left_the_crowns_land() -> void:
	WarBeats.settle_day(repo, s)
	assert_eq(s.event_state["scheduled"], [], "before it has crossed")
	_homeward(Play.town_m(repo, String(TownStores.realm_towns(repo, s)[0])))
	WarBeats.settle_day(repo, s)
	assert_eq(s.event_state["scheduled"], [], "going home, still on the crown's land")
	_beat()
	WarBeats.settle_day(repo, s)
	assert_eq((s.event_state["scheduled"] as Array).size(), 1, "once")


func test_home_with_little() -> void:
	assert_eq(_beat(), "war_02e")


func test_home_loaded() -> void:
	s.ai_hosts[foray]["plunder"] = 50
	assert_eq(_beat(), "war_02l")


func test_a_lost_field_is_turned_back_whatever_they_carry() -> void:
	s.ai_hosts[foray]["plunder"] = 50
	var mine := String(Play.land_regiments(repo)[0])
	var theirs := String(EnemyAi.regiments_of(s, foray)[0])
	var ended := {"kind": "end", "battle_id": 1, "winner": "att", "rounds": 1, "left": [{"code": mine, "side": "def", "why": "rout"}]}
	WarBeats.settle_day(repo, s, [ended])
	assert_false(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER), "a field the crown lost")
	ended["winner"] = ""
	ended["left"] = [{"code": theirs, "side": "att", "why": "withdrawn"}]
	WarBeats.settle_day(repo, s, [ended])
	assert_false(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER), "a field nobody kept")
	ended["winner"] = "def"
	WarBeats.settle_day(repo, s, [ended])
	assert_true(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER))
	assert_false(EnemyAi.beaten(repo, s, EnemyAi.ROLE_MAIN), "the role asked about")
	assert_eq(_beat(), "war_02t")


## A battle fought and then ended "withdrawn" names no winner: the field is the side's
## that still stands on it when every unit of the other drew off.
func test_a_foray_that_drew_off_alone_is_turned_back() -> void:
	var land := Play.land_regiments(repo)
	var theirs := String(EnemyAi.regiments_of(s, foray)[0])
	var ended := {"kind": "end", "battle_id": 1, "why": "withdrawn", "winner": "", "rounds": 0,
		"att": [theirs], "def": [land[0], land[1]], "left": [{"code": theirs, "side": "att", "why": "withdrawn"}]}
	WarBeats.settle_day(repo, s, [ended])
	assert_false(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER), "no round was fought")
	ended["rounds"] = 2
	(ended["left"] as Array).append_array([{"code": land[0], "side": "def", "why": "withdrawn"},
		{"code": land[1], "side": "def", "why": "withdrawn"}])
	WarBeats.settle_day(repo, s, [ended])
	assert_false(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER), "both drew off")
	(ended["left"] as Array).pop_back()
	WarBeats.settle_day(repo, s, [ended])
	assert_true(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER), "one unit of the crown's still stands there")
	assert_eq(_beat(), "war_02t")


## The riders turn away from the crown's men before a blow is struck. The battle names the crown its
## winner, for no one else is left there, but the council is told of no victory.
func test_a_foray_that_drew_off_before_a_blow_is_not_turned_back() -> void:
	var theirs := String(EnemyAi.regiments_of(s, foray)[0])
	WarBeats.settle_day(repo, s, [{"kind": "end", "battle_id": 1, "why": "emptied", "winner": "def", "rounds": 0,
		"att": [theirs], "def": [Play.land_regiments(repo)[0]], "left": [{"code": theirs, "side": "att", "why": "withdrawn"}]}])
	assert_false(EnemyAi.beaten(repo, s, EnemyAi.ROLE_RAIDER))
	assert_eq(_beat(), "war_02e")


func test_a_column_that_gave_itself_up_is_turned_back() -> void:
	s.foes[EnemyAi.regiments_of(s, foray)[0]]["captured"] = true
	assert_eq(_beat(), "war_02t")


## Every variant opens, answers in every way with an outcome line and a moved
## council, and only the one with a saddlebag to turn out plants the silver.
func test_every_variant_plays_to_every_answer() -> void:
	for id: String in VARIANTS:
		var ids: Array = repo.chapter_event_choices.filter(func(c: Dictionary) -> bool: return c["event_id"] == id) \
			.map(func(c: Dictionary) -> String: return String(c["choice_id"]))
		assert_eq(ids, ["pay", "patrols", "lords"], id)
		for choice: String in ids:
			var t := s.copy()
			var sys := EventSystem.new(repo)
			t.event_state["scheduled"] = [{"event_id": id, "due_tick": t.tick}]
			assert_eq(String(sys.roll(t).get("event_id", "")), id)
			var out := sys.apply_choice(choice, t)
			assert_gt((out["effects"] as Array).size(), 0, "%s %s costs or pays something" % [id, choice])
			assert_gt((out["drift"] as Array).size(), 0, "%s %s moves the council" % [id, choice])
			assert_eq("foray_silver_seen" in t.event_state["flags"], id == "war_02t", "%s %s: the silver" % [id, choice])
			assert_false(TemplateVoicer.line_for(repo, "event_%s_%s" % [id, choice], [], t.tick).contains("[missing"),
				"%s %s has its outcome line" % [id, choice])


func test_the_beat_opens_behind_the_councils_own_matter() -> void:
	var sys := EventSystem.new(repo)
	s.event_state["scheduled"] = [{"event_id": "war_02e", "due_tick": s.tick}, {"event_id": "war_01", "due_tick": s.tick},
		{"event_id": "c0_12", "due_tick": s.tick}]
	assert_eq(String(sys.roll(s).get("event_id", "")), "c0_12", "the story beat first")
	sys.apply_choice("nothing", s)
	assert_eq(String(s.pending_event.get("event_id", "")), "war_02e", "then the war's, the same council")
	sys.apply_choice("lords", s)
	assert_eq(String(s.pending_event.get("event_id", "")), "war_01", "one behind the other")
	sys.apply_choice("rally", s)
	assert_true(s.pending_event.is_empty())


func test_a_beat_not_yet_due_stays_on_the_queue() -> void:
	var sys := EventSystem.new(repo)
	s.event_state["scheduled"] = [{"event_id": "c0_12", "due_tick": s.tick}, {"event_id": "war_02e", "due_tick": s.tick + 1}]
	sys.roll(s)
	sys.apply_choice("nothing", s)
	assert_true(s.pending_event.is_empty(), "next month's")
