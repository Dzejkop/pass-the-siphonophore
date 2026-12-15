// Volume inside the membrane. Optical bend and extinction are kept
// separate from light emitted or reflected along the incident path.
struct Medium {
	vec2 bend;
	vec3 transmission;
	vec3 radiance;
};

// Minuscule clear vesicles ride along in the fluid. Treat each one as
// a weak secondary lens. Their centers move in all three dimensions.
void vesicle(vec4 sphere, vec3 p, vec3 ray, float path, float aa, vec3 tint, inout Medium m){
	vec3 q=p-sphere.xyz;
	float t=-dot(q,ray);
	vec3 section=(q+t*ray)/sphere.w;
	float r2=dot(section,section);
	if(r2<2.25 && t>0. && t<path){
		float z=sqrt(max(0.,1.-r2));
		vec3 n=section-ray*z;
		float back=smoothstep(-.32,.29,sphere.z);
		float r=sqrt(r2);
		float blur=min(.5,aa/sphere.w);
		float cover=1.-smoothstep(1.-blur,1.+blur,r);
		float rim=peak(r-.84,.115+blur*.5);
		vec3 key=vec3(-.32,-.44,.835);
		float glint=peak(length(n-key),.182+blur*.61);
		float lens=peak(r-.774,.077+blur*.42)*smoothstep(-.02,.63,n.y);
		float solar=peak(r-.932,.052+blur*.57)*smoothstep(.24,.9,-n.y);
		float flare=peak(length(section.xy-vec2(.45,.55)),.34);
		float focus=.6+.4*smoothstep(-.64,.48,sphere.z);
		m.bend-=section.xy*(.039+.045*z)*cover*focus;
		m.transmission*=1.-cover*(.077+.54*rim+.18*peak(r-.65,.10))*focus;
		m.radiance+=(ICE*(1.52*glint+.09*rim+.44*solar)+mix(tint,ICE,.31)*(.045+.32*flare+(.35+.25*back)*lens))*cover*focus;
	}
}

// Two suspended strands, at different depths in the chord, carry
// loose granules. Shear moves the strands past each other in a turn.
// Keep pigment localized to a small fraction of the clear aperture.
void granules(vec3 p,vec3 ray,float path,vec3 center,float t,vec2 flow,vec3 tint,float aa,inout Medium m){
	for(int j=0;j<2;j++){
		float side=float(j)-.5;
		vec2 u=(p+ray*path*(.5-.49*side)).xy-center.xy*(.64+.38*side);
		float d=length(u);
		vec2 swirl=rotation(side*t*.62+.92*d-.25*sin(t))*(u-flow*side*1.84);
		float lod=clamp(log2(210.*aa),0.,2.5);
		vec3 silk=textureLod(tissue,swirl*.244+vec2(.37*side,.24*side)+.013*t,lod).rgb;
		float w=.39+.086*sin(t+side*4.04)+.31*(silk.r-.5);
		float track=peak(d-w,.131)+.58*peak(d-.72,.116);
		float spark=pow(max(silk.b,0.),2.2);
		float line=pow(max(silk.g,0.),2.42)*peak(d-w,.052);
		m.radiance+=mix(tint,ICE,.44)*track*(.315*spark+.23*line);
		m.bend+=.022*vec2(-u.y,u.x)*track*(silk.r-.5);
	}
}

