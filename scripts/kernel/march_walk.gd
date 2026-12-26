class_name MarchWalk
extends RefCounted
## How far a column came along its road, in whole metres: one stretch of it
## (`MarchRoute.walk`, `BattleTaskSystem.pursuit_walk`) or its day
## (`ArmyMarch.march_one`, `march_ahead`).

## Where it stopped.
var at := Vector2i.ZERO
## The points of its road it reached, in order.
var passed: Array = []
## The points still before it. A stretch's only.
var ahead: Array = []
## The metres it came. A day's only.
var metres := 0
## Whether the bounds of a pursuit order were watched on the way.
var limited := false
## Why such a bound stopped it, a message; "" when none did.
var stopped_by: Variant = ""
## Whether the day brought it to its end, or to a halt before a unit, which is an arrival too.
var arrived := false
## The share of the day it walks: under 1 where a foe it sees stops it on the way. A forecast's only.
var share := 1.0
## Whether its battle holds it, so that no later day of a forecast moves it.
var held := false


## The metres from `here` through the points it passed to where it stopped, rounded up.
func metres_from(here: Vector2i) -> int:
	return ceili(MarchRoute.length_from(here, passed + [at]))


## Whether a pursuit's bound stopped it.
func stopped() -> bool:
	return not Msg.is_blank(stopped_by)
