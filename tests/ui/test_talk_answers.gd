extends SessionTest
## What the king may answer stands whole on the talk sheet at the design window, in both
## languages: the sheet grows with the column of answers as they come, one by one
## (ConversationScene.REPLY_REVEAL_STEP), and stays on the map.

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
		session.fixture(func(s: GameState) -> void:
			s.pending_event = null
			s.council["chancellor"] = two[0]
			s.council["steward"] = two[1]
			s.debate = CouncilDebate.new()
			s.debate.favours = two[0]
			s.debate.opposes = two[1]
			s.debate.order = "LEVY_RAISE"
			s.debate.axis = "militarism"
			s.debate.since_day = s.absolute_day())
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


## The talk on `beats`, once its `count` answers have all come.
func __answered(beats: Array[ConversationBeats.Beat], count: int) -> ConversationScene:
	var stage: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(stage)
	stage.start(beats, TickReport.new())
	await wait_until(func() -> bool:
		return stage.reply_buttons().size() == count \
			and stage.reply_buttons().all(func(b: Button) -> bool: return b.is_visible_in_tree()), 3.0)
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
