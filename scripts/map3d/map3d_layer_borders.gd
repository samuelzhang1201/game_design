class_name Map3DLayerBorders
extends RefCounted
## The kingdom borders, the province seams and the hovered kingdom's outline
## (spec 2026-09-20 §1), drawn as ribbons through Map3DLayerLines
## (Lines/KingdomBand, KingdomHalo, Kingdoms, Seams, Hover, and RealmGlow round
## the player's own realm) from the live
## MapOwnership outlines, and rebuilt only when ownership moves — the same
## signature WorldMapView keys its rings on.

var ctx: Map3DContext
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var lines: Map3DLayerLines
var _sig := 0
## The hovered kingdom ("" none) and each kingdom's draped mesh, kept until
## ownership turns.
var _hover := ""
var _hover_meshes: Dictionary = {}


func bind(p_ctx: Map3DContext, p_game: Map3DGameView, p_lines: Map3DLayerLines, p_qual: Map3DQualityView = null) -> void:
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	ctx = p_ctx
	game = p_game
	lines = p_lines


## Rebuild the realm band, the halo, the ink and the seams if ownership moved
## since they were built (the signature WorldMapView keys its rings on).
func refresh() -> bool:
	var st := game.state()
	var sig := 0 if st == null else hash([st.province_owner.hash(), st.manor_province.hash()])
	if sig == _sig and lines.line_mesh("Kingdoms") != null:
		return false
	_sig = sig
	_hover_meshes.clear()
	draw_hover(_hover)
	_build(st)
	return true


func _build(st: GameState) -> void:
	var repo := ctx.repo
	var step := qual.line_step()
	# The kingdom border (spec 2026-09-19-map3d-border-look,
	# replacing the thin solid black line): a band in the realm's
	# own colour inside each outline, fading inward — ONE mesh, the colour per
	# vertex; where two kingdoms meet each draws its band on its own side — a
	# pale halo, and the warm ink line over both.
	var rings: Array = []
	var bands: Array = []
	var band_colours: Array = []
	for code: String in repo.kingdoms:
		var own := Map3DBorders.kingdom_lines(repo, st, ctx.meta, code, step)
		rings.append_array(own)
		var c := MapPalette.color_of(repo, code)
		for r: PackedVector2Array in Map3DBorders.inward_rings(own):
			bands.append(r)
			band_colours.append(c)
	# the coast is the shore's to draw (look route 2026-09-30): the ink, the
	# halo and the band keep to the land borders
	# (without a terrain — a fixture — every point would read as water)
	if _skips_coast():
		rings = _land_only(rings)
		var kept_bands: Array = []
		var kept_colours: Array = []
		for bi in bands.size():
			for run: PackedVector2Array in _land_only([bands[bi]]):
				kept_bands.append(run)
				kept_colours.append(band_colours[bi])
		bands = kept_bands
		band_colours = kept_colours
	# the looks are Map3DLayerLines' line .tres (the
	# inspector's); each kingdom's band wears its realm's colour per vertex
	lines.set_lines("KingdomBand", bands, Map3DLayerLines.KINGDOM_BAND, Map3DPriority.KINGDOM_BAND,
		band_colours)
	lines.set_lines("KingdomHalo", rings, Map3DLayerLines.KINGDOM_HALO, Map3DPriority.KINGDOM_HALO)
	lines.set_lines("Kingdoms", rings, Map3DLayerLines.KINGDOM_INK, Map3DPriority.KINGDOMS)
	lines.set_lines("Seams", Map3DBorders.seam_lines(repo, st, ctx.meta, step),
		Map3DLayerLines.SEAM, Map3DPriority.SEAMS)
	lines.set_lines("RealmGlow", realm_glow_lines(st, step), Map3DLayerLines.REALM_GLOW,
		Map3DPriority.REALM_GLOW)


## The player's own realm, lit (王国疆域加一圈淡淡的亮边 —
## the far view's focal point): its outline's inward rings on land only, which
## lines/realm_glow.tres draws as a pale rim fading inward.
func realm_glow_lines(st: GameState, step: float) -> Array:
	var code := ctx.repo.resolve_realm("player_realm")
	if not ctx.repo.kingdoms.has(code):
		return []
	var inward := Map3DBorders.inward_rings(Map3DBorders.kingdom_lines(ctx.repo, st, ctx.meta, code, step))
	return _land_only(inward) if _skips_coast() else inward


## Whether the coast is left to the shore (map3d_border_skip_coast; without a
## terrain — a fixture — every point would read as water).
func _skips_coast() -> bool:
	return ctx.repo.bal("map3d_border_skip_coast") > 0.0 and ctx.terrain != null


## The runs of `rings` over land (Map3DBorders.land_runs).
func _land_only(rings: Array) -> Array:
	var sea_y := float(ctx.meta.get("sea_y", 0.0))
	var wet := func(xz: Vector2) -> bool: return ctx.height_at(xz) < sea_y + 0.5
	return Map3DBorders.land_runs(rings, wet, ctx.repo.bal("map3d_border_coast_probe_m"))


## The hovered kingdom's live outline in the border's own ink, wider — the
## 2D map's hover ribbon (map3d_hover_border_width_px); "" clears it. Like the
## border it keeps to the land (visual review 2026-10-05: a hover inked the
## whole coast, which is the shore's to draw).
func draw_hover(kingdom: String) -> void:
	_hover = kingdom
	if kingdom == "" or _hover_meshes.has(kingdom):
		var mesh: ArrayMesh = _hover_meshes.get(kingdom)
		lines.put_baked("Hover", mesh, mesh.surface_get_material(0) as ShaderMaterial
			if mesh != null else null)
		return
	var own := Map3DBorders.kingdom_lines(ctx.repo, game.state(), ctx.meta,
		kingdom, qual.line_step())
	var outline := _land_only(own) if _skips_coast() else own
	lines.set_lines("Hover", outline, Map3DLayerLines.HOVER, Map3DPriority.HOVER)
	_hover_meshes[kingdom] = lines.line_mesh("Hover")


func hovered() -> String:
	return _hover
