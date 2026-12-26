# scripts/kernel/ledger.gd
class_name Ledger
extends RefCounted
## The LEDGER — the realm's ontology.
## Rows of data/ledger/ledger_*.csv checked as a schema, and turned with
## the live state into the picture the LEDGER screen draws. It reads, never
## writes; it draws no RNG and reads no clock.

const LAYERS := ["things", "people", "know"]   # bottom to top
const STATUSES := ["live", "planned"]


## The type `type_id`, or null for one the table does not name.
static func type_row(repo: DataRepository, type_id: String) -> LedgerType:
	for r in repo.ledger_types:
		if r.type_id == type_id:
			return r
	return null


## The link type `link_id`, or null for one the table does not name.
static func link_row(repo: DataRepository, link_id: String) -> LedgerLinkType:
	for r in repo.ledger_links:
		if r.link_id == link_id:
			return r
	return null


static func type_of(node_id: String) -> String:
	if node_id.contains("|"):
		return ""
	if node_id.begins_with("type:"):
		return node_id.substr(5)
	return node_id.get_slice(":", 0)


static func validate(repo: DataRepository) -> Array[String]:
	var errors: Array[String] = []
	var lenses := {}
	for l in repo.ledger_lenses:
		lenses[l.lens] = true
	var types: Dictionary[String, LedgerType] = {}
	for r in repo.ledger_types:
		types[r.type_id] = r
		if not r.layer in LAYERS:
			errors.append("%s: unknown layer %s" % [r.type_id, r.layer])
		_check_status(errors, r.type_id, r.status, r.milestone)
		_check_lenses(errors, r.type_id, r.lenses, lenses)
		if r.instances != "" and not LedgerResolvers.has_instances(r.instances):
			errors.append("%s: unknown instance list %s" % [r.type_id, r.instances])
	var clusters := {}
	for c in repo.ledger_clusters:
		clusters[c.cluster] = true
		if not repo.ledger_palette.has(c.colour):
			errors.append("cluster %s: unknown colour %s" % [c.cluster, c.colour])
		if not lenses.has(c.lens):
			errors.append("cluster %s: unknown lens %s" % [c.cluster, c.lens])
	var governed := {}
	for flow in repo.ledger_governance:
		governed[repo.ledger_governance[flow].ledger_type] = true
	for r in repo.ledger_types:
		var id := r.type_id
		if not clusters.has(r.cluster):
			errors.append("%s: unknown cluster %s" % [id, r.cluster])
		# folding is open only as far as _province_code can place a star
		var fold := r.fold_to
		if fold != "" and not types.has(fold):
			errors.append("%s: folds into unknown type %s" % [id, fold])
		elif fold != "" and fold != FOLD_INTO:
			errors.append("%s: folds into %s; only a %s can be folded into" % [id, fold, FOLD_INTO])
		elif fold != "" and not PLACED.has(id):
			errors.append("%s: folds into a %s, but nothing places a %s in one" % [id, FOLD_INTO, id])
		if fold != "" and governed.has(id):
			errors.append("%s: a governed flow (ledger_governance.csv) must not fold" % id)
		if not r.star in ["pool", "instance"]:
			errors.append("%s: unknown star %s" % [id, r.star])
	var links: Dictionary[String, LedgerLinkType] = {}
	for r in repo.ledger_links:
		var id := r.link_id
		links[id] = r
		if not r.look in ["flow", "tie", "kin", "structure"]:
			errors.append("%s: unknown look %s" % [id, r.look])
		_check_status(errors, id, r.status, r.milestone)
		_check_lenses(errors, id, r.lenses, lenses)
		if r.live() and not LedgerResolvers.has(r.resolver):
			errors.append("%s: live without a reader" % id)
		for end: String in [r.from_type, r.to_type]:
			if not types.has(end):
				errors.append("%s: unknown type %s" % [id, end])
			elif r.live() and types[end].planned():
				errors.append("%s: live on a planned type" % id)
		if r.governor_seat != "" and not repo.seats.has(r.governor_seat):
			errors.append("%s: unknown seat %s" % [id, r.governor_seat])
		if not r.governor_kind in ["", "seat", "faction"]:
			errors.append("%s: unknown governor kind %s" % [id, r.governor_kind])
	for a in repo.ledger_actions:
		if not types.has(a.target) and not links.has(a.target):
			errors.append("%s: unknown target %s" % [a.action_code, a.target])
		if not repo.actions.has(a.action_code):
			errors.append("%s: unknown action" % a.action_code)
		elif not repo.order_costs.has(a.action_code):
			errors.append("%s: no order_costs row (invariant 8)" % a.action_code)
	for lp in repo.ledger_loops:
		for l in lp.links:
			if not links.has(l):
				errors.append("loop %s: unknown link %s" % [lp.loop_id, l])
		if not lp.kind in ["virtuous", "vicious"]:
			errors.append("loop %s: unknown kind %s" % [lp.loop_id, lp.kind])
	for n in repo.ledger_static_nodes:
		if not types.has(n.type_id):
			errors.append("static node %s: unknown type %s" % [n.node_id, n.type_id])
		elif types[n.type_id].instances != "static":
			errors.append("static node %s: type %s does not list static instances" % [n.node_id, n.type_id])
		elif type_of(n.node_id) != n.type_id:
			errors.append("static node %s: its id must begin %s:" % [n.node_id, n.type_id])
	for l in repo.ledger_static_links:
		if not links.has(l.link_id):
			errors.append("static link %s: unknown link type" % l.link_id)
			continue
		var type := links[l.link_id]
		if type.resolver != "static":
			errors.append("static link %s: its link type is not read from the table" % l.link_id)
		if type_of(l.from) != type.from_type:
			errors.append("static link %s: from %s is not a %s" % [l.link_id, l.from, type.from_type])
		if type_of(l.to) != type.to_type:
			errors.append("static link %s: to %s is not a %s" % [l.link_id, l.to, type.to_type])
	return errors


