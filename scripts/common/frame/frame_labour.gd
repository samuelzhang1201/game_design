class_name FrameLabour
extends RefCounted
## What a background thread works out for a FrameJob, made whole on the main thread before it sets
## out. The main thread goes on writing the campaign meanwhile, so a labour holds what it needs of
## it as values of its own: no member of it is the session, the kernel, its state or a record of
## the state, nor something that leads there. The repository's tables it may read, as nobody
## writes them; not what the rules keep on it (DerivedCache), which asking for may write.
## tests/test_threads.gd holds the rule.


## Runs on the thread; what it returns is handed to the main thread.
func work() -> Variant:
	return null
