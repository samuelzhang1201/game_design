class_name StateTx
extends RefCounted
## The one way to change GameState all-or-nothing
## (docs/architecture/KERNEL_INTERNALS.md §5).
##
##     var tx := StateTx.begin(state)
##     var work := tx.work            # change this, never `state`
##     if refused: return refusal     # not committed: `state` is as it was
##     tx.commit(["military_events", "metrics"])
##
## `work` is GameState.copy: its own dictionaries, and its own tables of the records it shares
## with the live state. A shared record is never written: a writer takes its own through
## StateRecord.edit. So letting `work` go undoes everything, and a commit puts work's fields
## in the live state's place. `work` also shares the live state's StateCache: every bucket is
## keyed by what it reads (or by the state object), so what `work` built is right or
## unreachable whatever the end. A transaction may begin on another's `work` (nesting): its
## commit changes that work alone.
##
## A what-if run that is never meant to commit takes trial().

## On in the test suite: a transaction that ends finds every record it shared as it was.
static var check_shared := false

var live: GameState
var work: GameState
var __done := false
## The live state's `commits` as this one began.
var __at := 0
## With check_shared: each shared record -> its fingerprint as the transaction began.
var __began: Dictionary = {}


static func begin(state: GameState) -> StateTx:
	var tx := StateTx.new()
	tx.live = state
	tx.__at = state.commits
	tx.work = state.copy()
	tx.work.cache = state.cache   # warm reads; kept whatever the end (StateCache)
	if check_shared:
		for field in GameState.RECORDS:
			for record: StateRecord in StateRecord.records_in(state.get(field)):
				tx.__began[record] = record.fingerprint()
	return tx


## An independent copy for a what-if run that is never committed.
static func trial(state: GameState) -> GameState:
	return state.copy()


## Put `fields` of `work`, and every record it wrote, into the live state. A transaction
## commits once.
func commit(fields: Array) -> void:
	assert(not __done, "StateTx: committed twice")
	__end()
	if live.commits != __at:
		# its work was copied before the other's writes and would undo them
		push_error("StateTx: another transaction on the same state was committed since this one began")
	live.commits += 1
	for field: String in fields:
		live.set(field, work.get(field))
	for field in GameState.RECORDS:
		if work.get(field) != live.get(field):   # compared record by record, by identity
			live.set(field, work.get(field))
			if field == "military_cohorts":
				live.military_index = work.military_index   # built on the table that moved


## Let the work go. Dropping an uncommitted transaction does the same.
func rollback() -> void:
	if not __done:
		__end()


func __end() -> void:
	__done = true
	for name in changed(__began):
		push_error("StateTx: a %s that the live state shares was written (StateRecord.edit)" % name)


## The classes of the records in `began` (record -> its fingerprint then) that have changed.
static func changed(began: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for record: StateRecord in began:
		if record.fingerprint() != began[record]:
			out.append(String((record.get_script() as Script).get_global_name()))
	return out
