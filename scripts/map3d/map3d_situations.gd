class_name Map3DSituations
extends RefCounted
## What a figure on the 3D map is doing, as situation codes (#739, layer 2).
## A resolver reads the kernel's state and the battle's projection and says
## which situations hold; `map3d_animation.csv` says which clip each plays, and
## Map3DAnimator.pick takes the one of highest priority that has a row. Logic
## that needs code (a duel's schedule, a fall's timing, a step's rate) stays
## code and only says which situation it is in.
##
## Every code a resolver can emit is listed here; `test_map3d_animation_table`
## checks the table against this list both ways.

## A regiment's piece (regiment).
const MARCHING := "marching"
const GARRISONED := "garrisoned"
const STANDBY := "standby"
## The battle projection's action for a regiment (`map_units`), lower-cased.
const BATTLE_PREFIX := "battle_"
const BATTLE := ["battle_attack", "battle_defend", "battle_garrison", "battle_march"]
## A stance the regiment stands under (battle_stances.csv); a row is optional:
## a stance without one plays its order's clip.
const STANCE_PREFIX := "stance_"
## One figure of a battle group, or a duellist, finding its place (figure).
const FIGURE_STEPPING := "figure_stepping"
const FIGURE_HALTED := "figure_halted"
## An archer group's figure (volley) and one an arrow strikes.
const VOLLEY_LOOSE := "volley_loose"
const VOLLEY_AIM := "volley_aim"
const ARROW_STRUCK := "arrow_struck"
## A figure taken out of its group.
const FALLEN := "fallen"

## The codes every table needs a row for (a stance's row is optional).
const REQUIRED := [MARCHING, GARRISONED, STANDBY, FIGURE_STEPPING, FIGURE_HALTED,
	VOLLEY_LOOSE, VOLLEY_AIM, ARROW_STRUCK, FALLEN] + BATTLE


## Whether `situation` is one a resolver can emit (`stances`: battle_stances' ids).
static func known(situation: String, stances: Array) -> bool:
	if situation in REQUIRED:
		return true
	return situation.begins_with(STANCE_PREFIX) and situation.trim_prefix(STANCE_PREFIX) in stances


## A regiment's piece: it walks (`walking`, while the clock runs, or easing
## in); the battle projection's `battle_action` for it ("" outside a battle);
## its stance; its standing order. A stance's standing clip never applies
## under a march order.
static func regiment(walking: bool, order: String, stance: String, battle_action: String) -> Array:
	var out: Array = []
	if walking:
		out.append(MARCHING)
	if battle_action != "":
		out.append(BATTLE_PREFIX + battle_action.to_lower())
	if stance != "" and order != ArmySystem.ORDER_MARCH:
		out.append(STANCE_PREFIX + stance)
	out.append(GARRISONED if order == ArmySystem.ORDER_GARRISON else STANDBY)
	return out


## A battle figure finding its place: stepping at `rate` (its ground over its
## stride), or held, or too slow to show a step.
static func figure(walking: bool, rate: float) -> String:
	return FIGURE_STEPPING if walking and absf(rate) >= 0.05 else FIGURE_HALTED


## An archer group's figure: loosing while its regiment fires, else aiming.
static func volley(fires: bool) -> String:
	return VOLLEY_LOOSE if fires else VOLLEY_AIM
