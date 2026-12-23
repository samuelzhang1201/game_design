class_name Map3DDuellist
extends RefCounted
## One figure in a duel this frame, as Map3DDuelDriver.gather finds it on its battle piece:
## what the pairing, the bout, the pace and the falls read of it. Made afresh each frame; what
## lasts longer is kept on the figure itself (Map3DPiece.Figure, .Steps).

var key := ""  ## "<code>:<slot>"
var code := ""  ## its unit
var slot := 0  ## its battle group's saved slot
var child: Map3DPiece  ## the group's figure
var anim: AnimationPlayer  ## the figure's player
var piece: Map3DPiece  ## the battle piece it stands in
var art: Dictionary = {}  ## its arm's army_art.csv row
var xz := Vector2.ZERO  ## where it stands, world XZ
var h := 0.0  ## its height as drawn, world metres
var yaw := 0.0  ## the way it faces
var at_once := false  ## it strikes as it arrives, with no guard before


func _init(p_code := "", p_slot := 0) -> void:
	code = p_code
	slot = p_slot
	key = "%s:%d" % [code, slot]


## Two that fight each other, the attacking side's first.
static func pair(a: Map3DDuellist, b: Map3DDuellist) -> Array[Map3DDuellist]:
	return [a, b]
