extends SessionTest
## What the king may answer stands whole on the talk sheet at the design window, in both
## languages: the sheet has the height of all its answers before the first can be seen, stays on
## the map, and no answer moves while the others come, one by one
## (ConversationScene.REPLY_REVEAL_STEP).

const DESIGN := Vector2i(1280, 720)
const PAPER: Theme = preload("res://assets/2D/ui/theme/paper_theme.tres")

var _window: Vector2i


func before_each() -> void:
	_window = get_tree().root.size
	get_tree().root.size = DESIGN


func after_each() -> void:
	get_tree().root.size = _window
	TranslationServer.set_locale("en")


## The two rulings, the one for neither side and "Leave it for now", between the two with the
## longest names of all who sit in the council or can be asked to it.
func test_a_quarrel_shows_every_ruling_and_the_way_to_leave_it() -> void:
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		session.run(&"start_campaign", [42])
		var two := __longest_names()
		__fall_out(two[0], two[1])
		var stage := await __answered(ConversationBeats.of_debate(session.kernel.state.debate).slice(1), 3)
		assert_true(stage.continue_button().is_visible_in_tree(), locale + ": he may leave it")
		__all_in_sight(stage, stage.reply_buttons() + [stage.continue_button()], locale)
		stage.queue_free()


## Four answers, each with its cost under it, are the most an event offers at once.
func test_an_event_shows_every_choice() -> void:
	for event: String in ["c0_21", "war_03w"]:
		for locale: String in ["en", "zh"]:
			TranslationServer.set_locale(locale)
			session.run(&"start_campaign", [42])
			session.fixture(func(s: GameState) -> void:
				s.pending_event = null
				session.kernel.engine.events._fire(event, s))
			var beats: Array[ConversationBeats.Beat] = [ConversationBeats.OfEvent.of(session.kernel.state.pending_event)]
			var stage := await __answered(beats, 4)
			__all_in_sight(stage, stage.reply_buttons(), "%s, %s" % [event, locale])
			stage.queue_free()


## A debate's two pages, one after the other; an event; a minister's matters.
func test_no_answer_moves_while_the_others_come() -> void:
	var levy := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"), "pitch_key": "raise_levies",
		"tradeoff": "Gold, and grumbling in every village that has to send its sons."}
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		session.run(&"start_campaign", [42])
		var two := __longest_names()
		__fall_out(two[0], two[1])
		var stage := __talk(ConversationBeats.of_debate(session.kernel.state.debate))
		await __stand_still(stage, 1, locale + ", the first of the two")
		stage.reply_buttons()[0].pressed.emit()
		await __stand_still(stage, 3, locale + ", the rulings")
		stage.queue_free()
		stage = __talk([ConversationBeats.OfMinister.of("char_marshal", "Aye.", [levy]),
			ConversationBeats.OfMinister.of("char_marshal", "Levies?", [levy, levy, levy])])
		await __stand_still(stage, 1, locale + ", a matter")
		stage.continue_button().pressed.emit()
		await __stand_still(stage, 3, locale + ", the next, with three offers")
		stage.queue_free()
		for event: String in ["c0_21", "ev_17"]:
			session.run(&"start_campaign", [42])
			session.fixture(func(s: GameState) -> void:
				s.pending_event = null
				session.kernel.engine.events._fire(event, s))
			stage = __talk([ConversationBeats.OfEvent.of(session.kernel.state.pending_event)])
			await __stand_still(stage, session.kernel.state.pending_event.choices.size(), "%s, %s" % [locale, event])
			stage.queue_free()


## The model's words of a debate come when they come: "Leave it for now" stands from the start,
## and neither they nor the answers that follow them move it.
func test_leave_it_for_now_stays_where_it_is_when_the_words_come_late() -> void:
	session.run(&"start_campaign", [42])
	__fall_out("char_marshal", "char_steward")
	var model := Model.new()
	add_child_autofree(model)
	session.use_client_for_tests(model)
	var stage := __talk(ConversationBeats.of_debate(session.kernel.state.debate))
	await wait_process_frames(5)
	assert_false(stage.reply_buttons().any(__can_be_seen), "nothing to answer before the words are there")
	var stood := stage.continue_button().get_global_rect()
	var long := "The levies were raised in haste, and the villages will remember who asked for them. ".repeat(8)
	model.completed.emit(true, JSON.stringify({"favours": long, "opposes": long}))
	await __stand_still(stage, 1, "the words that came late")
	assert_eq(stage.continue_button().get_global_rect(), stood)


