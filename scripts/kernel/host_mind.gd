class_name HostMind
extends StateRecord
## The mind of a host at war with the crown: GameState.ai_hosts[host code] (EnemyAi; a garrison's, EnemyGarrison).
## A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): read its fields, write it only
## through its methods, on the record HostMind.edit_of hands out.
##
## What it is about: `mode` (MODE_*), its target (`target_kind`, `target_id`, "" for
## none) and `think_day`, the day it last chose; `plunder`, whole gold; `parent`, the host a
## garrison came from; `kept_home`, why it never set out; `deployment`, its columns coming up
## before a town; `siege_id`, its town's record (Siege), held until the end has been told;
## `raided`, what it has had of each manor (RaidSystem); `parley_after_day`, no talks before it.
##
## Its days, -1 until they happen: `meal_due_day` and `meal_eaten_day` (EnemyHostMarch), and the
## war beats' `came_on_day`, `field_lost_day`, `beat_day` and `after_day`, with `field_held_by`,
## who kept such a field (WarBeats). `returns` is how often it has come home to set out again (EnemyMuster).
##
## The keys an old save kept here stay in `extra` until SiegeOpening.migrate takes them.

## The modes.
const MODE_ASSEMBLE := "ASSEMBLE"
const MODE_ADVANCE := "ADVANCE"
const MODE_DEPLOYING := "DEPLOYING"
const MODE_SIEGE := "SIEGE"
const MODE_RAID := "RAID"
const MODE_HOLD := "HOLD"
const MODE_RETREAT := "RETREAT"
const MODE_WITHDRAW := "WITHDRAW"
## A host that granted the crown a truce (BattleEnvoys): it camps where it stands and keeps its
## target, until the days its columns were let go for are out (`let_go_until`).
const MODE_TRUCE := "TRUCE"
## The modes in which a host's target is its own: another host counts it as
## taken (the overlap), and a host in one of them can be turned to RETREAT.
const TARGETING := [MODE_ADVANCE, MODE_DEPLOYING, MODE_SIEGE, MODE_RAID, MODE_HOLD]
## The modes of a host going home: it chooses nothing more.
const HOMEWARD := [MODE_RETREAT, MODE_WITHDRAW]

## What a target is.
const KIND_TOWN := "town"
const KIND_MANOR := "manor"
## A town of the host's own realm that the crown besieges (EnemyRelief); its id is the town's.
const KIND_RELIEF := "relief"
## The kinds whose id is a town's.
const AT_TOWNS: Array[String] = [KIND_TOWN, KIND_RELIEF]

## The day of a host that never talks with the crown again (`parley_after_day`).
const FOR_GOOD := 1 << 30

const ALWAYS: Array[String] = ["mode", "target_kind", "target_id", "think_day", "plunder"]
const SOMETIMES: Array[String] = ["parent", "kept_home", "meal_due_day", "meal_eaten_day", "deployment",
	"siege_id", "raided", "parley_after_day", "came_on_day", "field_lost_day", "field_held_by", "beat_day",
	"after_day", "returns"]

var mode := ""
var target_kind := ""
var target_id := ""
var think_day := 0
var plunder := 0
var parent := ""
var kept_home := ""
var meal_due_day := -1
var meal_eaten_day := -1
var deployment: Deployment = null
var siege_id := ""
## Manor cell (as a text) -> what the host has had of it.
var raided: Dictionary[String, Raid] = {}
var parley_after_day := -1
var came_on_day := -1
var field_lost_day := -1
var field_held_by: Array[String] = []
var beat_day := -1
var after_day := -1
## How many times it has come home to set out again (EnemyMuster), of those its doctrine counts.
var returns := 0


## A host's columns coming up before `town`: complete once one of them stands there.
class Deployment:
	extends StateRecord
	const ALWAYS: Array[String] = ["town", "started_day", "complete"]
	const SOMETIMES: Array[String] = ["completed_day"]
	var town := ""
	var started_day := 0
	var complete := false
	var completed_day := -1

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A host's raid on one manor: the days it has lived off it and the gold it has taken.
class Raid:
	extends StateRecord
	const ALWAYS: Array[String] = ["days", "taken"]
	var days := 0
	var taken := 0

	func _always() -> Array[String]:
		return ALWAYS


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Deployment.new()


static func make(in_mode: String, kind := "", id := "", day := 0, of_host := "") -> HostMind:
	var mind := HostMind.new()
	mind.mode = in_mode
	mind.target_kind = kind
	mind.target_id = id
	mind.think_day = day
	mind.parent = of_host
	return mind


static func from_dict(d: Dictionary) -> HostMind:
	var mind := HostMind.new()
	mind.read(d)
	return mind


## The mind of `host`, null for none. Read only.
static func of(state: GameState, host: String) -> HostMind:
	return state.ai_hosts.get(host)


