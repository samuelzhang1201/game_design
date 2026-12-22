shader_type spatial;
// A map figure's own material (the glTF StandardMaterial3D of its scene, copied over by
// Map3DFigureFront) drawn with its depth pulled toward the camera (figure_front.gdshaderinc),
// so houses and woods never hide it. The WAR ROOM keeps reading the scene's own material.
render_mode cull_disabled;
#include "res://scenes/map3d/materials/figure_front.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float metallic = 0.0;
uniform sampler2D metallic_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 metallic_channel = vec4(0.0, 0.0, 1.0, 0.0);
uniform float roughness = 1.0;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 roughness_channel = vec4(0.0, 1.0, 0.0, 0.0);
uniform float specular = 0.5;
uniform bool normal_enabled = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_scale = 1.0;
uniform bool backlight_enabled = false;
uniform vec4 backlight : source_color = vec4(0.0, 0.0, 0.0, 1.0);

void vertex() {
	POSITION = figure_front_position((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, 0.0);
}

void fragment() {
	ALBEDO = albedo_color.rgb * texture(albedo_texture, UV).rgb;
	METALLIC = metallic * dot(texture(metallic_texture, UV), metallic_channel);
	ROUGHNESS = roughness * dot(texture(roughness_texture, UV), roughness_channel);
	SPECULAR = specular;
	if (normal_enabled) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (backlight_enabled) {
		BACKLIGHT = backlight.rgb;
	}
	EMISSION = figure_rim_light(VERTEX, NORMAL, VIEW_MATRIX);
}
