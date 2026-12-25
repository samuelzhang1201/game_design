class_name Hazards
extends RefCounted
## Hazards as STATE: the pack's zones seeded at a new reign, each ending by
## its kind's months (data/army/hazard_kinds.csv); what is known of one
## abroad; their endings as news. Pure; ids and cells in sorted order.


static func kind_of(repo: DataRepository, kind: String) -> Dictionary:
	return repo.hazard_kinds.get(kind, {})


## One hazard per pack zone whose kind data/army/hazard_kinds.csv lists, from
## `start_tick` for its kind's months (0: no end of itself).
static func seed_pack(repo: DataRepository, state: GameState, start_tick: int) -> void:
	var rows: Dictionary = repo.world_table("society", "zones")
	var codes: Array = rows.keys()
	codes.sort()
	for code: String in codes:
		var row: Dictionary = rows[code]
		var k := kind_of(repo, String(row.get("type", "")))
		if k.is_empty():
			continue
		var cells: Array = []
		for c: String in String(row.get("cells", "")).split("|", false):
			if c.is_valid_int() and repo.cells.has(int(c)) and not cells.has(int(c)):
				cells.append(int(c))
		cells.sort()
		if cells.is_empty():
			continue
		var months := int(k["months"])
		add(state, code, String(row["type"]), DataRepository.authored(row, "label"), cells, start_tick,
			start_tick + months if months > 0 else -1, "pack")
	state.hazards_seeded = true


## A save written before the hazards were state: seeded once, at its own tick.
static func ensure(repo: DataRepository, state: GameState) -> void:
	if state != null and not state.hazards_seeded:
		seed_pack(repo, state, state.tick)


## Lays a hazard (Hazard's fields say what each value is).
static func add(state: GameState, id: String, kind: String, label: Variant, cells: Array, start: int, end: int,
		source: String) -> void:
	var hazard := Hazard.new()
	hazard.kind = kind
	hazard.label = label
	hazard.cells.assign(cells)
	hazard.start = start
	hazard.end = end
	hazard.source = source
	state.hazards[id] = hazard
	state.hazards_rev += 1


## Ends a hazard now (an event's hook); its record stays.
static func end_now(state: GameState, id: String) -> void:
	if state.hazards.has(id):
		var hazard := StateRecord.edit(state.hazards, id) as Hazard
		hazard.touch()
		hazard.end = state.tick
		state.hazards_rev += 1


static func is_active(state: GameState, id: String) -> bool:
	return state.hazards.has(id) and state.hazards[id].is_active(state)


static func active_ids(state: GameState) -> Array:
	var out: Array = state.hazards.keys().filter(func(id: String) -> bool: return is_active(state, id))
	out.sort()
	return out


## The active hazards holding a cell, id order. The cell index (cell ->
## [hazard id], active or not) is cached on the state (StateCache, bucket
## &"hazards"), keyed by the state object and hazards_rev: a transaction's
## `work` shares the cache but restarts the rev, so the object is in the key.
static func at_cell(state: GameState, cell: int) -> Array:
	var cache := StateCache.of(state, &"hazards")
	var key := [state.get_instance_id(), state.hazards_rev]
	if cache.get("key", []) != key:
		var index: Dictionary = {}
		var ids: Array = state.hazards.keys()
		ids.sort()
		for id: String in ids:
			for c in state.hazards[id].cells:
				(index.get_or_add(c, []) as Array).append(id)
		cache["index"] = index
		cache["key"] = key
	return ((cache["index"] as Dictionary).get(cell, []) as Array).filter(func(id: String) -> bool: return is_active(state, id))


static func at_point(repo: DataRepository, state: GameState, at: Vector2) -> Array:
	var cell := MapEconomy.cell_at(repo, at)
	return [] if cell < 0 else at_cell(state, cell)


