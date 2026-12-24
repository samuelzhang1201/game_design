class_name Siege
extends StateRecord
## One besieged town's record: GameState.sieges[id], id "s<n>" from GameState.siege_next_id.
## A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): read its fields, write it only
## through its methods, on the record Siege.edit_of hands out.
##
## The sides: `town`, `attacker` and `defender` (kingdom codes; the defender is the town's
## holder when it opened, SiegeSystem.holder_of: the occupier for an occupied town), `hosts`
## (the AI hosts in it, code order), `units` (a crown besieger's unit codes, code order; empty
## for the AI) and `task_id` ("" for the AI). The figures: `days`, `integrity` (0..1000, set
## at the opening: 1000 for walls or a citadel, else 0), `progress` (0..1000), `assault` (the
## next day's battles may storm), `assault_due` (an assault owed), `starved` (the hunger was
## told). The defence it raised: `militia` (TownMilitia.raise) and `woken` (TownMilitia.wake).
## The men's plan and its cuts: `alloc` (tactic code -> men) and `history` (SiegeTactics).
## The bombardment: `engines_built`, `engine_work`, `engine_wear`, `breach`
## (SiegeTactics.bombard). The blockade: `entries` and `stores` (SiegeBlockade).
##
## An old save lacks the plan, the bombardment and the blockade; such a record reads them at
## rest and saves them once they are set. A new record holds all of them from its opening.
## The flags are saved as 0 or 1. A host's mind keeps only `siege_id`, set until the siege's
## end has been told.

const ALWAYS: Array[String] = ["town", "attacker", "defender", "hosts", "units", "task_id", "opened_day", "days",
	"integrity", "progress", "assault", "assault_due", "starved", "militia", "woken"]
const SOMETIMES: Array[String] = ["alloc", "history", "engines_built", "engine_work", "engine_wear", "breach",
	"entries", "stores"]
## The fields saved as 0 or 1.
const FLAGS: Array[String] = ["assault", "assault_due", "starved", "breach"]
## The figures an old save kept on the host minds (migrate erases them).
const LEGACY := ["siege_progress", "siege_days", "siege_town", "assault", "assault_due", "starved"]

var town := ""
var attacker := ""
var defender := ""
var hosts: Array[String] = []
var units: Array[String] = []
var task_id := ""
var opened_day := 0
var days := 0
var integrity := 0
var progress := 0
var assault := false
var assault_due := false
var starved := false
var militia: Array[String] = []
var woken: Array[String] = []
## Tactic code -> the men put to it (SiegeTactics); empty for no plan received.
var alloc: Dictionary = {}
var history: Array[Line] = []
var engines_built := 0
var engine_work := 0
var engine_wear := 0
var breach := false
## Entry id (a pack route's code, or SiegeBlockade.COUNTRYSIDE) -> its entry.
var entries: Dictionary[String, Entry] = {}
## A town with no TownStores: its food left, supply units; a crown town keeps 0.
var stores := 0


## A way into the town (SiegeBlockade.entries_of): its route's group, its point in whole metres,
## its share of the town's inflow (per mille, the town's entries sum to 1000), and the
## besieging unit holding it shut ("" while open).
class Entry:
	extends StateRecord
	const ALWAYS: Array[String] = ["group", "x_m", "y_m", "inflow_share", "closed_by"]
	var group := ""
	var x_m := 0
	var y_m := 0
	var inflow_share := 0
	var closed_by := ""

	func _always() -> Array[String]:
		return ALWAYS

	static func make(group_code: String, at: Vector2i, share: int) -> Entry:
		var e := Entry.new()
		e.group = group_code
		e.x_m = at.x
		e.y_m = at.y
		e.inflow_share = share
		return e

	func clone() -> Entry:
		return super() as Entry


