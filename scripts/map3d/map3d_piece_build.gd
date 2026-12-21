class_name Map3DPieceBuild
extends RefCounted
## What a unit's piece IS: its figures and the measures of its model, made once
## when the piece is built (Map3DFormation.piece; a battle piece's by
## Map3DBattleGroups from its groups' models) and only read after. Model metres
## throughout. View-only.

## The piece's root; not in the tree when made, never owned (never saved into a scene).
var node: Node3D
## Every figure's AnimationPlayer, in slot order (a battle piece: every group's).
var anims: Array = []
## The figures under `node`, in slot order, taken at build (before any glow quad is a child).
var figs: Array = []
## Each figure's slot in the model's own frame, Vector3 (x right, z to the rear).
var slots: Array = []
## The layout it stands in (Map3DFormation.BLOCK, LINE, a battle's BATTLE).
var layout := ""
## Its figure's army_models.tres / army_art.csv key (Map3DFormation.figure_of).
var model := ""
## Its kernel bodies' unit_footprints.csv row (MapRegiments.army_piece).
var footprint := ""
var figures := 0
var height_m := 0.0  ## the whole model's height
var head_m := 0.0  ## where the headcount chip hangs (Map3DUnitRig.head_m)
var half_w_m := 0.0  ## the formation's larger half extent
var extent := Vector2.ZERO  ## the formation's half extents, across and back
var figure_extent := Vector2.ZERO  ## one figure's half extents
var pitch := Vector2.ZERO  ## one slot unit across and back
var size := 1.0  ## army_art.csv size
var statures: Array = []  ## an exact-pace arm's: each man's height share (Map3DMarchLag.stature), float
var stride_m := 0.0  ## the model metres one MARCH loop walks
var clip_s := 0.0  ## the MARCH clip's length
var exact_pace := false  ## army_art.csv exact_pace: its steps match the movement
var lag_cap := 0.0  ## how far a figure may trail its slot (Map3DUnitRig.lag)
var stand_deg := 0.0  ## army_art.csv stand_deg: the yaw its rest pose stands turned
var steps: Array = []  ## its MARCH clip's footfall shares (Map3DUnitSettle.steps_of), float
var chains: Dictionary = {}  ## action -> [clip, ...] it plays by turns (Map3DClipChain.of_art)
var phase_map := PackedFloat64Array()  ## Map3DMarchPhase.of_art
## A battle group's figure: its model's own height, before `height_m` is its bounds'.
var reference_height_m := 0.0
var bounds_model := AABB()  ## a battle group's figure: its meshes' box (Map3DBattleGroups.model_bounds)
