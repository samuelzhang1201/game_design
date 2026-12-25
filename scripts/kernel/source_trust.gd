class_name SourceTrust
extends StateRecord
## How much one character's word is worth to another. Directed: trust in A
## as a source, held by B. Derived from the listener's sentiment toward the
## speaker at campaign start, then moved only by the reckoning
## (ClaimLedger), so every change carries a reason.
##
## A row of GameState.source_trust by "speaker>listener": a StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4). An absent key is not an error: get_trust derives it on demand, which keeps
## the save small and lets pre-feature saves work untouched.

const ALWAYS: Array[String] = ["value", "log"]

var value := 0.0  ## 0..100
var log: Array[Change.Entry] = []  ## every change, each with its reason


func _init(p_value := 0.0) -> void:
	value = p_value


func _always() -> Array[String]:
	return ALWAYS


func move(delta: float, reason: Variant, tick: int) -> void:
	assert(not Msg.is_blank(reason), "source trust change requires a reason")
	touch()
	value = clampf(value + delta, 0.0, 100.0)
	log.append(Change.Entry.new(tick, delta, reason))


static func key(speaker: String, listener: String) -> String:
	return speaker + ">" + listener

## Derivation: a listener trusts a speaker in proportion to how they feel
## about them. clamp(50 + sentiment(listener -> speaker) / 2, 0, 100).
static func derive(data: DataRepository, state: GameState, speaker: String,
		listener: String) -> float:
	var base := data.bal("source_trust_default")
	return clampf(base + RelationshipGraph.feeling(state, listener, speaker) / 2.0, 0.0, 100.0)

## Seeds every derived pair. Optional — get_trust derives on demand — but a
## campaign calls it so the opening values are visible in the save.
static func init_from_relationships(data: DataRepository, state: GameState) -> Dictionary[String, SourceTrust]:
	var out: Dictionary[String, SourceTrust] = {}
	for tie in state.relationships:
		out[key(tie.to, tie.from)] = SourceTrust.new(derive(data, state, tie.to, tie.from))
	return out

static func get_trust(data: DataRepository, state: GameState, speaker: String,
		listener: String) -> float:
	var k := key(speaker, listener)
	if state.source_trust.has(k):
		return state.source_trust[k].value
	return derive(data, state, speaker, listener)

## Moves trust and logs why. A reason is mandatory, same rule as
## Character.change_opinion and RelationshipGraph.adjust.
static func adjust(data: DataRepository, state: GameState, speaker: String,
		listener: String, delta: float, reason: Variant, tick: int) -> void:
	var k := key(speaker, listener)
	if not state.source_trust.has(k):
		# Seed from the same derivation get_trust would have returned for this
		# pair, so the two can never disagree — including after a designer
		# retunes source_trust_default in intel/balance.csv.
		state.source_trust[k] = SourceTrust.new(derive(data, state, speaker, listener))
	(StateRecord.edit(state.source_trust, k) as SourceTrust).move(delta, reason, tick)
