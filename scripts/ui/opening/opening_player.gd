class_name OpeningPlayer
extends Control
## Plays the opening (OpeningFilm) before a new reign is laid, over the title. The screen goes
## to black, each shot is drawn on the player's stage (OpeningLayerShot), and the black stays
## until the flow has laid the reign's first screen and calls `leave`. One key skips it whole,
## from its first moment. The flow makes it and awaits `play` (GameRoot.begin_new_reign); its
## look is scenes/screens/opening_player.tscn, its timings data/screens/opening.

## The last shot is over, or the opening was skipped: the screen is black.
signal finished

enum Phase { IDLE, TO_BLACK, SHOT, DONE }

## This view's session: the nearest provider above it, found once as the view enters the tree
## (Session.of).
var session: Session
var __film: OpeningFilm
var __phase := Phase.IDLE
var __at := -1           ## the shot that plays, by its place in the film
var __t := 0.0           ## seconds into the phase
var __laid := false      ## the shot was laid in the frame just gone
var __shows: OpeningLayerShot
@onready var __stage: Control = $Stage
@onready var __black: ColorRect = $Black
@onready var __skip: Label = $Skip


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	visible = false
	set_process(false)


## Plays `film`. Returns when the last shot is over or the opening was skipped, the screen
## black; at once, with nothing shown, for a film of no shots.
func play(film: OpeningFilm) -> void:
	if film.shots.is_empty():
		return
	__film = film
	__shows = OpeningLayerShot.new(__stage, session.kernel.data)
	__shows.fetch(film.shots[0])
	visible = true
	__black.modulate.a = 0.0
	__phase = Phase.TO_BLACK
	__t = 0.0
	set_process(true)
	await finished


## Whether a shot is on the screen or the opening is on its way to one.
func playing() -> bool:
	return __phase in [Phase.TO_BLACK, Phase.SHOT]


## The shot that plays, by its place in the film; -1 when none does (on the way to black
## before the first, and once the opening is over).
func shot_index() -> int:
	return __at if __phase == Phase.SHOT else -1


## Ends the opening at once: black, and `finished`.
func skip() -> void:
	if playing():
		__finish()


## The reign's first screen is laid under the black: the black lifts off it, and the player is
## gone.
func leave() -> void:
	if not visible:
		queue_free()
		return
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	__skip.visible = false
	var lift := create_tween()
	lift.tween_property(__black, "modulate:a", 0.0, session.kernel.data.bal("opening_black_s"))
	lift.finished.connect(queue_free)


func _process(delta: float) -> void:
	match __phase:
		Phase.TO_BLACK:
			__t += delta
			var black_s := session.kernel.data.bal("opening_black_s")
			__black.modulate.a = 1.0 if black_s <= 0.0 else minf(__t / black_s, 1.0)
			if __black.modulate.a >= 1.0:
				__next_shot()
		Phase.SHOT:
			__step_shot(delta)


## The frame that laid a shot is a long one (its pictures go to the graphics card), and the
## screen was black in it: the shot's time begins after it.
func __step_shot(delta: float) -> void:
	if __laid:
		__laid = false
		return
	__t += delta
	var shot := __film.shots[__at]
	__shows.frame(__t)
	__black.modulate.a = shot.black_at(__t)
	if __t >= shot.seconds:
		__shows.end()
		__next_shot()


## One key ends it: Esc, Enter or Space.
func _input(event: InputEvent) -> void:
	if playing() and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept")):
		get_viewport().set_input_as_handled()
		skip()


## The next shot begins, in the black, and the pictures of the one after it are read
## meanwhile; after the last, the opening is over.
func __next_shot() -> void:
	__black.modulate.a = 1.0
	__at += 1
	while __at < __film.shots.size() and not __shows.begin(__film.shots[__at]):
		__at += 1
	if __at >= __film.shots.size():
		__finish()
		return
	if __at + 1 < __film.shots.size():
		__shows.fetch(__film.shots[__at + 1])
	__phase = Phase.SHOT
	__t = 0.0
	__laid = true


func __finish() -> void:
	__shows.end()
	__shows.drop()
	__phase = Phase.DONE
	__black.modulate.a = 1.0
	set_process(false)
	finished.emit()