static func _check_status(errors: Array[String], id: String, status: String, milestone: String) -> void:
	if not status in STATUSES:
		errors.append("%s: unknown status %s" % [id, status])
	if status == "planned" and milestone == "":
		errors.append("%s: planned without a milestone" % id)


static func _check_lenses(errors: Array[String], id: String, shown_by: Array[String], lenses: Dictionary) -> void:
	for l in shown_by:
		if not lenses.has(l):
			errors.append("%s: unknown lens %s" % [id, l])


# --- the picture -----------------------------------------------------------

## The whole realm as ONE picture: every listed instance, every pool, every
## planned type as a ghost, and the links that are the union of their egos —
## read by a worklist that expands every node it finds EXCEPT a foldable one
## (a manor, building or town) outside a controlled or opened province. Then
## the fold: each foldable node not in an opened province becomes its
## province's, its links re-pointed there and merged (counted; flows summed
## within one Intel level). `opened` is a set of province codes. Nodes and
## links by id;
## `folded` maps each folded instance's id to its province's star id.
static func galaxy(repo: DataRepository, state: GameState, opened: Dictionary) -> LedgerPicture:
	var out := LedgerPicture.new()
	out.day = state.absolute_day()
	# the month's plans are read once per picture, never across two (LedgerResolvers' memo)
	LedgerResolvers.begin_memo()
	var controlled := {}
	for code: String in MapManors.controlled_provinces(repo, state):
		controlled[code] = true
	var nodes: Dictionary[String, LedgerPicture.Star] = {}
	var raw: Dictionary[String, LedgerLink] = {}
	var queue: Array = []
	# _fold_target / _province_code once per node id: otherwise the skip below
	# and the fold loop each ask a busy id's province afresh every time it
	# turns up as an edge's end.
	var fold_cache := {}
	var fold_of := func(id: String) -> String:
		if not fold_cache.has(id):
			fold_cache[id] = _fold_target(repo, state, id, opened)
		return fold_cache[id]
	var prov_cache := {}
	var prov_of := func(id: String) -> String:
		if not prov_cache.has(id):
			prov_cache[id] = _province_code(repo, state, id)
		return prov_cache[id]
	for r in repo.ledger_types:
		var tid := r.type_id
		if r.planned():
			nodes["type:" + tid] = _star(repo, state, "type:" + tid)
			continue
		if r.instances == "":
			if r.fold_to == "":
				nodes["type:" + tid] = _star(repo, state, "type:" + tid)
			continue
		for row: Dictionary in LedgerResolvers.instances(r.instances, repo, state, tid):
			var id := String(row["id"])
			if not nodes.has(id):
				nodes[id] = _star(repo, state, id)
				queue.append(id)
	# each type's live rows, once a read rather than a scan of every row per
	# node
	var rows_of := {}
	for r in repo.ledger_links:
		if not r.live():
			continue
		for end: String in [r.from_type, r.to_type]:
			var rows: Array = rows_of.get(end, [])
			if not rows.has(r):
				rows.append(r)
			rows_of[end] = rows
	var i := 0
	while i < queue.size():
		var id: String = queue[i]
		i += 1
		for r: LedgerLinkType in rows_of.get(type_of(id), []):
			for reading in LedgerResolvers.run(r, repo, state, id):
				if not reading.touches(id):
					continue
				var gone := false
				for e: String in [reading.from, reading.to]:
					if not nodes.has(e) and not e.begins_with("type:") \
							and Msg.is_blank(LedgerResolvers.label_of(repo, state, e)):
						gone = true
				if gone:
					continue
				# a link both of whose ends fold to the same province is
				# dropped at the merge below (`a == b`) however it is
				# believed — skip believing it now (province -> its own
				# manors is most of the worklist's edges, and its belief is
				# never read).
				var fa: String = fold_of.call(reading.from)
				var fb: String = fold_of.call(reading.to)
				if (fa if fa != "" else reading.from) != (fb if fb != "" else reading.to):
					var bl := _believed(repo, state, r, reading)
					raw[bl.id] = bl
				for e: String in [reading.from, reading.to]:
					if nodes.has(e):
						continue
					nodes[e] = _star(repo, state, e)
					if _expands(repo, state, e, controlled, opened):
						queue.append(e)
	# a row between two pools: a lever, with no figure of its own
	for r in repo.ledger_links:
		if not r.live():
			continue
		if not nodes.has("type:" + r.from_type) or not nodes.has("type:" + r.to_type):
			continue
		var lever := _believed(repo, state, r,
			LedgerLink.Reading.tie("type:" + r.from_type, "type:" + r.to_type))
		raw[lever.id] = lever
	# the fold
	var fold: Dictionary[String, String] = {}
	for id: String in nodes:
		var p: String = fold_of.call(id)
		if p != "":
			fold[id] = p
	for id: String in fold:
		var pid := fold[id]
		if not nodes.has(pid):
			nodes[pid] = _star(repo, state, pid)
		var folds := nodes[pid].folds
		folds[type_of(id)] = int(folds.get(type_of(id), 0)) + 1
	for id: String in nodes:
		var type := type_row(repo, type_of(id))
		if type != null and type.fold_to != "" and not fold.has(id):
			nodes[id].home_id = "province:" + String(prov_of.call(id))
	var merged: Dictionary[String, LedgerLink] = {}
	var keys: Array = raw.keys()
	keys.sort()
	for k: String in keys:
		var l := raw[k]
		l.move(fold.get(l.from, l.from), fold.get(l.to, l.to))
		if l.from == l.to:
			continue
		if merged.has(l.id):
			merged[l.id].merge(l)
		else:
			merged[l.id] = l
	for id: String in fold:
		nodes.erase(id)
	# what each folded instance folded into (its province's star), for the
	# LEDGER's search: a folded manor is found by opening its province
	out.folded = fold
	# a planned row touching at least one ghost (planned) type: its ghost end is its type sphere;
	# its other end is that type's pool sphere if one stands, else the
	# instance of that type with the most links in the galaxy (ties: lowest
	# id); the row is left out if neither end can be found. `commands` and
	# `contradicts` touch no ghost type and are never drawn.
	var link_counts := {}
	for lid: String in merged:
		for end: String in [merged[lid].from, merged[lid].to]:
			link_counts[end] = int(link_counts.get(end, 0)) + 1
	for r in repo.ledger_links:
		if r.live():
			continue
		if not _is_planned(repo, r.from_type) and not _is_planned(repo, r.to_type):
			continue
		var from_id := _planned_end(repo, nodes, link_counts, r.from_type)
		var to_id := _planned_end(repo, nodes, link_counts, r.to_type)
		if from_id == "" or to_id == "":
			continue
		var pl := _planned(repo, state, r)
		pl.move(from_id, to_id)
		merged[pl.id] = pl
	var ids: Array = nodes.keys()
	ids.sort()
	for id: String in ids:
		out.stars.append(nodes[id])
	var lids: Array = merged.keys()
	lids.sort()
	for lid: String in lids:
		out.links.append(merged[lid])
	_loops(repo, state, out)
	LedgerResolvers.end_memo()
	return out


