class_name FrameJob
extends FrameWork
## A FrameWork whose labour a background thread does: it starts when it is handed over, and its one
## step, once the thread is done, takes what it made. The labour runs beside the main thread, so it
## may touch only what nobody else changes meanwhile, and never the scene tree.

## What the thread hands back.
class __Box:
	var made: Variant


var __labour: Callable
var __take: Callable
var __what: String
var __box: __Box
var __task := -1


## `labour() -> Variant` runs on the thread, `take(made)` on the main thread. `what` names the job
## for the engine's debugger.
func _init(p_what_for: For, labour: Callable, take: Callable, what := "", p_uploads := false) -> void:
	super(p_what_for, Callable(), p_uploads)
	__labour = labour
	__take = take
	__what = what


func begin() -> void:
	super()
	var box := __Box.new()
	var labour := __labour
	__box = box
	__task = WorkerThreadPool.add_task(func() -> void: box.made = labour.call(), false, __what)


func ready() -> bool:
	return __task >= 0 and WorkerThreadPool.is_task_completed(__task)


## Only once the thread is done: nobody waits for one that is not.
func orphaned() -> bool:
	return not __take.is_valid() and ready()


## Takes what the thread made, waiting for it if it is not done.
func step() -> bool:
	var box := __box
	drop()
	__take.call(box.made)
	return not pending


## Lets go of the thread, once it is done, and of what it made.
func drop() -> void:
	super()
	if __task >= 0:
		WorkerThreadPool.wait_for_task_completion(__task)
	__task = -1
	__box = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and __task >= 0:
		WorkerThreadPool.wait_for_task_completion(__task)
