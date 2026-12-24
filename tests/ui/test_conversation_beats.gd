extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository

func before_each() -> void:
	data = SuiteData.repo()

## What a beat says (messages, or a list of them) as the stage words it.
func _said(what: Variant, state: GameState) -> String:
	return " ".join(Words.each(data, state, what if what is Array else [what]))

func test_minister_beats_group_concern_with_pitch() -> void:
	var s := SuiteData.campaign(data, 42)
	var engine := TickEngine.new(data)
	var r := engine.advance(s)
	# The month's settlement fills the civil pool, so
	# the stores are emptied after it and the concerns rescanned; what this
	# test is about is the steward speaking to a low pool.
	s.metrics["grain"] = 10.0
	r.concerns = ConcernScanner.scan(s, data)
	r.suggestions = engine.suggestions.generate(s, r.concerns)
	if not s.pending_event.is_empty():
		engine.events.apply_choice(String(s.pending_event["choices"][0]["choice_id"]), s)
		r.event = {}
	var beats := ConversationBeats.build(r, s, data)
	assert_gt(beats.size(), 1)
	var steward_beat := {}
	for b in beats:
		if b["kind"] == "minister" and b["portrait_id"] == "char_steward":
			steward_beat = b
	assert_false(steward_beat.is_empty(), "steward speaks about grain")
	assert_string_contains(_said(steward_beat["text"], s), "Grain")
	assert_gt(steward_beat["suggestions"].size(), 0)
	# no numeric metric values spoken beyond the template's own {value} fills:
	assert_eq(beats[-1]["kind"], "summary")
	assert_eq(beats[-1]["portrait_id"], "round_table")

## A standing-menu suggestion raises no topic, so it
## neither speaks a pitch line nor renders a reply option in conversation —
## the court screen's order bar is its home.
func test_standing_suggestions_stay_off_the_conversation_stage() -> void:
	var s := SuiteData.campaign(data, 42)
	var r := TickReport.new()
	r.tick = 1
	r.suggestions = [{"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling.",
		"source": "standing"}]
	var beats := ConversationBeats.build(r, s, data)
	for b in beats:
		if b["kind"] == "minister":
			assert_eq(b["suggestions"].size(), 0,
				"no beat may carry a standing suggestion as a reply option")
	# The same suggestion tagged as concern-driven does reach the stage.
	r.suggestions[0]["source"] = "concern"
	var found := false
	for b in ConversationBeats.build(r, s, data):
		if b["kind"] == "minister" and b["portrait_id"] == "char_marshal":
			found = b["suggestions"].size() == 1
	assert_true(found, "a concern-driven suggestion renders on its minister's beat")

func test_event_beat_first_when_pending() -> void:
	var s := SuiteData.campaign(data, 42)
	var engine := TickEngine.new(data)
	var r := engine.advance(s)
	engine.events._fire("ev_01", s)
	r.event = s.pending_event.duplicate(true)
	var beats := ConversationBeats.build(r, s, data)
	assert_eq(beats[0]["kind"], "event")
	assert_eq(beats[0]["portrait_id"], "round_table")

## The summary beat carries no "text" at
## build time - it's computed at display time by ConversationBeats.summary_lines
## so a quick-reply/free-text order taken later in the SAME conversation can
## still be reflected. This test covers the "last tick's already-decided
## outcomes" half of that (report.outcomes -> council_summary_open + one
## council_summary_decision per outcome); the "resolved this session" half
## (state.recent_outcomes -> council_summary_now) is covered in
## tests/ui/test_conversation_scene.gd, since it needs a live quick-reply.
func test_summary_reflects_outcomes_without_numbers() -> void:
	var s := SuiteData.campaign(data, 42)
	var engine := TickEngine.new(data)
	engine.advance(s)
	engine.actions.execute(ActionRequest.make("LEVY_RAISE"), s)
	var r2 := engine.advance(s)
	if not s.pending_event.is_empty():
		r2.event = {}
	var beats := ConversationBeats.build(r2, s, data)
	assert_eq(beats[-1]["kind"], "summary")
	assert_false(beats[-1].has("text"), "summary text is composed at display time now")
	var summary := _said(ConversationBeats.summary_lines(r2, s, data), s)
	assert_string_contains(summary, "Train the standing army")
	for ch in ["0","1","2","3","4","5","6","7","8","9"]:
		assert_false(ch in summary, "no digits in summary (COUNCIL_SYSTEM.md): " + summary)

## A broken promise (report.promise_events) is narrated: the wronged minister
## gets a minister beat about it, inserted before any concern/pitch beat
## (right after the event beat, if any) - here it lands first outright since
## r.event is cleared and no other minister beat can precede index 0.
func test_broken_promise_becomes_minister_beat_before_concerns() -> void:
	var s := SuiteData.campaign(data, 42)
	var engine := TickEngine.new(data)
	var r := engine.advance(s)
	if not s.pending_event.is_empty():
		engine.events.apply_choice(String(s.pending_event["choices"][0]["choice_id"]), s)
		r.event = {}
	r.promise_events.append({"character_id": "char_marshal",
		"promise_code": "LEVY_RAISE", "status": "broken"})
	var beats := ConversationBeats.build(r, s, data)
	assert_eq(beats[0]["kind"], "minister")
	assert_eq(beats[0]["portrait_id"], "char_marshal")
	assert_gt(_said(beats[0]["text"], s).length(), 0, "promise beat is spoken")

## The Steward's warning that the pay empties the treasury names the day it
## runs dry, worded from the concern's date.
func test_the_treasury_months_concern_names_the_day_it_runs_dry() -> void:
	var s := SuiteData.campaign(data, 42)
	var r := TickReport.new()
	r.concerns = [{"seat": "steward", "metric": "treasury_months", "told": "treasury_months", "value": 3,
		"day": Calendar.date(5), "severity": 0.5}]
	var text := ""
	for b in ConversationBeats.build(r, s, data):
		if b["kind"] == "minister" and b["portrait_id"] == "char_steward":
			text = _said(b["text"], s)
	assert_string_contains(text, Words.text(data, s, Calendar.date(5)))
	assert_false(text.contains("missing template"), text)
