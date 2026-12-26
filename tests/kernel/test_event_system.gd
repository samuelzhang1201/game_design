extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

const RunDir := preload("res://tests/run_dir.gd")
var data: DataRepository
var s: GameState
var es: EventSystem

func before_each() -> void:
	data = SuiteData.repo()
	# Synthetic pool: deterministic, independent of the real content task.
	data.events = [
		SuiteData.filled(StoryEvent.new(), {"event_id": "ev_a", "category": "folk", "trigger": "always", "weight": 1.0,
			"cooldown_ticks": 4, "once": false, "voice": "template", "title_key": "event_ev_a"}),
		SuiteData.filled(StoryEvent.new(), {"event_id": "ev_once", "category": "folk", "trigger": "always", "weight": 1.0,
			"cooldown_ticks": 0, "once": true, "voice": "template", "title_key": "event_ev_once"}),
		SuiteData.filled(StoryEvent.new(), {"event_id": "ev_gated", "category": "realm", "trigger": "grain<5", "weight": 99.0,
			"cooldown_ticks": 0, "once": false, "voice": "template", "title_key": "event_ev_gated"}),
	]
	# A synthetic pool has no chapter: clear the prologue too, or
	# new_campaign schedules its opener into a pool that cannot fire it.
	data.chapter_events = []
	data.chapter_event_choices = []
	data.events_by_id = {}
	for row in data.events:
		data.events_by_id[row.event_id] = row
	data.event_choices = [
		SuiteData.filled(EventChoice.new(), {"event_id": "ev_a", "choice_id": "accept", "label": "Accept the geese", "effects": "metric:peasant_contentment:2", "requires": "",
			"leaning": {"tax_incidence": 20.0} as Dictionary[String, float]}),
		SuiteData.filled(EventChoice.new(), {"event_id": "ev_a", "choice_id": "refuse", "label": "Refuse", "effects": "metric:peasant_contentment:-2", "requires": ""}),
		SuiteData.filled(EventChoice.new(), {"event_id": "ev_once", "choice_id": "ok", "label": "So be it", "effects": "flag:seen_once", "requires": ""}),
		SuiteData.filled(EventChoice.new(), {"event_id": "ev_gated", "choice_id": "ok", "label": "Endure", "effects": "", "requires": ""}),
	]
	s = SuiteData.campaign(data, 42)
	s.tick = 1
	es = EventSystem.new(data)

func test_pity_forces_event_within_window() -> void:
	var fired := 0
	for i in 30:
		s.tick += 1
		var ev := es.roll(s)
		if ev != null:
			fired += 1
			es.apply_choice(ev.choices[0].choice_id, s)
	assert_gt(fired, 3)  # 35% + pity 6 over 30 ticks fires several times

func test_trigger_gates_eligibility() -> void:
	# grain healthy: ev_gated (weight 99) must never fire
	for i in 40:
		s.tick += 1
		var ev := es.roll(s)
		if ev != null:
			assert_ne(ev.event_id, "ev_gated")
			es.apply_choice(ev.choices[0].choice_id, s)

func test_once_fires_at_most_once() -> void:
	var seen := 0
	for i in 60:
		s.tick += 1
		var ev := es.roll(s)
		if ev != null:
			if ev.event_id == "ev_once":
				seen += 1
			es.apply_choice(ev.choices[0].choice_id, s)
	assert_lte(seen, 1)

func test_apply_choice_runs_effects_and_signature_drift() -> void:
	s.pending_event = null
	es._fire("ev_a", s)
	var pc0: float = s.metrics["peasant_contentment"]
	var out := es.apply_choice("accept", s)
	assert_eq(s.metrics["peasant_contentment"], pc0 + 2.0)
	assert_eq(out.choice_id, "accept")
	assert_null(s.pending_event)
	# tax_incidence +20 signature drifts seated ministers (e.g. Mirella -40 axis)
	assert_gt(out.drift.size(), 0)

## A resolved choice's metric effects must carry a human reason
## (the choice's own label) so the UI layer can narrate them — see
## conversation_scene._on_event_choice / court_screen's EVENT_CHOICE log line.
func test_apply_choice_metric_effect_carries_choice_label_as_reason() -> void:
	s.pending_event = null
	es._fire("ev_a", s)
	var out := es.apply_choice("accept", s)
	assert_eq(out.reasons_under("peasant_contentment"), ["Accept the geese"])

## A choice's authored pose for the event's presenter (the optional `pose`
## column) comes back as a code, through a typed order's EVENT_CHOICE too;
## a choice with none carries "".
func test_apply_choice_carries_the_authored_pose() -> void:
	data.event_choices[1].pose = "afraid"
	s.pending_event = null
	es._fire("ev_a", s)
	assert_eq(es.apply_choice("refuse", s).pose, "afraid")
	es._fire("ev_a", s)
	assert_eq(es.apply_choice("accept", s).pose, "")
	es._fire("ev_a", s)
	var engine := TickEngine.new(data)
	engine.events = es
	var answer := CourtAnswer.new()
	answer.actions = [ActionRequest.make("EVENT_CHOICE", {"choice_id": "refuse"})]
	answer.event_id = "ev_once"
	assert_eq(OrderPipeline.apply_order(data, s, engine, answer, "test").rejected.size(), 1, "an answer to another event is none to this")
	assert_eq(PendingEvent.id_of(s.pending_event), "ev_a")
	answer.event_id = "ev_a"
	var out := OrderPipeline.apply_order(data, s, engine, answer, "test")
	assert_eq(out.executed[0].pose, "afraid")

