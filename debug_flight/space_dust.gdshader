shader_type particles;
render_mode disable_force, disable_velocity;

uniform vec3 offset_m;
uniform vec3 streak;
uniform float streak_scale = 1.0;
uniform float brightness;

void start() {
	// 固定编号对应固定空间位置，粒子生命周期重启时不跳变。
	vec3 seed = fract((float(INDEX) + 1.0) * vec3(0.1031, 0.11369, 0.13787));
	seed += dot(seed, seed.yzx + 19.19);
	TRANSFORM = mat4(1.0);
	// disable_velocity 后可用 VELOCITY 保存初始位置。
	VELOCITY = fract((seed.xxy + seed.yzz) * seed.zyx) * 72.0;
}

void process() {
	vec3 p = mod(VELOCITY + offset_m, 72.0) - 36.0;
	TRANSFORM[3].xyz = p;
	float d = length(p);
	float fade = smoothstep(6.0, 11.0, d) * (1.0 - smoothstep(26.0, 35.0, d));
	COLOR = vec4(0.64, 0.79, 1.0, brightness * fade * 0.55);
	CUSTOM = vec4(streak, streak_scale);
}
