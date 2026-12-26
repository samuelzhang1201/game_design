class_name FrameWork
extends RefCounted
## One piece of work that need not be done in the frame that finds it: FrameShare gives it a step now
## and then. Whoever has the work makes one, keeps it, and hands it to FrameShare.soon each time
## there is something to do; what is left to do is the owner's own list, not kept here.

## What it is for, in the order FrameShare serves it.
enum For {
	NOW,  ## what the player looks at is waiting for it
	DAY,  ## a day has ended and its picture follows
	AHEAD,  ## made before anybody asks: never on a frame that is late
}

var what_for: For
## Each step hands something to the graphics card (a texture, letters) whose price falls due only
## when the frame is drawn: counted, as the step's own time does not show it.
var uploads := false
## Its first step comes a frame after the one that handed it over: for work a frame finds that is
## heavy already, such as one in which the camera leaps.
var from_next := false
## How far off it is, the nearest first among works of one kind.
var distance := 0.0
## Whether it was handed over and is not done yet.
var pending: bool:
	get: return __pending
var __pending := false
## The longest step of this time and of the time before (usec): what the next one may take.
var longest_usec: int:
	get: return maxi(__longest, __longest_before)
var __longest := 0
var __longest_before := 0
var __step: Callable
var __new := false  ## no frame has been shared out since it was handed over


## `step` does a little of the work and returns whether that was the last of it. It is a method of
## the owner, never a lambda: a lambda goes on calling itself valid once its owner is freed (orphaned).
func _init(p_what_for: For, step: Callable, p_uploads := false) -> void:
	what_for = p_what_for
	__step = step
	uploads = p_uploads


## Taken in by FrameShare.soon.
func begin() -> void:
	__pending = true
	__new = true
	__longest_before = __longest
	__longest = 0


## Whether a step would do anything now.
func ready() -> bool:
	return not (from_next and __new)


## Whether nobody is left to do it for: its owner was freed.
func orphaned() -> bool:
	return not __step.is_valid()


## Does a little; true when that was the last.
func step() -> bool:
	if __step.call():
		__pending = false
	return not __pending


## A frame has been shared out, FrameShare says.
func waited() -> void:
	__new = false


## A step has taken `usec`, FrameShare says.
func took(usec: int) -> void:
	__longest = maxi(__longest, usec)


## Does what is left of it in this frame, for somebody who cannot wait.
func finish() -> void:
	while __pending:
		step()


## Gives it up.
func drop() -> void:
	__pending = false
