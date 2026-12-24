class_name RelationshipGraph
extends RefCounted
## The ties between people (Tie), a directed graph in GameState.relationships
## (COUNCIL_SYSTEM.md, "Relationships"). Deterministic, no RNG, no Nodes.
## Every discrete change of a tie carries a reason, a message (architecture invariant 4);
## the monthly healing is ambient and intentionally unlogged, so that a 60-year
## campaign's save does not balloon. How ties form by themselves is CourtTies'.

## Builds the starting graph from data/council/relationships.csv rows.
static func init_from_data(data: DataRepository) -> Array[Tie]:
	var out: Array[Tie] = []
	for row in data.relationships:
		var felt := clampf(float(row["sentiment"]), -100.0, 100.0)
		var tie := Tie.new(String(row["from_id"]), String(row["to_id"]))
		tie.become(String(row["rel_type"]), felt)
		tie.sentiment = felt
		tie.log.append(Change.Entry.new(0, 0.0, DataRepository.authored(row, "reason")))
		out.append(tie)
	return out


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


## Every tie touching id, outgoing and incoming, in stored (stable) order.
static func edges_for(state: GameState, id: String) -> Array[Tie]:
	return state.relationships.filter(func(tie: Tie) -> bool: return tie.from == id or tie.to == id)


## Applies a sentiment shock, with its reason; two who had no tie are acquainted by it.
static func adjust(state: GameState, from_id: String, to_id: String,
		delta: float, reason: Variant, tick: int) -> void:
	edit_of(state, from_id, to_id).move(delta, reason, tick)


## Per-tick ambient healing: every tie moves relationship_drift_per_tick
## toward its baseline (never past it). Returns the nonzero moves for the
## tick report; does not write the ties' logs (see class comment).
static func drift(state: GameState, data: DataRepository) -> Array[Change.OfRelationship]:
	var rate := data.bal("relationship_drift_per_tick")
	var out: Array[Change.OfRelationship] = []
	for i in state.relationships.size():
		if is_zero_approx(state.relationships[i].baseline - state.relationships[i].sentiment):
			continue
		var tie := StateRecord.edit_at(state.relationships, i) as Tie
		out.append(Change.OfRelationship.new(tie.from, tie.to, tie.heal(rate)))
	return out


## One role's relationships as messages, strongest feelings first, capped at `cap`:
## opinion.tie.feels for an outgoing tie, opinion.tie.regarded for an incoming one,
## the other person by id, the type as its word, the latest reason as it was logged.
## The dossier and the role's prompt (PromptBuilder) word the same lines.
static func ties_for(state: GameState, id: String, cap: int = 6) -> Array:
	var out: Array = []
	for tie: Tie in strongest(state, id, cap):
		var outgoing := tie.from == id
		out.append(Msg.make("opinion.tie.feels" if outgoing else "opinion.tie.regarded", {
			"character": tie.to if outgoing else tie.from,
			"tie": Msg.make("opinion.tie.type." + tie.type),
			"sentiment_signed": int(tie.sentiment),
			"reason": tie.why()}))
	return out


## The ties touching `id` whose other end is a character of the state,
## strongest feeling first, at most `cap`.
static func strongest(state: GameState, id: String, cap: int) -> Array[Tie]:
	var ties := edges_for(state, id)
	ties.sort_custom(func(a: Tie, b: Tie) -> bool: return absf(a.sentiment) > absf(b.sentiment))
	var out: Array[Tie] = []
	for tie in ties:
		if out.size() >= cap:
			break
		if state.characters.has(tie.to if tie.from == id else tie.from):
			out.append(tie)
	return out