## Whether the table names the type and plans it.
static func _is_planned(repo: DataRepository, type_id: String) -> bool:
	var type := type_row(repo, type_id)
	return type != null and type.planned()


## The node a planned row's `type_id` end draws as: its own ghost sphere if
## the type itself is planned, else that type's pool sphere if one stands
## in `nodes`, else the instance of that type with the most links (ties:
## the lowest id) — "" when nothing of that type stands at all.
static func _planned_end(repo: DataRepository, nodes: Dictionary, link_counts: Dictionary, type_id: String) -> String:
	if _is_planned(repo, type_id):
		return "type:" + type_id
	if nodes.has("type:" + type_id):
		return "type:" + type_id
	var best := ""
	var best_n := -1
	var ids: Array = nodes.keys()
	ids.sort()
	for id: String in ids:
		if id.begins_with("type:") or type_of(id) != type_id:
			continue
		var n := int(link_counts.get(id, 0))
		if n > best_n:
			best_n = n
			best = id
	return best


## Whether the worklist reads a node's own ego: a foldable node only inside a
## controlled or opened province (elsewhere it only folds); a pool never
## (its links come from the other end).
static func _expands(repo: DataRepository, state: GameState, id: String, controlled: Dictionary,
		opened: Dictionary) -> bool:
	if id.begins_with("type:"):
		return false
	var type := type_row(repo, type_of(id))
	if type == null or type.fold_to == "":
		return true
	var code := _province_code(repo, state, id)
	return controlled.has(code) or opened.has(code)


