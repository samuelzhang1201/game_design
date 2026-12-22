class_name BootLoads
extends RefCounted
## THE HEAVY ART READ ON WORKER THREADS AT LAUNCH, so entering the game does
## not stall on a black screen: once the title is made, the 3D world scene, the art
## tables every map and the WAR ROOM read (the regiments', couriers', houses' and
## wooden pieces' scenes, each table loading every model it names) and the overlay
## screens' scenes load behind it. When all of it is in, the overlays are made, a
## frame each, and then the title's living map (MainMenu): once that is drawn, a frame
## is dear. Main thread only: the workers run ResourceLoader's own load; this class
## only asks and collects.
##
## Two rules keep the launch from hanging for good (a headless run has no renderer
## and seldom shows it):
## - NO LOAD WAITS FOR ANOTHER. The loads run in lanes, one at a time in each, without
##   sub-threads, and two lanes read no file in common. A worker that waits for another
##   takes up an unrelated load meanwhile, so two can each hold what the other needs;
##   the engine looks for such a ring, but misses one that closes after its threads
##   have gone to sleep.
## - NO load() ON THE MAIN THREAD MEANWHILE. A worker waits for the main thread to
##   take its render calls, and a load() that needs a file the worker is reading,
##   itself or through a dependency, waits for the worker without taking them.

## The art tables read in the background (GameArt's; each loads its models).
const TABLES := [GameArt.ARMY_MODELS, GameArt.COURIER_MODELS, GameArt.HOUSE_MODELS, GameArt.WAR_PIECES]
## How long `step` takes the workers' render calls in one frame, in milliseconds:
## once a frame would let a worker make one such call a frame.
const SERVE_MS := 6

## What is still to read, a queue a lane; the first of each is on a worker thread.
static var _lanes: Array[Array] = []
## What has been collected, held so the cache keeps it for the map to take.
static var _held: Dictionary = {}
static var _world := ""


## Start reading: the world of `repo`'s pack and the art tables when the 3D map is on
## (and the world built), and beside them `scenes` (the overlays GameRoot instances
## next). Nothing when an earlier start is still being read.
static func start(repo: DataRepository, scenes: Array = []) -> void:
	if loading():
		return
	for lane: Array in lanes_of(repo, scenes):
		lane = lane.filter(func(path: String) -> bool: return not _held.has(path) and ResourceLoader.exists(path))
		if not lane.is_empty():
			_lanes.append(lane)
			_ask(lane[0])


static func lanes_of(repo: DataRepository, scenes: Array) -> Array[Array]:
	if repo.bal("map3d_default") <= 0.0:  # no 3D map (the suite): its models are never drawn
		return [scenes]
	_world = Map3DView.scene_path_for(repo.map_id)
	return [[_world] + TABLES, scenes]


static func _ask(path: String) -> void:
	if path == _world:
		Map3DWorldLoader.request(path)
	else:
		ResourceLoader.load_threaded_request(path)


## One frame's share of the reading: serve the workers, collect what they have
## finished and hand them the next. True when everything is in.
static func step() -> bool:
	var until := Time.get_ticks_usec() + SERVE_MS * 1000
	while loading():
		for lane: Array in _lanes.duplicate():
			var path: String = lane[0]
			# asked twice in a frame, the status takes the workers' render calls
			if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				continue
			if path == _world:
				Map3DWorldLoader.packed(path)
			else:
				_held[path] = ResourceLoader.load_threaded_get(path)
			lane.pop_front()
			if lane.is_empty():
				_lanes.erase(lane)
			else:
				_ask(lane[0])
		if Time.get_ticks_usec() >= until:
			return not loading()
		OS.delay_usec(100)
	return true


## Whether anything is still being read.
static func loading() -> bool:
	return not _lanes.is_empty()
