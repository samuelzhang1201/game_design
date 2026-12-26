class_name Siege
extends StateRecord
## One besieged town's record: GameState.sieges[id], id "s<n>" from GameState.siege_next_id.
## A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): read its fields, write it only
## through its methods, on the record Siege.edit_of hands out.
##
## The sides: `town`, `attacker` and `defender` (kingdom codes; the defender is the town's
## holder when it opened, MapOwnership.town_holder: the occupier for an occupied town), `hosts`
## (the AI hosts in it, code order), `units` (a crown besieger's unit codes, code order; empty
## for the AI) and `task_id` ("" for the AI). The figures: `days`, `integrity` (0..1000, set
## at the opening: 1000 for walls or a citadel, else 0), `assault` (the
## next day's battles may storm), `assault_due` (an assault owed), `starved` (the hunger was
## told). The defence it raised: `militia` (TownMilitia.raise) and `woken` (TownMilitia.wake).
## The men's plan and its cuts: `alloc` (tactic code -> men), `plan_order` (the king's, SiegeOrders)
## and `history` (SiegeTactics).
## The bombardment: `engines_built`, `engine_work`, `engine_wear`, `breach`
## (SiegeTactics.bombard). The storm: `ladders` (the man-days of work in them,
## SiegeTactics.make_ladders) and `quiet_days` (days of siege since it opened or was last
## stormed). The blockade: `entries` and `stores` (SiegeBlockade).
##
## An old save lacks the plan, the bombardment and the blockade; such a record reads them at
## rest and saves them once they are set. A new record holds all of them from its opening.
## The flags are saved as true or false. A host's mind keeps only `siege_id`, set until the siege's
## end has been told.

const ALWAYS: Array[String] = ["town", "attacker", "defender", "hosts", "units", "task_id", "opened_day", "days",
	"integrity", "assault", "assault_due", "starved", "militia", "woken"]
const SOMETIMES: Array[String] = ["alloc", "history", "engines_built", "engine_work", "engine_wear", "breach",
	"ladders", "quiet_days", "plan_order", "entries", "stores"]
## The figures an old save kept on the host minds (SiegeOpening.migrate erases them).
const LEGACY := ["siege_progress", "siege_days", "siege_town", "assault", "assault_due", "starved"]

## Two groups of a town's entries (Entry.group) that no convoy uses: the open country and the sea.
const COUNTRYSIDE := "countryside"
const SEA := "searoutes"

var town := ""
var attacker := ""
var defender := ""
var hosts: Array[String] = []
var units: Array[String] = []
var task_id := ""
var opened_day := 0
var days := 0
var integrity := 0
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
var ladders := 0
var quiet_days := 0
## The courier who brought the king's plan (`alloc`): one sent before him changes it no more.
var plan_order := 0
## Entry id (a pack route's code, or COUNTRYSIDE) -> its entry.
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
## `engine_worn`: `engines`, how many stand after it), the breach (`breach`: `integrity`), the
## ladders ready or lost in a storm thrown back (`ladders_ready`, `ladders_lost`).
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

	## The ladders ready or lost: `ladders_ready` or `ladders_lost`.
	static func of_ladders(today: int, what: String, why: Variant) -> Line:
		return __line(today, what, why)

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


static func from_dict(d: Dictionary) -> Siege:
	var s := Siege.new()
	s.read(d)
	return s


## An older save's town gave way by a figure a day, `progress`; a town falls by no figure now.
func read(row: Dictionary) -> void:
	var known := row.duplicate()
	known.erase("progress")
	super(known)


func clone() -> Siege:
	return super() as Siege


## A record as it stands when the siege opens: it saves its plan and its bombardment from the first day.
static func opened(town_code: String, by: String, held_by: String, today: int, has_walls: bool) -> Siege:
	var rec := Siege.new()
	rec.town = town_code
	rec.attacker = by
	rec.defender = held_by
	rec.opened_day = today
	rec.integrity = 1000 if has_walls else 0
	for f: String in ["alloc", "history", "engines_built", "engine_work", "engine_wear", "breach", "ladders", "quiet_days"]:
		rec._hold(f)
	return rec


# --- Finding a record --------------------------------------------------------------

## True when the town's burg features hold walls or a citadel.
static func walled(repo: DataRepository, town_code: String) -> bool:
	return repo.burgs.has(town_code) and repo.burgs[town_code].works() != "town"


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


## How many of the town's ways are shut.
func closed_ways() -> int:
	return entries.values().filter(func(e: Entry) -> bool: return e.closed_by != "").size()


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


## Of the crown's besieging units those of `codes` stay.
func keep_units(codes: Array) -> void:
	touch()
	units.assign(units.filter(func(c: String) -> bool: return c in codes))


func set_task(task: String) -> void:
	touch()
	task_id = task


## The figures at rest: the last host left.
func reset_figures() -> void:
	touch()
	days = 0
	assault = false
	assault_due = false
	starved = false
	engines_built = 0
	engine_work = 0
	engine_wear = 0
	breach = false
	ladders = 0
	quiet_days = 0
	for f: String in ["engines_built", "engine_work", "engine_wear", "breach", "ladders", "quiet_days"]:
		_hold(f)


## An old mind's figures (migrate): the longer days, an owed assault, the hunger told; an armed
## assault is owed, not armed; the walls stand at 1000 less the progress it had made.
func take_old_figures(repo: DataRepository, old_progress: int, old_days: int, owed: bool, hungry: bool) -> void:
	touch()
	days = maxi(days, old_days)
	assault_due = assault_due or owed
	starved = starved or hungry
	assault = false
	if walled(repo, town):
		integrity = mini(integrity, 1000 - old_progress)


## One more day of the siege, and one more since its last storm.
func count_day() -> void:
	touch()
	days += 1
	quiet_days += 1
	_hold("quiet_days")


## The town was stormed today.
func note_storm() -> void:
	touch()
	quiet_days = 0
	_hold("quiet_days")


## The work in the ladders, man-days: 0 when a storm thrown back has lost them.
func set_ladders(work: int) -> void:
	touch()
	ladders = work
	_hold("ladders")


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


## The king's plan came with courier `courier`.
func set_plan_order(courier: int) -> void:
	touch()
	plan_order = courier
	_hold("plan_order")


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
