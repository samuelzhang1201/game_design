class_name TacticPicture
extends Control
## A tactic drawn small: an arrowhead for each man of a full block, where he would stand on the map
## and the way he would look (Map3DBlock.place_of), the foe towards the top.

## The room round the block and the size of an arrowhead, in its files' and ranks' rooms.
const MARGIN := 0.7
const HEAD := 0.42

var __places: Array[Map3DBlock.Place] = []
var __ink := Color.WHITE


func show_tactic(repo: DataRepository, tactic: String, ink: Color) -> void:
	__places.assign(range(Map3DBlock.full(repo)).map(
		func(slot: int) -> Map3DBlock.Place: return Map3DBlock.place_of(repo, tactic, slot)))
	set_ink(ink)


func set_ink(ink: Color) -> void:
	__ink = ink
	queue_redraw()


func _draw() -> void:
	if __places.is_empty():
		return
	var round_it := Rect2(__places[0].across, __places[0].back, 0, 0)
	for place in __places:
		round_it = round_it.expand(Vector2(place.across, place.back))
	round_it = round_it.grow(MARGIN)
	var k := minf(size.x / maxf(round_it.size.x, 4.6), size.y / maxf(round_it.size.y, 3.4))  # a plain block's own size at most
	for place in __places:
		var at := size / 2.0 + (Vector2(place.across, place.back) - round_it.get_center()) * k
		var turn := Transform2D(deg_to_rad(place.turn_deg), at)
		draw_colored_polygon(turn * PackedVector2Array([Vector2(0, -HEAD) * k, Vector2(HEAD * 0.8, HEAD) * k,
			Vector2(0, HEAD * 0.5) * k, Vector2(-HEAD * 0.8, HEAD) * k]), __ink)
