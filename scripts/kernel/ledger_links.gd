class_name LedgerLinks
extends RefCounted
## The LEDGER's links between things as they stand: what a manor works and
## yields, who stands on and holds what, who sits where, the couriers, the
## reports and the court's relations (spec 2026-09-30-ledger-ontology-design).
## Read only; LedgerResolvers.run dispatches a link type to them.

# --- the links -------------------------------------------------------------

static func type_link(from_t: String, to_t: String, flow: int, key: String) -> Dictionary:
	return {"from": "type:" + from_t, "to": "type:" + to_t, "flow": flow, "subj": {}, "key": key}


static func link(from_id: String, to_id: String, flow: int, key: String,
		subj: Dictionary = {}) -> Dictionary:
	return {"from": from_id, "to": to_id, "flow": flow, "subj": subj, "key": key}


static func rest(id: String) -> String:
	return id.substr(id.get_slice(":", 0).length() + 1)


## A link type whose links are written down (data/ledger/ledger_static_links.csv,
## spec 2026-09-30-ledger-galaxy-design §3b): the crown's own figure, no
## Intel subject. The type level is one link counting them.
static func static_links(row: Dictionary, repo: DataRepository, id: String, all: bool) -> Array:
	var out: Array = []
	for l: Dictionary in repo.ledger_static_links:
		if String(l["link_id"]) != String(row["link_id"]):
			continue
		if all or id == "" or id == String(l["from"]) or id == String(l["to"]):
			out.append(link(String(l["from"]), String(l["to"]), int(l["flow"]), "count"))
	if id == "" and not all:
		return [type_link(String(row["from_type"]), String(row["to_type"]), out.size(), "count")] \
			if not out.is_empty() else []
	return out


## The written-down node `id` (data/ledger/ledger_static_nodes.csv), or {}.
static func static_node(repo: DataRepository, id: String) -> Dictionary:
	for n: Dictionary in repo.ledger_static_nodes:
		if String(n["node_id"]) == id:
			return n
	return {}


## A manor's Intel subject, from ONE build per cell per memo — a galaxy asks
## for the same manor's subject from several readers (works, yields, holds,
## stands_on, part_of), each rebuilding MapTerrain.cell_center's vertex
## average afresh; a pure function of repo + cell, safe to cache for the
## length of one memo. The cached Dictionary is SHARED across every caller
## within that memo — callers must not mutate the returned `subj`.
static func manor_subj(repo: DataRepository, cell: int) -> Dictionary:
	if not LedgerResolvers.memo_active():
		return _manor_subj_raw(repo, cell)
	var subjs: Dictionary = LedgerResolvers.memo_value("manor_subj", {})
	if not subjs.has(cell):
		subjs[cell] = _manor_subj_raw(repo, cell)
		LedgerResolvers.memo_put("manor_subj", subjs)
	return subjs[cell]


static func _manor_subj_raw(repo: DataRepository, cell: int) -> Dictionary:
	return MissiveLog.subject("manor", MapManors.code_of(repo, cell), cell,
		MapTerrain.cell_center(repo, repo.cells[cell]))


static func _province_subj(repo: DataRepository, code: String) -> Dictionary:
	var prov: Dictionary = repo.provinces.get(code, {})
	return MissiveLog.subject("province", code, -1,
		Vector2(float(prov.get("center_x", 0.0)), float(prov.get("center_y", 0.0))))


## The crown's own intake a month — what reaches its two purses.
static func intake_of(repo: DataRepository, state: GameState) -> Dictionary:
	return intake(repo, state)


static func intake(repo: DataRepository, state: GameState) -> Dictionary:
	var p := RealmEconomy.purses(repo, state)
	var lord: Dictionary = p["lord"]
	var share: Dictionary = p["realm_share"]
	return {"tax": int(lord["tax"]) + int(share["tax"]),
		"strategic": int(lord["strategic"]) + int(share["strategic"]),
		"civil": int(lord["civil"]) + int(share["civil"])}


