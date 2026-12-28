shader_type spatial;
render_mode unshaded, shadows_disabled;

// The desktop Anon fights on. The mesh lies flat, in meters.
uniform vec2 half_size = vec2(34.0, 26.0);
uniform sampler2D logo : source_color, filter_nearest, repeat_disable;

varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	vec2 cell = floor(at / 4.0);
	float checker = mod(cell.x + cell.y, 2.0);
	vec3 color = mix(vec3(0.80, 0.82, 1.0), vec3(0.86, 0.88, 1.0), checker);
	vec2 line = abs(fract(at / 4.0) - 0.5);
	color = mix(color, vec3(0.70, 0.73, 1.0), step(0.488, max(line.x, line.y)));
	// A big arrow in the middle.
	vec2 uv = (at + vec2(6.0, 8.5)) / vec2(12.0, 17.0);
	vec4 arrow = texture(logo, uv);
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	color = mix(color, mix(color, arrow.rgb, 0.22), arrow.a * inside);
	vec2 edge = half_size - abs(at);
	float gap = min(edge.x, edge.y);
	color = mix(color, color * vec3(0.72, 0.72, 0.92), step(gap, 0.0));
	color = mix(color, vec3(0.35, 0.38, 0.98), step(abs(gap - 0.25), 0.25));
	ALBEDO = color;
}