## A reasoned line of the siege's history (SiegeTactics), of one `kind`: a cut of the men's
## plan (`alloc_cut`: `tactic`, `from` and `to` men), an engine built or worn (`engine_built`,
## `engine_worn`: `engines`, how many stand after it), the breach (`breach`: `integrity`).
## A line saves only the fields its kind has.
class Line:
	extends StateRecord
	const ALWAYS: Array[String] = ["day", "kind"]
	const SOMETIMES: Array[String] = ["tactic", "from", "to", "engines", "integrity", "reason"]
	var day := 0
	var kind := ""
	var tactic := ""
	var from := 0
	var to := 0
	var engines := 0
	var integrity := 0
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	static func cut(today: int, tactic_code: String, had: int, has: int, why: Variant) -> Line:
		var l := __line(today, "alloc_cut", why)
		l.tactic = tactic_code
		l.from = had
		l.to = has
		for f: String in ["tactic", "from", "to"]:
			l._hold(f)
		return l

	## An engine built or worn: `engine_built` or `engine_worn`, with the engines standing after.
	static func of_engines(today: int, what: String, standing: int, why: Variant) -> Line:
		var l := __line(today, what, why)
		l.engines = standing
		l._hold("engines")
		return l

	static func breached(today: int, left: int, why: Variant) -> Line:
		var l := __line(today, "breach", why)
		l.integrity = left
		l._hold("integrity")
		return l

	static func __line(today: int, what: String, why: Variant) -> Line:
		var l := Line.new()
		l.day = today
		l.kind = what
		l.reason = why
		return l

	func clone() -> Line:
		return super() as Line


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func to_dict() -> Dictionary:
	var d := super()
	for f: String in FLAGS:
		if d.has(f):
			d[f] = 1 if d[f] else 0
	return d


func read(d: Dictionary) -> void:
	var saved := d
	if FLAGS.any(func(f: String) -> bool: return d.has(f)):
		saved = d.duplicate()
		for f: String in FLAGS:
			if saved.has(f):
				saved[f] = int(saved[f]) == 1
	super(saved)


static func from_dict(d: Dictionary) -> Siege:
	var s := Siege.new()
	s.read(d)
	return s


func clone() -> Siege:
	return super() as Siege


# --- Finding a record --------------------------------------------------------------

## True when the town's burg features hold walls or a citadel.
static func walled(repo: DataRepository, town_code: String) -> bool:
	var feats := String((repo.burgs.get(town_code, {}) as Dictionary).get("features", "")).split("|")
	return "walls" in feats or "citadel" in feats


## The id of `town_code`'s record, "" for none.
static func of_town(state: GameState, town_code: String) -> String:
	for id: String in state.sieges:
		if state.sieges[id].town == town_code:
			return id
	return ""


## The record of `town_code`, null for none. Read only.
static func at_town(state: GameState, town_code: String) -> Siege:
	return state.sieges.get(of_town(state, town_code))


## The record the host's mind names, null for none. Read only.
static func of_host(state: GameState, host: String) -> Siege:
	var mind := HostMind.of(state, host)
	return state.sieges.get(mind.siege_id) if mind != null else null


## Record `id`, to be written (StateRecord.edit).
static func edit_of(state: GameState, id: String) -> Siege:
	return edit(state.sieges, id) as Siege


## The record of the town a host in DEPLOYING or SIEGE besieges, opened if the town has none,
## to be written; the host joins its `hosts` and its mind names it. Null for any other host.
## `levy` false opens it with no militia (an old save's siege, already running: migrate).
static func ensure_for(repo: DataRepository, state: GameState, host: String, levy := true) -> Siege:
	var mind := HostMind.of(state, host)
	if mind == null or mind.mode not in [EnemyAi.MODE_DEPLOYING, EnemyAi.MODE_SIEGE] \
			or mind.target_kind != EnemyAi.KIND_TOWN:
		return null
	var target := mind.target_id
	var old := of_host(state, host)
	if old != null and old.town != target:
		leave(state, host)
		drop(state, host)
	var id := of_town(state, target)
	if id == "":
		id = open(repo, state, target, SiegeSystem.kingdom_of(repo, state, host), levy)
	var rec := edit_of(state, id)
	rec.add_host(host)
	HostMind.edit_of(state, host).join_siege(id)
	return rec


## The host leaves its town's record; the figures reset once no host is left. The mind keeps
## `siege_id` until the end is told (drop).
static func leave(state: GameState, host: String) -> void:
	for id: String in state.sieges.keys():
		if not host in state.sieges[id].hosts:
			continue
		var rec := edit_of(state, id)
		rec.remove_host(host)
		if rec.hosts.is_empty():
			rec.reset_figures()
			__forget(state, id)


## The mind forgets its record; the record goes once no host is in it and no mind names it.
static func drop(state: GameState, host: String) -> void:
	var mind := HostMind.of(state, host)
	var id := mind.siege_id if mind != null else ""
	if id != "":
		HostMind.edit_of(state, host).forget_siege()
	__forget(state, id)


