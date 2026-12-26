class_name Map3DContext
extends RefCounted
## What every piece of the 3D map stands on (docs/architecture/MAP3D.md): the data, the
## built world's metadata, its terrain, the heights and the coordinates. It also
## assembles the three views (`qual`, `game`, `cam`), each given to the parts that read
## it — so a layer never reaches for the session or
## for the view. Map3DView makes one at load; an editor preview
## makes one from the pack alone.


var repo: DataRepository
## The build's root metadata `map3d_world`: {m_per_px, pack_origin, pack_px, sea_y}.
var meta: Dictionary = {}
var bounds := Rect2()
var world: Node3D
## The world's Terrain3D, or null (test fixtures, previews without terrain).
var terrain: Node
## The graphics tier (the view's): what the SubViewport's pixel scale follows.
## The parts whose look follows the tier get it themselves at bind (MAP3D.md).
var qual: Map3DQualityView
## The game the map draws (the screen's feed, DEV MODE): the parts that read it get it at bind.
var game: Map3DGameView
## The camera and the view it draws into (Map3DCameraRig writes its pose): the parts that read it get it at bind.
var cam: Map3DCameraView
## What is left of each frame (the screen's feed), for the parts whose work can wait; null: they do it at once.
var share: FrameShare
## Test seam: when valid, replaces the terrain lookup in height_at.
var height_fn: Callable = Callable()
var _water_normals: NoiseTexture2D
var _marked: Array = []
var _burg_ground: Dictionary = {}
var _pack_ground: Dictionary = {}
var _houses: Dictionary = {}
## What a camp and a town's fire keep off in this world.
var clear_ground := Map3DCampGround.Seeker.new()
var __wall_lines: Dictionary[String, Array] = {}  ## wall_line() by settlement
var _houses_loaded := false
var _farms: Dictionary = {}
var _farms_loaded := false


func _init(p_repo: DataRepository, p_meta: Dictionary, p_world: Node3D = null) -> void:
	repo = p_repo
	meta = p_meta
	bounds = Map3DGeometry.world_bounds(meta) if meta.has("pack_px") else Rect2()
	world = p_world
	qual = Map3DQualityView.new(repo)
	game = Map3DGameView.new(repo)
	cam = Map3DCameraView.new(self, qual)
	if world != null:
		terrain = world.get_node_or_null("Terrain3D")


## Ground height at a world XZ: the terrain's where it has data, never below
## the sea plane.
func height_at(xz: Vector2) -> float:
	if height_fn.is_valid():
		return float(height_fn.call(xz))
	var sea := float(meta.get("sea_y", 0.0))
	if terrain == null or terrain.get("data") == null:
		return sea
	var y: float = terrain.data.get_height(Vector3(xz.x, 0.0, xz.y))
	return sea if is_nan(y) else maxf(y, sea)


func to_world(pack_px: Vector2) -> Vector2:
	return Map3DGeometry.pack_to_world(meta, pack_px)


func to_pack(xz: Vector2) -> Vector2:
	return Map3DGeometry.world_to_pack(meta, xz)


## Where the view opens (world XZ): the middle of the player's home province
## (MapManors.home_province), else the capital, else the map's centre — of
## `of` when given (the title aiming at a loaded reign), else the live state.
func home(of: GameState = null) -> Vector2:
	var place: PackPlace = repo.provinces.get(MapManors.home_province(repo, of if of != null else game.state()))
	if place == null:
		place = repo.capital_of(repo.resolve_realm("player_realm"))
	return to_world(place.at) if place != null else bounds.get_center()


func ground_of_pack(pack_px: Vector2) -> Vector3:
	var xz := to_world(pack_px)
	return Vector3(xz.x, height_at(xz), xz.y)


## The ripple normal map both waters share: the
## generator is scenes/map3d/materials/water_ripples.tres (its seed set there).
func water_normals() -> Texture2D:
	if _water_normals == null:
		_water_normals = load("res://scenes/map3d/materials/water_ripples.tres") as NoiseTexture2D
	return _water_normals


## The burgs that get a marker (their group has a map3d_settlements row),
## sorted by code.
func marked_burgs() -> Array:
	if _marked.is_empty():
		var out: Array = []
		for code: String in repo.burgs:
			if repo.map3d_settlements.has(repo.burgs[code].group):
				out.append(code)
		out.sort()
		# shared, cached: callers read it, never mutate it
		out.make_read_only()
		_marked = out
	return _marked


## Every marked burg's ground point, read ONCE at load (the data never
## moves, so nothing asks the terrain per frame).
func settle_ground() -> void:
	_burg_ground.clear()
	for code: String in marked_burgs():
		_burg_ground[code] = ground_of_pack(repo.burgs[code].at)
	cam.forget_projection()  # the settlements stand on their ground now


func burg_ground(code: String) -> Vector3:
	if not _burg_ground.has(code):
		_burg_ground[code] = ground_of_pack(repo.burgs[code].at)
	return _burg_ground[code]


## A fixed pack point's ground, looked up once (cells, landmarks).
func pack_ground(pack_px: Vector2) -> Vector3:
	if not _pack_ground.has(pack_px):
		_pack_ground[pack_px] = ground_of_pack(pack_px)
	return _pack_ground[pack_px]


func cell_ground(id: int) -> Vector3:
	return pack_ground(MapTerrain.cell_center(repo, repo.cells[id]))


## The build's baked farmsteads, {code: its rows}: the farms of the manors with no settlement,
## which are no burg's and stand in no other list of houses. Kept as houses() is.
func farms() -> Dictionary:
	if not _farms_loaded:
		_farms_loaded = true
		_farms = Map3DAssetCache.farms(repo.map3d_dir() + "/bake/houses.csv", world)
	return _farms


## The build's baked houses, grouped by burg, parsed once
## (Map3DAssetCache); a build without them is {} and no houses are drawn.
func houses() -> Dictionary:
	if not _houses_loaded:
		_houses_loaded = true
		_houses = Map3DAssetCache.houses(repo.map3d_dir() + "/bake/houses.csv", world)
	return _houses


## The wall an open settlement would have (bake/town_walls.csv), as rows of houses(); [] for one the
## bake found no line for. Read when it is asked for: the crown walls few towns.
func wall_line(code: String) -> Array:
	if not __wall_lines.has(code):
		__wall_lines[code] = Map3DHouses.load_csv(repo.map3d_dir() + "/bake/town_walls.csv", code).get(code, [])
	return __wall_lines[code]


## The settlements' own streets and markets (Map3DStreets); a build without them is {}.
func streets() -> Dictionary[String, Array]:
	return Map3DAssetCache.streets(repo.map3d_dir() + "/bake/streets.csv", burg_xz)


## The towns' stone quays (Map3DQuays); a build without them is {}.
func quays() -> Dictionary[String, Array]:
	return Map3DAssetCache.quays(repo.map3d_dir() + "/bake/quays.csv", burg_xz)


## A settlement's place on the ground, world XZ; INF for one not on this map.
func burg_xz(code: String) -> Vector2:
	return to_world(repo.burgs[code].at) if repo.burgs.has(code) else Vector2.INF
