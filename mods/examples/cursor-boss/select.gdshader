shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// The selection box of a desktop, but with a height.
uniform vec3 size = vec3(1.0);
uniform float flash = 0.0;
uniform float fade = 1.0;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	vec3 gap = (0.5 - abs(at)) * size;
	float low = min(gap.x, min(gap.y, gap.z));
	float high = max(gap.x, max(gap.y, gap.z));
	// Every side of a box has one gap of zero, so the middle one is the distance to the nearest edge.
	float middle = gap.x + gap.y + gap.z - low - high;
	vec3 meters = (at + 0.5) * size;
	float ants = step(0.5, fract((meters.x + meters.y + meters.z) * 0.9 - TIME * 1.6));
	float edge = step(middle, 0.13);
	vec3 blue = mix(vec3(0.05, 0.2, 0.95), vec3(1.0), flash);
	ALBEDO = mix(blue, mix(vec3(1.0), vec3(0.02, 0.03, 0.4), ants), edge);
	ALPHA = mix(0.2 + 0.55 * flash, 1.0, edge) * fade;
}
