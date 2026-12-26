class_name Chronicle
extends RefCounted
## The CHRONICLE (docs/design/PRD.md CH-3; PROLOGUE_ACTS.md §7.2): the chapter's stories that have
## opened, how far each has come, how it stands, what the king can do about it and what moved it.
## It says what the king has been told and nothing else: the stage and the moves are ChapterArcs'
## record, and of a faction's log only the lines he knows (FactionCourse.known_log). Its texts are
## data/story/arc_texts.csv. Read only.

## The story that a lost town belongs to: the invasion's.
const __WAR := "spears"
## The orders against a faction (FactionOrders) move each member; the story is moved once.
const __ORDER := "faction.reason."


## One story on the page.
class Story extends RefCounted:
	var arc := ""
	var title: Dictionary = {}
	var ended := false
	var stands_at: Dictionary = {}   ## its stage by name, or its end
	var since := 0                   ## the month it came to that
	var stands: Variant = {}         ## how things stand, or why it ended
	var help: Variant = {}           ## Msg.ok() once it has ended
	var moves: Array[Move] = []      ## the newest first


## One line of what moved a story.
class Move extends RefCounted:
	var tick := 0
	var came_to: Dictionary = {}   ## the stage or the end it brought, by name; Msg.ok() for none
	var said: Variant = {}

	func _init(month: int, line: Variant, to: Dictionary = Msg.ok()) -> void:
		tick = month
		said = line
		came_to = to


## The stories that have opened, in the table's order.
static func stories(repo: DataRepository, state: GameState) -> Array[Story]:
	var out: Array[Story] = []
	for arc in ChapterArcs.ids(repo):
		if ChapterArcs.stage_of(state, arc) != "" or ChapterArcs.outcome_of(state, arc) != "":
			out.append(__story(repo, state, arc))
	return out


static func __story(repo: DataRepository, state: GameState, arc: String) -> Story:
	var record := state.arcs[arc]
	var out := Story.new()
	out.arc = arc
	out.title = Msg.make("chronicle.story." + arc)
	out.ended = record.outcome != ""
	out.moves = __moves(repo, state, arc)
	if out.ended:
		out.stands_at = Msg.make("chronicle.end." + record.outcome)
		out.since = record.tick
		out.stands = Msg.make("chronicle.ended", {"reason": record.reason})
	else:
		out.stands_at = __stage(repo, record.stage)
		out.since = record.stage_tick()
		out.stands = __said(repo, state, arc, record.stage, ArcText.STANDS)
		out.help = __said(repo, state, arc, record.stage, ArcText.HELP)
	return out


## A faction's stage has its name in the faction's own table.
static func __stage(repo: DataRepository, stage: String) -> Dictionary:
	return repo.faction_stages[stage].named() if repo.faction_stages.has(stage) else Msg.make("chronicle.stage." + stage)


static func __said(repo: DataRepository, state: GameState, arc: String, stage: String, part: String) -> Variant:
	var first: ArcText = null
	for row in repo.arc_texts:
		if row.arc_id == arc and row.stage == stage and row.part == part and (first == null or row.order < first.order) \
				and TriggerDsl.evaluate(row.requires, state, repo):
			first = row
	if first == null:
		return Msg.ok()
	return first.said("text", first.text) if first.figures_of == "" \
		else Msg.make(first.words_key + ".text", __figures(repo, arc, first.figures_of))


## The figures an end asks for, each under its metric's name, and `months`, how long it has to last.
static func __figures(repo: DataRepository, arc: String, outcome: String) -> Dictionary:
	for rule in ChapterArcs.rules_of(repo, arc):
		if rule.outcome != outcome:
			continue
		var out := {"months": rule.run_months}
		for clause in rule.requires.split("&"):
			var line := TriggerDsl.metric_line(clause)
			if line != null:
				out[line.metric] = Msg.num(int(line.bound))
		return out
	return {}


static func __moves(repo: DataRepository, state: GameState, arc: String) -> Array[Move]:
	var record := state.arcs[arc]
	var out: Array[Move] = []
	for by in record.moves:
		out.append(Move.new(by.tick, __because(by.reason) if by.event_id == "" else __answer(repo, by),
			__stage(repo, by.stage) if by.stage != "" else Msg.ok()))
	if repo.factions.has(arc) and state.factions.has(arc):
		out.append_array(__of_faction(repo, state, arc))
	if arc == __WAR:
		out.append_array(__of_towns(repo, state))
	if record.outcome != "":
		out.append(Move.new(record.tick, __because(record.reason), Msg.make("chronicle.end." + record.outcome)))
	# by month, and within a month in the order they were put here
	var at := {}
	for i in out.size():
		at[out[i]] = i
	out.sort_custom(func(a: Move, b: Move) -> bool: return a.tick > b.tick if a.tick != b.tick else at[a] > at[b])
	return out


## A reason standing as a line of its own.
static func __because(reason: Variant) -> Dictionary:
	return Msg.make("chronicle.because", {"reason": reason})


## The scene, and what the king said in it where he had a choice.
static func __answer(repo: DataRepository, by: ArcMove) -> Dictionary:
	var offered := repo.event_choices_all().filter(func(c: EventChoice) -> bool: return c.event_id == by.event_id)
	var given := offered.filter(func(c: EventChoice) -> bool: return c.choice_id == by.choice_id)
	return Msg.make("chronicle.scene", {"story_title": by.event_id}) if offered.size() < 2 or given.is_empty() \
		else Msg.make("chronicle.answer", {"story_title": by.event_id, "answer": given[0].named()})


## Who came to the faction or left it, as far as the king knows, and his orders against it. Its
## stages are the record's.
static func __of_faction(repo: DataRepository, state: GameState, faction: String) -> Array[Move]:
	var out: Array[Move] = []
	var ordered := {}
	for line: Dictionary in FactionCourse.known_log(repo, state, faction):
		match String(line["kind"]):
			"join", "leave", "found":
				if String(line["who"]) != repo.factions[faction].leader:   # it is his from the first
					out.append(Move.new(int(line["tick"]), FactionCards.log_line(line)))
			"commit":
				var once := [line["tick"], line["reason"]]
				if Msg.key_of(line["reason"]).begins_with(__ORDER) and not ordered.has(once):
					ordered[once] = true
					out.append(Move.new(int(line["tick"]), __because(line["reason"])))
	return out


## The towns the invasion took while the story was open.
static func __of_towns(repo: DataRepository, state: GameState) -> Array[Move]:
	var out: Array[Move] = []
	var invaders := HostMind.hosts_in(repo, state, "%s|%s" % [RaidHost.ROLE_RAIDER, RaidHost.INVASION])
	var record := state.arcs[__WAR]
	for lost in state.town_losses:
		var month := Calendar.tick_of_day(lost.day)
		if lost.host in invaders and (record.outcome == "" or month <= record.tick):
			out.append(Move.new(month, Msg.make("chronicle.town_lost", {"town": lost.town})))
	return out
