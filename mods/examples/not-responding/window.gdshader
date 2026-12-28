shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform sampler2D art : source_color, filter_linear_mipmap, repeat_disable;
// The white veil that a window gets when it stops responding.
uniform float veil : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = mix(texture(art, UV).rgb, vec3(0.92), veil * 0.65) * COLOR.rgb;
}
