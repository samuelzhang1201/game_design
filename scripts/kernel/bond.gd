class_name Bond
extends RefCounted
## A bond the king has given his council: figures of the realm that must stand past their lines when
## the month of the reckoning opens (Reckoning), whenever the king hears the branch that reads them. The lines are the branch's own
## (data/story/chapter_branches.csv), never a second copy. The page of it is a letter of kind
## `bond` (MissiveLog): while the bond stands the letter carries `bond` {branches, due_tick} and its
## figures are the realm's now, or the reckoning's once its month has come (`facts`); once read, it keeps the figures it was read at.

## The month (a tick) the council reads the figures of, answered in time or not
## (bond_month, data/story/balance.csv).
class Reckoning extends RefCounted:
	const KEY := "reckoning"   # of GameState.event_state
	var tick := 0
	## metric -> the realm's figure when that month opened.
	var figures: Dictionary[String, float] = {}

	func to_dict() -> Dictionary:
		return {"tick": tick, "figures": figures.duplicate()}

	static func from_dict(d: Dictionary) -> Reckoning:
		var out := Reckoning.new()
		out.tick = int(d["tick"])
		for metric: String in d["figures"]:
			out.figures[metric] = float(d["figures"][metric])
		return out

	## The one `state` keeps; null before that month, and in a save older than the rule.
	static func of(state: GameState) -> Reckoning:
		return from_dict(state.event_state[KEY]) if state.event_state.has(KEY) else null


## A line's name on the page, by its metric.
const LABELS := {"treasury": "letter.label.bond_treasury", "grain": "letter.label.bond_grain",
	"unrest": "letter.label.bond_unrest", "peasant_contentment": "letter.label.bond_contentment"}
## The same name inside a sentence.
const NAMES := {"treasury": "outcome.bond.figure.treasury", "grain": "outcome.bond.figure.grain",
	"unrest": "outcome.bond.figure.unrest", "peasant_contentment": "outcome.bond.figure.contentment"}


## The month opens in which the council reads the figures: they are noted as they stand, for a
## king who has yet to answer what comes before the reckoning as for any other. Waiting gains
## nothing after it.
static func open_month(repo: DataRepository, state: GameState) -> void:
	if state.tick != int(repo.bal("bond_month")):
		return
	var noted := Reckoning.new()
	noted.tick = state.tick
	for metric: String in LABELS:
		noted.figures[metric] = float(state.metrics[metric])
	state.event_state[Reckoning.KEY] = noted.to_dict()


## The figures `branch` is decided on: those of the reckoning's month when the bond that stands
## names the branch, {} (the realm's own, now) otherwise.
static func figures_for(state: GameState, branch: String) -> Dictionary[String, float]:
	var page := standing(state)
	var noted := Reckoning.of(state)
	if noted == null or page.is_empty() or not branch in page["bond"]["branches"]:
		return {}
	return noted.figures


## Writes the bond down: the page the player keeps, read when one of `branches` is taken.
static func write(repo: DataRepository, state: GameState, branches: Array) -> void:
	var letter := MissiveWriter.bond(repo, state, [])
	letter["bond"] = {"branches": branches.duplicate(), "due_tick": int(repo.bal("bond_month"))}
	MissiveLog.add(repo, state, letter)


## The page of the bond that stands, {} when none does.
static func standing(state: GameState) -> Dictionary:
	for m: Dictionary in state.missives:
		if m.has("bond"):
			return m
	return {}


## The lines `branch` asks of the king as the road stands: those of its first rule that draws any
## and whose other clauses hold. A rule for a king who burned the mills stands before the rest.
static func lines(repo: DataRepository, state: GameState, branch: String) -> Array[TriggerDsl.MetricLine]:
	for rule: Dictionary in repo.chapter_branches.get(branch, []):
		var drawn: Array[TriggerDsl.MetricLine] = []
		var others := true
		for clause: String in String(rule["requires"]).split("&"):
			var line := TriggerDsl.metric_line(clause)
			if line != null:
				drawn.append(line)
			elif not TriggerDsl.evaluate(clause, state, repo):
				others = false
		if others and not drawn.is_empty():
			return drawn
	return []


## What is written on the page `letter` of the bond that stands: each line with where the realm is
## today, or was in the reckoning's month once that has come, a figure the road no longer asks for, and the month it is read.
static func facts(repo: DataRepository, state: GameState, letter: Dictionary) -> Array:
	var bond: Dictionary = letter["bond"]
	var out := __figures(repo, state, String(bond["branches"][0]))
	out.append(MissiveLog.words("due", Msg.make("letter.label.bond_due"), Calendar.month(int(bond["due_tick"]))))
	return out


## `branch` is taken: the bond that stands and names it is read. The page keeps the figures it
## was decided on, and the reply says which lines decided it (a message). `Msg.ok()` when no bond is read.
static func read(repo: DataRepository, state: GameState, branch: String) -> Dictionary:
	var page := standing(state)
	if page.is_empty() or not branch in page["bond"]["branches"]:
		return Msg.ok()
	var figures := figures_for(state, branch)
	var missed: Array = lines(repo, state, branch).filter(func(l: TriggerDsl.MetricLine) -> bool: return not l.holds(state, figures))
	var said := Msg.make("outcome.bond.kept") if missed.is_empty() else Msg.make("outcome.bond.broken",
		{"clauses": missed.map(func(l: TriggerDsl.MetricLine) -> Dictionary: return __missed(state, l, figures))})
	var written := __figures(repo, state, branch)
	written.append(MissiveLog.words("verdict", Msg.make("letter.label.bond_verdict"), said))
	# the one page of its kind (missive_keep_bond): it takes the place of the page it settles
	MissiveLog.add(repo, state, MissiveWriter.bond(repo, state, written))
	return said


static func __figures(repo: DataRepository, state: GameState, branch: String) -> Array:
	var asked := lines(repo, state, branch)
	var figures := figures_for(state, branch)
	var out: Array = []
	for l: TriggerDsl.MetricLine in asked:
		var key := ""
		if l.above:
			key = "letter.text.bond_over" if l.holds(state, figures) else "letter.text.bond_over_not"
		else:
			key = "letter.text.bond_under" if l.holds(state, figures) else "letter.text.bond_under_not"
		out.append(MissiveLog.words(l.metric, Msg.make(LABELS[l.metric]), Msg.make(key, __against(state, l, figures))))
	for metric: String in LABELS:
		if not asked.any(func(l: TriggerDsl.MetricLine) -> bool: return l.metric == metric):
			out.append(MissiveLog.words(metric, Msg.make(LABELS[metric]),
				Msg.make("letter.text.bond_unasked", {"now": Intel.num(int(figures.get(metric, state.metrics.get(metric, 0.0))))})))
	return out


static func __missed(state: GameState, l: TriggerDsl.MetricLine, figures: Dictionary[String, float]) -> Dictionary:
	return Msg.make("outcome.bond.missed.over" if l.above else "outcome.bond.missed.under",
		{"figure": Msg.make(NAMES[l.metric])}.merged(__against(state, l, figures)))


## A figure, its line and how far it is from it: at least 1, where it misses by a fraction.
static func __against(state: GameState, l: TriggerDsl.MetricLine, figures: Dictionary[String, float]) -> Dictionary:
	var now := int(l.now(state, figures))
	return {"line": Intel.num(int(l.bound)), "now": Intel.num(now), "by": Intel.num(maxi(1, absi(now - int(l.bound))))}
