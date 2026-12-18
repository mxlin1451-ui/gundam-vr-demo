shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

void vertex() {
	float seed = float(INSTANCE_ID) * 2.39996;
	float phase = seed + TIME * (3.0 + sin(seed) * 8.0);
	VERTEX.xy = mat2(vec2(cos(phase),sin(phase)),vec2(-sin(phase),cos(phase))) * VERTEX.xy;
}

void fragment() {
	ALBEDO = COLOR.rgb * (0.35 + 0.7 * abs(NORMAL.z));
	ALPHA = COLOR.a;
}
