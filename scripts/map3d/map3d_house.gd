class_name Map3DHouse
extends RefCounted
## One building the bake placed: a row of houses.csv (Map3DHouses.load_csv), or anything else that
## stands on the ground as one does (a tent of a camp, Map3DUnitCamps).

var burg_code := ""  ## its settlement's, a farmstead's or a mill's (Map3DHouses.LONE)
var rank := 0  ## its place in the settlement: 0 is the middle, the church or the palace
var type := ""  ## data/screens/map3d/map3d_houses.csv
var at := Vector2.ZERO  ## its middle, world XZ
var yaw_deg := 0.0
var scale := 1.0
var height_scale := 1.0  ## its height, on top of `scale`
var stretch := 1.0  ## its width, on top of `scale`, along its own x
var wall := -1  ## its tints by index; -1: picked from where it stands (Map3DHouses.variant_of)
var roof := -1
var y := 0.0  ## the height of a building that does not take its own from the ground (Map3DHouses.seat_of)
## Where it stands, (lowest, seat), once Map3DLayerHouses has read the ground under it; INF before.
var seat := Vector2.INF


func _init(p_type := "", p_at := Vector2.ZERO, p_scale := 1.0, p_yaw_deg := 0.0) -> void:
	type = p_type
	at = p_at
	scale = p_scale
	yaw_deg = p_yaw_deg