## Erases record `id` when no host is in it and no mind names it.
static func __forget(state: GameState, id: String) -> void:
	if not state.sieges.has(id) or not state.sieges[id].hosts.is_empty():
		return
	for h: String in state.ai_hosts:
		if state.ai_hosts[h].siege_id == id:
			return
	state.sieges.erase(id)


## A besieger with no host (the crown's): the record of `town_code` with `codes` (sorted)
## besieging for `side` and task `task`, opened if the town has none, joined (its units
## added) when its attacker is the same. Returns the id; "" when the town's record is another
## attacker's.
static func open_units(repo: DataRepository, state: GameState, town_code: String, side: String, codes: Array,
		task: String) -> String:
	var id := of_town(state, town_code)
	if id == "":
		id = open(repo, state, town_code, side)
		edit_of(state, id).set_task(task)
	if state.sieges[id].attacker != side:
		return ""
	edit_of(state, id).add_units(codes)
	return id


## An old save's minds, converted once: a mind in DEPLOYING or SIEGE before a town joins its
## record, which takes the larger of its own and the mind's progress, days, assault_due and
## starved (an armed `assault` is owed: assault_due 1, assault 0; a walled town's integrity
## is 1000 − progress); a mind in any other mode with a `siege_town` names a record of that
## town with no host, so its lift is still told once. Every mind loses the six old keys. A
## mind's occupation (`occupied`: cell string -> house before, and `occupied_house`) becomes
## GameState.occupations[its target town], `host` that host, `day` the day it converts (the
## capture's day was not saved), and the two keys go. Logged in
## military_migration["siege_record"] (and ["occupation"]); a second run changes nothing.
static func migrate(repo: DataRepository, state: GameState) -> void:
	var minds := 0
	var occupied := 0
	for h: String in EnemyAi.host_codes(state):
		var mind := HostMind.of(state, h)
		if mind.extra.has("occupied") or mind.extra.has("occupied_house"):
			var old := HostMind.edit_of(state, h).take_old(["occupied", "occupied_house"])
			var cells: Dictionary = old.get("occupied", {})
			var target_town := HostMind.of(state, h).target_id
			if not cells.is_empty() and target_town != "" and not state.occupations.has(target_town):
				var by: Variant = SiegeSystem.host_label(repo, state, h)
				state.occupations[target_town] = {"town": target_town, "occupier": SiegeSystem.kingdom_of(repo, state, h),
					"from": repo.resolve_realm("player_realm"), "house": String(old.get("occupied_house", "")),
					"host": h, "by": by, "day": state.absolute_day(), "cells": cells.duplicate()}
				occupied += 1
		var kept: Dictionary = HostMind.of(state, h).extra
		if not LEGACY.any(func(k: String) -> bool: return kept.has(k)):
			continue
		var rec := ensure_for(repo, state, h, false)
		var figures := HostMind.edit_of(state, h).take_old(LEGACY)
		var old_town := String(figures.get("siege_town", ""))
		if rec != null:
			rec.take_old_figures(repo, int(figures.get("siege_progress", 0)), int(figures.get("siege_days", 0)),
				int(figures.get("assault_due", 0)) == 1 or int(figures.get("assault", 0)) == 1, int(figures.get("starved", 0)) == 1)
			minds += 1
		elif old_town != "":
			var id := of_town(state, old_town)
			if id == "":
				id = open(repo, state, old_town, SiegeSystem.kingdom_of(repo, state, h), false)
			HostMind.edit_of(state, h).join_siege(id)
			minds += 1
	if occupied > 0:
		state.military_migration["occupation"] = {"day": state.absolute_day(), "towns": occupied,
			"reason": Msg.diag("siege_record.occupations_moved")}
	if minds > 0:
		state.military_migration["siege_record"] = {"day": state.absolute_day(), "minds": minds,
			"reason": Msg.diag("siege_record.siege_figures_moved")}


