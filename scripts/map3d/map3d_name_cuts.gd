class_name Map3DNameCuts
extends Control
## The kingdoms' names cut ahead, in every size a zoom letters them in (MapLettering.cuts), a little in
## each frame from the map's first on: under the title, whose map shows no HUD, so that a reign opens
## with them done. Each of those frames also hands the graphics card the letters' picture again, which
## takes longer than USEC and is not counted in it. Frees itself when the last is cut.

## How long of each frame cuts, in microseconds.
const USEC := 1000

var __repo: DataRepository
var __uncut: Array[Map3DName] = []


func _init(repo: DataRepository) -> void:
	__repo = repo
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for cut in MapLettering.cuts(repo.bal("map_label_min_px"), repo.bal("map_label_hide_px")):
		for code: String in repo.kingdoms:
			var named := Map3DName.new()
			named.text = String(repo.kingdoms[code]["label"])
			named.cut = cut
			__uncut.append(named)


func _process(_delta: float) -> void:
	if __uncut.is_empty():
		queue_free()
	else:
		queue_redraw()


## Letters names where nobody sees them.
func _draw() -> void:
	var font := UiPalette.map_label_font()
	var until := Time.get_ticks_usec() + USEC
	var out_of_sight := Vector2.ONE * -10000.0
	while font != null and not __uncut.is_empty() and Time.get_ticks_usec() < until:
		var named: Map3DName = __uncut.pop_back()
		MapLettering.draw_centred(self, __repo, font, named.text, out_of_sight, named.cut,
			Rect2(out_of_sight, Vector2.ONE), 1.0, named.cut)
