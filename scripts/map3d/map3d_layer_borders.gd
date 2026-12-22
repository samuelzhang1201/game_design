class_name Map3DLayerBorders
extends RefCounted
## The kingdom borders, the province seams and the hovered kingdom's outline,
## drawn as ribbons through Map3DLayerLines
## (Lines/KingdomBand, KingdomHalo, Kingdoms, Seams, Hover, and RealmGlow round
## the player's own realm) from the live
## MapOwnership outlines, and redrawn only when ownership moves. A worker works
## the new lines out (Map3DBorderDraft); the old ones stay until they are ready.

var ctx: Map3DContext
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var lines: Map3DLayerLines
## The ownership drawn, or being worked out.
var _sig := 0
var _draft: Map3DBorderDraft
var _job_id := -1  ## the worker's task, -1 for none
## The hovered kingdom ("" none), each kingdom's outline as last worked out,
## and the meshes made of them so far.
var _hover := ""
var _outlines: Dictionary = {}
var _hover_meshes: Dictionary = {}


func bind(p_ctx: Map3DContext, p_game: Map3DGameView, p_lines: Map3DLayerLines, p_qual: Map3DQualityView = null) -> void:
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	ctx = p_ctx
	game = p_game
	lines = p_lines


## Sends a worker for the new borders when ownership moved since the ones drawn,
## and draws them once it is back: whether they were drawn now. With none drawn
## yet it waits for them.
func refresh() -> bool:
	var drawn := lines.line_mesh("Kingdoms") != null
	if _job_id < 0:
		var st := game.state()
		var sig := 0 if st == null else hash([st.province_owner.hash(), st.manor_province.hash()])
		if sig == _sig and drawn:
			return false
		_sig = sig
		_draft = Map3DBorderDraft.new(ctx, qual, st)
		_job_id = WorkerThreadPool.add_task(_draft.work, false, "map3d borders")
	if drawn and not ready():
		return false
	settle()
	return true


## Whether new borders wait to be drawn.
func ready() -> bool:
	return _job_id >= 0 and WorkerThreadPool.is_task_completed(_job_id)


## Draws the borders being worked out, waiting for them.
func settle() -> void:
	if _job_id < 0:
		return
	var draft := _joined()
	# the looks are Map3DLayerLines' line .tres (the inspector's)
	lines.lay("KingdomBand", draft.band, Map3DLayerLines.KINGDOM_BAND, Map3DPriority.KINGDOM_BAND)
	lines.lay("KingdomHalo", draft.ink, Map3DLayerLines.KINGDOM_HALO, Map3DPriority.KINGDOM_HALO)
	lines.lay("Kingdoms", draft.ink, Map3DLayerLines.KINGDOM_INK, Map3DPriority.KINGDOMS)
	lines.lay("Seams", draft.seams, Map3DLayerLines.SEAM, Map3DPriority.SEAMS)
	lines.lay("RealmGlow", draft.glow, Map3DLayerLines.REALM_GLOW, Map3DPriority.REALM_GLOW)
	_outlines = draft.outlines
	_hover_meshes.clear()
	draw_hover(_hover)


## Calls the worker back and drops what it did, before the world is given back:
## it reads the world's ground.
func release() -> void:
	if _job_id >= 0:
		_joined()
		_sig = 0  # worked out again when the map is next shown


func _joined() -> Map3DBorderDraft:
	WorkerThreadPool.wait_for_task_completion(_job_id)
	_job_id = -1
	var draft := _draft
	_draft = null
	return draft


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _job_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_job_id)


## The hovered kingdom's outline in the border's own ink, wider
## (lines/hover.tres); "" clears it. Like the border it keeps to the land.
func draw_hover(kingdom: String) -> void:
	_hover = kingdom
	var mesh: ArrayMesh = _hover_meshes.get(kingdom)
	if mesh != null or not _outlines.has(kingdom):
		lines.put_baked("Hover", mesh, mesh.surface_get_material(0) as ShaderMaterial if mesh != null else null)
		return
	lines.lay("Hover", _outlines[kingdom], Map3DLayerLines.HOVER, Map3DPriority.HOVER)
	_hover_meshes[kingdom] = lines.line_mesh("Hover")


func hovered() -> String:
	return _hover