func test_scheduled_event_fires_regardless_of_roll() -> void:
	EventEffects.apply("schedule:ev_once:2", s, data)
	s.tick += 1
	es.roll(s)  # a tick on, the random roll may fire anything (ev_once included)
	s.pending_event = null
	s.tick += 2
	var ev := es.roll(s)
	assert_eq(PendingEvent.id_of(ev), "ev_once")


func test_reload_with_pending_event_is_bit_identical() -> void:
	# Force an event, save/load, then resolve on both independently: both should diverge identically
	es._fire("ev_a", s)
	var s_hash_before_save := SaveLoad.state_hash(s)
	var path := RunDir.dir("event_system").path_join("ev_test.json")
	SaveLoad.save_game(s, path)
	var loaded := SaveLoad.load_game(path)

	# (i) Hash is preserved through save/load
	assert_eq(SaveLoad.state_hash(loaded), s_hash_before_save)

	# (ii) pending_event matches exactly
	assert_eq(loaded.pending_event.to_dict(), s.pending_event.to_dict())

	# (iii) Resolve independently on both; hashes diverge by the same effects
	var s_es := EventSystem.new(data)
	var loaded_es := EventSystem.new(data)
	s_es.apply_choice("accept", s)
	loaded_es.apply_choice("accept", loaded)
	assert_eq(SaveLoad.state_hash(s), SaveLoad.state_hash(loaded))

	# (iv) One subsequent roll on each (same tick) yields same result
	s.tick += 1
	loaded.tick += 1
	var roll_s := s_es.roll(s)
	var roll_loaded := loaded_es.roll(loaded)
	assert_eq(PendingEvent.id_of(roll_s), PendingEvent.id_of(roll_loaded), "the same event, or none in both")

func test_no_eligible_choices_returns_empty() -> void:
	# Add an event with no eligible choices (requires unfilled seat)
	var ev_no_choice: StoryEvent = SuiteData.filled(StoryEvent.new(), {"event_id": "ev_no_choice", "category": "folk", "trigger": "always", "weight": 1.0,
		"cooldown_ticks": 0, "once": false, "voice": "template", "title_key": "event_none"})
	data.events.append(ev_no_choice)
	data.events_by_id["ev_no_choice"] = ev_no_choice
	data.event_choices.append(SuiteData.filled(EventChoice.new(), {"event_id": "ev_no_choice", "choice_id": "gated_choice", "label": "Gated", "effects": "", "requires": "seat_filled=admiral"}))

	# Try to fire this event; should return null and leave state unchanged
	var pity_before := int(s.event_state.pity)
	var cooldowns_before: Dictionary = s.event_state.cooldowns.duplicate()
	var once_before: Array = s.event_state.once.duplicate()
	var pending_before := s.pending_event

	var result := es._fire("ev_no_choice", s)

	assert_null(result)
	# State should be unchanged
	assert_eq(int(s.event_state.pity), pity_before)
	assert_eq(s.event_state.cooldowns, cooldowns_before)
	assert_eq(s.event_state.once, once_before)
	assert_eq(s.pending_event, pending_before)


## A beat of the main story and an ambient event in the pool, and nothing drawn by chance.
func _with_a_story() -> void:
	var beat: StoryEvent = SuiteData.filled(StoryEvent.new(), {"event_id": "c_beat", "category": "chapter", "trigger": "never",
		"once": true, "voice": "template", "title_key": "event_c_beat"})
	data.chapter_events = [beat]
	data.events_by_id["c_beat"] = beat
	data.chapter_event_choices = [SuiteData.filled(EventChoice.new(), {"event_id": "c_beat", "choice_id": "on", "label": "On", "effects": "", "requires": ""})]
	data.balance["event_base_chance"] = 0.0
	data.balance["event_pity_ticks"] = 1000.0
	s.pending_event = null
	EventState.edit_of(s).scheduled.clear()


## An ambient event nobody has heard never keeps the main story back: the beat takes its place, and
## the ambient one comes again in the first month without a beat.
func test_the_main_story_passes_an_unheard_ambient_event() -> void:
	_with_a_story()
	es._fire("ev_once", s)
	s.tick += 1
	assert_eq(es.roll(s).event_id, "ev_once", "it waits on while no beat is due")
	EventState.edit_of(s).schedule("c_beat", s.tick + 1)
	s.tick += 1
	assert_eq(es.roll(s).event_id, "c_beat")
	s.tick += 1
	assert_eq(es.roll(s).event_id, "c_beat", "a beat is never passed")
	es.apply_choice("on", s)
	assert_null(s.pending_event, "the ambient one is not of this council")
	assert_eq(es.roll(s).event_id, "ev_once")
	assert_eq(s.event_state.once.count("ev_once"), 1)
	assert_eq(s.event_state.scheduled.size(), 0)


func test_an_ambient_event_put_off_yields_to_every_beat_that_is_due() -> void:
	_with_a_story()
	EventState.edit_of(s).schedule("ev_a", s.tick)
	EventState.edit_of(s).schedule("c_beat", s.tick)
	assert_eq(es.roll(s).event_id, "c_beat", "though it stood first in the queue")
	es.apply_choice("on", s)
	s.tick += 1
	assert_eq(es.roll(s).event_id, "ev_a")
