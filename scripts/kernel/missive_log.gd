class_name MissiveLog
extends RefCounted
## The crown's letters: GameState.missives, the one writer. Each column keeps
## missive_keep_per_column letters; the oldest leaves when one more arrives. Whole numbers and
## strings only.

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


## Which cap a kind of letter counts against: "supply", "battle", "law",
## "receipt", "scout", "bond", or "" for the rest (missive_keep_per_column).
static func keep_group(kind: String) -> String:
	if kind in SCOUT_KINDS:
		return "scout"
	if kind in BOND_KINDS:
		return "bond"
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
	return "missive_keep_per_column"


## What a letter is about. The letter keeps it as the save does; this and `make` are the only readers and writers of that form.
static func subject_of(m: Dictionary) -> MapTarget:
	return MapTarget.from_dict(m["subject"])


static func exact(key: String, label: Variant, value: int) -> Dictionary:
	return {"key": key, "label": label, "exact": value}


static func span(key: String, label: Variant, lo: int, hi: int) -> Dictionary:
	return {"key": key, "label": label, "lo": lo, "hi": hi}


## A letter's title and a fact's label are messages (letter.title.*, letter.label.*),
## or a data table's label as it stands; the screens word them.

## A fact in words: `text` is a sentence, or a message (Msg) the screen words.
static func words(key: String, label: Variant, text: Variant) -> Dictionary:
	return {"key": key, "label": label, "text": text}


## A letter about `subject`. `actions` are the orders it offers, each {action_code, params,
## label: Msg}; a letter that offers none has no `actions` field.
static func make(kind: String, col: String, day: int, subject: MapTarget, title: Variant,
		facts: Array, actions: Array = []) -> Dictionary:
	var m := {"kind": kind, "column": col, "day": day, "subject": subject.to_dict(), "title": title,
		"facts": facts.duplicate(true)}
	if not actions.is_empty():
		m["actions"] = actions.duplicate(true)
	return m


## A letter's orders as the screen draws them, each validated against the
## state now: [{action_code, params, label, error}], error Msg.ok() for one
## the crown may give. A letter about a faction keeps no orders: who stands in
## it and at what price changes, so they are the faction's now; so are the supply letter's.
static func actions_of(repo: DataRepository, state: GameState, m: Dictionary) -> Array:
	var system := ActionSystem.new(repo)
	var out: Array = []
	var orders: Array = m.get("actions", [])
	if String(m["kind"]) == "faction":
		var about := subject_of(m)   # one of an older save is about the realm's home
		orders = FactionOrders.offers(repo, state, about.code) if about.kind == MapTarget.Kind.FACTION else []
	elif m.has("about"):
		orders = SupplyLetters.offers(repo, state, m)
	for a: Dictionary in orders:
		var spec := a.duplicate(true)
		spec["error"] = system.validate(ActionRequest.make(String(a["action_code"]), (a["params"] as Dictionary).duplicate()), state)
		out.append(spec)
	return out


## What a letter says, its facts as the screens show them: the letter's own, but for the page of a
## bond that stands, whose figures are the realm's now (Bond.facts).
static func facts_of(repo: DataRepository, state: GameState, m: Dictionary) -> Array:
	return Bond.facts(repo, state, m) if m.has("bond") else m["facts"]


## File a letter: a fresh id, unread, then the column's cap. Returns the id.
static func add(repo: DataRepository, state: GameState, m: Dictionary) -> int:
	state.next_missive_id += 1
	var entry := m.duplicate(true)
	entry["id"] = state.next_missive_id
	entry["read"] = false
	state.missives.append(entry)
	# The cap counts the new letter's own sort (keep_group), each against its
	# own balance row (_keep_key).
	var group := keep_group(String(entry["kind"]))
	var keep := maxi(1, int(repo.bal(_keep_key(group))))
	var mine := column(state, String(entry["column"])).filter(
		func(lt: Dictionary) -> bool: return keep_group(String(lt["kind"])) == group)
	for i in range(keep, mine.size()):
		state.missives.erase(mine[i])
	return state.next_missive_id


## A column's letters, newest (highest id) first.
static func column(state: GameState, col: String) -> Array:
	var out: Array = state.missives.filter(func(m: Dictionary) -> bool: return String(m["column"]) == col)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) > int(b["id"]))
	return out


static func find(state: GameState, id: int) -> Dictionary:
	for m: Dictionary in state.missives:
		if int(m["id"]) == id:
			return m
	return {}


static func unread(state: GameState) -> int:
	var n := 0
	for m: Dictionary in state.missives:
		if not bool(m.get("read", false)):
			n += 1
	return n


## The letters the player has not yet SEEN: ids above
## GameState.missives_seen_id not marked `seen` one by one. The MISSIVE
## tab's count; `read` is the note's own gold edge, apart.
static func unseen(state: GameState) -> int:
	var n := 0
	for m: Dictionary in state.missives:
		if int(m["id"]) > state.missives_seen_id and not bool(m.get("seen", false)):
			n += 1
	return n


## Mark letters seen: every letter so far (id < 0: the board was shown), or
## one letter (a spy's report opened in its dialog). Returns whether the count
## of unseen letters can have changed.
static func mark_seen(state: GameState, id := -1) -> bool:
	if id < 0:
		if state.missives_seen_id >= state.next_missive_id:
			return false
		state.missives_seen_id = state.next_missive_id
		for m: Dictionary in state.missives:
			m.erase("seen")   # the mark covers them now
		return true
	var m := find(state, id)
	if m.is_empty() or id <= state.missives_seen_id or bool(m.get("seen", false)):
		return false
	m["seen"] = true
	return true


static func mark_read(state: GameState, id: int) -> void:
	var m := find(state, id)
	if not m.is_empty():
		m["read"] = true

## Only already-filtered report data is attached to a local or delivered missive.
static func battle_payload(letter: Dictionary, payload: Dictionary) -> Dictionary:
	for key: String in ["battle_id", "details", "settlements"]:
		if payload.has(key): letter[key] = payload[key].duplicate(true) if payload[key] is Dictionary or payload[key] is Array else payload[key]
	return letter