## The mind of `host`, to be written (StateRecord.edit).
static func edit_of(state: GameState, host: String) -> HostMind:
	return edit(state.ai_hosts, host) as HostMind


# --- The hosts and their rows ---------------------------------------------------

## Every host's code, in dictionary order.
static func host_codes(state: GameState) -> Array:
	var codes: Array = state.ai_hosts.keys()
	codes.sort()
	return codes


## The regiment codes of a host's foes, in code order; [] for an unknown host.
static func regiments_of(state: GameState, host_code: String) -> Array:
	var out: Array = []
	for c: Variant in state.foes:
		if state.foes[c].host == host_code:
			out.append(String(c))
	out.sort()
	return out


## The regiment codes of a host and of the garrisons it left, in code order.
static func columns_of(state: GameState, host_code: String) -> Array[String]:
	var out: Array[String] = []
	for c: String in state.foes:
		if state.foes[c].host != "" and parent_of(state, state.foes[c].host) == host_code:
			out.append(c)
	out.sort()
	return out


## The host a garrison came from; any other host is its own.
static func parent_of(state: GameState, host: String) -> String:
	var mind := of(state, host)
	return mind.parent if mind != null and mind.parent != "" else host


## Whether `host` is the rebels' (GameState.revolt), or a garrison it left.
static func is_rebels(state: GameState, host: String) -> bool:
	return state.revolt != null and parent_of(state, host) == state.revolt.host


## The host's row of repo.raid_hosts, the rebels' by GameState.revolt, a garrison's its parent's
## (EnemyGarrison); null for none.
static func row_of(repo: DataRepository, state: GameState, host_code: String) -> RaidHost:
	var parent := parent_of(state, host_code)
	for row in repo.raid_hosts:
		if row.host_code == parent:
			return row
	return __rebel_row(repo, state.revolt) if state.revolt != null and state.revolt.host == parent else null


## The rebels' host: its camp is the town they muster at, where it gathers from the day they rose, as
## its doctrine's `muster_days` say.
static func __rebel_row(repo: DataRepository, revolt: Revolt) -> RaidHost:
	var out := RaidHost.new()
	out.host_code = revolt.host
	out.camp_day = revolt.day
	out.appear_day = revolt.day
	out.role = RaidHost.ROLE_REBEL
	if repo.burgs.has(revolt.seat):
		out.start_px = repo.burgs[revolt.seat].at
	return out


## The host's role (RaidHost.ROLE_*), "" for none.
static func role_of(repo: DataRepository, state: GameState, host_code: String) -> String:
	var row := row_of(repo, state, host_code)
	return row.role if row != null else ""


## The host's doctrine: its role's row of data/battle/ai_doctrines.csv; a blank one, which wants
## nothing, for a host with no role.
static func doctrine_of(repo: DataRepository, state: GameState, host_code: String) -> AiDoctrine:
	var known: AiDoctrine = repo.ai_doctrines.get(role_of(repo, state, host_code))
	return known if known != null else AiDoctrine.new()


## Where the host goes home to: its start point (raid_hosts.csv start_x /
## start_y, PACK px), in whole metres.
static func home_m(repo: DataRepository, state: GameState, host_code: String) -> Vector2i:
	var row := row_of(repo, state, host_code)
	return MapCoords.pack_to_metres(repo, row.start_px if row != null else Vector2.ZERO)


## The day `host` sets out, as far as is known today: its row's, or the end of its muster at the camp when
## that is later (EnemyMuster); a reserve not before its main host.
static func sets_out_on(repo: DataRepository, state: GameState, host: String) -> int:
	var day := row_of(repo, state, host).appear_day
	if state.ai_hosts[host].mode != MODE_ASSEMBLE:
		return day
	if role_of(repo, state, host) == RaidHost.ROLE_RESERVE:
		for lead in hosts_in(repo, state, RaidHost.ROLE_MAIN):
			day = maxi(day, sets_out_on(repo, state, lead))
	var since: int = state.ai_hosts[host].think_day
	var muster := doctrine_of(repo, state, host).muster_days
	return maxi(day, since + muster) if muster > 0 and since > 0 else day


## The hosts whose role is one of `roles` ("main", or several: "main|reserve"), in code order.
static func hosts_in(repo: DataRepository, state: GameState, roles: String) -> Array[String]:
	var wanted := roles.split("|")
	var out: Array[String] = []
	for h: String in host_codes(state):
		if role_of(repo, state, h) in wanted:
			out.append(h)
	return out


## The first main host (code order) out of ASSEMBLE, the one a reserve
## follows; "" when none.
static func main_host(repo: DataRepository, state: GameState) -> String:
	for h: String in host_codes(state):
		if role_of(repo, state, h) == RaidHost.ROLE_MAIN and state.ai_hosts[h].mode != MODE_ASSEMBLE:
			return h
	return ""


