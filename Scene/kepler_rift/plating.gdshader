shader_type spatial;
render_mode specular_schlick_ggx;
varying vec3 hull_pos;
varying vec2 metres;
varying vec3 tint;
float hash21(vec2 p){
	vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
	a+=dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}
void vertex(){
	hull_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	metres=vec2(length(mat3(MODEL_MATRIX)*TANGENT),length(mat3(MODEL_MATRIX)*BINORMAL));
	tint=COLOR.rgb;
}
void fragment(){
	vec2 pos=UV*metres;
	vec2 blocks=max(round(metres/vec2(9.,6.)),vec2(1.));
	vec2 cell=UV*blocks;
	vec2 cell_size=metres/blocks;
	vec2 track=abs(fract(cell)-.5);
	vec2 border=(.5-track)*cell_size;
	float dist=min(border.x,border.y);
	float px=max(length(fwidth(pos)),.001);
	float rnd=hash21(floor(cell)+12.19);
	float cut=1.-smoothstep(.055,.10+px,dist);
	float bevel=1.-smoothstep(.01,.055+px,abs(dist-.16));
	float scuff=hash21(floor(hull_pos.xz*1.9+hull_pos.y*.57));
	float patch=hash21(floor(pos*vec2(.29,.085)));
	float patina=.76+.22*rnd+.12*patch+.055*scuff;
	float detail=1.-smoothstep(.22,2.8,px);
	float port=step(.82,rnd)*step(.31,track.x)*step(.37,track.y)*detail;
	vec3 color=mix(tint,tint*tint,.62);
	color=mix(color,vec3(dot(color,vec3(.24,.62,.14))),.16);
	ALBEDO=color*patina*(1.-cut*.55*detail)*(1.-port*.81)+vec3(.067*bevel*detail);
	ROUGHNESS=.48+.26*rnd;
	METALLIC=.44;
	EMISSION=color*vec3(.016,.027,.055);
}
