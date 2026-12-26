class_name WarPictures
extends RefCounted
## The wall map's and the index chart's pictures, each painted in the background
## (FrameJob): each is a pixel loop over the whole continent, about a tenth of a
## second. The room asks for them as it dresses its wall (`paint`) and has them
## hung once the sheet is laid (`hang`), so its first frame has both. What they
## show is the repository's alone, never a campaign's: a picture is painted once
## per repository and shared by every room drawn on it. A painter reads the
## pack's tables and what it was handed, never the kernel's state or its caches.

## [repository id, picture, its sizes] -> ImageTexture; the main thread's.
static var _pictures: Dictionary = {}
## The DataRepository.derived_generation the pictures were painted under.
static var __generation: int = -1

var __share: FrameShare
var __jobs: Array[FrameJob] = []


## One picture on its way.
class __Painting extends FrameLabour:
	var __painter: Callable  ## what it holds is its maker's to keep to the repository (above)

	func _init(painter: Callable) -> void: __painter = painter

	func work() -> Image: return __painter.call()


func _init(share: FrameShare = null) -> void:
	__share = share


## Gives `mat` the picture under `key` for `repo`: the one already painted, else
## by `hang` what `painter` (-> Image, called on a thread) makes of it. Pictures
## painted before DataRepository.derived_generation moved are dropped (the kernel
## bumps a counter and names no class out here).
func paint(mat: StandardMaterial3D, repo: DataRepository, key: Array, painter: Callable) -> void:
	if __generation != DataRepository.derived_generation:
		__generation = DataRepository.derived_generation
		_pictures.clear()
	var full := [repo.get_instance_id()] + key
	if _pictures.has(full):
		mat.albedo_texture = _pictures[full]
		return
	var job := FrameJob.new(FrameWork.For.NOW, __Painting.new(painter), __give.bind(mat, full), "war_picture", true)
	__jobs.append(job)
	FrameShare.soon(__share, job)


## Waits for the pictures asked for that no frame has hung yet.
func hang() -> void:
	for job in __jobs:
		job.finish()
	__jobs.clear()


func __give(image: Image, mat: StandardMaterial3D, key: Array) -> void:
	_pictures[key] = ImageTexture.create_from_image(image)
	mat.albedo_texture = _pictures[key]
