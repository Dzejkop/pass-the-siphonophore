// Surface intersection in eye space. XY follows pond coordinates, Z faces
// the camera. One material instance holds one connected run of cells.
uniform int count;
uniform vec2 box_size;
uniform vec4 cells[10];     // center, radius, specialization
uniform vec4 dyes[10];      // RGB pigment, light output
uniform vec4 motion[10];    // membrane strain, nucleus offset
uniform vec4 forces[10];    // contact pressure, adhesion, oscillator
uniform vec4 internal[10];  // slow circulation, hover, identity, recoil

uniform vec4 slosh[10];     // signed 3rd-order wave and displacement of bulk fluid
uniform vec4 inclusions[60]; // eye-space xyz and radius of each vesicle
uniform float layer_depth;

// The square of the front intersection's depth is a smooth polynomial.
// Its gradient gives the true sphere normal even at grazing incidence.
// Return (-0.5 * gradient, depth squared) in world units.
vec3 surface_field(vec2 point, vec4 cell, vec2 shear, vec4 force, float tick, vec2 ripple){
	vec2 p=(point-cell.xy)/cell.z;
	vec2 s=shear+vec2(cos(tick*.81),sin(tick*.95))*.014;
	mat2 strain=mat2(vec2(1.-s.x,-s.y),vec2(-s.y,1.+s.x))*inversesqrt(1.-dot(s,s));
	vec2 q=strain*p;
	float h=1.-dot(q,q);
	if(h < -6.)return vec3(0.,0.,-1e6);
	vec2 normal=strain*q;
	// Surface tension supports a subtle travelling three-lobed oscillation.
	vec2 w=ripple+vec2(cos(tick),sin(tick))*.009;
	vec2 harmonic=vec2(q.x*q.x-q.y*q.y,2.*q.x*q.y);
	h+=dot(w,vec2(q.x*harmonic.x-q.y*harmonic.y,q.y*harmonic.x+q.x*harmonic.y));
	normal-=1.5*strain*vec2(dot(w,harmonic),dot(w,vec2(-harmonic.y,harmonic.x)));
	float force_size=length(force.xy);
	vec2 dir=force.xy/max(.00001,force_size);
	float dent=max(0.,dot(p,dir)-.17);
	vec2 across=p-dot(p,dir)*dir;
	h+=force_size*(.18*dot(across,across)-.63*dent*dent);
	normal+=force_size*(.63*dent*dir-.18*across);
	return vec3(normal*cell.z,h*cell.z*cell.z);
}


// The back surface is the same height field with the opposite sign of Z.
// Re-evaluate the whole field, rather than intersecting a sphere belonging
// to the nearest cell. This keeps rays passing through joins continuous.
vec3 field_at(vec2 point){
	vec3 field=vec3(0.,0.,-1.e7);
	for(int i=0;i<10;i++){
		if(i>=count)break;
		float tick=forces[i].w*.57+internal[i].z*3.1;
		vec3 h=surface_field(point,cells[i],motion[i].xy,forces[i],tick,slosh[i].xy);
		float k=max(forces[i].z,.01);
		float b=clamp(.5+.5*(h.z-field.z)/k,0.,1.);
		field=mix(field,h,b);
		field.z+=k*b*(1.-b);
	}
	return field;
}

// Solve F(t) = z(t)^2 - H(p(t)) from inside the fluid. The initial
// chord is exact for a sphere. Safeguard the Newton step with an interior
// bracket, especially at the concave neck between two joined cells.
float chord(vec3 pos,vec3 ray,vec3 front,float rad){
	float upper=3.18*rad;
	float lower=.00001;
	float t=clamp(-2.*dot(front,ray),.016*rad,upper);
	for(int i=0;i<4;i++){
		vec3 p=pos+t*ray;
		vec3 slope=field_at(p.xy);
		float value=p.z*p.z-slope.z;
		if(abs(value)<.00024*rad*rad)break;
		if(value>0.)upper=t;
		else lower=t;
		float derivative=2.*dot(ray,vec3(slope.xy,p.z));
		float candidate=t-value/max(.02,derivative);
		t=(candidate>lower && candidate<upper) ? candidate : .5*(lower+upper);
	}
	return t;
}

// Trace from the membrane into the plate behind the colony. RGB follows
// a narrow fan of directions. The main path is physically bent twice.
vec2 project_ray(vec3 start,vec3 ray,vec3 end,vec3 rear,float eta,float separation,out float trapped){
	float cos_i=max(0.,dot(ray,rear));
	float k=1.-(1.-cos_i*cos_i)/(eta*eta);
	trapped=1.-smoothstep(-.001,.043,k);
	// Continue smoothly at the critical angle. Below it refraction
	// yields zero, and the rear contributes internal reflection alone.
	vec3 outgoing=(ray-rear*cos_i)/eta+rear*sqrt(max(0.,k));
	vec2 offset=end.xy-start.xy+outgoing.xy*max(.0,separation+end.z)/max(.28,-outgoing.z);
	float norm=length(offset);
	// Bound the footprint for grazing rays and avoid sampling off the copy.
	return offset*min(1.,134./max(.01,norm));
}

vec2 safe_uv(vec2 uv){
	// Reflect edge samples back into the image with mirrored boundary conditions.
	vec2 edge=vec2(1.)-abs(1.-mod(uv,vec2(2.)));
	return clamp(edge,vec2(.0002),vec2(.9998));
}

vec3 sample_plate(vec2 uv,vec2 spread){
	vec2 target=safe_uv(uv);
	return vec3(textureLod(background,safe_uv(uv-spread),0.).r,
				textureLod(background,target,0.).g,
				textureLod(background,safe_uv(uv+spread),0.).b);
}

// A four-sample footprint where the far wall becomes nearly tangent.
// Bounded taps retain the detail of a pore sliding through a cell.
vec3 transmit_glass(vec2 uv,vec2 shift,vec2 pixel,vec2 dx,vec2 dy){
	vec2 spread=shift*.019;
	float scale=length(spread/pixel);
	spread/=max(1.,scale/1.64);
	float w=clamp((max(length(dx/pixel),length(dy/pixel))-1.15)*.58,0.,1.);
	vec3 base=sample_plate(uv,spread);
	if(w>.001){
		dx*=min(.27,2.67/max(.01,length(dx/pixel)));
		dy*=min(.27,2.67/max(.01,length(dy/pixel)));
		vec3 soft=sample_plate(uv+dx+dy,spread)+sample_plate(uv-dx-dy,spread)
		         +sample_plate(uv+dx-dy,spread)+sample_plate(uv-dx+dy,spread);
		base=mix(base,soft*.25,w);
	}
	return base;
}