// Integrate a small, translucent organelle. Substructure drifts at
// different rates in each slice, while the envelope follows inertia.
Medium contents(vec3 p, vec3 ray, float path, int index, float aa, vec3 tint, float power){
	Medium m=Medium(vec2(0.),vec3(1.),vec3(0.));
	vec4 data=internal[index];
	vec4 wave=slosh[index];
	float t=data.x+data.z;
	float kind=cells[index].w;
	vec2 drift=vec2(cos(t*1.37),sin(.93*t))*.133+motion[index].zw+.34*wave.zw;
	vec3 center=vec3(drift,.1*sin(t));
	vec3 q=p-center;
	float u=clamp(-dot(q,ray),0.,path);
	vec3 section=q+ray*u;
	float d=length(section);
	float size=(kind<.5 ? .20 : .246)+.012*sin(4.*t)+.012*data.w;
	vec2 uv=rotation(t)*section.xy;
	float phi=atan(uv.y,uv.x+.00001);
	size*=1.+.09*sin(phi*3.-2.*t)+.068*cos(phi*5.+t);
	if(d<size+.19){
		float tube=peak(d-size,.008+aa*.6);
		float shadow=peak(d-size-.018,.017);
		float wall=1.-smoothstep(size-aa,size+aa,d);
		vec3 chroma=mix(tint,ICE,.18);
		vec3 gold=vec3(1.,.57,.154);
		vec3 fuel=kind<.5 ? mix(AMBER,vec3(1.,.83,.36),.56) : (kind<1.5 ? gold : vec3(.73,.47,1.));
		float brightness=.706+.62*power;
		float len=sqrt(max(.0,size*size-d*d));
		mat2 rot=rotation(t*.34);
		float ds=2.*len/9.;
		vec3 sum=vec3(0.);
		float through=1.;
		for(int j=0;j<9;j++){
			if(len<=0.)break;
			vec3 v=(section+ray*((float(j)+.5)*ds-len))/size;
			v.xy=rot*v.xy;
			vec3 a=textureLod(tissue,v.xy*.107+.024*v.z+vec2(.013*t,.023*t),clamp(log2(129.*aa),0.,2.5)).rgb;
			float k=length(v);
			float density=.18+.44*a.g+.82*a.b+.19*a.r;
			vec3 emit=fuel*(.16+1.52*a.b+.29*a.g);
			if(kind<.5){
				float theta=atan(v.y,v.x+.0001);
				float shell=.54+.095*cos(4.*theta+.82*t)+.24*(a.r-.5);
				float seedling=peak(k-.26*a.r,.27);
				emit+=fuel*(seedling*3.1+peak(k-shell,.077)*1.49);
				emit+=chroma*(.15+.61*a.g)*peak(k-.87,.127);
				emit+=vec3(.98,.92,.53)*a.b*2.11;
			}else if(kind<1.5){
				emit+=mix(gold,vec3(1.,.94,.59),.63)*peak(k-.12,.33)*3.96;
				emit+=gold*peak(k-.74-.094*a.g,.088)*1.47;
				emit+=vec3(1.,.43,.06)*peak(k-.61+.18*a.r,.071)*1.11;
			}else{
				float spiral=cos(15.1*length(v.xy)-2.*atan(v.y,v.x+.0001)+2.*v.z+t*6.);
				emit+=mix(vec3(.37,.8,1.),fuel,k)*pow(.5+.5*spiral,5.)*peak(v.z,.36)*4.24;
				emit+=fuel*peak(k-.83+.18*a.r,.07)*.35;
			}
			sum+=through*emit*ds*3.47;
			through*=exp(-ds*density*4.02);
		}
		float caustic=clamp(.52+dot(section.xy,vec2(2.,2.)),0.,1.);
		m.bend-=section.xy*wall*(.23+len);
		m.transmission*=mix(1.,through,wall)*(1.-.41*shadow-.33*tube);
		m.radiance+=sum*brightness*wall+mix(chroma,fuel,.39)*tube*(.14+.59*caustic);
		m.radiance+=mix(chroma,fuel,.47)*peak(d-size-.042,.0076+aa)*.27*(1.-caustic);
		vec3 wall_n=(section-ray*len)/size;
		m.radiance+=ICE*wall*(.88*peak(length(wall_n-vec3(-.32,-.58,.75)),.149+aa)+
				.45*peak(d-size+.023+.013*caustic,.006+aa*.5)*caustic);
		m.radiance+=fuel*peak(d-size,.139)*(.03+.13*power);
	}
	granules(p,ray,path,center,t,wave.zw,tint,aa,m);
	for(int j=0;j<6;j++){
		vesicle(inclusions[index*6+j],p,ray,path,aa,tint,m);
	}
	return m;
}