## A model that answers when told to.
class Model:
	extends Node

	signal completed(ok: bool, raw: String)


	func request_completion(_system: String, _user: String, _model: String, _json: bool) -> void:
		pass


## `favours` and `opposes` sit in the council and have fallen out over a levy.
func __fall_out(favours: String, opposes: String) -> void:
	session.fixture(func(s: GameState) -> void:
		s.pending_event = null
		s.council["chancellor"] = favours
		s.council["steward"] = opposes
		s.debate = CouncilDebate.new()
		s.debate.favours = favours
		s.debate.opposes = opposes
		s.debate.order = "LEVY_RAISE"
		s.debate.axis = "militarism"
		s.debate.since_day = s.absolute_day())


## Whether the player sees `answer`.
static func __can_be_seen(answer: Button) -> bool:
	return answer.is_visible_in_tree() and (answer.get_parent() as CanvasItem).modulate.a > 0.0


## Follows the page frame by frame until its `count` answers have all come: each stands where it
## stood in the first frame it was seen, the button under them too, and not all come at once.
func __stand_still(stage: ConversationScene, count: int, where: String) -> void:
	await get_tree().process_frame   # the page that was pressed away is drawn no more
	await get_tree().process_frame
	var stood := {}
	var moved: Array[String] = []
	var fewest := count
	var until := Time.get_ticks_msec() + 4000
	var after := 0
	while after < 5 and Time.get_ticks_msec() < until:
		var seen := stage.reply_buttons().filter(__can_be_seen)
		if not seen.is_empty():
			fewest = mini(fewest, seen.size())
		if seen.size() == count:
			after += 1
		if stage.continue_button().is_visible_in_tree():
			seen.append(stage.continue_button())
		for answer: Button in seen:
			var at := answer.get_global_rect()
			if not stood.has(answer):
				stood[answer] = at
			elif not at.is_equal_approx(stood[answer]):
				moved.append("%s: %s from %s to %s" % [where, answer.text, stood[answer], at])
				stood[answer] = at
		await get_tree().process_frame
	assert_eq(after, 5, where + ": every answer came")
	assert_eq(fewest, 1, where + ": one after another")
	assert_eq(moved, [] as Array[String])


func __talk(beats: Array[ConversationBeats.Beat]) -> ConversationScene:
	var stage: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(stage)
	stage.start(beats, TickReport.new())
	return stage


## The talk on `beats`, once its `count` answers have all come.
func __answered(beats: Array[ConversationBeats.Beat], count: int) -> ConversationScene:
	var stage := __talk(beats)
	await wait_until(func() -> bool:
		return stage.reply_buttons().size() == count \
			and stage.reply_buttons().all(__can_be_seen), 3.0)
	assert_eq(stage.reply_buttons().size(), count)
	await wait_process_frames(3)
	return stage


## Each of `answers`, and what stands under it, lies on the sheet below the one before it, and
## the sheet on the map.
func __all_in_sight(stage: ConversationScene, answers: Array, where: String) -> void:
	var sheet := stage.audience_window().get_global_rect()
	assert_true(stage.map_panel().get_global_rect().encloses(sheet), where + ": the sheet stays on the map")
	var foot := sheet.position.y
	for answer: Button in answers:
		var lines: Array[Control] = [answer]
		var cost := answer.get_parent().get_node_or_null("Cost") as Label
		if cost != null and not cost.text.is_empty():
			lines.append(cost)
		for line in lines:
			var at := line.get_global_rect()
			assert_true(line.is_visible_in_tree() and sheet.encloses(at), "%s: %s at %s on %s" % [where, line.get("text"), at, sheet])
			assert_gte(at.position.y, foot, "%s: %s lies clear of the line above it" % [where, line.get("text")])
			foot = at.end.y


## The two whose names run longest on an answer, in the language of the moment.
func __longest_names() -> Array[String]:
	var data := session.kernel.data
	var who: Array[String] = []
	who.assign(data.founding.map(func(p: AuthoredPerson) -> String: return p.id)
		+ data.candidates.map(func(c: SeatCandidate) -> String: return c.candidate))
	var font := PAPER.get_font("font", "TalkOption")
	var size := PAPER.get_font_size("font_size", "TalkOption")
	var width := func(id: String) -> float:
		return font.get_string_size(Words.text(data, session.kernel.state, Msg.person(id)), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	who.sort_custom(func(a: String, b: String) -> bool: return width.call(a) > width.call(b))
	return who.slice(0, 2)
