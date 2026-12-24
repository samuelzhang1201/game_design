class_name Bond
extends RefCounted
## A bond the king has given his council: figures of the realm that must stand past their lines on
## the day a chapter branch reads them. The lines are the branch's own
## (data/story/chapter_branches.csv), never a second copy. The page of it is a letter of kind
## `bond` (MissiveLog): while the bond stands the letter carries `bond` {branches, due_tick} and its
## figures are the realm's now (`facts`); once read, it keeps the figures it was read at.

## A line's name on the page, by its metric.
const LABELS := {"treasury": "letter.label.bond_treasury", "grain": "letter.label.bond_grain",
	"unrest": "letter.label.bond_unrest", "peasant_contentment": "letter.label.bond_contentment"}
## The same name inside a sentence.
const NAMES := {"treasury": "outcome.bond.figure.treasury", "grain": "outcome.bond.figure.grain",
	"unrest": "outcome.bond.figure.unrest", "peasant_contentment": "outcome.bond.figure.contentment"}


## Writes the bond down: the page the player keeps, read when one of `branches` is taken, in
## the month `due_tick`.
static func write(repo: DataRepository, state: GameState, branches: Array, due_tick: int) -> void:
	var letter := MissiveWriter.bond(repo, state, [])
	letter["bond"] = {"branches": branches.duplicate(), "due_tick": due_tick}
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
## today, a figure the road no longer asks for, and the month it is read.
static func facts(repo: DataRepository, state: GameState, letter: Dictionary) -> Array:
	var bond: Dictionary = letter["bond"]
	var out := __figures(repo, state, String(bond["branches"][0]))
	out.append(MissiveLog.words("due", Msg.make("letter.label.bond_due"), Calendar.month(int(bond["due_tick"]))))
	return out


## `branch` is taken: the bond that stands and names it is read. The page keeps the figures of
## this day, and the reply says which lines decided it (a message). `Msg.ok()` when no bond is read.
static func read(repo: DataRepository, state: GameState, branch: String) -> Dictionary:
	var page := standing(state)
	if page.is_empty() or not branch in page["bond"]["branches"]:
		return Msg.ok()
	var missed: Array = lines(repo, state, branch).filter(func(l: TriggerDsl.MetricLine) -> bool: return not l.holds(state))
	var said := Msg.make("outcome.bond.kept") if missed.is_empty() else Msg.make("outcome.bond.broken",
		{"clauses": missed.map(func(l: TriggerDsl.MetricLine) -> Dictionary: return __missed(state, l))})
	var written := __figures(repo, state, branch)
	written.append(MissiveLog.words("verdict", Msg.make("letter.label.bond_verdict"), said))
	# the one page of its kind (missive_keep_bond): it takes the place of the page it settles
	MissiveLog.add(repo, state, MissiveWriter.bond(repo, state, written))
	return said


static func __figures(repo: DataRepository, state: GameState, branch: String) -> Array:
	var asked := lines(repo, state, branch)
	var out: Array = []
	for l: TriggerDsl.MetricLine in asked:
		var key := ""
		if l.above:
			key = "letter.text.bond_over" if l.holds(state) else "letter.text.bond_over_not"
		else:
			key = "letter.text.bond_under" if l.holds(state) else "letter.text.bond_under_not"
		out.append(MissiveLog.words(l.metric, Msg.make(LABELS[l.metric]), Msg.make(key, __against(state, l))))
	for metric: String in LABELS:
		if not asked.any(func(l: TriggerDsl.MetricLine) -> bool: return l.metric == metric):
			out.append(MissiveLog.words(metric, Msg.make(LABELS[metric]),
				Msg.make("letter.text.bond_unasked", {"now": Intel.num(int(state.metrics.get(metric, 0.0)))})))
	return out


static func __missed(state: GameState, l: TriggerDsl.MetricLine) -> Dictionary:
	return Msg.make("outcome.bond.missed.over" if l.above else "outcome.bond.missed.under",
		{"figure": Msg.make(NAMES[l.metric])}.merged(__against(state, l)))


## A figure, its line and how far it is from it: at least 1, where it misses by a fraction.
static func __against(state: GameState, l: TriggerDsl.MetricLine) -> Dictionary:
	var now := int(l.now(state))
	return {"line": Intel.num(int(l.bound)), "now": Intel.num(now), "by": Intel.num(maxi(1, absi(now - int(l.bound))))}
