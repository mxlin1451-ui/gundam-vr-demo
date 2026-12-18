shader_type spatial;
render_mode cull_disabled;
varying vec3 site;
varying vec3 tint;
float hash3(vec3 p) {
	p=fract(p*.1031);
	p+=dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
float grit(vec3 p) {
	vec3 i=floor(p);
	vec3 f=fract(p);
	f=f*f*(3.-2.*f);
	vec3 a=vec3(1.,0.,0.);
	return mix(mix(mix(hash3(i),hash3(i+a),f.x),mix(hash3(i+a.yxz),hash3(i+a+a.yxz),f.x),f.y),
		mix(mix(hash3(i+a.zyx),hash3(i+a+a.zyx),f.x),mix(hash3(i+a.yxz+a.zyx),hash3(i+1.),f.x),f.y),f.z);
}
void vertex(){
	site=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	tint=COLOR.rgb;
}
void fragment(){
	float v=grit(site*.106);
	float grit1=grit(site*.5+v);
	float ridge=abs(grit(site*.23+grit1*.32)-.5);
	float dust=v*.41+grit1*.24+ridge*.18;
	vec3 basalt=mix(vec3(.25,.27,.32),vec3(.61,.54,.52),v);
	ALBEDO=tint*basalt*dust*(.6+smoothstep(.02,.12,ridge)*.6);
	ROUGHNESS=.91;
}
