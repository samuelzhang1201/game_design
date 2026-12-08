class_name StateTx
extends RefCounted
## The one way to change GameState all-or-nothing
## (docs/architecture/ARCHITECTURE_CHANGES.md, "StateTx", "StateTx journal").
##
##     var tx := StateTx.begin(state)
##     var work := tx.work            # change this, never `state`
##     if refused: return refusal     # not committed: rolled back
##     tx.commit(["military_cohorts", "military_rosters"])
##
## `work` copies the live state's dictionary fields (GameState.copy). The typed
## tables in JOURNALED are not copied: `work` shares them with the live state,
## and every write to them is journaled here (put, drop, clear for the tables;
## UnitRoster's methods call touch before changing a roster). `work` also shares
## the live state's StateCache; an undo empties it. `commit` writes
## back the copied fields named; a shared table is already written. A
## transaction that ends without a commit (rollback(), or simply dropped: the
## journal is undone when the transaction is freed) leaves the live state as it
## was. A transaction may begin on another's `work` (nesting): its commit hands
## its journal to the outer one, which can still undo it.
##
## A what-if run that is never meant to commit takes trial(), an independent
## copy that shares nothing.

## The tables `work` shares with the live state, written only through this class.
const JOURNALED: Array[String] = ["military_cohorts", "military_rosters"]

## The open transactions' instance ids, innermost last: a journaled write goes
## to the last. Ids, not references, so a dropped transaction is freed (and
## rolls back) when its caller lets go of it.
static var __open: Array[int] = []

var live: GameState
var work: GameState
var __done := false
var __id := 0
## Undo entries, oldest first: ["put", table, key, had, old] or ["roster", roster, snapshot].
var __journal: Array = []
## The rosters already snapshotted in this transaction (instance id -> true).
var __touched: Dictionary = {}


static func begin(state: GameState) -> StateTx:
	for id: int in __open:
		var open := instance_from_id(id) as StateTx
		if open != null and is_same(open.live, state):
			# A second transaction on the same state would see the first's
			# uncommitted writes in the shared tables. End the first one.
			push_error("StateTx: began beside an open transaction on the same state")
	var tx := StateTx.new()
	tx.__id = tx.get_instance_id()
	tx.live = state
	var share: Array[String] = JOURNALED.duplicate()
	share.append("cache")   # warm reads; emptied on a rollback (__undo)
	tx.work = state.copy(share)
	__open.append(tx.__id)
	return tx


## An independent copy for a what-if run that is never committed.
static func trial(state: GameState) -> GameState:
	return state.copy()


## Write `fields` of `work` back into the live state. A transaction commits once.
func commit(fields: Array) -> void:
	assert(not __done, "StateTx: committed twice")
	__done = true
	for field: String in fields:
		var value: Variant = work.get(field)
		if not is_same(value, live.get(field)):   # a shared table is already live
			live.set(field, value)
	__close()
	var outer := __innermost()
	if outer != null:
		outer.__journal.append_array(__journal)
		outer.__touched.merge(__touched)
	if not __journal.is_empty():
		MilitaryIndex.invalidate(live)
	__journal = []


## Undo every journaled write and end the transaction. Dropping an uncommitted
## transaction does the same.
func rollback() -> void:
	if __done:
		return
	__done = true
	__undo(__journal, live, work, __id)
	__journal = []


# While a RefCounted is being freed its methods cannot be called, only its
# members read: the undo is a static function of those members.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not __done:
		__done = true
		__undo(__journal, live, work, __id)


static func __undo(journal: Array, live_state: GameState, work_state: GameState, id: int) -> void:
	var at := __open.rfind(id)
	if at >= 0:
		__open.remove_at(at)
	for i: int in range(journal.size() - 1, -1, -1):
		var e: Array = journal[i]
		if e[0] == "put":
			if e[3]:
				e[1][e[2]] = e[4]
			else:
				e[1].erase(e[2])
		else:
			(e[1] as UnitRoster).restore(e[2])
	if not journal.is_empty():
		MilitaryIndex.invalidate(live_state)
		MilitaryIndex.invalidate(work_state)
	# The cache was shared with `work`: what was built from it may describe a
	# state that never happened, journaled or not (a copied field changed).
	live_state.cache.clear()


## Store `value` under `key` in a journaled table.
static func put(table: Dictionary, key: Variant, value: Variant) -> void:
	var tx := __innermost()
	if tx != null:
		tx.__journal.append(["put", table, key, table.has(key), table.get(key)])
	table[key] = value


## Remove `key` from a journaled table.
static func drop(table: Dictionary, key: Variant) -> void:
	if not table.has(key):
		return
	var tx := __innermost()
	if tx != null:
		tx.__journal.append(["put", table, key, true, table[key]])
	table.erase(key)


## Empty a journaled table.
static func clear(table: Dictionary) -> void:
	for key: Variant in table.keys():
		drop(table, key)


## A roster is about to change (UnitRoster's write methods): keep it as it was,
## once per transaction.
static func touch(roster: UnitRoster) -> void:
	var tx := __innermost()
	if tx == null or tx.__touched.has(roster.get_instance_id()):
		return
	tx.__touched[roster.get_instance_id()] = true
	tx.__journal.append(["roster", roster, roster.clone()])


static func __innermost() -> StateTx:
	return instance_from_id(__open.back()) as StateTx if not __open.is_empty() else null


func __close() -> void:
	var at := __open.rfind(__id)
	if at >= 0:
		__open.remove_at(at)
