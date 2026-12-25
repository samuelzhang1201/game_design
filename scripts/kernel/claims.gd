class_name ClaimLedger
extends RefCounted
## Every assertion made to a character (Claim, in GameState.claims), with the kernel's ground
## truth attached. A believed claim becomes a fact the listener knows, so a swallowed lie behaves
## exactly like knowledge until reality contradicts it, at which point resolve_due collects the debt.

const FACT_PREFIX := "claim_"
const BETRAYAL_PREFIX := "betrayal_"


## Records what `claimant` said to `listener` and, when it is believed, teaches it to them.
static func record(data: DataRepository, state: GameState, claimant: String, listener: String,
		said: Statement, plausibility: float, tick: int) -> Claim:
	var claim := Claim.new()
	claim.claimant = claimant
	claim.listener = listener
	claim.said = said
	claim.tick = tick
	claim.belief = Belief.score(data, state, listener, claimant, said, plausibility).belief
	claim.status = Claim.OPEN if claim.belief >= data.bal("belief_threshold") else Claim.DISBELIEVED
	if claim.is_open():
		claim.fact_code = "%s%d" % [FACT_PREFIX, state.claims.size()]
		KnowledgeBase.add_fact(state, claim.fact_code, KnownFact.new(KnownFact.RUMOUR, said.clone() as Statement, claimant))
		KnowledgeBase.learn(state, listener, claim.fact_code, claim.belief)
	state.claims.append(claim)
	return claim


## Believed claims still awaiting their reckoning, in record order.
static func open_claims(state: GameState) -> Array[Claim]:
	return state.claims.filter(func(claim: Claim) -> bool: return claim.is_open())


## Resolves every open claim whose listener has since learned a true fact about the same thing
## ("The reckoning"). Deterministic, and once each: a resolved claim is open no more.
static func resolve_due(data: DataRepository, state: GameState, tick: int) -> Array[Claim.Reckoning]:
	var out: Array[Claim.Reckoning] = []
	for at in state.claims.size():
		if state.claims[at].is_open() and _reality_known(state, state.claims[at]):
			var claim := StateRecord.edit_at(state.claims, at) as Claim
			claim.settle()
			out.append(_reckon(data, state, claim, tick))
	return out


## True when the listener knows a true fact on the same claim_type and
## subject that is not the claim's own fact, and did not arrive via this same
## claimant — reality has caught up with what they were told, through an
## independent route (a lie is exposed by an independent route, not by the
## speaker's own earlier word). Named for reality rather than contradiction
## because it fires for honest claims too, which is how truth-telling earns
## trust.
static func _reality_known(state: GameState, claim: Claim) -> bool:
	var about := KnowledgeBase.facts_about(state, claim.listener, claim.said)
	for code in about:
		if code != claim.fact_code and about[code].source != claim.claimant and about[code].said.truth:
			return true
	return false


static func _reckon(data: DataRepository, state: GameState, claim: Claim, tick: int) -> Claim.Reckoning:
	var out := Claim.Reckoning.new()
	out.claim = claim
	if claim.said.truth:
		out.trust_delta = data.bal("truth_told_trust_gain")
		SourceTrust.adjust(data, state, claim.claimant, claim.listener, out.trust_delta,
			Msg.make("opinion.reason.told_truth", {"subject": claim.said.subject}), tick)
		return out
	out.trust_delta = -data.bal("lie_caught_trust_penalty")
	var reason := Msg.make("opinion.reason.lied", {"subject": claim.said.subject})
	SourceTrust.adjust(data, state, claim.claimant, claim.listener, out.trust_delta, reason, tick)
	RelationshipGraph.adjust(state, claim.listener, claim.claimant, -data.bal("lie_relationship_penalty"), reason, tick)
	KnowledgeBase.unlearn(state, claim.listener, claim.fact_code)
	out.betrayal = "%s%d" % [BETRAYAL_PREFIX, state.claims.size() + state.knowledge.size()]
	KnowledgeBase.add_fact(state, out.betrayal, KnownFact.new(KnownFact.SECRET, Statement.new("loyalty", claim.claimant,
		"%s lied about %s." % [_display_name(state, claim.claimant), claim.said.subject])))
	# The wronged character knows it firsthand; propagation spreads it.
	KnowledgeBase.learn(state, claim.listener, out.betrayal, 100.0)
	return out


static func _display_name(state: GameState, char_id: String) -> String:
	if state.characters.has(char_id):
		return state.characters[char_id].display_name
	return char_id
