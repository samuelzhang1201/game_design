class_name Map3DFeed
extends RefCounted
## What a 3D map's screen hands its view (a view reads no session; MapScreen.feed_from,
## the title): the reign, the clock's speed, the share of the day run, the kernel's
## revision and whether a day is part-way through,
## each a Callable, and the frame's share (FrameShare), kept until the world loads and then set on its context's Map3DGameView.
## Fed nothing, the view draws no reign on a paused clock.

var state_fn: Callable = func() -> GameState: return null
var clock_fn: Callable = func() -> int: return 0
var day_fn: Callable = func() -> float: return 0.0
var settling_fn: Callable = func() -> bool: return false
var share: FrameShare = null  ## null: what could wait is done at once
var revision_fn := Callable()  ## unset: no kernel behind the state (Map3DGameView.revision_fn)


## The screen's Callables; an invalid one leaves the one before (the state is always taken).
func take(state: Callable, clock := Callable(), day := Callable(), revision := Callable(),
		settling := Callable(), p_share: FrameShare = null) -> void:
	state_fn = state
	if clock.is_valid():
		clock_fn = clock
	if day.is_valid():
		day_fn = day
	if revision.is_valid():
		revision_fn = revision
	if settling.is_valid():
		settling_fn = settling
	if p_share != null:
		share = p_share


## Set on `ctx`, the context the view's layers read.
func apply(ctx: Map3DContext) -> void:
	ctx.game.state_fn = state_fn
	ctx.game.clock_fn = clock_fn
	ctx.game.day_fn = day_fn
	ctx.game.revision_fn = revision_fn
	ctx.game.settling_fn = settling_fn
	ctx.share = share
	if share != null and ctx.cam.viewport != null:
		share.count(ctx.cam.viewport)
