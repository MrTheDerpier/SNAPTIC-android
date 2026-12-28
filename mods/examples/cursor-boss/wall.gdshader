shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// The edge of the screen. Only shows itself when Anon is near.
uniform vec3 player = vec3(0.0, -1000.0, 0.0);

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float near = 1.0 - smoothstep(2.0, 8.0, distance(at, player));
	vec2 line = abs(fract(vec2(at.x + at.z, at.y) / 1.5) - 0.5);
	float grid = step(0.44, max(line.x, line.y));
	ALBEDO = mix(vec3(0.25, 0.35, 1.0), vec3(1.0), grid * 0.4);
	ALPHA = near * (0.12 + 0.6 * grid);
}
