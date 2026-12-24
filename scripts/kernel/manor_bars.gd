class_name ManorBars
extends RefCounted
## What the MANORS bars show: each manor's people and its wealth — its worth a
## month, tax and goods in gold — exact for every manor of a province the
## crown controls; for any other manor only once a CREDIBLE spy's report on
## that very manor has come in, as that report's estimate (its range and
## middle), never the truth. Pure: the 3D map's HUD draws the rows
## (Map3DHudManorBars).


## A manor's wealth a month, whole gold: what its line (ManorEconomy.line_of)
## pays in tax and makes in goods' worth, strategic and civil.
static func worth_of(line: Dictionary) -> int:
	return int(line.get("tax", 0)) + int(line.get("strategic", 0)) + int(line.get("civil", 0))


## Every manor the bars may show, in cell order.
static func rows(repo: DataRepository, state: GameState) -> Array[ManorBar]:
	var out: Array[ManorBar] = []
	if state == null:
		return out
	var seen: Dictionary = {}
	var everything := Intel.dev_all
	var provinces: Array = MapManors.controlled_provinces(repo, state)
	if everything:
		provinces = repo.world_table("political", "provinces").keys()
	for prov in provinces:
		for cell: int in MapManors.manors_of_province(repo, String(prov), state):
			if seen.has(cell):
				continue
			seen[cell] = true
			out.append(__known(repo, state, cell))
	var reports := __reports(state)
	for cell: int in reports:
		if seen.has(cell):
			continue
		var row := __estimated(cell, reports[cell])
		if row != null:
			out.append(row)
	out.sort_custom(func(a: ManorBar, b: ManorBar) -> bool: return a.cell < b.cell)
	return out


## The most people among `bars`, at least 1 (the high end of an estimate counts), so every bar
## is drawn against the same scale.
static func most_people(bars: Array[ManorBar]) -> int:
	var out := 1
	for bar in bars:
		out = maxi(out, bar.people.hi)
	return out


## The most worth among `bars`, as most_people.
static func most_worth(bars: Array[ManorBar]) -> int:
	var out := 1
	for bar in bars:
		if bar.worth != null:
			out = maxi(out, bar.worth.hi)
	return out


## The row for one manor as rows() has it, null when the bars do not show it.
## Only this manor is read: the map asks for the one under the pointer.
static func row_of(repo: DataRepository, state: GameState, cell: int) -> ManorBar:
	if state == null:
		return null
	var province := MapManors.province_of(repo, cell, state)
	var known := repo.world_table("political", "provinces").has(province) if Intel.dev_all \
		else province in MapManors.controlled_provinces(repo, state)
	if known and cell in MapManors.manors_of_province(repo, province, state):
		return __known(repo, state, cell)
	var report: Dictionary = __reports(state).get(cell, {})
	return __estimated(cell, report) if not report.is_empty() else null


## A manor the crown knows: its line's own figures.
static func __known(repo: DataRepository, state: GameState, cell: int) -> ManorBar:
	var line := RealmEconomy.line_of(repo, state, cell)
	var people := int(line.get("people", 0))
	var worth := worth_of(line)
	return ManorBar.new(cell, false, ManorFigure.new(people, people), ManorFigure.new(worth, worth))


## The newest credible report on each manor that has one: cell -> letter.
static func __reports(state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for m: Dictionary in state.missives:
		if String(m.get("column", "")) != "credible":
			continue
		var about := MissiveLog.subject_of(m)
		if about.kind != MapTarget.Kind.MANOR or about.cell < 0:
			continue
		if not out.has(about.cell) or int(m["id"]) > int(out[about.cell]["id"]):
			out[about.cell] = m
	return out


## A manor known by a `report` alone: the ranges it gives; null when the report
## has no word of the people.
static func __estimated(cell: int, report: Dictionary) -> ManorBar:
	var people: ManorFigure = null
	var worth: ManorFigure = null
	for fact: Dictionary in report["facts"]:
		match String(fact["key"]):
			"people":
				people = ManorFigure.new(int(fact["lo"]), int(fact["hi"]))
			"worth":
				worth = ManorFigure.new(int(fact["lo"]), int(fact["hi"]))
	return ManorBar.new(cell, true, people, worth) if people != null else null


## The bars' figures in words, for the manor's hover: exact for the crown's
## own land, "≈ lo–hi … (a spy's estimate)" for a scouted manor; "" for none.
## A message (manor.bars.*).
static func words_of(bar: ManorBar) -> Variant:
	if bar == null:
		return ""
	if not bar.estimate:
		return Msg.make("manor.bars.exact", {"people": Intel.num(bar.people.middle()),
			"worth": Intel.num(bar.worth.middle())})
	var figures := {"people_lo": Intel.num(bar.people.lo), "people_hi": Intel.num(bar.people.hi)}
	if bar.worth == null:
		return Msg.make("manor.bars.estimate", figures)
	figures.merge({"worth_lo": Intel.num(bar.worth.lo), "worth_hi": Intel.num(bar.worth.hi)})
	return Msg.make("manor.bars.estimate_worth", figures)
