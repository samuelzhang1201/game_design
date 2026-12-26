class_name Map3DUnitDress
extends RefCounted
## Each map figure's tunic in its realm's colour, so
## the sides of a mixed fight are told apart at a glance. A figure mesh of an arm listed in
## GameArt.UNIT_REALM_TINT takes that table's overlay material (it paints the model's tunic mask
## over the scene's own material, which the WAR ROOM's tin and ink keep reading) in the realm's
## colour (`dyed`): one material for every figure of a model and a realm, never a value of the
## figure's own, for which the renderer has few places (docs/architecture/MAP3D.md). An arm with no
## entry keeps its own colours; a mesh not drawn from the overlay's `albedo_atlas` (a prop on its own
## texture) is left bare.

static var _dyed: Dictionary[Array, Material] = {}  ## [overlay, colour] -> that overlay in the colour


## The tunics, the unit's mounted commander under his realm's banner (Map3DCommanderRider), and
## every figure drawn over the houses and woods it stands among (Map3DFigureFront).
## No SOLDIER carries a standard (every soldier of a unit alike); the standard's
## scene stays an argument because the Units layer still passes it.
static func sync(repo: DataRepository, piece: Map3DPiece, reg: Unit, realm_flags: ArtTable,
		_national_standard: PackedScene) -> void:
	paint(piece, cloth_of(repo, reg), GameArt.table(GameArt.UNIT_REALM_TINT))
	Map3DCommanderRider.sync(repo, piece, reg, realm_flags)
	if piece.build.node != null:
		Map3DFigureFront.apply(piece.build.node)  # drawn over houses and woods
		Map3DUnitGround.shade(repo, piece)  # and seated on the ground by the shade at his feet


## The realm's map colour as cloth: its hue at saturation `sat`, and the value whose linear
## relative luminance is `lum` — every realm's tunic equally light and equally strong, told apart by
## hue alone (one HSV value would leave a sky-blue tunic far lighter than a coral one, and the palette's
## more vivid blue louder than its red).
static func tint(base: Color, sat: float, lum: float) -> Color:
	var s := sat if base.s > 0.01 else 0.0  # a grey (MapPalette.FALLBACK) has no hue to tint
	var lo := 0.0
	var hi := 1.0
	for i in 30:
		var mid := (lo + hi) * 0.5
		if luminance(Color.from_hsv(base.h, s, mid)) < lum:
			lo = mid
		else:
			hi = mid
	return Color.from_hsv(base.h, s, (lo + hi) * 0.5)


## Linear relative luminance (Rec. 709) of an sRGB colour.
static func luminance(c: Color) -> float:
	var l := c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b


static func tint_of(repo: DataRepository, kingdom_code: String) -> Color:
	return tint(MapPalette.color_of(repo, kingdom_code), float(repo.bal("map3d_unit_tint_sat")),
		float(repo.bal("map3d_unit_tint_lum")))


## What the men of `reg` wear: their realm's colour, a hired company its own (company_<code> of the
## palette, as it stands there: a grey and a white have no hue to even out).
static func cloth_of(repo: DataRepository, reg: Unit) -> Color:
	return MapPalette.named(repo, "company_" + reg.company) if reg.company != "" else tint_of(repo, reg.kingdom_code)


## `overlay` in `colour`, its next passes too (the commander's trapper): the one copy every figure
## of its model and that colour wears. `overlay` itself, the editor's, is never written to.
static func dyed(overlay: Material, colour: Color) -> Material:
	var key := [overlay, colour]
	if not _dyed.has(key):
		var copy := overlay.duplicate() as Material
		if copy is ShaderMaterial:
			(copy as ShaderMaterial).set_shader_parameter("realm_tint", colour)
		if overlay.next_pass != null:
			copy.next_pass = dyed(overlay.next_pass, colour)
		_dyed[key] = copy
	return _dyed[key]


## Every figure mesh of `piece` (a physical-groups piece's too, groups placed later included)
## wears `table`'s material for the piece's model and the realm's tint; set only where it differs.
static func dress(repo: DataRepository, piece: Map3DPiece, kingdom_code: String, table: ArtTable) -> void:
	paint(piece, tint_of(repo, kingdom_code), table)


## Every figure mesh of `piece` wears `table`'s material for the piece's model and the tint
## `colour` (a figure drawn beside a piece in its colours: a champion, Map3DDuelShow).
static func paint(piece: Map3DPiece, colour: Color, table: ArtTable) -> void:
	var mat := table.of(piece.build.model) as Material if table != null else null
	if mat == null:
		return
	var atlas: Texture2D = (mat as ShaderMaterial).get_shader_parameter("albedo_atlas") if mat is ShaderMaterial else null
	var worn := dyed(mat, colour)
	piece.looks.tint = colour
	piece.looks.has_tint = true
	for fig: Node in _figures(piece):
		for m: MeshInstance3D in _bodies(fig):
			if not _on_atlas(m, atlas):
				continue  # a carried prop on its own texture (the archer's bow, quiver, arrow)
			if m.material_overlay != worn:
				m.material_overlay = worn


## Whether mesh `m` is drawn from `atlas`, the one its overlay's mask is painted on (no atlas: any mesh).
static func _on_atlas(m: MeshInstance3D, atlas: Texture2D) -> bool:
	if atlas == null or m.mesh == null or m.mesh.get_surface_count() == 0:
		return atlas == null
	var own := Map3DFigureFront.source_of(m.get_active_material(0)) as BaseMaterial3D
	return own == null or own.albedo_texture == atlas


static func _figures(piece: Map3DPiece) -> Array:
	if not piece.in_battle():
		return piece.build.figs
	var out: Array = []
	for group: Map3DPiece.Group in piece.battle.groups:
		out.append_array(_figures(group.figure))
	return out


## A figure's meshes, not its carried standard's.
static func _bodies(node: Node) -> Array:
	var out: Array = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		if not c is Map3DNationalFlag:
			out.append_array(_bodies(c))
	return out
