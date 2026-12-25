class_name Map3DMarchPhase
extends RefCounted
## A MARCH clip's distance-to-phase map (a
## measured atlas is tools/units3d/data/cavalry_march_phase.json): F(z) = floor(z) * S + f(frac(z)), f piecewise linear
## through the knots (phase, model metres) of army_art.csv `phase_map`, f(0) = 0,
## f(1) = S, strictly increasing. Where a constant stride_m would slide a planted hoof,
## the map plays each part of the clip at the
## travel its native hooves actually carry. No installed arm names a `phase_map`. Pure; no clock, no autoload.


## Model metres one loop carries the piece (S).
static func loop_m(knots: PackedFloat64Array) -> float:
	return knots[knots.size() - 1]


## F(z): model metres from phase 0 of loop 0 to unwrapped phase z.
static func distance_at(knots: PackedFloat64Array, z: float) -> float:
	var loops := floorf(z)
	var p := z - loops
	var i := _segment(knots, p)
	return loops * loop_m(knots) + knots[i + 1] \
		+ (p - knots[i]) * (knots[i + 3] - knots[i + 1]) / (knots[i + 2] - knots[i])


## F^-1(F(z0) + d): the unwrapped phase reached `d` (>= 0) model metres on from z0.
static func phase_after(knots: PackedFloat64Array, z0: float, d: float) -> float:
	var s := loop_m(knots)
	var target := distance_at(knots, z0) + maxf(d, 0.0)
	var loops := floorf(target / s)
	var rest := target - loops * s
	var i := 0
	while i < knots.size() - 4 and knots[i + 3] <= rest:
		i += 2
	return loops + knots[i] + (rest - knots[i + 1]) * (knots[i + 2] - knots[i]) / (knots[i + 3] - knots[i + 1])


## The AnimationPlayer speed_scale that carries a figure now at clip phase `p` (0..1)
## over the next `dt` seconds through the phases `model_speed` (model m/s) walks it:
## the exact secant of the map over that step, so a frame crossing knots (or loops)
## keeps its hooves. `clip_s` is the clip's length. With no step (dt 0, e.g. a
## step(0.0) refresh) it is the loop's mean rate: the local slope of a near-flat
## segment (the atlas's 0.75..0.76) would be ~1e9 and fling the clip.
static func rate(knots: PackedFloat64Array, p: float, model_speed: float, dt: float,
		clip_s: float) -> float:
	if model_speed <= 0.0:
		return 0.0
	if dt <= 0.0:
		return model_speed * clip_s / loop_m(knots)
	return (phase_after(knots, p, model_speed * dt) - p) * clip_s / dt


## The flat index of the knot starting the segment holding phase p (half-open: a
## knot starts its segment).
static func _segment(knots: PackedFloat64Array, p: float) -> int:
	var i := 0
	while i < knots.size() - 4 and knots[i + 2] <= p:
		i += 2
	return i
