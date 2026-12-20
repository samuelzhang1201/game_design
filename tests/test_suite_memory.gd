extends GutTest
## A finished test file is freed at the end of its frame (tests/pre_run.gd), so a run does not
## hold every file's repository and campaign until its end.

const PreRun := preload("res://tests/pre_run.gd")


## What the hook reads of GUT: the file that has just finished.
class FinishedFile extends RefCounted:
	var file: Variant
	func get_current_script_object() -> Variant:
		return file


func test_the_run_frees_each_file_as_it_ends() -> void:
	var called: Array = gut.end_script.get_connections().map(
		func(c: Dictionary) -> StringName: return (c["callable"] as Callable).get_method())
	assert_has(called, &"free_finished", "the pre-run hook listens for a file's end")


func test_the_finished_file_is_freed() -> void:
	var ended := FinishedFile.new()
	var file := Node.new()
	ended.file = file
	var id := file.get_instance_id()
	var hook := PreRun.new()
	hook.gut = ended
	hook.free_finished()
	assert_true(is_instance_id_valid(id), "not inside the signal that ended it")
	await get_tree().process_frame
	assert_false(is_instance_id_valid(id), "the file is freed with what its fields hold")
	hook.free_finished()   # a file already gone is left alone
