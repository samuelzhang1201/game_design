class_name Map3DDuelRider
extends RefCounted
## One champion of the duel before a battle (Map3DDuelShow): his figure, what it can do, and the
## duel laid out for him: where he stands when, and what he plays from when. The show makes two,
## lays both out when the duel begins, and poses them each frame.

## A place he has reached at a moment, ridden to from the one before.
class Stop:
	var at := 0.0  ## seconds into the duel
	var xz := Vector2.ZERO
	var wheel := false  ## ridden to turning about, not faced


## A clip he plays from a moment.
class Act:
	var at := 0.0
	var clip := ""
	var held := false  ## he stays on its last frame
	var rate := 1.0  ## times the clip's own speed


## Where he is at a moment.
class Place:
	var xz := Vector2.ZERO
	var velocity := Vector2.ZERO  ## world metres a second

	func _init(p_xz: Vector2, p_velocity := Vector2.ZERO) -> void:
		xz = p_xz
		velocity = p_velocity


const __STILL_M := 0.001  ## two stops nearer than this are a halt

var piece: Map3DPiece
var anim: AnimationPlayer  ## null for a model with no clips
var duellist: Map3DDuellist  ## he, as a duellist of the front ranks is
var scale := 1.0
var length := 0.0  ## his horse's, as drawn, world metres
var width := 0.0
var gallop := 0.0  ## world metres a second
var walk := 0.0
var skeleton: Skeleton3D
var bones: Map3DRiderFall.Bones  ## what of it is the rider's
var look: Map3DCourierRide.Fading

var stops: Array[Stop] = []  ## in time order
var acts: Array[Act] = []  ## in time order
var walks_at := INF  ## from when he rides at a walk: a prisoner led away, and his captor
var still_at := INF  ## from when he turns no more
var thrown_at := INF  ## when he is thrown from the saddle
var fades_at := INF

var playing := ""  ## the action he plays now
var playing_at := -1.0  ## when it began, below 0 for a gait or a stand


## He stands at `xz` at `t`, ridden to from his last stop; a `wheel` is ridden turning about.
func ride_to(t: float, xz: Vector2, wheel := false) -> void:
	var stop := Stop.new()
	stop.at = t
	stop.xz = xz
	stop.wheel = wheel
	stops.append(stop)


## He plays `clip` from `t`, at `rate` times its own speed; a `held` one stays on its last frame.
func act(t: float, clip: String, held := false, rate := 1.0) -> void:
	var out := Act.new()
	out.at = t
	out.clip = clip
	out.held = held
	out.rate = rate
	acts.append(out)


## Where he stops last.
func last_xz() -> Vector2:
	return stops[-1].xz


## The seconds `clip` lasts, 0 when his model has none.
func clip_s(clip: String) -> float:
	var named := Map3DAnimator.clip_named(anim, clip) if anim != null else ""
	return anim.get_animation(named).length if named != "" else 0.0


## The act under way at `t` (a held one for good), null for none.
func act_at(t: float) -> Act:
	var out: Act = null
	for one: Act in acts:
		if one.at <= t and (one.held or t < one.at + clip_s(one.clip) / one.rate):
			out = one
	return out


## Where he is at `t`: along his stops, halted before the first and after the last.
func place(t: float) -> Place:
	for i in range(1, stops.size()):
		var to := stops[i]
		if t < to.at:
			var from := stops[i - 1]
			var dt := to.at - from.at
			if dt <= 0.0:
				return Place.new(to.xz)
			return Place.new(from.xz.lerp(to.xz, clampf((t - from.at) / dt, 0.0, 1.0)), (to.xz - from.xz) / dt)
	return Place.new(last_xz())


## The yaw he stands at at `t`: riding, his way; halted (or wheeling about), the way he last rode,
## turned through the last `turn_s` of the halt to the way he rides next.
func yaw(t: float, turn_s: float) -> float:
	var before := Vector2.ZERO  # the way he last rode, and when he halted
	var halted := 0.0
	var next := Vector2.ZERO  # the way he rides next, and when he sets off
	var sets_off := INF
	for i in range(1, stops.size()):
		var way := stops[i].xz - stops[i - 1].xz
		if way.length() <= __STILL_M or stops[i].wheel:
			continue
		if stops[i].at <= t:
			before = way
			halted = stops[i].at
		elif stops[i - 1].at <= t:
			return Map3DUnits.facing_yaw(way)
		else:
			next = way
			sets_off = stops[i - 1].at
			break
	var from := Map3DUnits.facing_yaw(before if before != Vector2.ZERO else next)
	if next == Vector2.ZERO:
		return from
	var turn := minf(turn_s, sets_off - halted)
	return lerp_angle(from, Map3DUnits.facing_yaw(next), clampf(1.0 - (sets_off - t) / maxf(turn, 0.0001), 0.0, 1.0))
