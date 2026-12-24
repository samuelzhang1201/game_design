class_name Map3DSwardBare
extends RefCounted
## Where nothing grows up close (Map3DLayerSward): the roads, the trails, the streets, the quays, the rivers
## and the houses with their yards, drawn into a small square of the map round the view. A whole-map
## picture as sharp as a trail needs would be 60 MB; this is redrawn on a worker thread each time
## the view has moved on, and the old one is right until the new one lands.

const PX := 1024          ## the square's side, texels
const M_PER_PX := 4.0     ## a trail is 16 m wide
const SIDE := PX * M_PER_PX
const BUCKET_M := 512.0   ## the spots are filed by squares of this
const STEP_M := 8.0       ## a road or a river is a row of spots this far apart
const MARKET_STEP_M := 4.0  ## a market is a lattice of spots this far apart

var texture: ImageTexture
## The square's corner, world XZ.
var at := Vector2.INF
var _spots: Dictionary = {}  # Vector2i bucket -> PackedVector3Array (x, z, half width)
var __found := PackedVector3Array()  ## spots found since, not yet filed
var _job_id := -1
var _job: Dictionary = {}


func _init(ctx: Map3DContext) -> void:
	var repo := ctx.repo
	for pair: Array in [["roads", "map3d_road_width_m"], ["trails", "map3d_trail_width_m"]]:
		for line: PackedVector2Array in Map3DBorders.route_lines(repo, ctx.meta, pair[0], STEP_M):
			for p: Vector2 in line:
				__file(p, repo.bal(pair[1]) * 0.5)
	var rivers := Map3DWorldLoader.data_dir(repo.map3d_scene()).path_join("rivers.json")
	if FileAccess.file_exists(rivers):
		for course in Map3DRivers.parse(FileAccess.get_file_as_string(rivers)):
			var pos := course.pos
			var width := course.width
			for i in pos.size() - 1:
				var n := maxi(ceili(pos[i].distance_to(pos[i + 1]) / STEP_M), 1)
				for s in n:
					var q := pos[i].lerp(pos[i + 1], float(s) / n)
					__file(Vector2(q.x, q.z), width[i] * 0.5 + repo.bal("map3d_sward_bank_m"))
	var streets := ctx.streets()
	for code in streets:
		for street: Map3DStreets.Street in streets[code]:
			if street.rank == Map3DStreets.Rank.MARKET:
				for s in market_spots(street):
					__file(Vector2(s.x, s.y), s.z)
				continue
			for p in Map3DStreets.walk(street, STEP_M * 0.5):
				__file(p, street.half)
	var quays := ctx.quays()
	for code in quays:
		for quay: Map3DQuays.Quay in quays[code]:
			for p in Map3DQuays.walk(quay, STEP_M):
				__file(p, Map3DQuays.WALK_M * 0.5)
	for houses: Dictionary in [ctx.houses(), ctx.farms()]:
		__file_houses(repo, houses)


## A market as spots (x, z, half width): a lattice of the market's own turn, MARKET_STEP_M apart
## at most. Each spot is drawn as a square along the map's axes, so its half width is the lattice's
## half diagonal, which reaches every point of the market however it is turned, and half a texel
## more, since a blade is asked of the texel it stands in.
static func market_spots(market: Map3DStreets.Street) -> PackedVector3Array:
	var c := Map3DStreets.ring(market)
	var along := maxi(ceili(maxf(c[0].distance_to(c[1]), c[3].distance_to(c[2])) / MARKET_STEP_M), 1)
	var across := maxi(ceili(maxf(c[0].distance_to(c[3]), c[1].distance_to(c[2])) / MARKET_STEP_M), 1)
	var half := MARKET_STEP_M * sqrt(0.5) + M_PER_PX * 0.5
	var out := PackedVector3Array()
	for k in across:
		var t := (k + 0.5) / across
		for i in along:
			var p := c[0].lerp(c[3], t).lerp(c[1].lerp(c[2], t), (i + 0.5) / along)
			out.append(Vector3(p.x, p.y, half))
	return out


