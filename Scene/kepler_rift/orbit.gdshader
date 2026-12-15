shader_type sky;
// Kepler Rift • inertial sky. Planet and rings are analytic, with no world-size meshes.
uniform vec3 sun_dir = vec3(0.64, 0.46, 0.62);
float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}
float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 u = fract(p);
	u = u*u*(3.0-2.0*u);
	vec3 a = vec3(1.,0.,0.);
	return mix(mix(mix(hash(i),hash(i+a),u.x),mix(hash(i+a.yxz),hash(i+a+a.yxz),u.x),u.y),
		mix(mix(hash(i+a.zyx),hash(i+a+a.zyx),u.x),mix(hash(i+a.yxz+a.zyx),hash(i+1.),u.x),u.y),u.z);
}
float cloud(vec3 p) {
	return noise3(p)*.52 + noise3(p*2.13+4.3)*.26 + noise3(p*4.26-3.2)*.14 + noise3(p*8.4)*.08;
}
vec3 stars(vec3 ray,float k,float t) {
	vec3 p = ray*k;
	vec3 cell = floor(p);
	float seed = hash(cell);
	vec3 loc = vec3(hash(cell+4.),hash(cell+6.),hash(cell+8.))*.6+.2;
	float r=length(fract(p)-loc);
	return step(t,seed)*mix(vec3(.42,.72,1.),vec3(1.,.78,.56),hash(cell-2.))*
		(exp(-r*r*158.)*2.2+.12*exp(-r*r*29.));
}
void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 light = normalize(sun_dir);
	float warp = cloud(d*4.);
	float dust = cloud(d*10.+warp*3.);
	float band = d.y-d.x*.32+.11+(warp-.5)*.38;
	float veil = exp(-abs(band)*6.2)*pow(max(0.,dust-.25),2.);
	vec3 col = vec3(.002,.004,.012) + vec3(.008,.015,.035)*warp;
	col += mix(vec3(.07,.23,.41),vec3(.38,.11,.32),smoothstep(.28,.73,warp))*veil;
	col += stars(d,115.,.958) + stars(d,246.,.971)*.43 + stars(d,59.,.978)*1.3;
	float sun=length(d-light);
	col += vec3(1.,.75,.42)*(.003/(sun*sun+.00025)+17.*(1.-smoothstep(.018,.022,sun)));
	// A blue ice giant with tilted atmospheric bands and layered dust rings.
	vec3 center=normalize(vec3(-1.02,.16,-.79))*3.68;
	vec3 axis=normalize(vec3(-.29,.95,.09));
	float depth=dot(d,center);
	vec3 off=d*depth-center;
	float r=length(off);
	float hit=100.;
	if(depth>0.) {
		col += vec3(.035,.15,.41)*exp(-max(r-1.,0.)*18.)*.38;
		if(r<1.) {
			hit=depth-sqrt(1.-r*r);
			vec3 n=d*hit-center;
			float lat=dot(n,axis);
			float v=cloud(n*4.1+5.);
			float turbul=cloud(vec3(n.x*4.,lat*24.+v*4.,n.z*4.));
			float belts=.5+.5*sin(38.*lat+v*5.+turbul*2.);
			float l=max(dot(n,light),0.);
			vec3 albedo=mix(vec3(.03,.125,.26),vec3(.31,.62,.79),smoothstep(.14,.85,turbul*.8+belts*.2));
			albedo=mix(albedo,vec3(.79,.72,.55),smoothstep(.61,.78,turbul)*.61);
			float rim=pow(r,9.);
			col=vec3(.006,.012,.029)+albedo*(.021+pow(l,1.24)*.69);
			col+=vec3(.08,.39,.88)*(rim*.55+pow(r,68.)*1.8)*(.18+.82*l);
		}
		float den=dot(d,axis);
		float dist=dot(center,axis)/(den+.00001);
		vec3 p=d*dist-center;
		float rad=length(p);
		if(dist>0. && dist<hit && rad>1.19 && rad<2.27){
			float grain=noise3(vec3(rad*85.))*.52+.24+.22*sin(rad*165.);
			float ann=smoothstep(1.19,1.46,rad)*(1.-smoothstep(1.86,2.27,rad));
			float gap=smoothstep(.013,.021,abs(rad-1.76))*smoothstep(.003,.009,abs(rad-1.82));
			float shadow=dot(p,light)<0.?smoothstep(.95,1.04,length(cross(p,light))):1.;
			col=mix(col,vec3(.45,.51,.64)*(.07+.52*shadow),ann*grain*gap);
		}
	}
	COLOR=col;
}
