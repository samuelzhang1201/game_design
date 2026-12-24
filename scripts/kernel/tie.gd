class_name Tie
extends StateRecord
## What one person feels for another: a directed edge of the court's graph, held in
## GameState.relationships (RelationshipGraph finds, makes and heals them). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4): read its fields, write it only through its
## methods, on the record RelationshipGraph.edit_of hands out.

## The kinds the kernel itself gives. The founding ones (kin, ally, liege, …) are data's
## (data/council/relationships.csv).
const MET := "acquaintance"   ## of two whom a change first brought together
const FRIEND := "friend"
const RIVAL := "rival"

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
