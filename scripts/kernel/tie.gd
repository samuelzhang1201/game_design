class_name Tie
extends StateRecord
## What one person feels for another: a directed edge of the court's graph, held in
## GameState.relationships (RelationshipGraph makes and heals them). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4): read its fields, write it only through its
## methods, on the record edit_of hands out.

## The kinds the kernel itself gives. The founding ones (kin, ally, liege, …) are data's
## (data/council/relationships.csv).
const MET := "acquaintance"   ## of two whom a change first brought together
const FRIEND := "friend"
const RIVAL := "rival"
const FEUD := "blood_feud"    ## of the kin of one the king has punished (Punishments)

const ALWAYS: Array[String] = ["from", "to", "type", "sentiment", "baseline", "log"]

var from := ""
var to := ""
var type := MET
## -100..100.
var sentiment := 0.0
## What the feeling returns to with time (heal).
var baseline := 0.0
## Every change but the monthly healing, each with its reason. The last one is why it stands
## where it does. Saved as "log".
var log: Array[Change.Entry] = []


func _init(p_from := "", p_to := "") -> void:
	from = p_from
	to = p_to


func _always() -> Array[String]:
	return ALWAYS


## Moves the feeling by `delta`, within its bounds. A reason is mandatory, as for
## Character.change_opinion.
func move(delta: float, reason: Variant, tick: int) -> void:
	assert(not Msg.is_blank(reason), "relationship change requires a reason")
	touch()
	sentiment = clampf(sentiment + delta, -100.0, 100.0)
	log.append(Change.Entry.new(tick, delta, reason))


## Makes it a tie of `kind`, whose feeling returns to `rests_at` from now on.
func become(kind: String, rests_at: float) -> void:
	touch()
	type = kind
	baseline = rests_at


## One month's step of at most `rate` toward the baseline; what it moved by.
func heal(rate: float) -> float:
	var step := clampf(baseline - sentiment, -rate, rate)
	touch()
	sentiment += step
	return step


## Why it stands where it does: the reason of its last change, "" for none.
func why() -> Variant:
	return "" if log.is_empty() else log[-1].reason


func clone() -> Tie:
	return super() as Tie


## The directed tie from_id -> to_id, or null when none exists. Read only.
static func edge(state: GameState, from_id: String, to_id: String) -> Tie:
	var at := __find(state, from_id, to_id)
	return state.relationships[at] if at >= 0 else null


## The same to be written (StateRecord.edit_at): made, an acquaintance without a
## feeling, when the pair has none.
static func edit_of(state: GameState, from_id: String, to_id: String) -> Tie:
	var at := __find(state, from_id, to_id)
	if at < 0:
		at = state.relationships.size()
		state.relationships.append(Tie.new(from_id, to_id))
	return StateRecord.edit_at(state.relationships, at) as Tie


## What from_id feels for to_id, 0 for one they have no tie to.
static func feeling(state: GameState, from_id: String, to_id: String) -> float:
	var tie := edge(state, from_id, to_id)
	return tie.sentiment if tie != null else 0.0


static func __find(state: GameState, from_id: String, to_id: String) -> int:
	for i in state.relationships.size():
		if state.relationships[i].from == from_id and state.relationships[i].to == to_id:
			return i
	return -1
