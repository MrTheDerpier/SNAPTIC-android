shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, depth_draw_never;

// A wallpaper that goes all the way around: evening sky, square clouds and rolling hills.
varying vec3 ray;

void vertex() {
	ray = VERTEX;
}

float noise(vec2 at) {
	return fract(sin(dot(at, vec2(127.1, 311.7))) * 43758.5453);
}

float hill(float angle, float seed, float height) {
	return height * (0.55 + 0.45 * sin(angle * 3.0 + seed)) + height * 0.4 * sin(angle * 7.0 + seed * 2.3);
}

void fragment() {
	vec3 to = normalize(ray);
	float angle = atan(to.x, to.z);
	float up = asin(clamp(to.y, -1.0, 1.0));
	// Big pixels.
	const float SIZE = 0.012;
	angle = floor(angle / SIZE) * SIZE;
	up = floor(up / SIZE) * SIZE;
	vec3 color = mix(vec3(0.93, 0.76, 1.0), vec3(0.42, 0.42, 0.98), smoothstep(0.0, 0.45, up));
	color = mix(color, vec3(0.13, 0.11, 0.48), smoothstep(0.35, 1.3, up));
	float star = step(0.9965, noise(floor(vec2(angle, up) / SIZE)));
	color = mix(color, vec3(1.0), star * smoothstep(0.45, 0.9, up));
	vec2 cloud_at = floor(vec2(angle * 6.0 + TIME * 0.02, up * 26.0));
	float cloud = step(0.72, noise(cloud_at) * 0.5 + noise(floor(cloud_at * vec2(0.34, 1.0))) * 0.62);
	color = mix(color, vec3(1.0, 0.95, 1.0), 0.75 * cloud * step(0.2, up) * step(up, 0.5));
	color = mix(color, vec3(0.55, 0.45, 0.95), step(up, hill(angle, 0.7, 0.13)));
	color = mix(color, vec3(0.34, 0.33, 0.85), step(up, hill(angle, 2.9, 0.08) - 0.01));
	color = mix(color, vec3(0.18, 0.19, 0.62), step(up, hill(angle, 5.1, 0.045) - 0.03));
	color = mix(color, vec3(0.08, 0.08, 0.35), smoothstep(-0.05, -0.6, up));
	ALBEDO = color;
}
