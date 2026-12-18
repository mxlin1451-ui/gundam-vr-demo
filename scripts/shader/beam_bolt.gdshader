shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float intensity : hint_range(0.0, 8.0) = 1.0;
instance uniform vec4 tint : source_color = vec4(0.09, 1.0, 0.23, 1.0);
instance uniform vec3 dims = vec3(1.0, 1.0, 16.0);
instance uniform bool continuous = false;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	// s: 1 at the head (-Z), 0 at the tail.
	float s = clamp(0.5 - local_pos.z, 0.0, 1.0);
	vec3 q = local_pos * dims;
	float half_w = 0.5 * dims.x;
	float taper = continuous ? 1.0 : max(pow(max(sin(s * PI), 0.0), 0.45), 0.001);
	float d = length(q.xy) / half_w / taper;
	float end_fade = continuous ? 1.0 : smoothstep(0.0, 0.055, s) * smoothstep(0.0, 0.045, 1.0 - s);
	float halo = exp2(-7.0 * d * d) * pow(clamp(1.0 - d, 0.0, 1.0), 0.7);
	float sheath = exp2(-60.0 * d * d);
	float core = 1.0 - smoothstep(0.035, 0.11, d);
	vec3 white = vec3(1.0);
	vec3 light = tint.rgb * (halo * 0.55 + sheath * 1.8) * end_fade + mix(tint.rgb, white, 0.94) * core * 3.0 * end_fade;
	float head_dist = length(vec3(q.xy, (1.0 - s) * dims.z)) / half_w;
	light += tint.rgb * exp2(-5.0 * head_dist * head_dist) * 1.2 + white * exp2(-40.0 * head_dist * head_dist) * 2.0;
	ALBEDO = light * intensity;
}
