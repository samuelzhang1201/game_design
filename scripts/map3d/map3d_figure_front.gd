class_name Map3DFigureFront
extends RefCounted
## A map figure is drawn over the houses and woods it stands among (owner 2026-12-01: 人物和建筑
## 重叠时，人物应该完全覆盖建筑之上，同理，人物遇上植被也是，显示人物优先). Each figure surface
## drawn by a StandardMaterial3D (the scene's glTF material, a commander's dyed copy, his banner
## cloth) wears instead a copy of FRONT — the same look in figure_front.gdshader, its depth pulled
## toward the camera (figure_front.gdshaderinc, project shader global `figure_pull`) — keeping the
## material's next passes (the tint overlays, pulled alike). One copy per source material, shared
## by every figure. Only the map's figures: the WAR ROOM keeps the scene's own material.

const FRONT := preload("res://scenes/map3d/materials/figure_front.tres")
const _SOURCE := &"figure_front_source"

static var _fronts: Dictionary = {}


## Every mesh under `node` (a flag's own cloth, drawn by material_override, left alone).
static func apply(node: Node) -> void:
	if node is MeshInstance3D:
		_apply_mesh(node as MeshInstance3D)
	for c in node.get_children():
		apply(c)


static func _apply_mesh(m: MeshInstance3D) -> void:
	if m.mesh == null or m.material_override != null:
		return
	for i in m.mesh.get_surface_count():
		var own := m.get_active_material(i) as StandardMaterial3D
		if own != null:
			m.set_surface_override_material(i, front_of(own))


## The pulled copy of `own` (cached).
static func front_of(own: StandardMaterial3D) -> ShaderMaterial:
	if _fronts.has(own):
		return _fronts[own]
	var f := FRONT.duplicate() as ShaderMaterial
	f.set_meta(_SOURCE, own)
	f.render_priority = own.render_priority
	f.next_pass = own.next_pass
	f.set_shader_parameter("albedo_color", own.albedo_color)
	f.set_shader_parameter("albedo_texture", own.albedo_texture)
	f.set_shader_parameter("metallic", own.metallic)
	f.set_shader_parameter("metallic_texture", own.metallic_texture)
	f.set_shader_parameter("metallic_channel", _channel(own.metallic_texture_channel))
	f.set_shader_parameter("roughness", own.roughness)
	f.set_shader_parameter("roughness_texture", own.roughness_texture)
	f.set_shader_parameter("roughness_channel", _channel(own.roughness_texture_channel))
	f.set_shader_parameter("specular", own.metallic_specular)
	f.set_shader_parameter("normal_enabled", own.normal_enabled)
	f.set_shader_parameter("normal_texture", own.normal_texture)
	f.set_shader_parameter("normal_scale", own.normal_scale)
	f.set_shader_parameter("backlight_enabled", own.backlight_enabled)
	f.set_shader_parameter("backlight", own.backlight)
	_fronts[own] = f
	return f


## The scene's own material behind `mat` (itself when it is not a pulled copy).
static func source_of(mat: Material) -> Material:
	return mat.get_meta(_SOURCE) if mat != null and mat.has_meta(_SOURCE) else mat


static func _channel(ch: int) -> Vector4:
	var v := Vector4.ZERO
	v[ch] = 1.0
	return v
