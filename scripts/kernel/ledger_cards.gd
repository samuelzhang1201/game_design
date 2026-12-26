# scripts/kernel/ledger_cards.gd
class_name LedgerCards
extends RefCounted
## What the LEDGER puts in the left column: a thing
## the map already has a card for opens that card; anything else is a card
## of its threads, every figure with its source and its age. No numeric
## credibility.

## The stars of the goods the factor buys.
const FACTORS_GOODS: Array[String] = ["civil_goods", "strategic_goods"]


## The thing whose own card the map already has, null for a node with none
## (its card is `entry`).
static func carded(repo: DataRepository, state: GameState, node_id: String) -> MapTarget:
	var rest := LedgerLinks.rest(node_id)
	match node_id.get_slice(":", 0):
		"manor":
			return MapTarget.manor(int(rest))
		"town":
			return MapTarget.burg(rest)
		"regiment":
			return MapTarget.regiment(rest)
		"courier":
			return MapTarget.courier(int(rest))
		"house":
			return MapTarget.house(rest) if rest in HouseContract.houses(repo, state) else null
	return null


## The card of a node's threads.
static func entry(repo: DataRepository, state: GameState, node_id: String, picture: LedgerPicture) -> LineCard:
	var kind := node_id.get_slice(":", 0)
	var rest := node_id.substr(kind.length() + 1)
	var lines: Array = []   # a String, or a message (a link line)
	var written := LedgerLinks.static_node(repo, node_id)
	if written != null and written.note != "":
		lines.append(written.note)   # a data note
	var t := Ledger.type_of(node_id)
	var row := Ledger.type_row(repo, t)
	if row != null and row.planned():
		lines.append(Msg.make("ledger.card.planned_node", {"milestone": row.milestone, "note": row.notes}))
	var head: Variant = _head(repo, state, kind, rest)
	if not Msg.is_blank(head):
		lines.append(head)
	if kind == "type" and rest in FACTORS_GOODS:
		lines.append(GoodsFactor.said_of_buildings(repo, state))
	var folds: Variant = _folds_line(repo, node_id, picture)
	if not Msg.is_blank(folds):
		lines.append(folds)
	# A governor's ties to each workshop or supply line fold into ONE line
	# per flow, carrying his factors.
	var governs := {}
	for l in picture.links:
		if not l.touches(node_id):
			continue
		var gflow := _governed_flow(repo, l) if l.leaves(node_id) else ""
		if gflow != "":
			if not governs.has(gflow):
				governs[gflow] = lines.size()
				lines.append("")
			continue
		lines.append(_line(repo, state, l, node_id, picture.day))
	for gflow: String in governs:
		var n := 0
		for l in picture.links:
			if l.leaves(node_id) and _governed_flow(repo, l) == gflow:
				n += 1
		lines[int(governs[gflow])] = Msg.make("ledger.card.governs", {"flow": gflow, "count": n,
			"factors": factors_text(repo, state, gflow)})
	if kind == "character":
		# his record (GameState.records): what the crown has caught him at
		for rec: Variant in state.records.get(rest, []):
			lines.append(rec)   # a record's message, or an older save's String
	return LineCard.new(LedgerResolvers.label_of(repo, state, node_id), lines)


