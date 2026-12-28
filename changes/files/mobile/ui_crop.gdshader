// shaders/canvas/premultiplied_viewport.gdshader, but only covering the part of the screen that has
// windows on it. Blending the empty rest is wasted work.
shader_type canvas_item;
render_mode blend_premul_alpha;

// Left, top, right and bottom, as fractions of the container.
uniform vec4 area = vec4(0.0, 0.0, 1.0, 1.0);

uniform vec2 container_size;

varying float modulate_alpha;

void vertex() {
	modulate_alpha = COLOR.a;
	VERTEX = mix(area.xy, area.zw, UV) * container_size;
	UV = mix(area.xy, area.zw, UV);
}

void fragment() {
	COLOR.rgb *= modulate_alpha;
}
