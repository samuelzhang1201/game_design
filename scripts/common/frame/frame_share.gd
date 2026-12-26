class_name FrameShare
extends Node
## Shares out what is left of each frame among the works (FrameWork) that can wait. GameRoot makes
## one and hands it on through the Session; it runs last of all `_process`, when the camera, the
## walking pieces and the poses, which never go through it, have had what they need.
##
## A frame has `frame_target_ms`. The share takes what is left of it, less what drawing the picture
## took the last time, and never more than `frame_share_ms`: first what is needed now, the nearest
## first, then the day, then what is made ahead. The first two get at least one step in every frame,
## however late it is, so they always end; on a late frame nothing is made ahead. After the
## first, a step begins only if one as long as the work's longest still fits. At most
## `frame_uploads` steps a frame hand something to the graphics card.

const LAST := 1000  ## its `process_priority`

## Tests: that many steps a frame instead of a time, so that nothing hangs on the machine's speed (0: by time).
var steps_a_frame := 0
var __repo: DataRepository
var __works: Array[FrameWork] = []
## When this frame's `_process` began (usec).
var __began := 0
## The views whose drawing is counted against the frame, by instance id: one freed is dropped.
var __drawn: Array[int] = []


func _init(repo: DataRepository) -> void:
	__repo = repo
	process_priority = LAST


## Has `work` done within the next frames; at once with no `share` (a tool, a preview, a test of
## one part) or with nothing to share out (`frame_share_ms` 0). Work already waiting is left as it stands.
static func soon(share: FrameShare, work: FrameWork) -> void:
	if work.pending:
		return
	work.begin()
	if not shares(share):
		work.finish()
	elif not work in share.__works:
		share.__works.append(work)


## Whether there is anything to share out. Without it soon() does all of a work at once, so what is
## only made ahead, for nobody yet, is better not handed over.
static func shares(share: FrameShare) -> bool:
	return share != null and share.__repo.bal("frame_share_ms") > 0.0


## Counts what drawing `view` takes against the frame, beside the window itself.
func count(view: Viewport) -> void:
	if not view.get_instance_id() in __drawn:
		RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
		__drawn.append(view.get_instance_id())


func _enter_tree() -> void:
	get_tree().process_frame.connect(__begin)
	count(get_viewport())


func _exit_tree() -> void:
	get_tree().process_frame.disconnect(__begin)
	for work in __works:
		work.drop()
	__works.clear()


func __begin() -> void:
	__began = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	share_out()


## One frame's steps.
func share_out() -> void:
	__give_steps()
	for work in __works:
		work.waited()


func __give_steps() -> void:
	var left_ms := __repo.bal("frame_target_ms") - float(Time.get_ticks_usec() - __began) / 1000.0 - __draw_ms()
	var until := Time.get_ticks_usec() + int(minf(left_ms, __repo.bal("frame_share_ms")) * 1000.0)
	var uploads := int(__repo.bal("frame_uploads"))
	var steps := 0
	while true:
		var work := __next(left_ms <= 0.0 and steps_a_frame == 0, uploads <= 0)
		if work == null:
			return
		var from := Time.get_ticks_usec()
		if steps > 0 and steps_a_frame == 0 and from + work.longest_usec > until:
			return
		uploads -= int(work.uploads)
		work.step()
		work.took(Time.get_ticks_usec() - from)
		steps += 1
		if steps >= steps_a_frame if steps_a_frame > 0 else Time.get_ticks_usec() >= until:
			return


## The work whose turn it is, null with none.
func __next(late: bool, no_upload: bool) -> FrameWork:
	__works.assign(__works.filter(__waits))
	var best: FrameWork = null
	for work in __works:
		if (late and work.what_for == FrameWork.For.AHEAD) or (no_upload and work.uploads) or not work.ready():
			continue
		if best == null or work.what_for < best.what_for \
				or (work.what_for == best.what_for and work.distance < best.distance):
			best = work
	return best


## Whether `work` is still to be done, for somebody.
static func __waits(work: FrameWork) -> bool:
	if work.pending and work.orphaned():
		work.drop()
	return work.pending


## The milliseconds the main thread took to draw the last picture, without any wait for the screen.
func __draw_ms() -> float:
	var ms := RenderingServer.get_frame_setup_time_cpu()
	for id: int in __drawn.duplicate():
		var view := instance_from_id(id) as Viewport
		if view == null:
			__drawn.erase(id)
		elif not view is SubViewport or (view as SubViewport).render_target_update_mode != SubViewport.UPDATE_DISABLED:
			ms += RenderingServer.viewport_get_measured_render_time_cpu(view.get_viewport_rid())
	return ms
