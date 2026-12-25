class_name Map3DLayerBorders
extends RefCounted
## The kingdom borders, the province seams and the hovered kingdom's outline,
## drawn as ribbons through Map3DLayerLines
## (Lines/KingdomBand, KingdomHalo, Kingdoms, Seams, Hover, and RealmGlow round
## the player's own realm) from the live
## MapOwnership outlines, and redrawn only when ownership moves. The new lines are
## worked out in the background (Map3DBorderDraft, a FrameJob); the old ones stay until then.

var ctx: Map3DContext
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var lines: Map3DLayerLines
## The ownership drawn, or being worked out.
var _sig := 0
var __job: FrameJob
var __anew := false  ## drawn since `refresh` last said so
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


## Has the new borders worked out when ownership moved since the ones drawn; they are drawn when the
## frame's share comes to it (FrameShare). With none drawn yet it waits for them. Whether new ones
## were drawn since it was last asked.
func refresh() -> bool:
	var drawn := lines.line_mesh("Kingdoms") != null
	if not __waits():
		var st := game.state()
		var sig := 0 if st == null else hash([st.province_owner.hash(), st.manor_province.hash()])
		if sig != _sig or not drawn:
			_sig = sig
			__job = FrameJob.new(FrameWork.For.NOW, Map3DBorderDraft.new(ctx, qual, st), __draw, "map3d borders", true)
			FrameShare.soon(ctx.share, __job)
	if not drawn:
		settle()
	var anew := __anew
	__anew = false
	return anew


## Whether new borders were drawn that `refresh` has not told of yet.
func drawn_anew() -> bool:
	return __anew


func __waits() -> bool:
	return __job != null and __job.pending


## Draws the borders being worked out, waiting for them.
func settle() -> void:
	if __waits():
		__job.finish()


func __draw(draft: Map3DBorderDraft) -> void:
	# the looks are Map3DLayerLines' line .tres (the inspector's)
	lines.lay("KingdomBand", draft.band, Map3DLayerLines.KINGDOM_BAND, Map3DPriority.KINGDOM_BAND)
	lines.lay("KingdomHalo", draft.ink, Map3DLayerLines.KINGDOM_HALO, Map3DPriority.KINGDOM_HALO)
	lines.lay("Kingdoms", draft.ink, Map3DLayerLines.KINGDOM_INK, Map3DPriority.KINGDOMS)
	lines.lay("Seams", draft.seams, Map3DLayerLines.SEAM, Map3DPriority.SEAMS)
	lines.lay("RealmGlow", draft.glow, Map3DLayerLines.REALM_GLOW, Map3DPriority.REALM_GLOW)
	_outlines = draft.outlines
	_hover_meshes.clear()
	draw_hover(_hover)
	__anew = true


## Calls the thread back and drops what it did, before the world is given back:
## it reads the world's ground.
func release() -> void:
	if __waits():
		__job.drop()
		_sig = 0  # worked out again when the map is next shown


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
