class_name ChapterArc
extends StateRecord
## How one of the chapter's stories stands: the stage it has come to and what moved it, the ending
## it came to, when and why, and how long an ending that has to last has held so far. `state.arcs`
## holds arc_id -> ChapterArc; only ChapterArcs writes it. What happened in a scene is a flag, and
## the rules of data/story/ read it: it is not kept here a second time.

const SOMETIMES: Array[String] = ["months_held", "outcome", "tick", "reason", "told", "stage", "moves"]

## outcome -> the months in a row one of its rules has held, for those that need a run.
var months_held: Dictionary[String, int] = {}
var outcome := ""          # an outcome of the arc's rules; "" while the story is open
var tick := 0              # the month it ended
var reason: Dictionary = {}   # the message that says why
var told := 0              # the month its ending went before the council as a scene, 0 before
var stage := ""            # the stage it has come to as far as the king knows; "" before it opens
var moves: Array[ArcMove] = []   # oldest first, those from before it opened with them


func _always() -> Array[String]:
	return []


func _sometimes() -> Array[String]:
	return SOMETIMES


## The one of `state` to write.
static func edit_of(state: GameState, arc: String) -> ChapterArc:
	if not state.arcs.has(arc):
		state.arcs[arc] = ChapterArc.new()
	return StateRecord.edit(state.arcs, arc)


## The month it came to the stage it stands at; 0 before it opens.
func stage_tick() -> int:
	for at in range(moves.size() - 1, -1, -1):
		if moves[at].stage != "":
			return moves[at].tick
	return 0


func count(months: Dictionary[String, int]) -> void:
	touch()
	months_held = months


func end(how: String, month: int, why: Dictionary) -> void:
	touch()
	months_held = {}
	outcome = how
	tick = month
	reason = why


func tell(month: int) -> void:
	touch()
	told = month


func move(by: ArcMove) -> void:
	touch()
	moves.append(by)
	if by.stage != "":
		stage = by.stage