## The one type a node folds into (`fold_to`): its province's star.
const FOLD_INTO := "province"
## The types _province_code can place in a province — all that may fold
## (validate names any other foldable row).
const PLACED := ["manor", "building", "town"]


## The province a foldable node stands in (live state), or "".
static func _province_code(repo: DataRepository, state: GameState, id: String) -> String:
	var rest := id.substr(id.get_slice(":", 0).length() + 1)
	match type_of(id):
		"manor":
			return MapManors.province_of(repo, int(rest), state)
		"building":
			return MapManors.province_of(repo, int(rest.get_slice(":", 0)), state)
		"town":
			return LedgerResolvers.burg_province(repo, state, rest)
	return ""


## The province node a node folds into, or "" (not foldable, no province,
## its province is opened, or a type sphere — a `type:` id is never
## foldable, however its type_id happens to parse).
static func _fold_target(repo: DataRepository, state: GameState, id: String, opened: Dictionary) -> String:
	if id.begins_with("type:"):
		return ""
	var type := type_row(repo, type_of(id))
	if type == null or type.fold_to == "":
		return ""
	var code := _province_code(repo, state, id)
	if code == "" or opened.has(code):
		return ""
	return "province:" + code


static func _star(repo: DataRepository, state: GameState, id: String) -> LedgerPicture.Star:
	var s := LedgerPicture.Star.new()
	s.id = id
	s.type = type_of(id)
	var row := type_row(repo, s.type)
	s.label = LedgerResolvers.label_of(repo, state, id)
	s.planned = row != null and row.planned()
	s.cluster = row.cluster if row != null else "economy"
	s.gauges = LedgerResolvers.gauges_of(repo, state, id)
	return s


static func _planned(repo: DataRepository, state: GameState, r: LedgerLinkType) -> LedgerLink:
	var l := LedgerLink.of_type(r, "type:" + r.from_type, "type:" + r.to_type)
	l.planned = true
	l.planned_note = r.planned_note
	l.governor = governor(repo, state, r)
	return l


## A live link as the crown believes it. A governed flow's reader hands its
## `claims`: the accounts are
## built from them, and the thread's flow is the first account's (the
## governor's word).
static func _believed(repo: DataRepository, state: GameState, r: LedgerLinkType, t: LedgerLink.Reading) -> LedgerLink:
	var l := LedgerLink.of_type(r, t.from, t.to)
	l.governor = governor(repo, state, r)
	l.sentiment = t.sentiment
	if not t.claims.is_empty():
		l.accounts = _claimed(repo, state, r, t)
	else:
		l.accounts = [_account(repo, state, t)]
	return l


## The accounts of a governed flow: each claim, then this month's audit's
## figure for this thread, its node's fact — equal figures merged into one account naming
## every source. The crown's own books: every account is `full`.
static func _claimed(repo: DataRepository, state: GameState, r: LedgerLinkType, t: LedgerLink.Reading) -> Array[LedgerLink.Account]:
	var told := t.claims.duplicate()
	var flow := governed_flow(repo, r)
	var node := t.from if t.from.begins_with(Governance.type_of_flow(repo, flow) + ":") else t.to
	var audit := _audit_figure(state, flow, node, t.claims[0].value)
	if audit != null:
		told.append(audit)
	var out: Array[LedgerLink.Account] = []
	for account in told:
		var same := out.find_custom(func(o: LedgerLink.Account) -> bool: return o.value == account.value)
		if same < 0:
			out.append(account)
		else:
			out[same].and_by(account)
	return out