## The box (pack px) outside which no point is in hazard `id`: at_point answers
## with a cell whose centre is within two of the land grid's buckets of the
## point (MapEconomy.cell_at).
static func reach_px(repo: DataRepository, state: GameState, id: String) -> Rect2:
	var land := MapEconomy.land_grid(repo)
	var centres: Dictionary = land["centres"]
	var out := Rect2()
	var first := true
	for c in state.hazards[id].cells:
		if not centres.has(c):
			continue   # water: cell_at never answers with it
		var at := Rect2(centres[c], Vector2.ZERO)
		out = at if first else out.merge(at)
		first = false
	return Rect2() if first else out.grow(float(land["bucket"]) * 2.0 + 0.001)


## In the crown's realm every hazard is known; abroad only a public kind.
static func known(repo: DataRepository, state: GameState, id: String) -> bool:
	if Intel.dev_all:
		return true
	var h := state.hazards[id]
	if bool(kind_of(repo, h.kind).get("public", false)):
		return true
	for c in h.cells:
		if __on_crown_land(repo, state, c):
			return true
	return false


static func touches_province(repo: DataRepository, state: GameState, id: String, province: String) -> bool:
	for c in state.hazards[id].cells:
		if MapManors.province_of(repo, c, state) == province:
			return true
	return false


## What a new reign is told of the land it takes up: a line (a message) for each active hazard
## lying on the crown's own land whose kind has an `opening_rank`, the worst first (lowest rank,
## then most of the crown's cells, then id). Past hazard_opening_news_lines the worst are named
## and the last line stands for the rest.
static func opening_news(repo: DataRepository, state: GameState) -> Array[Dictionary]:
	var found: Array = []   # [rank, -cells of the crown's, id]
	for id: String in active_ids(state):
		var h := state.hazards[id]
		var rank := int(kind_of(repo, h.kind).get("opening_rank", 0))
		if rank == 0:
			continue
		var own := h.cells.filter(func(c: int) -> bool: return __on_crown_land(repo, state, c)).size()
		if own > 0:
			found.append([rank, -own, id])
	found.sort()
	var most := int(repo.bal("hazard_opening_news_lines"))
	var named := found.size() if found.size() <= most else most - 1
	var news: Array[Dictionary] = []
	for row: Array in found.slice(0, named):
		var h := state.hazards[String(row[2])]
		news.append(Msg.make("hazard.news.began", {"hazard": h.label,
			"hazard_kind": DataRepository.authored(kind_of(repo, h.kind), "label")}))
	if found.size() > named:
		news.append(Msg.make("hazard.news.more", {"places": found.size() - named}))
	return news


static func __on_crown_land(repo: DataRepository, state: GameState, cell: int) -> bool:
	return MapOwnership.owner_of(repo, state, MapManors.province_of(repo, cell, state)) == repo.resolve_realm("player_realm")


## After the tick turns: the hazards ending this tick, as news (messages), id order.
static func settle_month(repo: DataRepository, state: GameState) -> Array:
	var news: Array = []
	var ids: Array = state.hazards.keys()
	ids.sort()
	for id: String in ids:
		var h := state.hazards[id]
		if h.end == state.tick and known(repo, state, id):
			news.append(Msg.make("hazard.news.over", {"hazard": h.label}))
	return news


## The month's toll on the crown's land regiments standing in an active
## hazard: its kind's wounds_permille of the fit heads (whole, never past the
## headcount) and its morale, each reported with its reason. Code order. The
## news are messages.
static func settle_regiments(repo: DataRepository, state: GameState) -> Array:
	var news: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval or not state.military_rosters.has(code):
			continue
		for id: String in at_point(repo, state, ArmyRoute.position_of(repo, state, reg)):
			var marker := "hazard:" + code + ":" + id
			if int(state.conduct_marks.get(marker, -1)) == state.tick:
				continue
			var h := state.hazards[id]
			var k := kind_of(repo, h.kind)
			var fit := ArmySystem.fit_count(repo, state, code)
			@warning_ignore("integer_division")  # whole heads
			var lost := fit * int(k.get("wounds_permille", 0)) / 1000
			if lost > 0:
				var result := MilitaryRoster.transfer_units(repo, state, "hazard:%d:%s:%s" % [state.tick, code, id],
					[MenMove.OfUnit.new(code, "fit", "wounded", lost)], Msg.make("army.personnel.hazard_wounds", {"hazard": h.label}))
				if not result.is_ok():
					continue
				# a hazard we do not know is felt, never named
				var what := Msg.make("hazard.news.the", {"hazard": h.label}) if known(repo, state, id) \
					else Msg.make("hazard.news.trouble")
				news.append(Msg.make("hazard.news.wounds", {"regiment": code, "lost": lost, "what": what}))
			state.conduct_marks[marker] = state.tick
			# the month's drift toward the supply mark gives back more than this
			# takes, so the regiment is HELD lower while it stands here: no news
			var entry := Regiment.edit_of(state, code)
			entry.morale = clampi(entry.morale + int(k.get("morale", 0)), 0, 100)
	return news


