shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// The mesh is a straight tube along z from 0 to 1. Everything else happens here.
uniform vec3 from_point;
uniform vec3 to_point;
uniform float sag = 0.0;
uniform float wave = 0.0;
uniform float radius = 0.055;
// Meters of cable before this part, so the pattern goes on around a corner.
uniform float offset = 0.0;
uniform vec3 color : source_color = vec3(0.16, 0.55, 1.0);
uniform float rgb = 0.0;
uniform float speed = 9.0;

varying float meters;
varying float light;

vec3 curve(float t) {
	vec3 along = to_point - from_point;
	vec3 side = cross(along, vec3(0.31, 0.9, 0.17));
	side = length(side) > 0.001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	vec3 up = normalize(cross(side, along) + vec3(0.0, 0.0001, 0.0));
	float free = sin(t * PI);
	vec3 at = from_point + along * t;
	at.y -= sag * 4.0 * t * (1.0 - t);
	at += (side * sin(t * 24.0 - TIME * 45.0) + up * cos(t * 17.0 - TIME * 38.0)) * wave * free;
	return at;
}

void vertex() {
	float t = VERTEX.z;
	vec3 at = curve(t);
	vec3 ahead = curve(min(t + 0.01, 1.01)) - curve(t - 0.01);
	ahead = length(ahead) > 0.00001 ? normalize(ahead) : vec3(0.0, 0.0, 1.0);
	vec3 side = abs(ahead.y) > 0.95 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	side = normalize(cross(ahead, side));
	vec3 up = cross(side, ahead);
	vec3 out_dir = side * VERTEX.x + up * VERTEX.y;
	// Never thinner than about a pixel and a half of the game's own picture.
	float wide = max(radius, distance(at, CAMERA_POSITION_WORLD) * 0.0035);
	VERTEX = at + out_dir * wide;
	NORMAL = out_dir;
	light = 0.72 + 0.28 * out_dir.y;
	meters = offset + t * distance(from_point, to_point);
}

vec3 rainbow(float h) {
	return clamp(abs(fract(h + vec3(0.0, 0.667, 0.333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

void fragment() {
	vec3 base = mix(color, rainbow(meters * 0.09 - TIME * 0.7), rgb);
	// Packets on their way.
	float packet = step(0.9, fract((meters + TIME * speed) * 0.4));
	ALBEDO = mix(base * light, vec3(1.0), packet * 0.75);
}