func __file_houses(repo: DataRepository, houses: Dictionary) -> void:
	for code: String in houses:
		var paved := Map3DHouseApron.kind_of(repo.burgs[code].group if repo.burgs.has(code) else "", repo) == "brick"
		var yard := repo.bal("map3d_sward_yard_paved_m" if paved else "map3d_sward_yard_m")
		for h: Map3DHouse in houses[code]:
			var row: Dictionary = repo.map3d_houses.get(h.type, {})
			if String(row.get("role", "")) == "wall":
				continue  # it grows up to the stone
			__file(h.at, float(row.get("footprint_m", 0.0)) * h.scale * 0.5 + yard)


## More bare ground, found after the spots were filed (a settlement's open fires): `spots` are
## (x, z, half width). `follow` files them and has the square drawn again on a worker.
func add(spots: PackedVector3Array) -> void:
	__found.append_array(spots)


## Files what `add` was given; only while no worker reads the spots. True when there was any.
func __file_found() -> bool:
	if __found.is_empty():
		return false
	for s in __found:
		__file(Vector2(s.x, s.y), s.z)
	__found.clear()
	return true


func __file(p: Vector2, half: float) -> void:
	var key := Vector2i((p / BUCKET_M).floor())
	var got: PackedVector3Array = _spots.get(key, PackedVector3Array())
	got.append(Vector3(p.x, p.y, half))
	_spots[key] = got  # a packed array is a value


## Follow the view's `eye` (world XZ): true when the square changed. `reach` is how far from the
## eye it must hold; a jump out of it is drawn at once, a drift on a worker.
func follow(eye: Vector2, reach: float) -> bool:
	var landed := false
	if _job_id >= 0 and WorkerThreadPool.is_task_completed(_job_id):
		landed = __take()
	var d := (eye - at - Vector2.ONE * SIDE * 0.5).abs()  # infinite before the first
	var off := maxf(d.x, d.y)
	if off > SIDE * 0.5 - reach:
		__wait()
		__file_found()
		_job = {"at": corner_for(eye)}
		_job["image"] = drawn(_spots, _job["at"])
		return __show()
	if _job_id < 0 and (__file_found() or off > (SIDE * 0.5 - reach) * 0.5):
		var job := {"at": corner_for(eye)}
		var spots := _spots  # only read while the worker runs: what add() is given waits
		_job = job
		_job_id = WorkerThreadPool.add_task(func() -> void: job["image"] = drawn(spots, job["at"]), false, "map3d sward bare")
	return landed


## The corner of the square round `eye`, on whole texels so a road's edge never crawls.
static func corner_for(eye: Vector2) -> Vector2:
	return ((eye / M_PER_PX).round() - Vector2.ONE * PX * 0.5) * M_PER_PX


## The square with its corner at `from`: white where nothing grows.
static func drawn(spots: Dictionary, from: Vector2) -> Image:
	var img := Image.create(PX, PX, false, Image.FORMAT_L8)
	var lo := Vector2i((from / BUCKET_M).floor()) - Vector2i.ONE
	var hi := Vector2i(((from + Vector2.ONE * SIDE) / BUCKET_M).floor()) + Vector2i.ONE
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			for s: Vector3 in spots.get(Vector2i(x, z), PackedVector3Array()):
				var a := ((Vector2(s.x, s.y) - from - Vector2.ONE * s.z) / M_PER_PX).round()
				var b := ((Vector2(s.x, s.y) - from + Vector2.ONE * s.z) / M_PER_PX).round()
				img.fill_rect(Rect2i(Vector2i(a), Vector2i(b - a)), Color.WHITE)  # clipped to the image
	return img


func __take() -> bool:
	__wait()
	return __show()


func __show() -> bool:
	if not _job.has("image"):
		return false
	at = _job["at"]
	if texture == null:
		texture = ImageTexture.create_from_image(_job["image"])
	else:
		texture.update(_job["image"])
	_job = {}
	return true


func __wait() -> void:
	if _job_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_job_id)
		_job_id = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _job_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_job_id)
