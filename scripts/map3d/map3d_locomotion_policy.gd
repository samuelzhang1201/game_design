class_name Map3DLocomotionPolicy
extends RefCounted
## Each arm's locomotion policy row as the 3D map reads it
## (ArmGait): the admitted MARCH phase and the turn -> pose provider that Map3DUnitTurn steps a
## standing piece's turn through. Presentation only: nothing in the kernel reads it.

static var _cache: Dictionary[ArmGait, Policy] = {}  ## by the arm's row, which nobody writes


## An arm's policy.
class Policy:
	var error := ""  ## why it cannot be used, "" when it can
	var phase := 0.0  ## the MARCH phase admitted to start, stop and hold
	var solve := Callable()  ## its turn -> pose provider, bound to the arm's plan


static func policy(repo: DataRepository, arm: String) -> Policy:
	var gait: ArmGait = repo.arm_gaits.get(arm)
	if gait == null:
		return _refused("%s has no installed locomotion policy" % arm)
	if not _cache.has(gait):
		_cache[gait] = _policy(gait)
	return _cache[gait]


static func _refused(why: String) -> Policy:
	var out := Policy.new()
	out.error = why
	return out


static func _policy(gait: ArmGait) -> Policy:
	# Only a frozen MARCH hold is admitted here, so hold_phases are MARCH phases too.
	if gait.hold_clip != "MARCH":
		return _refused("%s hold clip %s is not admitted" % [gait.arm, gait.hold_clip])
	var phase := admitted_phase(gait)
	if phase < 0.0:
		return _refused("%s has no MARCH phase admitted to start, stop and hold" % gait.arm)
	var script: Variant = load(gait.provider) if gait.provider.ends_with(".gd") and ResourceLoader.exists(gait.provider) else null
	if not script is GDScript or not (script as GDScript).get_script_method_list().any(func(m: Dictionary) -> bool: return m.name == "solve"):
		return _refused("%s has no turn -> pose provider" % gait.arm)
	if not FileAccess.file_exists(gait.plan):
		return _refused("%s has no pivot plan" % gait.arm)
	var out := Policy.new()
	out.phase = phase
	out.solve = Callable(script, "solve").bind(gait.plan)
	return out


## The first MARCH phase that `gait` may start, stop and be held at; -1 when there is none.
static func admitted_phase(gait: ArmGait) -> float:
	for phase in gait.march_start_phases:
		if phase >= 0.0 and phase < 1.0 and gait.march_stop_phases.has(phase) and gait.hold_phases.has(phase):
			return phase
	return -1.0


## The Skeleton3D under an AnimationPlayer's root, or null.
static func skeleton(anim: AnimationPlayer) -> Skeleton3D:
	var root := anim.get_node_or_null(anim.root_node)
	if root == null: return null
	var found := root.find_children("*", "Skeleton3D", true, false)
	return found[0] if not found.is_empty() else null