## Opens `town_code`'s record for `side`; with `levy`, a foreign town's standing garrison
## wakes (TownMilitia.wake, the record's `woken`), then a town with no defenders raises its
## militia (TownMilitia.raise, the record's `militia`). Returns its id.
static func open(repo: DataRepository, state: GameState, town_code: String, side: String, levy := true) -> String:
	state.siege_next_id += 1
	var id := "s%d" % state.siege_next_id
	var rec := Siege.new()
	rec.town = town_code
	rec.attacker = side
	rec.defender = SiegeSystem.holder_of(repo, state, town_code)
	rec.opened_day = state.absolute_day()
	rec.integrity = 1000 if walled(repo, town_code) else 0
	for f: String in ["alloc", "history", "engines_built", "engine_work", "engine_wear", "breach"]:
		rec._hold(f)
	state.sieges[id] = rec
	if levy:
		TownMilitia.wake(repo, state, id)
		TownMilitia.raise(repo, state, id)
	# its entries and its food, once its defenders stand (SiegeBlockade)
	SiegeBlockade.ensure(repo, state, id)
	return id


# --- Reading ---------------------------------------------------------------------

## The per-mille share of the open entries (1000 with no entries).
func open_share() -> int:
	if entries.is_empty():
		return 1000
	var share := 0
	for e: String in entries:
		if entries[e].closed_by == "":
			share += entries[e].inflow_share
	return share


## Whether the blockade's entries and stores are set (an old save's record has neither).
func has_blockade() -> bool:
	return holds("entries")


## The walls as a battle sees them: 0 once breached.
func standing_integrity() -> int:
	return 0 if breach else integrity


# --- Writing ---------------------------------------------------------------------

func add_host(host: String) -> void:
	if host in hosts:
		return
	touch()
	hosts.append(host)
	hosts.sort()


func remove_host(host: String) -> void:
	touch()
	hosts.erase(host)


## Adds the crown's besieging units, code order.
func add_units(codes: Array) -> void:
	touch()
	for c: String in codes:
		if not c in units:
			units.append(c)
	units.sort()


func set_task(task: String) -> void:
	touch()
	task_id = task


## The figures at rest: the last host left.
func reset_figures() -> void:
	touch()
	progress = 0
	days = 0
	assault = false
	assault_due = false
	starved = false
	engines_built = 0
	engine_work = 0
	engine_wear = 0
	breach = false
	for f: String in ["engines_built", "engine_work", "engine_wear", "breach"]:
		_hold(f)


## The larger of the record's figures and an old mind's (migrate): its progress, days, an
## owed assault, the hunger told; an armed assault is owed, not armed; a walled town's
## integrity is 1000 − progress.
func take_old_figures(repo: DataRepository, old_progress: int, old_days: int, owed: bool, hungry: bool) -> void:
	touch()
	progress = maxi(progress, old_progress)
	days = maxi(days, old_days)
	assault_due = assault_due or owed
	starved = starved or hungry
	assault = false
	if walled(repo, town):
		integrity = 1000 - progress


func set_progress(value: int) -> void:
	touch()
	progress = value


## One more day of the siege.
func count_day() -> void:
	touch()
	days += 1


func owe_assault(owed: bool) -> void:
	touch()
	assault_due = owed


func arm_assault(armed: bool) -> void:
	touch()
	assault = armed


## The hunger has been told.
func mark_starved() -> void:
	touch()
	starved = true


## The men's plan for the day (SiegeTactics): tactic code -> men.
func set_plan(plan: Dictionary) -> void:
	touch()
	alloc = plan.duplicate()
	_hold("alloc")


func add_lines(lines: Array[Line]) -> void:
	touch()
	history.append_array(lines)
	_hold("history")


## The bombardment's day (SiegeTactics.bombard): the engines standing, the work towards the
## next, the wear on them, the walls; `breached` sets the breach for good.
func bombarded(built: int, work: int, wear: int, walls: int, breached: bool) -> void:
	touch()
	engines_built = built
	engine_work = work
	engine_wear = wear
	integrity = walls
	breach = breach or breached
	for f: String in ["engines_built", "engine_work", "engine_wear", "breach"]:
		_hold(f)


## The blockade's opening (SiegeBlockade.ensure): the town's entries, all open, and its food.
func set_blockade(ways: Dictionary[String, Entry], food: int) -> void:
	touch()
	entries = ways
	stores = food
	_hold("entries")
	_hold("stores")


## The besiegers holding each entry shut today: entry id -> unit code ("" for open).
func close_entries(by: Dictionary) -> void:
	touch()
	for e: String in entries:
		entries[e].touch()
		entries[e].closed_by = String(by.get(e, ""))


func set_stores(food: int) -> void:
	touch()
	stores = food
	_hold("stores")


func add_woken(codes: Array) -> void:
	touch()
	woken.append_array(codes)


func add_militia(code: String) -> void:
	touch()
	militia.append(code)
