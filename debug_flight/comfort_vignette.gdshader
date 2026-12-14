shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

uniform float strength : hint_range(0.0, 1.0);
uniform float clear_radius = 0.7002;
varying float edge;

void vertex() {
	// 无盖圆柱的两圈顶点映射为视锥内外圈。逐眼取投影，保留非对称视锥的光轴。
	vec2 scale = abs(vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]));
	float outer = length((vec2(1.0) + abs(PROJECTION_MATRIX[2].xy)) / scale) + 0.05;
	float inner = mix(outer, min(clear_radius, outer), strength);
	float radius = VERTEX.y > 0.0 ? outer : inner;
	edge = (radius - inner) / 0.22;
	POSITION = PROJECTION_MATRIX * vec4(normalize(VERTEX.xz) * radius, -1.0, 1.0);
}

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = smoothstep(0.0, 1.0, edge) * smoothstep(0.0, 0.65, strength);
}