## The first line of a store of goods' card: the factor's price for them today and why it is low. Of a
## supply chain card: a supply line's road — "from Walborough, 250
## km, 15% lost on the way — flowing" — and a war workshop's rate ("Runs at half"). The
## crown's own depots: exact, like their threads.
static func _head(repo: DataRepository, state: GameState, kind: String, rest: String) -> Variant:
	match kind:
		"type":
			if rest in FACTORS_GOODS:
				return GoodsFactor.said(repo, state, rest.trim_suffix("_goods"), GoodsFactor.full_permille(repo))
		"supply_line":
			if not state.regiments.has(rest) \
					or Units.is_naval(repo, rest, state):
				return ""  # a fleet has no supply line
			var road := SupplyRoad.of(repo, state, rest)
			if road == null:
				return ""
			var said: Variant = road.state
			if said == SupplyLines.FRONT:   # its town ahead of the column
				said = SupplyLines.words("front_card", {}, "label")
			@warning_ignore("integer_division")
			return Msg.make("ledger.card.supply_head", {"town": road.town, "km": road.length_km,
				"pct": road.loss_permille / 10, "line_state": said})
		"workshop":
			if not rest.is_valid_int():
				return ""
			return Msg.make("ledger.card.runs", {"rate_word": WorkshopSystem.rate_word(repo, WorkshopSystem.rate_of(state, int(rest)))})
		"trade_route":
			# The route's state and its trade.
			for r: Dictionary in MarketSystem.routes(repo, state):
				if String(r["kingdom"]) == rest:
					var p := {"gold": Msg.num(int(r["value"])), "deals": int(r["deals"])}
					return Msg.make("ledger.card.route_open", p) if bool(r["open"]) \
						else Msg.make("ledger.card.route_closed", p)
			return ""
		"artisans":
			# Uncontrolled: no master of works, no card — matches
			# work_speed_permille's own plain 1000‰ there and
			# LedgerResolvers.label_of's "" (the focus falls back).
			if not repo.provinces.has(rest) or not MapManors.controlled_provinces(repo, state).has(rest):
				return ""
			@warning_ignore("integer_division")  # whole percent from per-mille
			return Msg.make("ledger.card.works_faster", {"pct": (ManorBuildings.work_speed_permille(repo, state, rest) - 1000) / 10})
	return ""


## What a province's star folds, named by the types' own labels in their
## table's order — "Folds 37 manors, 2 towns, 1 building" (a type's
## `label_one` for one of it) — or "" when it folds nothing.
static func _folds_line(repo: DataRepository, node_id: String, picture: LedgerPicture) -> Variant:
	var star := picture.star(node_id)
	if star == null:
		return ""
	var parts: Array = []
	for r in repo.ledger_types:
		var n := int(star.folds.get(r.type_id, 0))
		if n > 0:
			parts.append(Msg.make("ledger.card.folded_count", {"count": n, "what_lower": _type_words(r, n)}))
	return "" if parts.is_empty() else Msg.make("ledger.card.folds", {"items": parts})


## A type named for `n` of it: its label, or its `label_one` for one (the
## mirrored cell; the line words it in lower case: "manors", "1 town").
static func _type_words(type: LedgerType, n: int) -> Variant:
	return type.one() if n == 1 else type.named()


## "37 manors: " for a link the galaxy merged from 37 (its folded end's
## type named), "" for a link that stands for one.
static func _count_prefix(repo: DataRepository, l: LedgerLink) -> Variant:
	var n := l.count
	if n <= 1:
		return ""
	var row := Ledger.link_row(repo, l.type)
	for end: String in [row.from_type, row.to_type]:
		var t := Ledger.type_row(repo, end)
		if t != null and t.fold_to != "":
			return Msg.make("ledger.card.count_folded", {"count": n, "what_lower": _type_words(t, n)})
	return Msg.make("ledger.card.count", {"count": n})


static func thread_entry(repo: DataRepository, state: GameState, link: LedgerLink) -> LineCard:
	var type := Ledger.link_row(repo, link.type)
	var title := Msg.make("ledger.card.link_title", {"prefix": _count_prefix(repo, link),
		"from": LedgerResolvers.label_of(repo, state, link.from),
		"does": type.does_to(LedgerResolvers.label_of(repo, state, link.to))})
	var lines: Array = []
	if link.planned:
		lines.append(Msg.make("ledger.card.planned_link", {"milestone": type.milestone, "note": type.waits_for()}))
	if link.accounts.size() > 1:
		lines.append(Msg.make("ledger.card.accounts_head"))
	for acc in link.accounts:
		lines.append(_account(acc, state.absolute_day()))
	if type.resolver == "court_relations":
		var tie := Tie.edge(state, LedgerLinks.rest(link.from), LedgerLinks.rest(link.to))
		if tie != null:
			lines.append(Msg.make("ledger.card.tie_why", {"reason": tie.why()}))
	if link.governor != "":
		var c: Character = state.characters.get(link.governor)
		if c != null:
			lines.append(Msg.make("ledger.card.governed_by", {"character": link.governor}))
	var flow := _governed_flow(repo, link)
	if flow != "":
		lines.append(_factors_line(repo, state, flow))
	return LineCard.new(title, lines)


