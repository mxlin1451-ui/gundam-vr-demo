shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

uniform float strength : hint_range(0.0, 1.0);
uniform float damage = 0.0;
uniform float clear_radius = 0.7002;
varying float edge;

void vertex() {
	// 无盖圆柱的两圈顶点映射为视锥内外圈。逐眼取投影，保留非对称视锥的光轴。
	vec2 scale = abs(vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]));
	float outer = length((vec2(1.0) + abs(PROJECTION_MATRIX[2].xy)) / scale) + 0.05;
	// 固定中央清晰区，强度只控制边缘遮光比例。
	float clear_edge = min(clear_radius, outer);
	float inner = mix(clear_edge, 0.01, step(0.001, damage));
	float radius = VERTEX.y > 0.0 ? outer : inner;
	edge = (radius - clear_edge) / 0.22;
	POSITION = PROJECTION_MATRIX * vec4(normalize(VERTEX.xz) * radius, -1.0, 1.0);
}

void fragment() {
	float border = smoothstep(0.49, 1.11, length(SCREEN_UV * 2.0 - 1.0));
	float red = border * damage * 0.64;
	float shade = smoothstep(0.0, 1.0, edge) * strength;
	float opacity = red + shade * (1.0 - red);
	ALBEDO = vec3(1.0, 0.008, 0.002) * red / max(opacity, 0.0001);
	ALPHA = opacity;
}
