class_name Map3DLocomotionPolicy
extends RefCounted
## Each arm's locomotion policy row as the 3D map reads it
## (data/army/unit_locomotion.csv, loaded by DataRepository into
## unit_footprints[arm].locomotion): the admitted MARCH phase, the stride,
## the contact bound and the turn -> pose provider that Map3DUnitTurn steps a standing
## piece's turn through. Presentation only: nothing in the kernel reads it.

const KEYS: Array[String] = ["march_stop_phases", "march_start_phases", "hold_clip", "hold_phases", "stride_m", "contact_um", "provider", "plan"]

static var _cache: Dictionary[Array, Policy] = {}  ## by [arm, policy row hash]; the row is read-only data


## An arm's policy.
class Policy:
	var error := ""  ## why it cannot be used, "" when it can
	var phase := 0.0  ## the MARCH phase admitted to start, stop and hold
	var stride_m := 0.0
	var contact_um := 0
	var solve := Callable()  ## its turn -> pose provider, bound to the arm's plan


static func policy(repo: DataRepository, arm: String) -> Policy:
	var raw: Variant = repo.unit_footprints.get(arm, {}).get("locomotion")
	if not raw is Dictionary: return _refused("%s has no installed locomotion policy" % arm)
	var key := [arm, raw.hash()]
	if not _cache.has(key): _cache[key] = _policy(arm, raw)
	return _cache[key]


static func _refused(why: String) -> Policy:
	var out := Policy.new()
	out.error = why
	return out


static func _policy(arm: String, raw: Dictionary) -> Policy:
	for key: String in KEYS:
		if not raw.has(key): return _refused("%s locomotion policy lacks %s" % [arm, key])
	# Only a frozen MARCH hold is admitted here, so hold_phases are MARCH phases too.
	if raw.hold_clip != "MARCH": return _refused("%s hold clip %s is not admitted" % [arm, raw.hold_clip])
	var phase := admitted_phase([raw.march_start_phases, raw.march_stop_phases, raw.hold_phases])
	if phase < 0.0: return _refused("%s has no MARCH phase admitted to start, stop and hold" % arm)
	if not (raw.stride_m is float or raw.stride_m is int) or float(raw.stride_m) <= 0.0 \
		or not _positive_whole(raw.contact_um):
		return _refused("%s locomotion policy has an invalid stride or contact bound" % arm)
	var path := String(raw.provider)
	var script: Variant = load(path) if path.begins_with("res://") and path.ends_with(".gd") and ResourceLoader.exists(path) else null
	if not script is GDScript or not (script as GDScript).get_script_method_list().any(func(m: Dictionary) -> bool: return m.name == "solve"):
		return _refused("%s has no turn -> pose provider" % arm)
	if not FileAccess.file_exists(String(raw.plan)):
		return _refused("%s has no pivot plan" % arm)
	var out := Policy.new()
	out.phase = phase
	out.stride_m = float(raw.stride_m)
	out.contact_um = int(raw.contact_um)
	out.solve = Callable(script, "solve").bind(raw.plan)
	return out


## The one MARCH phase every list admits ("*" admits any); -1 when there is none or a list is malformed.
static func admitted_phase(lists: Array) -> float:
	if not lists.all(func(l: Variant) -> bool: return l is Array or (l is String and l == "*")): return -1.0
	var fixed: Array = lists.filter(func(l: Variant) -> bool: return l is Array)
	if fixed.is_empty(): return 0.0
	for p: Variant in fixed[0]:
		if not (p is float or p is int) or float(p) < 0.0 or float(p) >= 1.0: continue
		if fixed.all(func(l: Array) -> bool: return l.has(p)): return float(p)
	return -1.0


## The Skeleton3D under an AnimationPlayer's root, or null.
static func skeleton(anim: AnimationPlayer) -> Skeleton3D:
	var root := anim.get_node_or_null(anim.root_node)
	if root == null: return null
	var found := root.find_children("*", "Skeleton3D", true, false)
	return found[0] if not found.is_empty() else null


## A whole number above zero (an int, or a float holding one), as the row's contact bound must be.
static func _positive_whole(v: Variant) -> bool:
	if v is int: return v > 0
	if v is float: return is_finite(v) and v == floorf(v) and v > 0.0
	return false
