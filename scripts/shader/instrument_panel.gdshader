shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D atlas : source_color, filter_linear, repeat_disable;
uniform float frame_index;
uniform float power = 1.0;
uniform bool central = false;

void fragment() {
	// The three imported display surfaces have their V origin at the bottom.
	vec2 uv = vec2(UV.x, 1.0 - UV.y);
	vec2 cell = vec2(mod(frame_index, 12.0), floor(frame_index / 12.0));
	vec2 pad = vec2(6.0, 4.0) / vec2(textureSize(atlas, 0));
	vec2 coords = (cell + clamp(uv, pad, 1.0 - pad)) / vec2(12.0, 8.0);
	vec3 screen = texture(atlas, coords).rgb * 2.35;
	float sweep = power * 1.4 - uv.y;
	float on = smoothstep(0.0, 0.12, sweep);
	float band = exp(-abs(sweep - 0.04) * 72.0);
	vec2 p = (uv - 0.5) * vec2(1.21, 1.0);
	float angle = atan(p.x, -p.y) / TAU + 0.5;
	float ring = smoothstep(0.196, 0.205, length(p)) * (1.0 - smoothstep(0.26, 0.27, length(p)));
	float ticks = step(0.23, fract(angle * 80.0)) * step(angle, power * 1.45);
	float charge = central ? ring * ticks * (1.0 - smoothstep(0.72, 0.96, power)) : 0.0;
	float valid = float(all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0))));
	ALBEDO = valid * (screen * on + vec3(0.35, 0.53, 1.0) * (band + charge) * smoothstep(0.0,0.12,power));
}
