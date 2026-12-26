class_name TalkDebate
extends RefCounted
## A council debate on the talk sheet (COUNCIL_SYSTEM.md, "Council debates"): the one who
## approves speaks, the other answers, and the king rules or leaves it. It is the part of the
## ConversationScene that plays the ConversationBeats.OfDebate beats; the kernel holds who
## argues, about what and what a ruling does.

var __stage: ConversationScene
## The day of the debate this talk has brought to the sheet, or that already stood as the
## talk began (it waits by the seal); -1 for none.
var __known := -1
## The day of the debate whose words were settled in this talk, and the model's words for it,
## null for the template lines: both pages speak from the same source.
var __worded_day := -1
var __lines: DebateLines
## The page whose words did not stand ready as it opened, null for none.
var __waited: ConversationBeats.OfDebate


func _init(stage: ConversationScene) -> void:
	__stage = stage


## A talk begins.
func begin() -> void:
	var debate := CouncilDebates.standing(__stage.session.kernel.state) if __stage.session.kernel.state != null else null
	__known = debate.since_day if debate != null else -1
	__worded_day = -1
	__lines = null
	__waited = null


## The debate that something said in this talk has opened, as its two beats, before the
## council's next matter; none when there is no new one.
func newly_opened() -> Array[ConversationBeats.Beat]:
	var state := __stage.session.kernel.state
	var debate := CouncilDebates.standing(state) if state != null else null
	if debate == null or debate.since_day == __known:
		return []
	__known = debate.since_day
	return ConversationBeats.of_debate(debate)


## Whether the debate of `beat` still waits for the king.
func stands(beat: ConversationBeats.OfDebate) -> bool:
	var debate := CouncilDebates.standing(__stage.session.kernel.state)
	return debate != null and debate.since_day == beat.debate.since_day


## Whether the page on the sheet had to wait for its words: nobody knows then how long they
## will be, and the sheet has its full height from the start (ConversationScene._fit_sheet).
func waited_for_words() -> bool:
	return __waited != null and __stage.current_beat() == __waited


## The page of `beat`: who has fallen out and over what (on the first), the words, then what
## the king may answer. He may leave it from the start, while the words are still coming; the
## answers have their room on the sheet by then, and surface with the words.
func play(beat: ConversationBeats.OfDebate) -> void:
	__stage.continue_button().visible = true
	if not beat.is_answer:
		__stage._say("", Msg.make("ui.talk.debate_opens",
			{"name": Msg.person(beat.debate.favours), "other": Msg.person(beat.debate.opposes), "label": beat.debate.label}))
	__add_answers(beat)
	if __worded_day == beat.debate.since_day:
		__speak(beat)
		return
	__worded_day = beat.debate.since_day
	__lines = null
	# whichever comes first, the model's reply or the end of the wait, settles both pages
	var settled := [false]
	var settle := func(lines: DebateLines) -> void:
		if settled[0] or not is_instance_valid(__stage):
			return
		settled[0] = true
		__lines = lines
		if __stage.current_beat() == beat and __stage.matter_open():
			__speak(beat)
	__stage.session.voice_debate(beat.debate, settle)
	if not settled[0]:
		__waited = beat
		__stage._fit_sheet()
		__stage.get_tree().create_timer(__stage.session.kernel.data.bal("ui_debate_wait_s")).timeout.connect(settle.bind(null))


func __speak(beat: ConversationBeats.OfDebate) -> void:
	var session := __stage.session
	var debate := beat.debate
	__stage._say(beat.speaker, __words(beat))
	if __lines != null and not beat.speaker in __lines.heard:
		__lines.heard.append(beat.speaker)
		session.send(&"hear", [beat.speaker, __lines.of(debate, beat.speaker), [debate.favours, debate.opposes]])
	__stage._reveal_replies_staggered()


## What the king may answer on the page of `beat`.
func __add_answers(beat: ConversationBeats.OfDebate) -> void:
	var debate := beat.debate
	if not beat.is_answer:
		__stage._add_reply(Msg.make("ui.talk.debate_hear", {"name": Msg.person(debate.opposes)}), __stage._advance)
	else:
		for offer in CouncilDebates.offers(__stage.session.kernel.state, debate.since_day):
			__stage._add_reply(offer.label, __rule.bind(offer.request), [__cost(debate, String(offer.request.params["side"]))])


## The model's words, else the template line for the speaker's side of the axis and for what
## they think of the king's decision.
func __words(beat: ConversationBeats.OfDebate) -> Variant:
	if __lines != null:
		return __lines.of(beat.debate, beat.speaker)
	var c := __stage.session.kernel.state.characters[beat.speaker] as Character
	var leans := "more" if float(c.ideology[beat.debate.axis]) > 0.0 else "less"
	return __line("debate_%s_%s_%s" % [beat.debate.axis, leans, "against" if beat.is_answer else "for"], beat.speaker)


func __line(key: String, who: String) -> Variant:
	var state := __stage.session.kernel.state
	return TemplateVoicer.line(__stage.session.kernel.data, key, (state.characters[who] as Character).traits, state.tick)


## What a ruling for `side` does to the two, without its figures.
static func __cost(debate: CouncilDebate, side: String) -> Dictionary:
	if side == CouncilDebates.NEITHER:
		return Msg.make("ui.talk.debate_costs_neither")
	return Msg.make("ui.talk.debate_costs_side", {"name": Msg.person(side), "other": Msg.person(debate.other(side))})


func __rule(request: ActionRequest) -> void:
	var since := __stage._opinion_mark()
	# answered inside the step, before the screens hear that the debate is off the table
	__stage.session.send(&"try_execute", [request], func(outcome: OrderOutcome) -> void:
		if not outcome.ok:
			__stage._say("herald", outcome.error)
			return
		ruled(outcome, since))


## The king has ruled, by a button or in his own words: the face of the one at the sheet,
## their word on it (`said`, the model's, else a template line), then the clerk's.
func ruled(outcome: OrderOutcome, since: int, said: CourtWords.Line = null) -> void:
	var beat := __stage.current_beat() as ConversationBeats.OfDebate
	__stage.close_matter()
	await __stage._react(since)
	if said != null:
		__stage._say(said.speaker, said.text)
	else:
		var side := String(outcome.params["side"])
		var fate := "unsettled" if side == CouncilDebates.NEITHER else ("upheld" if side == beat.speaker else "overruled")
		__stage._say(beat.speaker, __line("debate_" + fate, beat.speaker))
	__stage._say("herald", [TemplateVoicer.line(__stage.session.kernel.data, "outcome_" + CouncilDebates.RULE, [],
		__stage.session.kernel.state.tick)] + outcome.reasons_under("promise"))


## The debate on the sheet ended without the king: the month turned under the open sheet, or
## one of the two left the council.
func check() -> void:
	if not is_instance_valid(__stage):
		return
	var beat := __stage.current_beat() as ConversationBeats.OfDebate
	if beat == null or not __stage.matter_open() or stands(beat):
		return
	__stage.close_matter()
	__stage._say("", Msg.make("ui.talk.debate_over"))
