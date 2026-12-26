class_name Map3DCommanderFigure
extends RefCounted
## The mounted commander's model (scenes/models/units/commander.tscn): one mesh of
## two surfaces, the body, horse and staff on the atlas and the banner's CLOTH, which
## carries its realm's flag.

const SCENE := "res://scenes/models/units/commander.tscn"
const CLOTH := "banner_cloth"  ## the cloth surface's material name in the .glb
const TINT := "commander"  ## his overlay's key in GameArt.UNIT_REALM_TINT
const _BARE := &"commander_bare_cloth"  ## the scene's own cloth material, kept on the mesh
const _PLAIN := &"commander_plain_body"  ## the scene's own body material, kept on the mesh

static var _cloths: Dictionary = {}  ## [scene cloth material, flag] -> that cloth with the flag on it
static var _dyed: Dictionary = {}  ## [scene body material, overlay] -> that body with the overlay as its next pass


## The index of the cloth surface on `mesh`, -1 when it has none.
static func cloth_surface(mesh: MeshInstance3D) -> int:
	for i in mesh.mesh.get_surface_count():
		var mat := mesh.mesh.surface_get_material(i)
		if mat != null and mat.resource_name == CLOTH:
			return i
	return -1


## Puts `flag` (a realm's, Map3DNationalFlag.texture_for) on the banner of `figure`, an
## instance of the scene; null leaves the scene's bare cloth (a realm with no flag art).
## Every commander of one realm shares one material.
static func set_flag(figure: Node, flag: Texture2D) -> void:
	for mesh: MeshInstance3D in Map3DUnits.meshes(figure):
		var i := cloth_surface(mesh)
		if i < 0:
			continue
		if not mesh.has_meta(_BARE):
			mesh.set_meta(_BARE, mesh.get_surface_override_material(i))
		var bare := mesh.get_meta(_BARE) as BaseMaterial3D
		var key := [bare, flag]
		if flag != null and not _cloths.has(key):
			var dyed := bare.duplicate() as BaseMaterial3D
			dyed.albedo_color = Color.WHITE  # the flag's own colours
			dyed.albedo_texture = flag
			_cloths[key] = dyed
		mesh.set_surface_override_material(i, _cloths[key] if flag != null else bare)


## The index of the body surface on `mesh` (the atlas: rider, horse, staff), -1 when it has none.
static func body_surface(mesh: MeshInstance3D) -> int:
	var cloth := cloth_surface(mesh)
	for i in mesh.mesh.get_surface_count():
		if i != cloth:
			return i
	return -1


## Dyes the coat of `figure` in the colour his realm's soldiers wear (Map3DUnitDress.tint_of).
## The BODY surface takes a copy of the scene's material, shared by every commander, whose next
## pass is the tint overlay (GameArt.UNIT_REALM_TINT's `commander`: the model's tunic mask), and
## the mesh the colour as `realm_tint`. That overlay's own next pass, set in its .tres, dyes the
## horse's trapper by a second mask at the cavalry's anchor: the instance colour reaches every pass.
## Never a `material_overlay`: that draws on the cloth too, whose UVs span the whole mask. A realm
## with no palette colour keeps the scene's own material.
static func set_tint(figure: Node, repo: DataRepository, kingdom_code: String) -> void:
	var table := GameArt.table(GameArt.UNIT_REALM_TINT)
	var overlay := table.of(TINT) as Material if table != null else null
	var dye := overlay != null and MapPalette.color_of(repo, kingdom_code) != MapPalette.FALLBACK
	for mesh: MeshInstance3D in Map3DUnits.meshes(figure):
		if cloth_surface(mesh) < 0:
			continue   # not his own mesh: the torch he carries by night (Map3DUnitFires)
		var i := body_surface(mesh)
		if i < 0:
			continue
		if not mesh.has_meta(_PLAIN):
			mesh.set_meta(_PLAIN, mesh.get_surface_override_material(i))
		var plain := mesh.get_meta(_PLAIN) as Material
		var key := [plain, overlay]
		if dye and not _dyed.has(key):
			var body := plain.duplicate() as Material
			body.next_pass = overlay
			_dyed[key] = body
		mesh.set_surface_override_material(i, _dyed[key] if dye else plain)
		if dye:
			mesh.set_instance_shader_parameter("realm_tint", Map3DUnitDress.tint_of(repo, kingdom_code))


## A mounted figure under `parent` that rides for `realm` in a show before a battle (Map3DEnvoyShow,
## Map3DRiteShow): in its colour, under its flag, not yet placed; null when the model is missing.
static func rides_for(repo: DataRepository, flags: ArtTable, realm: String, parent: Node3D) -> Node3D:
	var scene := Map3DAssetCache.scene(SCENE)
	if scene == null:
		Map3DWorldLoader.warn_once("commander", "map3d units: no model at " + SCENE)
		return null
	var out := scene.instantiate() as Node3D
	parent.add_child(out)  # no owner: never saved into the authored scene
	set_flag(out, Map3DNationalFlag.texture_for(repo, flags, realm))
	set_tint(out, repo, realm)
	Map3DFigureFront.apply(out)  # drawn over houses and woods
	return out


## The scale of `figure`, not yet placed, that makes it as large as a commander among his men in a battle.
static func battle_scale(ctx: Map3DContext, cam: Map3DCameraView, figure: Node3D) -> float:
	var repo := ctx.repo
	return Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), cam.view_size.y,
		Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), cam.view_size.y),
		maxf(Map3DUnits.model_size(figure).y, 0.01), repo.bal("map3d_commander_size"))
