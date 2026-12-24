class_name Map3DSymbolPoint
extends RefCounted
## One unit among the 3D map's far symbols (Map3DUnitSymbols.point_of, ghost_of): what it is
## grouped, drawn and picked by. It is never handed the unit's men. View-only.

var code := ""
var world := Vector3.ZERO  ## the ground it stands on
var pos := Vector2.ZERO  ## that ground on the screen, design px
var arm := ""
var frame := ""  ## `own`, `hostile` or `ghost`
var side := ""  ## who it may share a stack with: the frame and the realm
var royal := false
var naval := false
var ink := Color()  ## its frame's
