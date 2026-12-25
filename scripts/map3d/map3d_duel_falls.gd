class_name Map3DDuelFalls
extends RefCounted
## The fallen of the battles (Map3DDuelDriver's falling): each body plays its death and lies where it
## fell until its battle is over, then holds, fades and is freed; the men stepping up over it are held
## back until it lies (Map3DFall.age). It owns the bodies. A body takes the place of the living man he
## was and is no longer animated once he lies, so a field of bodies costs no more than the full blocks did.

var _bodies: Array[Map3DFall.Body] = []  ## the fallen
var _state: GameState  ## the game they fell in


## A body (a group child taken out by Map3DFall.step_up) falls in `wait_s` seconds, by one of its arm's
## clips for the `fallen` row (map3d_animation.csv: DEATH, in army_art's duel column), and lies until
## `battle` is over (-1: none, he only holds and fades). A front man falls by the first of them, which
## leaves his place to the man stepping up; one behind by the last, away from the man ahead of him. No DEATH
## clip: freed now, and the men stepping up do not wait. True when it lies as a body.
func fall(child: Map3DPiece, art: FigureArt, tune: Map3DDuelTune, battle := -1, wait_s := 0.0) -> bool:
	var anim: AnimationPlayer = child.build.anims[0] if not child.build.anims.is_empty() else null
	var row := tune.clips.row(Map3DSituations.FALLEN)
	var deaths: Array = art.duel.get(row.action, [])
	var clip := ""
	if is_instance_valid(anim) and not deaths.is_empty():
		clip = Map3DAnimator.clip_named(anim, String(deaths[0] if child.figure.fell_ahead else deaths[-1]))
	if clip == "":
		child.build.node.queue_free()
		return false
	Map3DAnimator.by_hand(anim, false)  # he is no piece's any more
	anim.set_meta("duel", true)  # nothing else plays a body
	anim.set_meta("fallen", true)  # nor does a release give it back its piece's action
	var body := Map3DFall.Body.new(child, anim.get_animation(clip).length)
	body.clip = clip
	body.blend_s = row.blend_s
	body.fight = battle
	body.t = -wait_s
	body.yaw = child.build.node.rotation.y
	body.spot = child.build.node.position
	var lying := __lying_at(body)
	body.fan = Map3DFall.turn_of(lying, tune.fall.fan)
	body.aside = child.build.node.basis.x * child.build.height_m * tune.fall.aside_h * (1.0 if lying % 2 == 0 else -1.0)
	_bodies.append(body)
	if wait_s <= 0.0:
		__drop(body)
	return true


## How many lie already where `body` falls: within half his height of it.
func __lying_at(body: Map3DFall.Body) -> int:
	var near := body.child.build.height_m * body.child.build.node.scale.y / 2.0
	return _bodies.filter(func(other: Map3DFall.Body) -> bool: return other.spot.distance_to(body.spot) < near).size()


func __drop(body: Map3DFall.Body) -> void:
	var anim: AnimationPlayer = body.child.build.anims[0]
	Map3DClipChain.stop(anim)
	anim.speed_scale = 1.0
	Map3DAnimator.play_at(anim, body.clip, body.blend_s, 0.0)
	body.down = true


func none() -> bool: return _bodies.is_empty()  ## no body lies on any field


## The battles as `state` has them: a body whose battle is over is let go, one of another game is gone.
func watch(state: GameState) -> void:
	if not is_same(state, _state):
		_state = state
		for body in _bodies:
			if is_instance_valid(body.child.build.node):
				body.child.build.node.queue_free()
		_bodies.clear()
	for body in _bodies:
		if body.fight >= 0 and BattleSystem.battle_by_id(state, body.fight) == null:
			body.fight = -1
			body.over_t = body.t


## One frame: each body's clock runs on, holding back the men stepping up; one that lies still is not
## animated any more; one whose battle is over fades.
func step(delta: float, running: bool, tune: Map3DDuelTune) -> void:
	for body: Map3DFall.Body in _bodies.duplicate():
		var child := body.child
		if not is_instance_valid(child.build.node):
			_bodies.erase(body)  # freed with its piece
			continue
		var anim: AnimationPlayer = child.build.anims[0]
		if not body.still:
			anim.speed_scale = 1.0 if running else 0.0
		if not running:
			continue
		Map3DFall.age(body, delta)  # its clock; it holds back the men stepping up
		if body.t >= 0.0 and not body.down:
			__drop(body)
		if body.down and not body.still:
			var share := smoothstep(0.0, body.clip_s, body.t)
			child.build.node.rotation.y = body.yaw + body.fan * share
			child.build.node.position = body.spot + body.aside * share
			if body.t >= body.clip_s:
				body.still = true
				Map3DAnimator.play_at(anim, body.clip, 0.0, body.clip_s)
				anim.pause()
		if body.fight >= 0:
			continue
		var a := Map3DFall.alpha(body.t - maxf(body.clip_s, body.over_t), tune.fall.hold_s, tune.fall.fade_s)
		Map3DCourierRide.fade(child.build.node, a)
		if a <= 0.0:
			child.build.node.queue_free()
			_bodies.erase(body)


## The bodies that lie on the map now (tests, evidence).
func bodies() -> Array[Map3DFall.Body]: return _bodies
