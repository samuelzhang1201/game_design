extends GutTest
## The 3D map's view is a coordinator: it forwards to its layers and does none
## of their work, so it stays small. No other script has a line cap: a script is
## split when it holds more than one job, which a line count does not show.


func _lines(path: String) -> int:
	return FileAccess.get_file_as_string(path).split("\n").size()


## The view holds each layer's field, its bind, its step in _process and its
## forwarders, and the signals of the map's interactions; the layers do the
## work. Every new line in it must be a forwarder or a guard, and a change that
## is neither belongs in the layer. (_lines() counts split("\n").size(), one
## more than the file's own newlines.)
func test_the_view_is_a_coordinator() -> void:
	assert_lte(_lines("res://scripts/map3d/map3d_view.gd"), 640)
