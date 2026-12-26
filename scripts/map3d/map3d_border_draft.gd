class_name Map3DBorderDraft
extends FrameLabour
## The borders of one moment, worked out away from the frame: made on the main thread, where it
## takes what it reads (a copy of the two maps that say who holds what, never the game's state),
## then `work` on a thread, then read by Map3DLayerBorders. Its lines are ribbon arrays (Map3DBorders.ribbon_arrays).

## Every kingdom's border: the ink's and its halo's.
var ink: Array = []
## The same borders as the realm band, each in its kingdom's colour.
var band: Array = []
## The province seams.
var seams: Array = []
## The player's own realm's rim.
var glow: Array = []
## Kingdom -> its border alone, for the pointer resting on it.
var outlines: Dictionary = {}

var _repo: DataRepository
## Province -> the kingdom that holds it, and manor -> its province, where they are not the pack's.
var __province_owner: Dictionary
var __manor_province: Dictionary
var _meta: Dictionary
var _step_m: float
var _height: Callable
var _realm: String
var _colours: Dictionary = {}
## How far to either side of a point water makes it coast, metres; 0 draws the coast too.
var _coast_m := 0.0


func _init(ctx: Map3DContext, qual: Map3DQualityView, state: GameState) -> void:
	_repo = ctx.repo
	var held := MapOwnership.copy_of(state)
	__province_owner = held.province_owner
	__manor_province = held.manor_province
	_meta = ctx.meta
	_step_m = qual.line_step()
	_height = ctx.height_at
	_realm = _repo.resolve_realm("player_realm")
	for code: String in _repo.kingdoms:
		_colours[code] = MapPalette.color_of(_repo, code)
	# without a terrain (a fixture) every point would read as water
	if _repo.bal("map3d_border_skip_coast") > 0.0 and ctx.terrain != null:
		_coast_m = _repo.bal("map3d_border_coast_probe_m")


## Fills the lines and returns itself. The borders keep to the land: a coast is the shore's to draw.
func work() -> Map3DBorderDraft:
	var held := GameState.new()  # the thread's own: MapOwnership reads who holds what off a state
	held.province_owner = __province_owner
	held.manor_province = __manor_province
	var all: Array = []
	var colours: Array = []
	for code: String in _repo.kingdoms:
		# turned inward for the band and the rim, which reach one way; the ink reaches both
		var lines := Map3DBorders.inward_rings(Map3DBorders.kingdom_lines(_repo, held, _meta, code, _step_m))
		if _coast_m > 0.0:
			lines = Map3DBorders.land_runs(lines, _wet, _coast_m)
		outlines[code] = Map3DBorders.ribbon_arrays(lines, _height)
		if code == _realm:
			glow = Map3DBorders.ribbon_arrays(lines, _height, [], true)
		all.append_array(lines)
		for i in lines.size():
			colours.append(_colours[code])
	ink = Map3DBorders.ribbon_arrays(all, _height)
	band = Map3DBorders.ribbon_arrays(all, _height, [], true, colours)
	seams = Map3DBorders.ribbon_arrays(Map3DBorders.seam_lines(_repo, held, _meta, _step_m), _height)
	return self


func _wet(xz: Vector2) -> bool:
	return float(_height.call(xz)) < float(_meta.get("sea_y", 0.0)) + 0.5