## A march's pace through the active hazards at a point, per mille (1000 none).
static func pace_permille(repo: DataRepository, state: GameState, at: Vector2) -> int:
	var p := 1000
	for id: String in at_point(repo, state, at):
		var f := int(kind_of(repo, state.hazards[id].kind).get("pace_permille", 1000))
		@warning_ignore("integer_division")  # whole per mille
		p = p * f / 1000
	return p


## A manor's chief good under the active hazards holding its cell, per mille
## (1000 none): each kind's yield_permille, where `good` is one of its goods.
static func yield_permille(repo: DataRepository, state: GameState, cell: int, good: String) -> int:
	var p := 1000
	for id: String in at_cell(state, cell):
		var k := kind_of(repo, state.hazards[id].kind)
		if good in (k.get("goods", []) as Array):
			@warning_ignore("integer_division")  # whole per mille
			p = p * int(k.get("yield_permille", 1000)) / 1000
	return p


## The realm's toll this month: the lines of each active hazard whose kind takes
## one, id order (PROLOGUE_ACTS.md §3.4).
static func realm_toll(repo: DataRepository, state: GameState) -> Array[Change.OfMetric]:
	var out: Array[Change.OfMetric] = []
	for id: String in active_ids(state):
		var k := kind_of(repo, state.hazards[id].kind)
		for pair: Array in [["unrest", "unrest"], ["peasant_contentment", "contentment"]]:
			var d := float(k.get(pair[1], 0.0))
			if not is_zero_approx(d):
				out.append(Change.OfMetric.new(pair[0], d, Msg.make("world.month.hazard", {"hazard": state.hazards[id].label})))
	return out


## Lays every kind a reign begins under (`opens_reign`): the prologue's lean year. It comes by
## the calendar, so no answer of the council brings it or puts it off.
static func open_reign(repo: DataRepository, state: GameState) -> void:
	for kind: String in repo.hazard_kinds:
		if bool(repo.hazard_kinds[kind]["opens_reign"]):
			lay_over_goods(repo, state, kind)


## Lays `kind` over the manors of the player's realm whose chief good is one of
## the kind's goods, from this tick for its months; its id is the kind's code in
## lower case and its label the message hazard.label.<id>. Returns the id, or ""
## when it is already laid or covers no manor.
static func lay_over_goods(repo: DataRepository, state: GameState, kind: String) -> String:
	var k := kind_of(repo, kind)
	var id := kind.to_lower()
	if k.is_empty() or state.hazards.has(id):
		return ""
	var goods: Array = k.get("goods", [])
	var cells: Array = []
	var provinces: Array = Array(MapOwnership.provinces_of(repo, state, repo.resolve_realm("player_realm")))
	provinces.sort()
	for province: String in provinces:
		for cell: int in MapManors.manors_of_province(repo, province, state):
			var focus: FocusRule = repo.manor_focus.get(ManorFocus.focus_of(repo, state, cell))
			if focus != null and focus.good_code in goods and not cells.has(cell):
				cells.append(cell)
	if cells.is_empty():
		return ""
	cells.sort()
	var months := int(k["months"])
	add(state, id, kind, Msg.make("hazard.label." + id), cells, state.tick,
		state.tick + months if months > 0 else -1, "event")
	return id
