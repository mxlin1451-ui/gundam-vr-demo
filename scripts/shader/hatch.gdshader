shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never;

uniform float reveal = 0.0;
uniform float seal = 0.0;
uniform float latch = 0.0;
varying vec3 wall;
varying vec3 eye;

void vertex() {
	wall = VERTEX;
	eye = inverse(MODELVIEW_MATRIX)[3].xyz;
}

float strip(float d, float width) {
	return 1.0 - smoothstep(width, width + 0.006, abs(d));
}

// 从舱口继续沿视线求与走廊侧壁、地板或尽头的最近交点。
vec3 passage(vec2 p, vec2 ray) {
	vec2 limit = vec2(0.55, 0.85);
	vec2 t = (limit - sign(ray) * p) / max(abs(ray), vec2(0.00001));
	float z = min(4.0, min(t.x, t.y));
	vec2 q = abs(p + z * ray);
	float rib = abs(fract(z * 1.65) - 0.5);
	vec3 steel = vec3(0.065, 0.092, 0.12);
	if (z >= 4.0) {
		steel *= 0.48 + 0.4 * strip(q.x - 0.37, 0.012);
		steel += vec3(0.22, 0.37, 0.5) * strip(q.y - 0.55, 0.017);
	} else if (t.x < t.y) {
		steel *= 0.44 + 0.46 * smoothstep(0.01, 0.08, rib);
		steel += vec3(0.52, 0.65, 0.71) * strip(q.y - 0.16, 0.012);
	} else {
		steel *= 0.52 + 0.4 * step(0.18, fract(z * 9.0));
		steel += vec3(0.26, 0.43, 0.55) * strip(q.x - 0.43, 0.012);
	}
	return steel * exp(-0.18 * z);
}

void fragment() {
	vec2 p = vec2(atan(wall.x, -wall.z) * 2.6, wall.y);
	vec2 tile = abs(fract(p / vec2(1.36, 0.94) + vec2(0.0, 0.29)) - 0.5);
	float seam = 0.5 - max(tile.x, tile.y);
	vec3 red = vec3(1.0, 0.048, 0.015);
	vec2 streak = (p - vec2(1.57, -0.28)) * vec2(1.14, 7.6);
	float glow = exp(-dot(streak, streak)) + 0.94 * exp(-abs(p.x + 1.22) * 2.7 - abs(p.y) * 1.6);
	vec3 steel = vec3(0.009,0.007,0.011) + red * (0.204 * glow + 0.024 * exp(-abs(p.y) * 1.5));
	steel *= 0.33 + 0.67 * smoothstep(0.0, 0.005, seam) + 0.14 * strip(seam - 0.011, 0.002);
	float frame = max(abs(p.x) - 0.55, abs(p.y) - 0.85);
	if (wall.z < 0.0 && frame < 0.12) {
		vec3 base = steel;
		steel *= 0.32 + 0.44 * strip(frame - 0.075, 0.032);
		steel += red * 0.6 * strip(p.x - 0.44, 0.047) * strip(p.y - 0.924, 0.011);
		if (frame < 0.0) {
			float edge = p.y - mix(0.94, -0.86, seal);
			if (edge < 0.0) {
				steel = passage(p, (wall.xy - eye.xy) / max(0.0001, eye.z - wall.z));
			} else {
				steel = vec3(0.022, 0.006, 0.009) + red * 0.04 * exp(-abs(p.x + 0.34) * 4.5);
				steel *= 1.0 - 0.72 * strip(abs(p.x) - 0.46, 0.008) - 0.48 * strip(edge - 0.83, 0.005);
				steel += red * 0.22 * strip(edge - 0.042, 0.009);
			}
		}
		// 锁闩压紧后门框退入暗处，警示条熄灭。
		steel = mix(steel, base + red * 0.044 * exp(-abs(p.x) * 9.0), latch * 0.86);
	}
	ALBEDO = steel;
	ALPHA = 1.0 - reveal;
}
