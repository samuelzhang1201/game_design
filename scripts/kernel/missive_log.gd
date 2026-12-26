class_name MissiveLog
extends RefCounted
## The crown's letters: GameState.missives, the one writer. Each column keeps
## missive_keep_per_column letters; the oldest leaves when one more arrives.

const COLUMNS := ["truth", "credible", "consult", "rumour"]
## The marshal's letters: capped apart (missive_keep_supply), so a campaign's
## daily dispatches never push a spy's report or a receipt off a column.
const SUPPLY_KINDS := ["supply", "supply_month"]
## The battle reports, several a battle
## (BattleLetters): capped apart too (missive_keep_battle).
const BATTLE_KINDS := ["battle", "king_report"]
## A decree's letters (its sending and its reach): capped apart
## too (missive_keep_law), so a decree to every camp never pushes a spy's
## report or a receipt off a column.
const LAW_KINDS := ["law"]
## The couriers' receipts (the crown's own orders are ground
## truth): capped apart too (missive_keep_receipt), so a campaign's orders
## never push the steward's monthly report off the truth column.
const RECEIPT_KINDS := ["receipt"]
## The scouts' and contact letters: capped apart too (missive_keep_scout), so a march across the
## border never pushes a spy's report or a receipt off a column.
const SCOUT_KINDS := ["scout", "contact"]
## The page of the king's bond (Bond): one, and no other letter pushes it off (missive_keep_bond).
const BOND_KINDS := ["bond"]
## The answer to an inquiry of the king's (Inquiries).
const INQUIRY := "inquiry"
## The word that a wave of the enemy is in the realm (BorderWatch): one a wave, and no other letter
## pushes it off (missive_keep_border), since it is also how the watch knows whom it has told of.
const BORDER := "border_crossed"
const BORDER_KINDS := [BORDER]


## Which cap a kind of letter counts against: "supply", "battle", "law",
## "receipt", "scout", "bond", "border", or "" for the rest (missive_keep_per_column).
static func keep_group(kind: String) -> String:
	if kind in SCOUT_KINDS:
		return "scout"
	if kind in BOND_KINDS:
		return "bond"
	if kind in BORDER_KINDS:
		return "border"
	if kind in RECEIPT_KINDS:
		return "receipt"
	if kind in SUPPLY_KINDS:
		return "supply"
	if kind in BATTLE_KINDS:
		return "battle"
	if kind in LAW_KINDS:
		return "law"
	return ""


static func _keep_key(group: String) -> String:
	match group:
		"supply":
			return "missive_keep_supply"
		"battle":
			return "missive_keep_battle"
		"law":
			return "missive_keep_law"
		"receipt":
			return "missive_keep_receipt"
		"scout":
			return "missive_keep_scout"
		"bond":
			return "missive_keep_bond"
		"border":
			return "missive_keep_border"
	return "missive_keep_per_column"


## A letter's orders as the screen draws them, each checked against the
## state now. A letter about a faction keeps no orders: who stands in
## it and at what price changes, so they are the faction's now; so are the supply letter's and
## the prices of the Spymaster's.
static func orders_of(repo: DataRepository, state: GameState, m: Missive) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	if m.kind == "faction":
		# one of an older save is about the realm's home
		if m.subject.kind == MapTarget.Kind.FACTION:
			out = FactionOrders.offers(repo, state, m.subject.code)
	elif m.kind == "debate":
		out = CouncilDebates.offers(state, m.day)
	elif m.kind == INQUIRY:
		out = Inquiries.offers(repo, state, m)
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


## File a new letter: a fresh id, then the column's cap. Returns the id.
static func add(repo: DataRepository, state: GameState, m: Missive) -> int:
	state.next_missive_id += 1
	m.id = state.next_missive_id
	state.missives.append(m)
	# The cap counts the new letter's own sort (keep_group), each against its
	# own balance row (_keep_key).
	var group := keep_group(m.kind)
	var keep := maxi(1, int(repo.bal(_keep_key(group))))
	var mine := column(state, m.column).filter(func(one: Missive) -> bool: return keep_group(one.kind) == group)
	for i in range(keep, mine.size()):
		state.missives.erase(mine[i])
	return state.next_missive_id


## A column's letters, newest first.
static func column(state: GameState, col: String) -> Array[Missive]:
	return newest_first(state, func(m: Missive) -> bool: return m.column == col)


## The letters of which `wanted` (a letter -> bool) holds, newest (highest id) first.
static func newest_first(state: GameState, wanted: Callable) -> Array[Missive]:
	var out := state.missives.filter(wanted)
	out.sort_custom(func(a: Missive, b: Missive) -> bool: return a.id > b.id)
	return out


## The letter `id`, or null.
static func find(state: GameState, id: int) -> Missive:
	for m in state.missives:
		if m.id == id:
			return m
	return null


## The newest letter with a line `key` that `answers` (a letter, a fact -> bool), and that line; null for none.
static func newest_with(state: GameState, key: String, answers := Callable()) -> Missive.Found:
	var best: Missive.Found = null
	for m in state.missives:
		if best != null and m.id < best.letter.id:
			continue
		var fact := m.fact(key)
		if fact != null and (answers.is_null() or answers.call(m, fact)):
			best = Missive.Found.new(m, fact)
	return best


static func unread(state: GameState) -> int:
	return state.missives.filter(func(m: Missive) -> bool: return not m.opened).size()


## The letters the player has not yet SEEN: ids above
## GameState.missives_seen_id not marked `seen` one by one. The MISSIVE
## tab's count; `opened` is the note's own gold edge, apart.
static func unseen(state: GameState) -> int:
	return state.missives.filter(func(m: Missive) -> bool:
		return m.id > state.missives_seen_id and not m.seen).size()


## Mark letters seen: every letter so far (id < 0: the board was shown), or
## one letter (a spy's report opened in its dialog). Returns whether the count
## of unseen letters can have changed.
static func mark_seen(state: GameState, id := -1) -> bool:
	if id < 0:
		if state.missives_seen_id >= state.next_missive_id:
			return false
		state.missives_seen_id = state.next_missive_id
		for i in state.missives.size():
			if state.missives[i].seen:
				Missive.edit_of(state, state.missives[i].id).seen = false   # the mark covers it now
		return true
	var m := find(state, id)
	if m == null or id <= state.missives_seen_id or m.seen:
		return false
	Missive.edit_of(state, id).seen = true
	return true


static func mark_read(state: GameState, id: int) -> void:
	var m := find(state, id)
	if m != null and not m.opened:
		Missive.edit_of(state, id).opened = true
