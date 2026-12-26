shader_type canvas_item;
// A bank of mist over a shot of the opening (OpeningLayerShot): two sheets of the same noise
// sliding past each other, thin at the bank's edges. The node's modulate is its colour and
// how thick it is.

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform float drifted = 0.0;                      // how far it has drifted, a share of its width
uniform vec2 grain = vec2(1.6, 0.5);              // how many times the noise lies across it and down it
uniform float thin : hint_range(0.0, 1.0) = 0.25; // noise under this is clear air
uniform float thick : hint_range(0.0, 1.0) = 0.95;// noise over this is mist at its thickest

void fragment() {
	vec2 at = UV * grain;
	float near = texture(noise, at - vec2(drifted * grain.x, 0.0)).r;
	float far = texture(noise, at * 0.63 + vec2(0.37 - drifted * grain.x * 0.45, 0.21)).r;
	float bank = smoothstep(0.0, 0.5, UV.y) * smoothstep(1.0, 0.5, UV.y);
	COLOR.a *= smoothstep(thin, thick, 0.5 * (near + far)) * bank;
}