## The governed flow a link row touches ("workshop", "supply_line",
## "trade_route"; "works" for a link touching the artisans), or "".
static func governed_flow(repo: DataRepository, r: LedgerLinkType) -> String:
	for end: String in [r.from_type, r.to_type]:
		var flow := Governance.flow_of_type(repo, end)
		if flow != "":
			return flow
	return ""


## The newest audit of `flow` filed THIS month (the letter's `tick`): its
## figure for `node` (an AuditWriter fact is keyed by the LEDGER node id, or
## "total"), or null. An audit is a snapshot of ITS month and of HIS WORD: it
## stands only while the governor's live claim is the one the audit found
## beside the truth. When his claim has moved — the civil goods rose, a
## regiment marched — the audit no longer speaks to it and is dropped, so an
## honest governor's thread never splits against a stale audit.
static func _audit_figure(state: GameState, flow: String, node: String, claim: int) -> LedgerLink.Account:
	for i in range(state.missives.size() - 1, -1, -1):
		var m := state.missives[i]
		if m.kind != "audit" or Calendar.tick_of_day(m.day) != state.tick or m.subject.code != flow:
			continue
		var found := m.fact(node) as Missive.Audited
		if found == null or found.claimed != claim:
			return null
		return LedgerLink.Account.figure(found.exact,
			Msg.make("ledger.source.audit", {"date": Calendar.date_of_day(m.day)}), m.day)
	return null


## The truth turned into what the crown has been told (Intel is the one
## gate). A figure the crown only has in words has no value: the view draws
## its thread at a fixed vague width and fainter ink. A TIE (flow < 0) is
## structural, never a figure — it never asks Intel for a magnitude word
## (`Intel.fact` on -1 would fall through to `magnitude()`'s "a handful", a
## bogus quantity on a yes/no tie); it stays a tie, not IN_WORDS, so the
## view keeps drawing it at base width.
static func _account(repo: DataRepository, state: GameState, t: LedgerLink.Reading) -> LedgerLink.Account:
	var lvl := "full" if t.subject == null else LedgerResolvers.intel_level(repo, state, t.subject)
	if t.flow < 0:
		return LedgerLink.Account.new(LedgerLink.Account.TIE, "",
			Msg.make("intel.source.own_records") if lvl == "full" else Msg.make("intel.source.common_knowledge"),
			state.absolute_day(), lvl)
	if t.subject == null:
		return LedgerLink.Account.figure(t.flow, Msg.make("intel.source.own_records"), state.absolute_day())
	var f := fact(repo, state, t.subject, t.key, t.flow)
	return LedgerLink.Account.new(t.flow if lvl == "full" else LedgerLink.Account.IN_WORDS, f["text"], f["source"], int(f["day"]), lvl)


## Who governs a link: for a link touching a governed flow (a type of
## data/ledger/ledger_governance.csv — the workshops, the supply lines) the man who
## governs it NOW, given or not (Governance.governor_of); otherwise its
## seat's holder.
static func governor(repo: DataRepository, state: GameState, r: LedgerLinkType) -> String:
	# once per link row within one read (otherwise asked ~1,800 times opening
	# three provinces, ~40 rows)
	if LedgerResolvers.memo_active():
		var cache := LedgerResolvers.memo_bucket("governor")
		if not cache.has(r.link_id):
			cache[r.link_id] = _governor_now(repo, state, r)
		return cache[r.link_id]
	return _governor_now(repo, state, r)


## Intel.fact, remembered within one read per subject, key and figure.
static func fact(repo: DataRepository, state: GameState, subj: MapTarget, key: String, flow: int) -> Dictionary:
	if not LedgerResolvers.memo_active():
		return Intel.fact(repo, state, subj, key, flow)
	var cache := LedgerResolvers.memo_bucket("fact")
	var asked := [subj.key(), key, flow]
	if not cache.has(asked):
		cache[asked] = Intel.fact(repo, state, subj, key, flow)
	return cache[asked]


static func _governor_now(repo: DataRepository, state: GameState, r: LedgerLinkType) -> String:
	var flow := governed_flow(repo, r)
	if flow != "":
		return Governance.governor_of(repo, state, flow)
	return "" if r.governor_seat == "" else String(state.council.get(r.governor_seat, ""))


