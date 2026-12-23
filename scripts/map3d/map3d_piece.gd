class_name Map3DPiece
extends RefCounted
## A unit's piece on the 3D map: its build and one part for each file that keeps
## state on it. Each part is written only by its owner's functions; other files
## read its fields or call its owner (docs/architecture/MAP3D.md). The king's
## figure and a battle group's figure are pieces too. View-only: nothing reaches
## the kernel.

## What the piece is (Map3DPieceBuild): made once, only read after.
var build: Map3DPieceBuild
## Where it stands on the ground. Owner: Map3DUnitWalk.seat, Map3DUnitRig.seat and plant.
var seat := Seat.new()
## The clip its figures play. Owner: Map3DUnitAction (Map3DUnitRig.play_piece).
var clip := Clip.new()
## Its march's pace and its figures' trail. Owner: Map3DUnitRig.
var lag := Lag.new()
## A standing turn being stepped; null when none. Owner: Map3DUnitTurn.
var turn: Turn
## Its men walking in out of a battle; null when none. Owner: Map3DRally.
var rally: Rally
## A battle piece's groups and their walks' clock; null for an ordinary piece. Owner: Map3DBattleGroups.
var battle: Battle
## A battle group's figure: its walk, its turn in place, its duel steps; null otherwise.
var figure: Figure
## What the glow, the dress and the signals last drew it with: each file's own.
var looks := Looks.new()


func _init(p_build: Map3DPieceBuild = null) -> void:
	build = p_build if p_build != null else Map3DPieceBuild.new()


## Its root node (the build's).
func node() -> Node3D: return build.node
## Whether it is a battle piece.
func in_battle() -> bool: return battle != null
## Its figures' height as drawn, model metres: a battle piece's this frame (Map3DBattleGroups.place), else its build's.
func height_m() -> float: return battle.height_m if battle != null else build.height_m
## Its figures' rest half extents as drawn, the same way.
func extent() -> Vector2: return battle.extent if battle != null else build.extent


class Seat:
	var key: Array = []  ## [xz, yaw, k] it was last seated at: a pan moves none of it
	var camp_scale := 0.0  ## its scale at the camera's zoom; 0 before its first seating
	var ground := Vector3.ZERO  ## where its root stands
	var lift := 0.0  ## how far over its seat


class Clip:
	var action := ""  ## the action its figures play ("" none yet)
	var blend_s := 0.0  ## its map3d_animation.csv row's blend
	var settling := false  ## a halt held to its next footfall (Map3DUnitSettle, the action's own part)


class Lag:
	var lags: Array = []  ## each figure's trail behind its slot, Vector3; [] before it first moved
	var taus: Array = []  ## each figure's hashed lag time, float
	var vmax := 0.0  ## the fastest walk its trail follows
	var lagging := false  ## a figure still trails, or the piece moved this frame
	var pace_key: Array = []  ## [pace, walking] its rates were last set for
	var running := true  ## its players run (off screen they are stopped: Map3DUnits.show_piece)


class Turn:
	var from := 0.0  ## the yaw it turns from
	var by := 0.0  ## radians it turns
	var udeg := 0  ## the provider's pack turn, microdegrees
	var clip := ""  ## PIVOT_LEFT or PIVOT_RIGHT
	var t := 0.0  ## seconds turned
	var s := 0.0  ## seconds the turn takes
	var solve: Callable  ## the arm's turn -> pose provider


## Where a figure is drawn: its point and its facing.
class Stand:
	var xz := Vector2.ZERO  ## world XZ
	var yaw := 0.0
	var delay := 0.0  ## the share of its walk it holds back before setting off (Map3DBattleWalk.lanes)
	var turn: Array = []  ## [from yaw, to yaw, the share done] of a turn in place; [] when none

	func _init(p_xz := Vector2.ZERO, p_yaw := 0.0, p_turn: Array = []) -> void:
		xz = p_xz
		yaw = p_yaw
		turn = p_turn

	## Where `node` stands now.
	static func of(node: Node3D) -> Stand:
		return Stand.new(Vector2(node.global_position.x, node.global_position.z), node.global_rotation.y)


## A walk from one stand to another, on the battle piece's clock.
class Walk:
	var from: Stand
	var to: Stand
	var t0 := 0.0  ## when it began
	var s := 0.0  ## seconds it takes
	var need := NAN  ## seconds it needs by itself, until `s` is set to its block's longest; NAN after
	var charged := false  ## `s` has been cut to the charge's pace (Map3DDuelScrum.aim)

	func _init(p_from: Stand, p_to: Stand, p_t0: float, p_s: float) -> void:
		from = p_from
		to = p_to
		t0 = p_t0
		s = p_s