static func controlled_manors(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for code: String in MapManors.controlled_provinces(repo, state):
		out.append_array(MapManors.manors_of_province(repo, code, state))
	return out


static func works(repo: DataRepository, state: GameState, id: String) -> Array:
	if id == "":
		return [type_link("peasants", "manor", TickEngine.court_people(repo, state), "people")]
	if id.begins_with("peasants:"):
		var out: Array = []
		for cell: int in MapManors.manors_of_province(repo, rest(id), state):
			var line := RealmEconomy.line_of(repo, state, cell)
			out.append(link(id, "manor:%d" % cell, int(line["people"]), "people", manor_subj(repo, cell)))
		return out
	if id.begins_with("manor:"):
		var cell := int(rest(id))
		var line := RealmEconomy.line_of(repo, state, cell)
		return [link("peasants:" + MapManors.province_of(repo, cell, state), id,
			int(line["people"]), "people", manor_subj(repo, cell))]
	return []


static func part_of(repo: DataRepository, state: GameState, id: String) -> Array:
	if id == "":
		return [type_link("manor", "province", controlled_manors(repo, state).size(), "count")]
	if id.begins_with("manor:"):
		var cell := int(rest(id))
		return [link(id, "province:" + MapManors.province_of(repo, cell, state), -1, "count",
			manor_subj(repo, cell))]
	if id.begins_with("province:"):
		var out: Array = []
		for cell: int in MapManors.manors_of_province(repo, rest(id), state):
			out.append(link("manor:%d" % cell, id, -1, "count", manor_subj(repo, cell)))
		return out
	return []


## A manor's yield of `key` (tax, civil, strategic). The tax thread asks
## Intel by the fact key a spy files it under ("tax", SpySystem.report), so
## a report's estimate reaches it; the goods keep "gold" (no report carries
## them yet). At the type level the goods are the crown's whole intake; the tax
## is the king's own manors' alone, the houses' dues having their own thread
## (LedgerFlows.dues).
static func yields(repo: DataRepository, state: GameState, id: String, key: String,
		to_t: String) -> Array:
	var fact := "tax" if key == "tax" else "gold"
	if id == "":
		var flow := int(RealmEconomy.purses(repo, state)["lord"]["tax"]) if key == "tax" \
			else int(intake(repo, state)[key])
		return [type_link("manor", to_t, flow, fact)]
	if id.begins_with("manor:"):
		var cell := int(rest(id))
		var line := RealmEconomy.line_of(repo, state, cell)
		return [link(id, "type:" + to_t, int(line[key]), fact, manor_subj(repo, cell))]
	return []


static func stands_on(repo: DataRepository, state: GameState, id: String) -> Array:
	if id == "":
		var n := 0
		var mine := MapManors.controlled_provinces(repo, state)
		for key: String in state.manor_buildings:
			if MapManors.province_of(repo, int(key), state) in mine:
				n += (state.manor_buildings[key] as Array).size()
		return [type_link("building", "manor", n, "count")]
	if id.begins_with("manor:"):
		var cell := int(rest(id))
		var out: Array = []
		for code: String in state.manor_buildings.get(str(cell), []):
			out.append(link("building:%d:%s" % [cell, code], id, -1, "count", manor_subj(repo, cell)))
		return out
	if id.begins_with("building:"):
		var cell := int(rest(id).get_slice(":", 0))
		# a work still in hand stands on nothing yet (M5: the artisans raise it)
		if not ManorBuildings.has_building(state, cell, rest(id).get_slice(":", 1)):
			return []
		return [link(id, "manor:%d" % cell, -1, "count", manor_subj(repo, cell))]
	return []


static func holds(repo: DataRepository, state: GameState, id: String) -> Array:
	if id == "":
		return [type_link("house", "manor", controlled_manors(repo, state).size(), "count")]
	if id.begins_with("house:"):
		var out: Array = []
		for cell: int in LedgerResolvers.manors_of_house(repo, state, rest(id)):
			out.append(link(id, "manor:%d" % cell, -1, "count", manor_subj(repo, cell)))
		return out
	if id.begins_with("manor:"):
		var cell := int(rest(id))
		var owner := String(MapManors.owner_of(repo, state, cell))
		return [] if owner == "" else [link("house:" + owner, id, -1, "count", manor_subj(repo, cell))]
	return []


## House membership is indexed once per read, retaining sorted character ids.
static func member(state: GameState, id: String) -> Array:
	if id == "":
		var n := 0
		for cid: String in state.characters:
			if (state.characters[cid] as Character).family_name != "":
				n += 1
		return [type_link("character", "house", n, "count")]
	if id.begins_with("character:"):
		var c: Character = state.characters.get(rest(id))
		return [] if c == null or c.family_name == "" else [link(id, "house:" + c.family_name, -1, "count")]
	if id.begins_with("house:"):
		var out: Array = []
		var families := LedgerResolvers.memo_bucket("family_members") if LedgerResolvers.memo_active() else {}
		if families.is_empty():
			var ids: Array = state.characters.keys()
			ids.sort()
			for cid: String in ids:
				var family := (state.characters[cid] as Character).family_name
				(families.get_or_add(family, []) as Array).append(cid)
		for cid: String in families.get(rest(id), []):
			out.append(link("character:" + cid, id, -1, "count"))
		return out
	return []


static func sits(state: GameState, id: String) -> Array:
	if id == "":
		return [type_link("character", "seat", state.council.size(), "count")]
	if id.begins_with("character:"):
		var out: Array = []
		for seat: String in state.council:
			if String(state.council[seat]) == rest(id):
				out.append(link(id, "seat:" + seat, -1, "count"))
		return out
	if id.begins_with("seat:"):
		var cid := String(state.council.get(rest(id), ""))
		return [] if cid == "" else [link("character:" + cid, id, -1, "count")]
	return []


## The province a regiment has REACHED (ArmyRoute.position_of), not the one
## the pack seeded it in.
static func province_now(repo: DataRepository, state: GameState, reg: Dictionary) -> String:
	var at := ArmyRoute.position_of(repo, state, reg)
	return Intel.province_of(repo, state, MissiveLog.subject("point", "", -1, at))


## Every regiment's province NOW (province_now) plus its own row, from ONE
## pass — a galaxy asks `based_in` once per province AND once per regiment,
## and each call scanned every regiment's position afresh (the costliest
## reader after `holds`'s house index, spec 2026-09-30-ledger-galaxy-design
## §3). Built once regardless of the memo (fix round 1, M2: no duplicated
## loop) and cached only while a memo is on, so `based_in` never has to
## call `MapRegiments.regiments_of` a second time to get at the regiment rows.
static func regiment_provinces(repo: DataRepository, state: GameState) -> Dictionary:
	if LedgerResolvers.memo_active() and LedgerResolvers.memo_has("regiment_provinces"):
		return LedgerResolvers.memo_value("regiment_provinces")
	var idx := {}
	for reg: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		idx[String(reg["regiment_code"])] = {"province": province_now(repo, state, reg), "reg": reg}
	if LedgerResolvers.memo_active():
		LedgerResolvers.memo_put("regiment_provinces", idx)
	return idx


static func based_in(repo: DataRepository, state: GameState, id: String) -> Array:
	var here_of := regiment_provinces(repo, state)
	if id == "":
		return [type_link("regiment", "province", here_of.size(), "count")]
	var out: Array = []
	var codes: Array = here_of.keys()
	codes.sort()
	for code: String in codes:
		var entry: Dictionary = here_of[code]
		var here := String(entry["province"])
		if here == "":
			continue
		if id == "regiment:" + code or id == "province:" + here:
			var reg: Dictionary = entry["reg"]
			out.append(link("regiment:" + code, "province:" + here, ArmySystem.headcount(repo, reg), "heads",
				MissiveLog.subject("regiment", code, -1, ArmyRoute.position_of(repo, state, reg))))
	return out


static func _aim_province(repo: DataRepository, state: GameState, c: Dictionary) -> String:
	var px := ArmyRoute.metres_to_pack(repo, Vector2i(int(c["aim_x_m"]), int(c["aim_y_m"])))
	return Intel.province_of(repo, state, MissiveLog.subject("point", "", -1, px))


static func couriers(repo: DataRepository, state: GameState, id: String, spy: bool) -> Array:
	var mine: Array = []
	for c: Dictionary in state.couriers:
		# a decree riding to a province or a camp carries no orders to a regiment
		if (String(c["kind"]) == CourierSystem.SPY) == spy and not CourierSystem.place_bound(c):
			mine.append(c)
	if id == "":
		return [type_link("courier", "province" if spy else "regiment", mine.size(), "count")]
	var out: Array = []
	for c: Dictionary in mine:
		var cid := "courier:%d" % int(c["id"])
		var to := ("province:" + _aim_province(repo, state, c)) if spy else ("regiment:" + String(c["target"]))
		if to.ends_with(":"):
			continue
		if id == cid or id == to:
			out.append(link(cid, to, -1, "count"))
	return out


static func _subject_node(to_t: String, subj: Dictionary) -> String:
	match to_t:
		"manor":
			return "manor:%d" % int(subj.get("cell", -1))
		"town":
			return "town:" + String(subj.get("code", ""))
	return to_t + ":" + String(subj.get("code", ""))


static func describes(state: GameState, id: String, link_id: String, to_t: String) -> Array:
	var kind := String(LedgerResolvers.REPORT_KINDS.get(link_id, ""))
	var about: Array = []
	for i in range(state.missives.size() - 1, -1, -1):  # newest first
		var m: Dictionary = state.missives[i]
		if String((m["subject"] as Dictionary).get("kind", "")) == kind:
			about.append(m)
	if id == "":
		return [type_link("report", to_t, about.size(), "count")]
	var out: Array = []
	for m: Dictionary in about:
		var rid := "report:%d" % int(m["id"])
		var node := _subject_node(to_t, m["subject"])
		if id == rid or id == node:
			out.append(link(rid, node, -1, "count"))
	return out


## Adjacency retains stored edge order and expires with the snapshot memo.
static func relations(state: GameState, id: String, all: bool, rel_type: String) -> Array:
	if id == "" and not all:
		return []  # character to character: an instance tie only
	var edges: Array = state.relationships
	if LedgerResolvers.memo_active() and not all:
		var touching := LedgerResolvers.memo_bucket("character_relations")
		if touching.is_empty():
			for e: Dictionary in state.relationships:
				var from := "character:" + String(e["from"])
				var to := "character:" + String(e["to"])
				(touching.get_or_add(from, []) as Array).append(e)
				if to != from:
					(touching.get_or_add(to, []) as Array).append(e)
		edges = touching.get(id, [])
	var out: Array = []
	for e: Dictionary in edges:
		if String(e["type"]) != rel_type:
			continue
		var from := "character:" + String(e["from"])
		var to := "character:" + String(e["to"])
		if all or id == from or id == to:
			var l := link(from, to, absi(int(e["sentiment"])), "sentiment")
			l["sentiment"] = int(e["sentiment"])
			out.append(l)
	return out
