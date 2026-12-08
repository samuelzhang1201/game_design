class_name StateCache
extends RefCounted
## What the kernel derives from one GameState and keeps between reads: never
## saved, never read by the simulation as truth, only as a shortcut to an
## answer it could recompute (docs/architecture/KERNEL_INTERNALS.md §4).
##
## Each owner keeps its caches in a named bucket (`bucket(&"map_ownership")`).
## A state's cache belongs to that state: GameState.copy gives a copy an empty
## one; StateTx.begin shares the live state's with its `work`, and keeps it
## whatever the transaction's end. That is right only because of the one rule
## every bucket keeps: its key is everything the answer reads, or the state
## object itself. Then what `work` built is either right for the live state or
## never matched by it, after a commit or a rollback alike.

var __buckets: Dictionary = {}


## The owner's bucket, made empty on first ask. Kept by reference: write into it.
func bucket(owner: StringName) -> Dictionary:
	if not __buckets.has(owner):
		__buckets[owner] = {}
	return __buckets[owner]


## Forget one owner's caches (a change its keys do not see).
func drop(owner: StringName) -> void:
	__buckets.erase(owner)


## Forget everything.
func clear() -> void:
	__buckets.clear()


## A bucket for `state`, or a throwaway one when there is no state (a preview,
## a pack tool): the answer is computed and not kept.
static func of(state: GameState, owner: StringName) -> Dictionary:
	return state.cache.bucket(owner) if state != null else {}