## A man walking out of a battle into his place.
class RallyMan extends Stand:
	var moved := 0.0  ## the ground he covered this frame
	var there := false  ## on his place, turning to face with his piece


class Rally:
	var starts: Array[Stand] = []  ## where the battle's men stood, until they are paired
	var men: Array[RallyMan] = []  ## each figure on its way; null once in his place
	var centre := Vector2.ZERO  ## where the piece stood last frame
	var has_centre := false
	var sizes: Array[Vector3] = []  ## each figure's own scale in the piece
	var grown := 0.0  ## 0 the size he fought at .. 1 his piece's


## One group of a battle piece: its saved row and its figure.
class Group:
	var slot := 0
	var count := 0
	var role := ""  ## "front" or "reserve"
	var x_m := 0
	var y_m := 0
	var figure: Map3DPiece  ## the group's figure
	var bounds_world: Array = []  ## [x, z, w, d] its figure covers, world XZ
	var screen_bounds: Array = []  ## [x, y, w, h] its figure covers on screen, design px


class Battle:
	var groups: Array[Group] = []
	var starts: Array[Stand] = []  ## where the block it replaces stood, until the first placing pairs them
	var clock := 0.0  ## the walks' own clock (Map3DBattleGroups.tick)
	var easing := false  ## a figure is on its way
	var falls := 0  ## rear falls shown (Map3DFall.rear_fall)
	var fall_men := 0  ## men lost since the last fall shown (Map3DFall.extra_falls)
	var facing_deg := 0  ## the saved facing
	var sample_key: Array = []  ## the sample its groups were made from
	var figure_rects: Array[Rect2] = []  ## each figure's box on screen (Map3DPicker.figure_at)
	var gap := 0.0  ## the layer's formation gap; 0 before it is placed by the layer
	var centre := Vector2.ZERO  ## the unit's place, where its groups are drawn in toward
	var close := Vector2.ONE  ## how far in (Map3DBattleGroups.close_of)
	var has_close := false
	var line_back := Vector2.ZERO  ## its line, where the battlefield is drawn from (Map3DDuelScrum.line_back)
	var reference_height_m := 0.0  ## a group figure's own height: the scale's measure
	var reference_size := 1.0
	var height_m := 0.0  ## what its figures cover now, world metres (place)
	var extent := Vector2.ZERO
	var half_w_m := 0.0


class Figure:
	var walk: Walk  ## the walk it is on (Map3DBattleGroups.walk_figure); null before its first
	var at: Stand  ## where it is drawn now; null before its first placing
	var walking := false
	var paced: Array = []  ## [xz, clock] its MARCH was last paced from
	var stand_key: Array = []  ## [xz, yaw, k] it was last seated at
	var pivot := ""  ## the PIVOT clip of a turn in place it is posed by
	var posed: Array = []  ## the solve's key it was last posed by
	var ease: Array = []  ## [clock, bone poses] it eases out of into a pivot
	var duels_for := 0  ## the AnimationPlayer `duels` was worked out for
	var duels := false  ## whether it can duel (Map3DDuelDriver.can_duel)
	var walker: Map3DPiece  ## a body's: the figure walking up into its row (Map3DFall.fall_swap)
	var steps := Steps.new()  ## its duel's steps


## A duelling figure's steps: owned by the duel.
class Steps:
	var offset := Vector2.ZERO  ## its step toward its opponent
	var has_offset := false
	var yaw := NAN  ## the way it turns to face him; NAN when none
	var reach_offset := Vector2.ZERO  ## its step on to a blow's reach
	var scrum_far := false
	var paced_at := Vector2.ZERO  ## where it stood when its step was last paced
	var has_paced_at := false
	var pace := 0.0  ## its walk's speed share into the fight (the charge); 0 none
	var step_facing := false  ## it walks this step facing its way (in, out)
	var step_up := false  ## a tail man's walk up into his row


class Looks:
	var glow_key: Array = []  ## what its glow was last draped for (Map3DUnitGlow.place)
	var worn: Array = []  ## [realm, whether a commander leads it, the flags] it was last dressed for (Map3DUnitBuild._cut)
	var tint := Color()  ## its realm's tint on its figures (Map3DUnitDress.dress)
	var has_tint := false
	var signal_dimensions: Array = []  ## [height_m, extent] its signals were laid for (Map3DBattleSignals)
