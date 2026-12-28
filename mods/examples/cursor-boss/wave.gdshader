shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// A low wall around a click. The mesh is a tube of 1 by 1 meter that gets scaled.
uniform vec4 color : source_color = vec4(0.05, 0.12, 1.0, 1.0);
uniform float fade = 1.0;

varying float height;

void vertex() {
	height = VERTEX.y + 0.5;
}

void fragment() {
	// Solid lines at the bottom and top, so that it stands out on a white floor as well as on a dark one.
	float bottom = step(height, 0.2);
	float top = step(0.9, height);
	float bands = step(0.5, fract(height * 3.0 - TIME * 4.0));
	ALBEDO = mix(color.rgb, vec3(1.0), max(top, bands * 0.35 * (1.0 - bottom)));
	ALPHA = color.a * fade * max(max(bottom, top * 0.8), 0.6 - 0.3 * height);
}
