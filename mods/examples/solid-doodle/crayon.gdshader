shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// Wax on paper. The scribble is redrawn a few times per second, like a hand-drawn cartoon.
// UV.x is the distance along the line in metres, UV.y goes from -1 to 1 across it.

uniform vec3 color : source_color = vec3(1.0, 0.8, 0.2);
// 0 crayon, 1 rubber, 2 rocket, 3 brick
uniform int style = 0;
// Everything before this distance has been rubbed out.
uniform float erased = -1.0;
// 0 to 1, how close the line is to drying up.
uniform float tired = 0.0;
// 1 right after something bounced on it.
uniform float pulse = 0.0;
// Not solid yet.
uniform float ghost = 0.0;

varying float light;
varying vec3 at;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	light = 0.78 + 0.22 * n.y + 0.08 * n.x;
	at = VERTEX;
}

void fragment() {
	float frame = floor(mod(TIME * 5.0, 4.0)) * 17.0;
	vec2 wax = vec2(UV.x, UV.y * UV2.y);
	float edge = noise(vec2(UV.x * 3.0 + frame, sign(UV.y) * 9.0));
	float grain = noise(wax * vec2(5.0, 16.0) + frame);

	// Rough borders on the wide sides. UV2.x is 1 there and 0 on the narrow ones.
	if (UV2.x > 0.5 && (1.0 - abs(UV.y)) * UV2.y < edge * 0.13) {
		discard;
	}
	if (UV.x < erased + (noise(wax * 4.0) - 0.5) * 0.8) {
		discard;
	}
	if (ghost > 0.0 && fract((FRAGCOORD.x + FRAGCOORD.y) * 0.25) < ghost * 0.5) {
		discard;
	}

	vec3 c = color * light;
	c = mix(c, color * 0.62, step(0.66, grain) * 0.55);
	c = mix(c, vec3(1.0), step(grain, 0.2) * 0.35);
	if (style == 1) {
		vec2 cell = fract(wax * 0.9) - 0.5;
		c = mix(c, vec3(1.0, 0.92, 0.97), step(length(cell), 0.17 + 0.2 * pulse) * 0.85);
	} else if (style == 2) {
		float arrow = fract((UV.x + abs(wax.y) * 0.8) * 0.55 - TIME * 2.2);
		c = mix(c, vec3(0.93, 1.0, 0.97), step(arrow, 0.3) * 0.9);
	} else if (style == 3) {
		vec2 brick = vec2(wax.x * 1.1, wax.y * 2.2);
		brick.x += 0.5 * mod(floor(brick.y), 2.0);
		vec2 gap = min(fract(brick), 1.0 - fract(brick)) * vec2(1.0, 0.5);
		c = mix(c, vec3(0.45, 0.16, 0.1), step(min(gap.x, gap.y), 0.045) * 0.8);
	}
	// A darker outline, so a line stands out from any background.
	c = mix(c, color * 0.4, UV2.x * step((1.0 - abs(UV.y)) * UV2.y, 0.1 + edge * 0.13));
	c = mix(c, vec3(1.0), pulse * 0.45);
	float blink = step(0.5, fract(TIME * 3.0));
	c = mix(c, vec3(dot(c, vec3(0.33))) * 0.8 + 0.18, tired * (0.55 + 0.45 * blink));
	ALBEDO = clamp(c, 0.0, 0.97);
}
