shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
varying vec4 props;
void vertex(){props=INSTANCE_CUSTOM;}
float gauss(float d,float width){return exp2(-d*d/(width*width));}
void fragment(){
	vec2 p=(UV-.5)*2.;
	float d=length(p);
	float blur=props.g;
	float opacity=0.;
	vec3 col=COLOR.rgb;
	if(props.r>.5){
		// Silica frustules with bilateral pores and a folded central raphe.
		float k=props.b;
		p.y*=2.+k*1.24;
		float r=length(p);
		float rim=gauss(r-.67,.05+.17*blur);
		float striation=.5+.5*sin(55.*p.x+8.*abs(p.y)+2.*k);
		float rib=gauss(p.y,.084)*gauss(p.x,.51);
		float shell=(1.-smoothstep(.52,.75+.24*blur,r));
		vec3 pigments=mix(vec3(.17,.63,.78),vec3(.76,.82,.4),k*k);
		col=mix(pigments,vec3(.91,.99,1.),.54*rim+.23*rib);
		opacity=(.44*rim+.31*rib+shell*(.18+.48*striation))*(1.-blur);
		opacity+=gauss(d,.45)*.39*blur;
		opacity*=.59+.23*sin(TIME+k*21.);
	}else{
		float rim=gauss(d-.4,.088+.18*blur);
		float bright=gauss(length(p+vec2(.16,.22)),.12+.22*blur);
		opacity=(.52*rim+.81*bright+.27*gauss(d,.53))*(1.-.62*blur);
		col=mix(col,vec3(.89,.99,1.),bright*.92+rim*.28);
	}
	ALBEDO=col;
	ALPHA=COLOR.a*opacity*(1.-smoothstep(.77,1.,d));
}
