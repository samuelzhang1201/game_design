class_name MissiveBoard
extends RefCounted
## The letters as the king has them before him: what one says today and the orders it offers today.
## MissiveLog keeps them.


## A letter's orders as the screen draws them, each checked against the
## state now. A letter about a faction keeps no orders: who stands in
## it and at what price changes, so they are the faction's now; so are the supply letter's, the
## siege's, the missed pay's and the prices of the Spymaster's.
static func orders_of(repo: DataRepository, state: GameState, m: Missive) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	if m.kind == "faction":
		# one of an older save is about the realm's home
		if m.subject.kind == MapTarget.Kind.FACTION:
			out = FactionOrders.offers(repo, state, m.subject.code)
	elif m.kind == "debate":
		out = CouncilDebates.offers(state, m.day)
	elif m.kind == MissiveLog.INQUIRY:
		out = Inquiries.offers(repo, state, m)
	elif m.kind == SiegeLetters.KIND:
		out = SiegeLetters.offers(repo, state, m)
	elif m.kind == "pay_missed":
		out = IdleRegiments.offers(repo, state)
	elif m.supply != null:
		out = ArmyLetters.offers(repo, state, m.supply)
	else:
		for kept in m.orders:
			out.append(kept.copy())
	ActionSystem.check_offers(out, repo, state)
	return out


## What a letter says, its facts as the screens show them: the letter's own, but for the page of a
## bond that stands, whose figures are the realm's now (Bond.facts).
static func facts_of(repo: DataRepository, state: GameState, m: Missive) -> Array[Missive.Fact]:
	return Bond.facts(repo, state, m.bond) if m.bond != null else m.facts
