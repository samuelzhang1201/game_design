class_name DerivedCache
extends RefCounted
## What the kernel works out from one thing and keeps between reads: never saved, never read as
## truth, only a shortcut to an answer it could work out again (docs/architecture/KERNEL_INTERNALS.md
## §4.1). It belongs to that thing and goes with it: the repository's (`repo.derived_cache`, what
## a rule makes of the tables) or a state's (StateCache).
##
## Each owner keeps what is its own in a named bucket (`bucket(&"weather")`).
##
## Asking for a bucket may write one, so a cache is asked on the thread that made it. What a
## FrameLabour needs of the repository's it is handed when it is made, on the main thread.

var __buckets: Dictionary = {}
var __thread := OS.get_thread_caller_id()


## The owner's bucket, made empty on first ask. Kept by reference: write into it.
func bucket(owner: StringName) -> Dictionary:
	assert(__thread == OS.get_thread_caller_id(), "the cache of %s is asked on another thread" % owner)
	var kept: Variant = __buckets.get(owner)   # one look: it is asked thousands of times a month
	if kept == null:
		kept = {}
		__buckets[owner] = kept
	return kept


## Forget one owner's caches (a change its keys do not see).
func drop(owner: StringName) -> void:
	__buckets.erase(owner)


## Forget everything.
func clear() -> void:
	__buckets.clear()
