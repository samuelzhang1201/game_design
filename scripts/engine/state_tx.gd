class_name StateTx
extends RefCounted
## The one way to change GameState all-or-nothing, or to try something on it
## and look at the result (docs/architecture/ARCHITECTURE_CHANGES.md, "StateTx").
##
##     var tx := StateTx.begin(state)
##     var work := tx.work            # change this, never `state`
##     if refused: return refusal     # not committed: `state` is untouched
##     tx.commit(["military_cohorts", "military_rosters"])
##
## `work` is an independent copy of the live state (GameState.copy). `commit`
## writes back the fields named, and only those; a transaction that is never
## committed changes nothing, so a what-if run (a review, a trial) simply does
## not commit. A transaction may begin on another's `work` (nesting).
##
## Today every transaction copies the whole state. Tables that become typed
## will record undo entries here instead of being copied (#490, M7); callers
## do not change when that happens.

var live: GameState
var work: GameState
var __done := false


static func begin(state: GameState) -> StateTx:
	var tx := StateTx.new()
	tx.live = state
	tx.work = state.copy()
	return tx


## Write `fields` of `work` back into the live state. A transaction commits once.
func commit(fields: Array) -> void:
	assert(not __done, "StateTx: committed twice")
	__done = true
	for field: String in fields:
		live.set(field, work.get(field))
