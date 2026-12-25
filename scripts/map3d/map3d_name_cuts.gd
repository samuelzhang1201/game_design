class_name Map3DNameCuts
extends Control
## The kingdoms' names cut ahead, in every size a zoom letters them in (MapLettering.cuts), from the
## map's first frame on: under the title, whose map shows no HUD, so that a reign opens with them done.
## The next name is a work of the frame's share (FrameShare). Its letters are cut when the frame is
## drawn, which also hands the graphics card their picture again, so it counts as an upload; once it is
## drawn the one after it is asked for. Frees itself when the last is cut.

var __repo: DataRepository
var __share: FrameShare
var __uncut: Array[Map3DName] = []
var __due := false  ## the frame being drawn cuts the next one
var __cutting := FrameWork.new(FrameWork.For.AHEAD, __ask, true)


func _init(repo: DataRepository, share: FrameShare) -> void:
	__repo = repo
	__share = share
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for cut in MapLettering.cuts(repo.bal("map_label_min_px"), repo.bal("map_label_hide_px")):
		for code: String in repo.kingdoms:
			var named := Map3DName.new()
			named.text = repo.kingdoms[code].label
			named.cut = cut
			__uncut.append(named)


func _ready() -> void:
	FrameShare.soon(__share, __cutting)


func __ask() -> bool:
	__due = true
	queue_redraw()
	return true


## Letters the next name where nobody sees it.
func _draw() -> void:
	if not __due:
		return
	__due = false
	var font := UiPalette.map_label_font()
	if font != null and not __uncut.is_empty():
		var named: Map3DName = __uncut.pop_back()
		var out_of_sight := Vector2.ONE * -10000.0
		MapLettering.draw_centred(self, __repo, font, named.text, out_of_sight, named.cut,
			Rect2(out_of_sight, Vector2.ONE), 1.0, named.cut)
	if font == null or __uncut.is_empty():
		queue_free()
	else:
		FrameShare.soon(__share, __cutting)
