shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_mix;

// The paper you draw on: a grid that is only there around the pen.

uniform vec3 pen;
uniform vec3 color : source_color = vec3(1.0);
uniform float strength = 1.0;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = abs(fract(UV) - 0.5);
	float width = fwidth(UV.x) + fwidth(UV.y);
	float grid = smoothstep(0.5 - max(0.04, width), 0.5, max(cell.x, cell.y));
	float near = 1.0 - smoothstep(1.5, 9.0, distance(at, pen));
	ALBEDO = color;
	ALPHA = (grid * 0.55 + 0.05) * near * near * strength;
}
