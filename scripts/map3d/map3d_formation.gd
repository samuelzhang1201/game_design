class_name Map3DFormation
extends RefCounted
## A unit's piece: one large figure, or a loose CROWD of up to `map3d_piece_figures`
## (`figures_of`), each on a spot of its own (`crowd`). The maths is pure and the one
## scene-tree function, build(), only instances and places figures. Never reaches for
## the session.

const TRIES := 32  ## ways out of the middle a figure of a crowd tries
const LOOSE := 0.05  ## the most a figure stands off past its own room, a share of it
const LEVEL := 0.2  ## nearer than this share of its room to abreast of another, or behind him, is level


## How many figures show `men` people outside a battle: one per `battle_group_size`, a remainder
## its own, never more than `map3d_piece_figures`.
static func figures_of(repo: DataRepository, men: int) -> int:
	return mini(counts(men, int(repo.bal("battle_group_size"))).size(), int(repo.bal("map3d_piece_figures")))


## The people each figure stands for, `men` in all: `size` each, the last one the remainder.
static func counts(men: int, size: int) -> Array[int]:
	var out: Array[int] = []
	var left := men
	while left > 0:
		out.append(mini(size, left))
		left -= size
	return out


## Where the `count` figures of unit `code` stand round its middle, in the model's own metres
## (x right, z toward the rear): no ranks and no files. The first stands in the middle; each next
## walks out from it along each of TRIES ways to the first spot no other's room reaches, its room
## `pitch` (across and back) loosened by up to LOOSE, and takes the nearest, a spot level with a
## neighbour counting for more (`_level`). Drawn from the code alone, so a unit always
## stands alike, and a figure lost or gained moves no other.
static func crowd(code: String, count: int, pitch: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var chance := RandomNumberGenerator.new()
	chance.seed = code.hash()
	for i in count:
		var room := pitch * (1.0 + LOOSE * chance.randf())
		var turned := chance.randf()
		var spot := Vector2.ZERO
		var nearest := INF
		for t in TRIES:
			var way := Vector2.from_angle(TAU * (turned + t) / TRIES)
			var far := _clear(out, way, room, nearest)
			if far >= nearest:
				continue
			var counted := far + _level(out, way * far, room)
			if counted < nearest:
				nearest = counted
				spot = way * far
		out.append(spot)
	return out


## How much farther than it is (metres) `spot` counts for being level with figures of `taken`
## within two rooms: up to a room's diagonal for each it is straight abreast of or straight behind.
static func _level(taken: PackedVector2Array, spot: Vector2, room: Vector2) -> float:
	var out := 0.0
	for other in taken:
		var d := (spot - other).abs() / room
		var off := minf(d.x, d.y)
		if off < LEVEL and maxf(d.x, d.y) < 2.0:
			out += (1.0 - off / LEVEL) * room.length()
	return out


## How far along `way` (a unit vector) from the middle `room` first holds none of `taken`;
## given up at `most`.
static func _clear(taken: PackedVector2Array, way: Vector2, room: Vector2, most: float) -> float:
	var out := 0.0
	var moved := true
	while moved and out < most:
		moved = false
		for other in taken:
			var d := (way * out - other).abs()
			if d.x < room.x - 0.0001 and d.y < room.y - 0.0001:
				# out past the side of its box this way leads to
				var across := (other.x + signf(way.x) * room.x) / way.x if absf(way.x) > 0.0001 else INF
				var back := (other.y + signf(way.y) * room.y) / way.y if absf(way.y) > 0.0001 else INF
				out = minf(across, back)
				moved = true
	return out


## `slots` (x to the figure's right, z to its rear, in figures) in the model's own metres: times the
## figure's footprint (`extent` its half width and half length) times `gap`, the ranks a further
## `depth` apart. The WAR ROOM's tin pieces stand in these (army_formations.csv).
static func offsets(slots: Array, extent: Vector2, gap: float, depth := 1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for s: Vector2 in slots:
		out.append(Vector2(s.x * extent.x * 2.0 * gap, s.y * extent.y * 2.0 * gap * depth))
	return out


## An arm's army_art.csv rank_depth, 1 when it names none.
static func rank_depth(art: Dictionary) -> float:
	var d := String(art.get("rank_depth", ""))
	return float(d) if d != "" else 1.0


## An arm's army_art.csv spacing, 1 when it names none: its figures stand
## this share of the formation gap apart. A figure whose rest pose reaches wide
## for its height (a guard stance, a shield held out) closes up by it.
static func spacing(art: Dictionary) -> float:
	var d := String(art.get("spacing", ""))
	return float(d) if d != "" else 1.0


## The whole piece's half extents (model metres): the farthest figure's place plus
## one figure's own half extent, each way.
static func half_extent(offs: PackedVector2Array, extent: Vector2) -> Vector2:
	var far := Vector2.ZERO
	for o in offs:
		far = Vector2(maxf(far.x, absf(o.x)), maxf(far.y, absf(o.y)))
	return far + extent


## A Node3D holding one instance of `scene` per offset (x, z), all facing the
## parent's way. Each casts its shadow
## because the figure's scene says so (scenes/models/units/<arm>.tscn,
## edited in the editor). `first` is an already-made figure for the first slot
## (the caller measured it); none is saved (no owner).
static func build(scene: PackedScene, offs: PackedVector2Array, first: Node3D) -> Node3D:
	var root := Node3D.new()
	for i in offs.size():
		var fig: Node3D = first if i == 0 and first != null else scene.instantiate() as Node3D
		if fig == null:
			continue
		fig.name = "Figure%d" % i
		fig.position = Vector3(offs[i].x, 0.0, offs[i].y)
		root.add_child(fig)
	return root


## Every figure's AnimationPlayer under a built formation, in slot order.
static func anims_of(root: Node) -> Array:
	var out: Array = []
	for fig: Node in root.get_children():
		var a := Map3DUnits.find_anim(fig)
		if a != null:
			out.append(a)
	return out


## Unit `code`'s whole piece from its figure `scene` and its army_art.csv row
## `art`, `figures` strong with `gap` (Map3DLayerUnits' formation_gap): one
## figure measured, then the crowd built round it (its node not yet in the
## tree, no owner); null when the scene makes no Node3D.
static func piece(repo: DataRepository, scene: PackedScene, art: Dictionary, code: String, figures: int,
		gap: float) -> Map3DPiece:
	var one := scene.instantiate() as Node3D
	if one == null:
		return null
	var span := Map3DUnits.model_size(one)
	var ext := Map3DUnits.stand_extent(one)
	var pitch := Vector2(ext.x, ext.y * rank_depth(art)) * 2.0 * gap * spacing(art)
	var offs := crowd(code, figures, pitch)
	var node := build(scene, offs, one)
	var anims := anims_of(node)
	var half := half_extent(offs, ext)
	var clip := Map3DAnimator.clip_named(anims[0], "MARCH") if not anims.is_empty() else ""
	var b := Map3DPieceBuild.new()
	b.node = node
	b.anims = anims
	b.figs = node.get_children()
	b.slots = Array(offs).map(func(o: Vector2) -> Vector3: return Vector3(o.x, 0.0, o.y))
	b.figures = offs.size()
	b.height_m = span.y
	b.head_m = Map3DUnitRig.head_m(repo, one, span.y)
	b.half_w_m = maxf(half.x, half.y)
	b.extent = half
	b.figure_extent = ext
	b.pitch = pitch
	b.lag_cap = repo.bal("map3d_march_lag_cap_share") * minf(ext.x, ext.y)
	b.stand_deg = float(art.get("stand_deg", "0"))
	b.size = float(art.get("size", "1"))
	b.stride_m = float(art.get("stride_m", "0"))
	b.exact_pace = String(art.get("exact_pace", "0")) == "1"
	b.steps = Map3DUnitSettle.steps_of(art)
	b.chains = Map3DClipChain.of_art(art)
	b.phase_map = Map3DMarchPhase.of_art(art)
	b.clip_s = (anims[0] as AnimationPlayer).get_animation(clip).length if clip != "" else 0.0
	return Map3DPiece.new(b)


## The figure a regiment is drawn with, an army_models.tres / army_art.csv key:
## its roster row's `figure` when the art has that row (a town militia's,
## TownMilitia.FIGURE), else its piece (MapRegiments.army_piece).
static func figure_of(repo: DataRepository, reg: Dictionary) -> String:
	var figure := String(reg.get("figure", ""))
	return figure if repo.army_art.has(figure) else MapRegiments.army_piece(repo, reg)


## A regiment's piece (piece) from its figure's model (army_models.tres, loaded once
## and kept between views) and army_art.csv row, `figures` strong; null for an
## empty row, no figures or an arm with no model (a fleet).
static func of_regiment(repo: DataRepository, reg: Dictionary, figures: int, gap: float) -> Map3DPiece:
	if reg.is_empty() or figures <= 0:
		return null
	var model := figure_of(repo, reg)
	var path := GameArt.path(GameArt.ARMY_MODELS, model)
	var scene := Map3DAssetCache.scene(path) if path != "" else null
	if path != "" and scene == null:
		Map3DWorldLoader.warn_once("units:" + path, "map3d units: no model at " + path)
	if scene == null:
		return null
	var built := piece(repo, scene, repo.army_art.get(model, {}), String(reg.get("regiment_code", "")), figures, gap)
	if built == null:
		return null
	var b := built.build
	b.model = model  # keys its march's sound (Map3DUnitSound)
	b.footprint = MapRegiments.army_piece(repo, reg)  # its kernel bodies' unit_footprints.csv row
	if b.exact_pace:  # each man his own height and cadence (Map3DMarchLag.stature)
		var spread := repo.bal("map3d_march_stature_spread")
		b.statures = range(b.figs.size()).map(func(i: int) -> float:
			return Map3DMarchLag.stature(String(reg.get("regiment_code", "")), i, spread))
		for i in b.figs.size():
			(b.figs[i] as Node3D).scale = Vector3.ONE * float(b.statures[i])
		b.figure_extent *= float(b.statures.max())
	return built
