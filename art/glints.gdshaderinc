uniform int light_count;
uniform vec4 sources[8];   // luminous nuclei in the local frame
uniform vec3 emissions[8];

// Light from an active neighbour. The edge facing a signal lights up,
// with a narrow reflection where the eye bisects the incident ray.
vec3 signals(vec3 pos,vec3 n){
	vec3 light=vec3(.0);
	vec3 r=reflect(vec3(0.,0.,-1.),n);
	for(int i=0;i<8;i++){
		if(i>=light_count)break;
		vec3 delta=sources[i].xyz-pos;
		float d2=dot(delta,delta);
		vec3 l=delta*inversesqrt(max(.0001,d2));
		float facing=max(.0,dot(l,n));
		float alignment=max(.0,dot(r,l));
		float dist2=d2/(72.*72.);
		float attenuation=sources[i].w/(1.+dist2);
		vec3 hot=mix(emissions[i],vec3(1.),.33);
		float glint=pow(alignment,clamp(5.+62.*dist2,7.,180.));
		light+=attenuation*(emissions[i]*facing*(.22+.19*(1.-n.z))+1.46*hot*glint);
	}
	return light;
}

// Reflectance for unpolarized light striking the curved film. The ratio
// eta is the index outside divided by the index inside.
float reflectance(float cosine, float eta){
	float c=sqrt(max(.0,1.-eta*eta*(1.-cosine*cosine)));
	float s=(eta*cosine-c)/max(.0001,eta*cosine+c);
	float p=(eta*c-cosine)/max(.0001,eta*c+cosine);
	return .5*(s*s+p*p);
}

// Camera-space sky reflected in the skin. A slit of sun, skylight
// between two dark water columns, and ripples that break up the image
// of the sun. Everything is evaluated in the mirror direction.
vec3 surface_light(vec3 n, float angular_pixel, float t){
	vec3 r=reflect(vec3(0.,0.,-1.),n);
	vec2 sky=vec2(r.x+.60*r.y,r.y-.29*r.x);
	vec2 st=r.xy*.24+vec2(r.z*.08+t*.014,r.z*.14-t*.013);
	vec3 pattern=textureLod(tissue,st,clamp(log2(angular_pixel*296.),1.1,3.8)).rgb;
	float warp=(pattern.r-.47)*.063;
	float x=sky.x+warp;
	float y=sky.y+warp;
	float w=max(.012,angular_pixel*.92);
	float lintel=peak(x+.076,.31)*smoothstep(.41,1.05,y);
	float sunglow=peak(x+.033+.23*r.z,.109)*peak(r.z-.499,.192);
	float band=peak(x+.034+.23*r.z,.036+w)*peak(r.z-.44,.23);
	float cut=peak(x+.143+.275*r.z,w)*peak(r.z-.59,.19);
	float seam=peak(r.z-.29+warp*2.1,w+.009)*peak(x+.16,.21);
	float window=smoothstep(.46,.75,y);
	float sun=window*(.72*sunglow+1.64*band+.74*cut+.58*seam);
	float slit=r.x+.55*r.y+.28*r.z+.05+warp;
	float starboard=peak(slit,.049+w)*smoothstep(.28,.74,-y)*peak(r.z-.05,.54);
	float rimlight=peak(slit-.096,.019+w)*smoothstep(.27,.74,-y)*peak(r.z-.12,.31);
	vec3 sky_color=vec3(.34,.75,.94)*lintel*(.15+.22*pattern.g);
	sky_color+=vec3(.94,.987,1.)*sun*mix(.77,1.18,pattern.r);
	sky_color+=vec3(.41,.77,.93)*(.56*starboard+.46*rimlight);
	float stipple=peak(r.y-.72-r.x*.19+warp*2.,.069)*smoothstep(.04,.52,r.x);
	sky_color+=vec3(.86,.988,1.)*stipple*(.039+.24*pattern.g);
	return sky_color;
}

vec3 skin(vec3 n,vec3 fluid,vec3 mirrored,vec3 tint,float trapped,float reflectivity,float pixel,
          float hover,float t,vec3 grain){
	vec3 nw=vec3(n.x,-n.y,n.z);
	float edge=n.z+.009*(grain.g-.3);
	float side=dot(nw.xy,vec2(.65,-.76));
	float lit=max(0.,-side);
	float away=max(0.,side);
	float w=clamp(.48*pixel/max(.18,n.z),.002,.076);
	// Thin film interference changes faster at grazing angles. Blend it
	// into directional light instead of dyeing the transmitted scene.
	vec3 film=iridescence(16.2*edge+4.16*grain.r-.47*t+2.8*n.y);
	vec3 pearl=mix(ICE,film,.47);
	vec3 col=fluid*(1.-.87*max(trapped,reflectivity));
	col+=mirrored*.87*reflectivity;
	col*=1.-.57*peak(edge-.386,.051+w)-.18*peak(edge-.705,.038+w);
	col+=mix(tint,film,.41)*(.22+.57*away+.22*lit)*peak(edge-.248,.093+w);
	col+=mix(tint,pearl,.55)*(.13+.39*away)*peak(edge-.485,.024+w);
	col+=tint*(.094+.46*away)*peak(edge-.56,.13);
	col+=pearl*(.29+.91*lit+.32*away)*peak(edge-.113,.051+w);
	col+=mix(tint,film,.31)*(.48*trapped+.21*away*peak(edge-.67,.024+w));
	col+=mix(ICE,film,.37)*(.08+.64*lit)*peak(edge-.32,.016+w);
	col+=tint*hover*.4*peak(edge-.38,.17);
	col+=lightbox(nw,.09)*.38+surface_light(nw,pixel,t);
	return shoulder(col);
}
