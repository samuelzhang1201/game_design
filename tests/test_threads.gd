extends GutTest
## Who may start a background thread, and what it may hold. The kernel's state is written on the
## main thread only, so a thread that reads it may find a day half written.
##
## - Under scripts/ only FrameJob starts one.
## - What a FrameJob's thread works on is a FrameLabour, whose members hold and lead to none of
##   STATE. A member that is a Callable or has no type cannot be judged, so a labour does without
##   wherever it can.
## - What FrameShare calls back, a FrameWork's step or what takes a FrameJob's result, is a method:
##   a lambda calls itself valid after its owner was freed, and its work would never be dropped.

const SourceCode := preload("res://tests/source_code.gd")

const LAMBDA_HANDED_OVER := "\\bFrame(Work|Job)\\.new\\((?:[^()]|\\([^()]*\\))*\\bfunc\\b"
const HOME := "scripts/common/frame/frame_job.gd"
## The campaign and the way to it; a class that extends one of them counts as it. A Node is in the
## scene tree, which belongs to the main thread.
const STATE: Array[String] = ["Session", "Kernel", "GameState", "StateRecord", "Node"]


func test_only_a_frame_job_starts_a_thread() -> void:
	var starts := RegEx.create_from_string("\\b(Thread|WorkerThreadPool)\\b")
	var found: Array[String] = []
	for path in _scripts_under("res://scripts"):
		if starts.search(SourceCode.of(path)) != null:
			found.append(path.trim_prefix("res://"))
	assert_eq(found, [HOME] as Array[String], "give FrameShare a FrameJob instead")


func test_no_work_is_handed_over_as_a_lambda() -> void:
	var lambda := RegEx.create_from_string(LAMBDA_HANDED_OVER)
	assert_not_null(lambda.search("FrameWork.new(FrameWork.For.DAY, func() -> bool:"))
	assert_not_null(lambda.search("FrameJob.new(FrameWork.For.NOW, Draft.new(a, b),\n\tfunc(made: int) -> void: pass)"))
	assert_null(lambda.search("FrameWork.new(FrameWork.For.DAY, __step)\n\nfunc __step() -> bool:"))
	var found: Array[String] = []
	for path in _scripts_under("res://scripts"):
		if lambda.search(SourceCode.of(path)) != null:
			found.append(path.trim_prefix("res://"))
	assert_eq(found, [] as Array[String], "hand over a method of the owner")


func test_no_labour_reaches_the_state() -> void:
	var labours := 0
	for path in _scripts_under("res://scripts"):
		if not SourceCode.of(path).contains("extends FrameLabour"):
			continue
		for labour in _classes_of(load(path)):
			if labour.get_base_script() == FrameLabour:
				labours += 1
				assert_eq(_reaches(labour), "", "%s: hand it a copy of the values it needs" % path)
	assert_gt(labours, 0, "the scan finds the labours")


## The guard sees the state itself, a record of it, one in a list or a map, and one a class away.
func test_a_labour_that_reaches_the_state_is_caught() -> void:
	assert_eq(_reaches(HoldsNothing), "")
	assert_eq(_reaches(HoldsState), "state")
	assert_eq(_reaches(HoldsRecords), "units")
	assert_eq(_reaches(HoldsMap), "by_code")
	assert_eq(_reaches(HoldsGame).get_slice(".", 0), "game", "a method gives the state away as well")


class HoldsNothing extends FrameLabour:
	var repo: DataRepository
	var at: Vector2
	var kinds: Dictionary[String, String]

class HoldsState extends FrameLabour:
	var state: GameState

class HoldsRecords extends FrameLabour:
	var units: Array[Unit]

class HoldsMap extends FrameLabour:
	var by_code: Dictionary[String, Unit]

class HoldsGame extends FrameLabour:
	var game: Map3DGameView


## The members, and the method at their end, that lead from `script` to the state: "a.b" or
## "a.b()", "" when none does.
static func _reaches(script: Script, seen := {}) -> String:
	if script == null or seen.has(script):
		return ""
	seen[script] = true
	for member in script.get_script_property_list():
		if not member.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		for type in _types_of(member):
			if _is_state(type):
				return member.name
			# the tables: nobody writes them once they are loaded
			if type == "DataRepository":
				continue
			var further := _reaches(_script_of(type), seen)
			if further != "":
				return "%s.%s" % [member.name, further]
	for method in script.get_script_method_list():
		if not method.flags & METHOD_FLAG_STATIC and Array(_types_of(method["return"])).any(_is_state):
			return "%s()" % method.name
	return ""


## The classes a member names: its own, or what its list or map holds.
static func _types_of(member: Dictionary) -> PackedStringArray:
	if member.type == TYPE_OBJECT:
		return [String(member.class_name)]
	if member.hint == PROPERTY_HINT_ARRAY_TYPE or member.hint == PROPERTY_HINT_DICTIONARY_TYPE:
		return String(member.hint_string).split(";")
	return []


static func _is_state(type: String) -> bool:
	if ClassDB.class_exists(type):
		return ClassDB.is_parent_class(type, "Node")
	var script := _script_of(type)
	while script != null:
		if String(script.get_global_name()) in STATE:
			return true
		if script.get_base_script() == null:
			return ClassDB.is_parent_class(script.get_instance_base_type(), "Node")
		script = script.get_base_script()
	return false


static var _paths := {}  # class_name -> path

static func _script_of(type: String) -> Script:
	if _paths.is_empty():
		for c in ProjectSettings.get_global_class_list():
			_paths[String(c["class"])] = c.path
	return load(_paths[type]) if _paths.has(type) else null


## A script and the classes written inside it.
static func _classes_of(script: Script) -> Array[Script]:
	var out: Array[Script] = [script]
	for inner: Variant in script.get_script_constant_map().values():
		if inner is GDScript and (inner as GDScript).resource_path == "":
			out.append_array(_classes_of(inner))
	return out


static func _scripts_under(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_scripts_under(dir + "/" + sub))
	return out