static func _loops(repo: DataRepository, state: GameState, out: LedgerPicture) -> void:
	for lp in repo.ledger_loops:
		var loop := LedgerPicture.Loop.new()
		loop.id = lp.loop_id
		loop.kind = lp.kind
		var built := true
		for l in lp.links:
			loop.link_types.append(l)
			var type := link_row(repo, l)
			if type == null or not type.live():
				built = false
		loop.running = built and TriggerDsl.evaluate(lp.running, state, repo)
		out.loops.append(loop)


# --- orders ------------------------------------------------------------------

## The orders a sphere or a thread offers (data/ledger/ledger_actions.csv). A type
## with a star for each instance takes its orders per instance; a type without
## (a pool) takes them on its type sphere; a thread takes its link's rows.
## A row whose params name `character=@council` is generated from the
## council as it sits: one row
## per councillor by seat, "<label> <name>", the flow's own governor left
## out; without a state there is no council to read, and no such row.
static func actions_for(repo: DataRepository, node_id: String, state: GameState = null) -> Array[LedgerOrder]:
	var target := node_id.get_slice("|", 0) if node_id.contains("|") else type_of(node_id)
	var on_type := node_id.begins_with("type:")
	var type := type_row(repo, target)
	var has_list := type != null and type.star == "instance"
	var out: Array[LedgerOrder] = []
	for a in repo.ledger_actions:
		if a.target != target:
			continue
		if not node_id.contains("|") and on_type == has_list:
			continue  # an instance order on a type sphere, or a pool order on an instance
		if state != null and a.action_code == "SPY_SEND" and _spy_needless(repo, state, node_id):
			continue  # the crown's controlled lands are known exactly
		if not a.for_each_councillor():
			out.append(a)
		elif state != null:
			out.append_array(_per_councillor(repo, state, a))
	return out


## An order's line in the menu, as a message: whose goods it moves, by the name of the king's house where
## they are his, and a sale's with what it brings today.
static func line_of(repo: DataRepository, state: GameState, order: LedgerOrder, node_id: String) -> Variant:
	var names := {"house": MapManors.crown(state)}
	if order.action_code != "GOODS_SELL":
		return order.line_on(repo, node_id, names)
	var request := ActionRequest.make(order.action_code, order.params_on(node_id))
	var paid := ActionValidators.goods_trade_gold(repo, request, state) - int(OrderCost.gold_of(repo, order.action_code))
	return order.line_on(repo, node_id, names, maxi(paid, 0))


## What an order's line is explained by, as a message: a sale's by the factor's price and why it is low,
## a gift's by what it comes to.
static func hint_of(repo: DataRepository, state: GameState, order: LedgerOrder, node_id: String) -> Variant:
	var request := ActionRequest.make(order.action_code, order.params_on(node_id))
	if order.action_code == "GOODS_GIVE":
		return LordGoods.said(repo, state, request)
	if order.action_code != "GOODS_SELL":
		return order.explained()
	return GoodsFactor.said(repo, state, String(request.params["pool"]), ActionValidators.goods_full_permille(repo, request, state))


## Whether a province or town node lies in a province the crown controls.
static func _spy_needless(repo: DataRepository, state: GameState, node_id: String) -> bool:
	var own := node_id.substr(node_id.get_slice(":", 0).length() + 1)
	if type_of(node_id) == "province":
		return SpySystem.province_controlled(repo, state, own)
	var cells := MapEconomy.burg_cells(repo)
	if not cells.has(own):
		return false
	return SpySystem.province_controlled(repo, state, MapManors.province_of(repo, int(cells[own]), state))


static func _per_councillor(repo: DataRepository, state: GameState, order: LedgerOrder) -> Array[LedgerOrder]:
	var flow := ""
	for pair: String in order.params.split("|", false):
		if pair.get_slice("=", 0) == "flow":
			flow = pair.get_slice("=", 1)
	var skip := Governance.governor_of(repo, state, flow) if flow != "" else ""
	var seats: Array = state.council.keys()
	seats.sort()
	var seen := {}
	var out: Array[LedgerOrder] = []
	for seat: String in seats:
		var cid := String(state.council[seat])
		if cid == "" or cid == skip or seen.has(cid) or not state.characters.has(cid):
			continue
		seen[cid] = true
		out.append(order.to_councillor(cid))
	return out
