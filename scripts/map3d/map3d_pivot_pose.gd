class_name Map3DPivotPose
extends RefCounted
## What solving one phase of a figure's pivot hands back (Map3DPivotProvider): the pose, or why there
## is none.

var ok := false
var reason := ""  ## why it was refused; "" when it was not
var pose: Dictionary = {}  ## bone name -> its parent-relative Transform3D; empty when refused


static func of(p_pose: Dictionary) -> Map3DPivotPose:
	var out := Map3DPivotPose.new()
	out.ok = true
	out.pose = p_pose
	return out


static func refused(p_reason: String) -> Map3DPivotPose:
	var out := Map3DPivotPose.new()
	out.reason = p_reason
	return out
