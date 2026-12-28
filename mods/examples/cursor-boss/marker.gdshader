shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// Lies on the floor and shows where something is about to hit.
// kind 0: a target. kind 1: arrows along a lane.
uniform int kind = 0;
uniform vec4 color : source_color = vec4(0.1, 0.25, 1.0, 1.0);
uniform float progress = 0.0;
uniform vec2 size = vec2(1.0);

void fragment() {
	float shown;
	if (kind == 0) {
		vec2 at = UV * 2.0 - 1.0;
		float r = length(at);
		float rim = step(0.86, r) * step(r, 1.0);
		float closing = mix(0.86, 0.08, progress);
		float ring = step(abs(r - closing), 0.05);
		float cross_ = step(min(abs(at.x), abs(at.y)), 0.035) * step(0.55, r) * step(r, 1.0);
		shown = max(max(rim, ring), cross_) + 0.28 * step(r, 1.0);
	} else {
		vec2 at = vec2(UV.x * 2.0 - 1.0, UV.y * size.y / size.x);
		float arrows = step(0.62, fract(at.y * 0.9 - abs(at.x) * 0.55 + TIME * 2.2));
		float edge = step(0.9, abs(at.x));
		shown = max(edge, arrows * 0.75) + 0.2;
	}
	ALBEDO = color.rgb;
	ALPHA = min(shown, 1.0) * color.a;
}
