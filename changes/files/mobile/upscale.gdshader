// Shows the half-size sharpened picture. Every pixel is a block of the art, so no filtering.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D picture : filter_nearest, repeat_disable;

void fragment() {
	COLOR = vec4(textureLod(picture, UV, 0.0).rgb, 1.0);
}
