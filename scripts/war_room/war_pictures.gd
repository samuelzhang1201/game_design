class_name WarPictures
extends RefCounted
## The wall map's and the index chart's pictures, each painted on a worker
## thread: each is a pixel loop over the whole continent, about a tenth of a
## second. The room asks for them as it dresses its wall (`paint`) and hangs
## them once the sheet is laid (`hang`), so its first frame has both. What they
## show is the repository's alone, never a campaign's: a picture is painted once
## per repository and shared by every room drawn on it. A painter reads the
## pack's tables and what it was handed, never the kernel's state or its caches.

## [repository id, picture, its sizes] -> ImageTexture; the main thread's.
static var _pictures: Dictionary = {}
## The DataRepository.derived_generation the pictures were painted under.
static var __generation: int = -1

var __jobs: Array[Job] = []


## Gives `mat` the picture under `key` for `repo`: the one already painted, else
## at `hang` what `painter` (-> Image, called on a worker) makes of it. Pictures
## painted before the last DataRepository.forget_derived are dropped (the kernel
## bumps a counter and names no class out here).
func paint(mat: StandardMaterial3D, repo: DataRepository, key: Array, painter: Callable) -> void:
	if __generation != DataRepository.derived_generation:
		__generation = DataRepository.derived_generation
		_pictures.clear()
	var full := [repo.get_instance_id()] + key
	if _pictures.has(full):
		mat.albedo_texture = _pictures[full]
		return
	var job := Job.new(mat, full, painter)
	job.id = WorkerThreadPool.add_task(job.work, false, "war_picture")
	__jobs.append(job)


## Waits for the pictures asked for and gives each to its material.
func hang() -> void:
	for job in __jobs:
		WorkerThreadPool.wait_for_task_completion(job.id)
		_pictures[job.key] = ImageTexture.create_from_image(job.image)
		job.mat.albedo_texture = _pictures[job.key]
	__jobs.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:   # no method of its own can be called here
		for job in __jobs:
			WorkerThreadPool.wait_for_task_completion(job.id)


## One picture on its way.
class Job extends RefCounted:
	var id := -1
	var mat: StandardMaterial3D
	var key: Array
	var image: Image
	var __painter: Callable

	func _init(p_mat: StandardMaterial3D, p_key: Array, painter: Callable) -> void:
		mat = p_mat
		key = p_key
		__painter = painter

	func work() -> void:
		image = __painter.call()
