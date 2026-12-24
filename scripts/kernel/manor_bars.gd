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


## Every manor the bars may show, in cell order:
## {cell, people, worth, estimate (bool), people_lo/hi, worth_lo/hi}; a scouted
## manor's worth is -1 when its report predates the worth fact.
static func rows(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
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
		if not row.is_empty():
			out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["cell"]) < int(b["cell"]))
	return out


## The tallest bar's figures among `rows` (the hi end of an estimate counts),
## so every bar is drawn against the same scale: {people, worth}, at least 1.
static func scale_of(rows_: Array) -> Dictionary:
	var p := 1
	var w := 1
	for r: Dictionary in rows_:
		p = maxi(p, int(r["people_hi"]))
		w = maxi(w, int(r["worth_hi"]))
	return {"people": p, "worth": w}


## The row for one manor as rows() has it, {} when the bars do not show it.
## Only this manor is read: the map asks for the one under the pointer.
static func row_of(repo: DataRepository, state: GameState, cell: int) -> Dictionary:
	if state == null:
		return {}
	var province := MapManors.province_of(repo, cell, state)
	var known := repo.world_table("political", "provinces").has(province) if Intel.dev_all \
		else province in MapManors.controlled_provinces(repo, state)
	if known and cell in MapManors.manors_of_province(repo, province, state):
		return __known(repo, state, cell)
	var report: Dictionary = __reports(state).get(cell, {})
	return __estimated(cell, report) if not report.is_empty() else {}


## A manor the crown knows: its line's own figures.
static func __known(repo: DataRepository, state: GameState, cell: int) -> Dictionary:
	var line := RealmEconomy.line_of(repo, state, cell)
	var people := int(line.get("people", 0))
	var worth := worth_of(line)
	return {"cell": cell, "people": people, "worth": worth, "estimate": false,
		"people_lo": people, "people_hi": people, "worth_lo": worth, "worth_hi": worth}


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


## A manor known by a `report` alone: its range and middle; {} when the report
## has no word of the people.
static func __estimated(cell: int, report: Dictionary) -> Dictionary:
	var f := {}
	for x: Dictionary in report["facts"]:
		f[String(x["key"])] = x
	if not f.has("people"):
		return {}
	var p: Dictionary = f["people"]
	var row := {"cell": cell, "estimate": true,
		"people_lo": int(p["lo"]), "people_hi": int(p["hi"]),
		"people": (int(p["lo"]) + int(p["hi"])) >> 1,
		"worth": -1, "worth_lo": -1, "worth_hi": -1}
	if f.has("worth"):
		var w: Dictionary = f["worth"]
		row["worth_lo"] = int(w["lo"])
		row["worth_hi"] = int(w["hi"])
		row["worth"] = (int(w["lo"]) + int(w["hi"])) >> 1
	return row


## The bars' figures in words, for the manor's hover: exact for the crown's
## own land, "≈ lo–hi … (a spy's estimate)" for a scouted manor; "" for none.
## A message (manor.bars.*).
static func words_of(r: Dictionary) -> Variant:
	if r.is_empty():
		return ""
	if not bool(r["estimate"]):
		return Msg.make("manor.bars.exact", {"people": Intel.num(int(r["people"])),
			"worth": Intel.num(int(r["worth"]))})
	var people := {"people_lo": Intel.num(int(r["people_lo"])), "people_hi": Intel.num(int(r["people_hi"]))}
	if int(r["worth"]) >= 0:
		people.merge({"worth_lo": Intel.num(int(r["worth_lo"])), "worth_hi": Intel.num(int(r["worth_hi"]))})
		return Msg.make("manor.bars.estimate_worth", people)
	return Msg.make("manor.bars.estimate", people)