## A `governs` tie's factors: how well he runs the flow, as a
## percentage, his skill, and his opinion when it holds him back — never
## whether he skims. "Runs it at 85% of what it could — skill 8".
static func _factors_line(repo: DataRepository, state: GameState, flow: String) -> Dictionary:
	return Msg.make("ledger.card.factors_line", {"factors": factors_text(repo, state, flow)})


## "runs it at 85% of what it could — skill 8"; an empty seat's flow "no one
## governs it: it runs at 60% of what it could".
static func factors_text(repo: DataRepository, state: GameState, flow: String) -> Dictionary:
	var f := Governance.factors(repo, state, flow)
	@warning_ignore("integer_division")  # whole percent from per-mille
	var pct := int(f["efficiency"]) / 10
	if String(f["governor"]) == "":
		return Msg.make("ledger.card.ungoverned", {"pct": pct})
	if bool(f["held_back"]):
		return Msg.make("ledger.card.runs_held_back", {"pct": pct, "skill": int(f["skill"]), "opinion": int(f["opinion"])})
	return Msg.make("ledger.card.runs_at", {"pct": pct, "skill": int(f["skill"])})


## The flow a `governs` link ties its governor to ("workshop",
## "supply_line", "trade_route"; "works" for a tie to the artisans), or ""
## for any other link.
static func _governed_flow(repo: DataRepository, link: LedgerLink) -> String:
	var row := Ledger.link_row(repo, link.type)
	if row.resolver != "governs" or link.planned:
		return ""
	return Governance.flow_of_type(repo, row.to_type)


## The thing a node stands for, where the map has it; null for a node that has no place there.
static func place_of(repo: DataRepository, state: GameState, node_id: String) -> MapTarget:
	var rest := LedgerLinks.rest(node_id)
	match node_id.get_slice(":", 0):
		"manor":
			return MapTargets.on_map(repo, MapTarget.manor(int(rest)))
		"province", "peasants":
			return MapTargets.on_map(repo, MapTarget.province(rest)) if repo.provinces.has(rest) else null
		"town":
			return MapTargets.on_map(repo, MapTarget.burg(rest)) if repo.burgs.has(rest) else null
		"regiment":
			return null if Units.row(repo, rest, state) == null else MapTargets.on_map(repo, MapTarget.regiment(rest), state)
	return null


static func _line(repo: DataRepository, state: GameState, l: LedgerLink, node_id: String, today: int) -> Variant:
	var other: Variant = LedgerResolvers.label_of(repo, state, l.other_end(node_id))
	var type := Ledger.link_row(repo, l.type)
	var head := Msg.make("ledger.card.link_out", {"prefix": _count_prefix(repo, l), "does": type.does_to(other)}) if l.leaves(node_id) \
		else Msg.make("ledger.card.link_in", {"prefix": _count_prefix(repo, l), "other": other, "does": type.does()})
	if l.planned:
		return Msg.make("ledger.card.not_built", {"head": head})
	var accs := l.accounts
	if accs.size() > 1:  # accounts that differ are all named
		var each: Variant = _account(accs[0], today)
		for acc: LedgerLink.Account in accs.slice(1):
			each = Msg.make("ledger.card.or_account", {"first": each, "next": _account(acc, today)})
		return Msg.make("ledger.card.accounts_differ", {"head": head, "accounts": each})
	return head if accs.is_empty() else Msg.make("ledger.card.account", {"head": head, "account": _account(accs[0], today)})


## "1,240 · own records" / "thousands · common knowledge, 3 days ago": a
## message; its text and source are each a String or a message.
static func _account(acc: LedgerLink.Account, today: int) -> Dictionary:
	var age := today - acc.day
	var when: Variant = "" if age <= 0 else (Msg.make("ledger.card.yesterday") if age == 1 else Msg.make("ledger.card.days_ago", {"n": age}))
	if Msg.is_blank(acc.text):
		return Msg.make("ledger.card.source", {"source": acc.source, "when": when})
	return Msg.make("ledger.card.text_source", {"text": acc.text, "source": acc.source, "when": when})
