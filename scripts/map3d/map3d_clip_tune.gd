class_name Map3DClipTune
extends RefCounted
## Which clip a figure plays in a situation (map3d_animation.csv) and how long it stands its guard
## between the clips of a chain (balance.csv `map3d_unit_chain_rest_*`): what everything that takes a
## figure out of its piece's action, or gives it back, plays it by.

var rows: Dictionary = {}  ## DataRepository.map3d_animation
var rest_min_s := 0.0  ## the shortest guard between two clips of a chain
var rest_max_s := 0.0  ## the longest


static func of(repo: DataRepository) -> Map3DClipTune:
	var out := Map3DClipTune.new()
	out.rows = repo.map3d_animation
	out.rest_min_s = repo.bal("map3d_unit_chain_rest_min_s")
	out.rest_max_s = repo.bal("map3d_unit_chain_rest_max_s")
	return out


## `situation`'s row of the table (Map3DAnimator.row_of); {} when it has none.
func row(situation: String) -> Dictionary:
	return Map3DAnimator.row_of(rows, situation)


## The clip `situation` asks for, "" when it has no row.
func action(situation: String) -> String:
	return String(row(situation).get("action", ""))


## The seconds a figure takes to blend into `situation`'s clip.
func blend_s(situation: String) -> float:
	return float(row(situation).get("blend_s", 0.0))


## The chain `piece`'s arm plays `p_action` as (army_art.csv `chains`), null when it is one clip.
func chain(piece: Map3DPiece, p_action: String) -> Map3DClipChain:
	var clips: Array = piece.build.chains.get(p_action, [])
	if clips.is_empty():
		return null
	return Map3DClipChain.new(clips, rest_min_s, rest_max_s, action(Map3DSituations.CHAIN_GUARD), blend_s(Map3DSituations.CHAIN_GUARD))
