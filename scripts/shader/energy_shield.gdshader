shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

uniform vec2 span;
uniform vec2 impact;
uniform float age = 1.0;
uniform float fracture = 0.0;
uniform float integrity = 1.0;

void fragment() {
	vec2 p = (UV - 0.5) * span;
	vec2 period = vec2(1.73205, 1.0);
	vec2 tile = p * 4.3;
	vec2 a = mod(tile, period) - period * 0.5;
	vec2 b = mod(tile + period * 0.5, period) - period * 0.5;
	vec2 local = dot(a,a) < dot(b,b) ? a : b;
	vec2 cell = tile - local;
	float salt = fract(sin(dot(cell, vec2(61.17, 17.29))) * 43758.54);
	float d = max(abs(local.y), dot(abs(local), vec2(0.866025, 0.5)));
	float lattice = smoothstep(0.465, 0.495, d);
	float radius = length(p - impact);
	float wave = exp(-abs(radius - age * 8.5) * 9.0) * (1.0 - smoothstep(0.12, 0.64, age));
	float hot = exp(-radius * 4.6 - age * 9.0);
	float rim = smoothstep(0.78, 1.0, max(abs(UV.x - 0.5), abs(UV.y - 0.5)) * 2.0);
	float pulse = 0.75 + 0.25 * sin(TIME * 3.3 + p.y * 5.0);
	vec3 hue = mix(vec3(1.0,0.22,0.07), vec3(0.06,0.72,1.0), smoothstep(0.0,0.45,integrity));
	float crack = smoothstep(salt * 0.75, salt * 0.75 + 0.24, fracture);
	float flash = (1.0 - crack) * smoothstep(0.0, 0.12, fracture);
	ALBEDO = hue * ((0.018 + 0.076 * lattice + rim * 0.19) * pulse + flash * (0.24 + lattice))
		+ vec3(0.60,0.95,1.0) * (wave * (0.31 + lattice * 0.48) + 0.76 * hot);
	ALPHA = 1.0 - crack;
}
