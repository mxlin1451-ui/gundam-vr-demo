shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float noise_strength : hint_range(0.0, 1.0) = 0.45;
uniform float noise_scale : hint_range(1.0, 40.0) = 3.0;
uniform float noise_speed : hint_range(0.0, 8.0) = 5;
instance uniform vec4 tint : source_color = vec4(0.09, 1.0, 0.23, 1.0);

float hash(float value) {
	value = fract(value * 0.1031);
	value *= value + 33.33;
	return fract(value * (value + value));
}

float value_noise(float position) {
	float cell = floor(position);
	float weight = fract(position);
	weight = weight * weight * (3.0 - 2.0 * weight);
	return mix(hash(cell), hash(cell + 1.0), weight);
}

void fragment() {
	// UV.x runs from the tip to the emitter. Positive time flows toward the tip.
	float flow = UV.x * noise_scale + TIME * noise_speed;
	float broad_noise = value_noise(flow);
	float fine_noise = value_noise(flow * 2.37 + 17.0);
	float center_offset = (broad_noise - 0.5) * noise_strength * 0.12;
	float width = 1.0 + (fine_noise - 0.5) * noise_strength * 0.35;
	float intensity = 1.5;
	float across = abs(UV.y * 2.0*intensity - intensity - center_offset) / width;
	float core = (1.0 - smoothstep(0.07*intensity, 0.20*intensity, across))*intensity;
	float halo = (1.0 - smoothstep(0.0, intensity, across))*intensity;
	float brightness = 1.0 + (broad_noise + fine_noise - 1.0) * noise_strength * 0.4;
	ALBEDO = mix(tint.rgb, vec3(1.0), min(core, 1.0)) * brightness;
	float edge_fade = 1.0 - smoothstep(0.85, 1.0, abs(UV.y * 2.0 - 1.0));
	ALPHA = max(core, halo * halo * 0.65) * edge_fade * smoothstep(0.0, 0.035, UV.x);
}
