shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

void vertex() {
	// 只将速度在视线垂直方向上的分量拉长，沿视线运动的微粒仍是点。
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	vec3 motion = mat3(MODELVIEW_MATRIX) * INSTANCE_CUSTOM.xyz;
	vec2 drift = motion.xy - center.xy * motion.z / min(center.z, -0.1);
	float len = length(drift);
	vec2 axis = len > 0.0001 ? drift / len : vec2(1.0, 0.0);
	vec2 xy = axis * (VERTEX.x * (0.045 + min(len, 0.65 * INSTANCE_CUSTOM.w)))
	        + vec2(-axis.y, axis.x) * VERTEX.y * 0.045;
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(xy, 0.0), 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * max(0.0, 1.0 - dot(uv, uv));
}