## Whether `code` is a column of a host that goes home. That intent makes a real retreat, never
## immunity from contact.
static func homeward(state: GameState, code: String) -> bool:
	var foe: Regiment = state.foes.get(code)
	var host := foe.host if foe != null else ""
	return host != "" and state.ai_hosts.has(host) \
		and state.ai_hosts[host].mode in HOMEWARD


# --- Its mode and target ---------------------------------------------------------

## A change of mode, told as a host_mode event {type, host, mode, why, day} in `events`: every
## change goes through here. A host that leaves a town (SIEGE, DEPLOYING) leaves its siege's record
## and its figures (Siege.leave); SiegeSystem tells the siege lifted.
static func set_mode(state: GameState, host_code: String, mode: String, why: String, events: Array) -> void:
	var mind := edit_of(state, host_code)
	var leaves := mind.mode in [MODE_DEPLOYING, MODE_SIEGE] and mode not in [MODE_DEPLOYING, MODE_SIEGE]
	if leaves:
		Siege.leave(state, host_code)
	mind.enter(mode, not leaves)
	events.append({"type": "host_mode", "host": host_code, "mode": mode, "why": why,
		"day": state.absolute_day()})


## The new mode (set_mode); one that leaves a town drops the deployment.
func enter(next: String, keeps_deployment: bool) -> void:
	touch()
	if not keeps_deployment:
		deployment = null
	mode = next


func aim(kind: String, id: String) -> void:
	touch()
	target_kind = kind
	target_id = id


func think_on(day: int) -> void:
	touch()
	think_day = day


## The target is dropped and the next choice is due at once.
func choose_again() -> void:
	touch()
	target_kind = ""
	target_id = ""
	think_day = 0


func keep_home(why: String) -> void:
	touch()
	kept_home = why


# --- Its stores and purse --------------------------------------------------------

func owe_meal(day: int) -> void:
	touch()
	meal_due_day = day


func ate(day: int) -> void:
	touch()
	meal_eaten_day = day


## `gold` more in the plunder, or less of it.
func add_plunder(gold: int) -> void:
	touch()
	plunder += gold


## A day's `gold` off manor `cell`.
func note_raid(cell: String, gold: int) -> void:
	touch()
	if not raided.has(cell):
		raided[cell] = Raid.new()
	var raid: Raid = raided[cell]
	raid.touch()
	raid.days += 1
	raid.taken += gold


# --- Before a town ---------------------------------------------------------------

func start_deployment(day: int) -> void:
	touch()
	deployment = Deployment.new()
	deployment.town = target_id
	deployment.started_day = day


func complete_deployment(day: int) -> void:
	touch()
	deployment.touch()
	deployment.complete = true
	deployment.completed_day = day


func join_siege(id: String) -> void:
	touch()
	siege_id = id


func forget_siege() -> void:
	touch()
	siege_id = ""


# --- Parleys and war beats -------------------------------------------------------

## A later day the host already keeps stands (FOR_GOOD: it never talks again).
func hold_talks_until(day: int) -> void:
	touch()
	parley_after_day = maxi(parley_after_day, day)


func came(day: int) -> void:
	touch()
	came_on_day = day


## It was beaten on `day`.
func lost_field(day: int) -> void:
	touch()
	field_lost_day = day


## It left the crown a battle's field, which `leaders` kept.
func field_was_held_by(leaders: Array[String]) -> void:
	touch()
	for person: String in leaders:
		if not person in field_held_by:
			field_held_by.append(person)
	_hold("field_held_by")


## It is home and gathers again from `day`; a `counted` time is one of those its doctrine allows.
func muster_again(day: int, counted: bool) -> void:
	aim("", "")
	think_on(day)
	returns += 1 if counted else 0


func schedule_beat(day: int) -> void:
	touch()
	beat_day = day


func schedule_aftermath(day: int) -> void:
	touch()
	after_day = day


# --- What an old save kept here --------------------------------------------------

## The saved keys of `keys` the class does not know, taken out of the mind.
func take_old(keys: Array) -> Dictionary:
	touch()
	var taken := {}
	for key: String in keys:
		if extra.has(key):
			taken[key] = extra[key]
			extra.erase(key)
	return taken


## An assault an old save had armed is owed by the deployment that replaces it.
func owe_old_assault() -> void:
	touch()
	if int(extra.get("assault", 0)) == 1:
		extra["assault_due"] = 1
	extra["assault"] = 0


## A list of unit codes a mind may carry, renamed after a unit split (MilitaryReorganization).
func set_unit_codes(codes: Variant) -> void:
	touch()
	extra["unit_codes"] = codes
