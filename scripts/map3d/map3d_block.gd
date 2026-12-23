class_name Map3DBlock
extends RefCounted
## A battle's unit as a compact block: which file and rank each figure holds, how many figures
## stand, and how the block lies in the cell its unit holds (BattleCells). Pure geometry, in world
## metres of the block's own frame: across it (+ the unit's right) and ahead of its unit's point.


## How a block of one arm lies round its unit's point.
class Shape:
	var pitch := Vector2.ZERO  ## one figure's room: across, and back
	var side := 0.0  ## the middle of its files, across
	var front := 0.0  ## its front rank, ahead of the point
	var back := 0.0  ## how far behind the point its ground ends, its commander's included


## Where one figure of a block stands in it.
class Place:
	var file := 0  ## who steps up behind whom
	var rank := 0  ## 0 the front
	var across := 0.0  ## files' rooms to the unit's right of the block's middle
	var back := 0.0  ## ranks' rooms behind its front rank
	var turn_deg := 0  ## how far he looks to the right of the way the block looks


## The place of `slot` under `tactic` (tactic_places.csv), or in the plain block of files and ranks
## for a unit with none ("").
static func place_of(repo: DataRepository, tactic: String, slot: int) -> Place:
	var out := Place.new()
	var rows: Array = repo.tactic_places.get(tactic, [])
	if slot < rows.size():
		out.file = rows[slot]["file"]
		out.rank = rows[slot]["rank"]
		out.across = rows[slot]["across"]
		out.back = rows[slot]["back"]
		out.turn_deg = rows[slot]["turn_deg"]
		return out
	var files := int(repo.bal("map3d_block_files"))
	out.file = file_of(slot, files)
	out.rank = rank_of(slot, files)
	out.across = out.file - (files - 1) / 2.0
	out.back = out.rank
	return out


static func full(repo: DataRepository) -> int:
	return int(repo.bal("map3d_block_files")) * int(repo.bal("map3d_block_ranks"))


## How many figures stand for `fit` men of the `brought` the unit came with: a full block at the
## start of a battle, whatever the headcount, and one fewer for every such share lost.
static func figures(repo: DataRepository, fit: int, brought: int) -> int:
	if fit <= 0:
		return 0
	var most := full(repo)
	return clampi(ceili(float(most) * fit / maxi(brought, fit)), 1, most)


## The rank of `slot`, 0 the front: slots fill a block from the front, so it thins from the back.
static func rank_of(slot: int, files: int) -> int:
	@warning_ignore("integer_division")
	return slot / files


## The file of `slot`, 0 the leftmost: a rank fills from its middle out, so what is left of one
## stands before the block's middle.
static func file_of(slot: int, files: int) -> int:
	var i := slot % files
	@warning_ignore("integer_division")
	var out := (i + 1) / 2
	@warning_ignore("integer_division")
	return (files - 1) / 2 + (out if i % 2 == 1 else -out)


## Where the figure of `place` stands: across the block and ahead of its unit's point.
static func spot(shape: Shape, place: Place) -> Vector2:
	return Vector2(shape.side + place.across * shape.pitch.x, shape.front - place.back * shape.pitch.y)


## How far from the middle of the ground between two fronts an arm's front rank stands: half its
## longest blow (its reach and the `skin_m` it stops short by), so two blocks stand a weapon's
## length apart; never nearer than `skin_m` clear of what its own body reaches ahead. Model metres.
static func hold_of(b: Map3DPieceBuild, art: Dictionary, skin_m: float) -> float:
	var reach := Map3DDuel.reach_of(art)
	var longest := 0.0
	for clip: String in Map3DClipChain.of_column(art, "duel").get("STRIKE", []):
		if reach.has(clip):
			longest = maxf(longest, (reach[clip] as Vector2).length() + skin_m)
	return maxf(longest / 2.0, skin_m - b.bounds_model.position.z)


## The shape of a block of figures `b` of the arm `art` at the scale `k`, in a cell whose neighbour
## lies `lane` metres on, with `rider` metres for the commander behind it (0: none). Its front rank
## stands on its unit's point until the lines have `closed`, then at a weapon's length from the
## foe's. Its ground ends behind the last place of its `tactic`. Its files stand `map3d_block_file_share` of the lane apart, the same for every arm so that
## opposed files meet; a figure too wide for that keeps `map3d_block_wide_share` of its width. The
## ranks share the depth that is left, never nearer than a figure's length. Riders who strike to one
## side stand off to the other by their blows' bearing, so each has his foe on his weapon's hand and
## nobody turns.
static func shape_of(repo: DataRepository, b: Map3DPieceBuild, art: Dictionary, k: float, lane: float, rider: float,
		closed: bool, tactic := "") -> Shape:
	var out := Shape.new()
	var hold := hold_of(b, art, repo.bal("map3d_melee_skin_m")) * k
	var bearing := Map3DDuel.bearing(art)
	out.side = -hold * sin(bearing)
	var near := lane / 2.0 - hold * cos(bearing)
	out.front = near if closed else 0.0
	var ranks := int(repo.bal("map3d_block_ranks"))
	var tail := b.bounds_model.end.z * k
	var room := (near + lane / 2.0 - tail - rider) / maxi(ranks - 1, 1)
	var length := b.bounds_model.size.z * k * repo.bal("map3d_block_rank_clear")
	out.pitch = Vector2(maxf(lane * repo.bal("map3d_block_file_share"), b.bounds_model.size.x * k * repo.bal("map3d_block_wide_share")),
		maxf(minf(room, b.pitch.y * k), length))
	var deepest := 0.0
	for slot: int in full(repo):
		deepest = maxf(deepest, place_of(repo, tactic, slot).back)
	out.back = deepest * out.pitch.y + tail + rider - out.front
	return out
