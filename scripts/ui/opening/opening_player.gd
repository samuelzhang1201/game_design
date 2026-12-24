class_name OpeningPlayer
extends Control
## Plays the opening (OpeningFilm) before a new reign is laid, over the title. The screen
## goes to black, each shot is shown by the class of its kind (OpeningShotKind: a shot on the
## 3D map by OpeningMapShot, on the title's living map; a still cut into layers by
## OpeningLayerShot, on the player's own stage), and the black stays until the flow has laid
## the reign's first screen and calls `leave`. One key skips it whole, from its first
## moment. The flow makes it and awaits `play` (GameRoot.begin_new_reign); its look is
## scenes/screens/opening_player.tscn, its timings data/screens/opening.

## The last shot is over, or the opening was skipped: the screen is black.
signal finished

enum Phase { IDLE, TO_BLACK, SETTLE, SHOT, DONE }

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of).
var session: Session
var __film: OpeningFilm
var __realm: TitleRealm       ## whose living map the map shots are drawn on; null with none
var __map: Map3DView          ## that map while it is lent
var __phase := Phase.IDLE
var __at := -1                ## the shot that plays, by its place in the film
var __t := 0.0                ## seconds into the phase
var __frames := 0             ## frames left of a shot's wait in the black
var __map_shot := OpeningMapShot.new()
var __layer_shot := OpeningLayerShot.new()
var __showing: OpeningShotKind   ## what draws the shot that plays; null between shots
var __fields: Dictionary = {}  ## field -> the reign staged for it, made once for all its shots
@onready var __stage: Control = $Stage
@onready var __black: ColorRect = $Black
@onready var __skip: Label = $Skip


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	visible = false
	set_process(false)


## Plays `film`, its map shots on `realm`'s living map (null: there is none). Returns when
## the last shot is over or the opening was skipped, the screen black; at once, with nothing
## shown, when no shot of it can be shown.
func play(film: OpeningFilm, realm: TitleRealm) -> void:
	__film = film
	__realm = realm
	__map = realm.lend() if realm != null else null
	if not film.shots.any(shows):
		__give_back()
		return
	visible = true
	__black.modulate.a = 0.0
	__phase = Phase.TO_BLACK
	__t = 0.0
	set_process(true)
	await finished


## Whether `shot` can be shown now: a shot on the map needs the title's living map, a
## layered shot its pictures.
func shows(shot: OpeningFilm.Shot) -> bool:
	match shot.kind:
		OpeningFilm.KIND_MAP:
			return __map != null
		OpeningFilm.KIND_LAYERS:
			return OpeningLayerShot.complete(shot)
	return false


## Whether a shot is on the screen or the opening is on its way to one.
func playing() -> bool:
	return __phase in [Phase.TO_BLACK, Phase.SETTLE, Phase.SHOT]


## The shot that plays, by its place in the film; -1 when none does (on the way to black
## before the first, and once the opening is over).
func shot_index() -> int:
	return __at if __phase in [Phase.SETTLE, Phase.SHOT] else -1


## Ends the opening at once: black, and `finished`.
func skip() -> void:
	if not playing():
		return
	__end_shot()
	__finish()


## The reign's first screen is laid under the black: the black lifts off it, and the
## player is gone.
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
		Phase.SETTLE:
			__frames -= 1
			if __frames <= 0:
				__phase = Phase.SHOT
				__t = 0.0
		Phase.SHOT:
			__t += delta
			var shot := __film.shots[__at]
			__showing.frame(shot, __t)
			__black.modulate.a = shot.black_at(__t)
			if __t >= shot.seconds:
				__end_shot()
				__next_shot()


## One key ends it: Esc, Enter or Space.
func _input(event: InputEvent) -> void:
	if playing() and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept")):
		get_viewport().set_input_as_handled()
		skip()


## The next shot that can be shown begins in the black, where it waits
## `opening_settle_frames` for its picture to stand; after the last, the opening is over.
func __next_shot() -> void:
	__black.modulate.a = 1.0
	while true:
		__at += 1
		if __at >= __film.shots.size():
			__finish()
			return
		if __begin(__film.shots[__at]):
			__phase = Phase.SETTLE
			__frames = int(session.kernel.data.bal("opening_settle_frames"))
			return


## Puts `shot` on the screen at its first moment; false when it cannot be shown.
func __begin(shot: OpeningFilm.Shot) -> bool:
	if not shows(shot):
		return false
	if shot.kind == OpeningFilm.KIND_LAYERS:
		if __layer_shot.begin(__stage, session.kernel.data, shot):
			__showing = __layer_shot
		return __showing != null
	if not __fields.has(shot.field):
		__fields[shot.field] = session.kernel.staged_field(shot.field)
	if __map_shot.begin(__map, session.kernel.data, __fields[shot.field], shot):
		__showing = __map_shot
	return __showing != null


## Takes the shot that plays off the screen.
func __end_shot() -> void:
	if __showing != null:
		__showing.end()
	__showing = null


func __finish() -> void:
	__phase = Phase.DONE
	__black.modulate.a = 1.0
	set_process(false)
	__give_back()
	finished.emit()


## The title has its map again.
func __give_back() -> void:
	if __map != null:
		__realm.take_back()
	__map = null
