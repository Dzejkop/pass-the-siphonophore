shader_type canvas_item;
render_mode unshaded, blend_mix;
#include "res://art/optics.gdshaderinc"
#include "res://art/membrane.gdshaderinc"
#include "res://art/suspension.gdshaderinc"
#include "res://art/glints.gdshaderinc"

// A diffuse shadow and a sharper, displaced caustic on the substrate
// give a cue to height. Keep the bright side opposite the reflected key.
void project_light(vec2 point,vec4 cell,vec4 dye,vec2 strain,vec4 wave,
                   float tick,inout float shadow,inout vec3 light){
	vec2 q=(point-cell.xy)/cell.z;
	if(dot(q,q)<4.84){
		q-=vec2(dot(q,strain),dot(q,vec2(strain.y,-strain.x)))*.78;
		vec2 axis=vec2(.588,.809);
		vec2 behind=q-axis*(.33+.09*layer_depth);
		float r=length(behind);
		shadow=max(shadow,.49*(1.-smoothstep(.42,1.47,r)));
		vec2 x=behind-wave.zw*.35;
		float a=atan(x.y,x.x+.00001);
		float ripple=.04*cos(3.*a+tick*.66)+.045*sin(6.*a-tick);
		float ridge=length(x)-.73-ripple;
		float skew=dot(x,vec2(-axis.y,axis.x));
		float energy=smoothstep(.54,1.05,dot(axis,q))*peak(skew,.62);
		float streak=.13+.73*peak(skew+.22+.1*sin(tick),.14)+.54*peak(skew-.29,.09);
		float width=.033+.18*abs(skew);
		vec3 band=vec3(peak(ridge-.019,width),peak(ridge,width),peak(ridge+.02,width));
		band+=.31*peak(ridge-.16+ripple*1.4,.047+abs(skew)*.09);
		light+=energy*mix(dye.rgb,ICE,.21)*(.124*peak(ridge,.235)+.49*streak*band)*(.75+1.05*dye.w);
		light+=dye.rgb*dye.w*.16*peak(length(q)-.9,.46);
	}
}

void fragment(){
	vec2 point=(UV-.5)*box_size;
	vec3 field=vec3(0.,0.,-1e7);
	int specimen=0;
	float shade=0.;
	vec3 pool=vec3(0.);
	float closest=-1.e8;
	vec4 color_mix=vec4(0.);
	vec4 part=vec4(0.);
	float optical_radius=0.;
	float highlight_mix=0.;
	for(int i=0;i<10;i++){
		if(i>=count)break;
		vec4 cell=cells[i];
		float tick=forces[i].w*.57+internal[i].z*3.1;
		vec3 lobe=surface_field(point,cell,motion[i].xy,forces[i],tick,slosh[i].xy);
		project_light(point,cell,dyes[i],motion[i].xy,slosh[i],tick,shade,pool);
		// Blend the heights and their analytic derivatives together. The
		// waist coalesces on pickup and narrows as the joint stretches.
		float k=max(forces[i].z,.01);
		float mix_ratio=clamp(.5+.5*(lobe.z-field.z)/k,0.,1.);
		field=mix(field,lobe,mix_ratio);
		field.z+=k*mix_ratio*(1.-mix_ratio);
		optical_radius=mix(optical_radius,cell.z,mix_ratio);
		color_mix=mix(color_mix,dyes[i],mix_ratio);
		highlight_mix=mix(highlight_mix,internal[i].y,mix_ratio);
		if(lobe.z>closest){
			closest=lobe.z;
			part=cell;
			specimen=i;
		}
	}
	// The analytic silhouette gradient remains local even if an adjacent
	// pixel rejected a distant lobe during the broad phase.
	float aa=max(1.,1.17*dot(abs(field.xy),fwidth(point)));

	// Evaluate the ray only inside. Every invocation reaches the screen
	// derivatives below, including neighbours outside the silhouette.
	float rad=max(1.,optical_radius);
	float pixel=length(SCREEN_PIXEL_SIZE*viewport_span)*.72/rad;
	vec2 shift=vec2(0.);
	float trapped=0.;
	float reflectivity=0.;
	vec3 n=vec3(0.,0.,1.);
	vec3 transmission=vec3(1.);
	vec3 radiance=vec3(0.);
	vec3 tint=color_mix.rgb;
	float t=TIME*.3;
	if(field.z > -aa){
		float depth=sqrt(max(.001,field.z));
		vec3 pos=vec3(point,depth);
		vec3 front=vec3(field.xy,depth);
		n=normalize(front);
		float eta=.906;
		vec3 ray=refract(vec3(0.,0.,-1.),n,eta);
		float path=chord(pos,ray,front,rad);
		vec3 back=pos+path*ray;
		vec3 rear=normalize(vec3(field_at(back.xy).xy,back.z));
		vec2 bend=project_ray(pos,ray,back,rear,eta,rad*(1.84+.19*layer_depth),trapped);
		float travel=path/rad;
		float center=smoothstep(-.08,.32,closest/(part.z*part.z));
		vec3 p=vec3(point-part.xy,depth)/part.z;
		Medium medium=contents(p,ray,path/part.z,specimen,pixel,tint,color_mix.a);
		bend+=medium.bend*part.z*center;
		shift=bend/viewport_span;
		float entry=reflectance(n.z,eta);
		float exit_light=reflectance(max(.0,dot(ray,rear)),1./eta);
		reflectivity=1.-(1.-entry)*(1.-exit_light);
		// Beer attenuation over the actual chord, then the light from
		// internal structures. No flat alpha layer over the plate.
		vec3 attenuation=exp(-(vec3(.023)+.108*(1.-tint))*travel);
		transmission=attenuation*mix(vec3(1.),medium.transmission,center);
		radiance=medium.radiance*center+tint*(.019+.052*color_mix.a+.05*highlight_mix)*travel;
		radiance+=signals(pos,n);
	}
	vec2 uv=SCREEN_UV+shift;
	vec2 dx=dFdx(uv),dy=dFdy(uv);
	if(field.z < -aa && shade<.003 && dot(pool,pool)<.000004)discard;
	vec3 result=textureLod(background,SCREEN_UV,.0).rgb*(1.-shade)+pool;
	if(field.z > -aa){
		vec3 water=transmit_glass(uv,shift,SCREEN_PIXEL_SIZE,dx,dy);
		vec3 grain=textureLod(tissue,.19*n.xy+vec2(.018*t,-.01*t)+.058*n.z,.48).rgb;
		// As the normal turns away, reflect the nearby reef and any
		// previously drawn swimmers in the outer curve of the film.
		vec3 r=reflect(vec3(0.,0.,-1.),n);
		vec2 reach=rad*r.xy*min(2.52,(2.+n.z)/max(.01,-r.z));
		vec2 mirror_uv=safe_uv(SCREEN_UV+reach/viewport_span);
		vec3 mirror=textureLod(background,mirror_uv,0.).rgb*smoothstep(.19,.65,-r.z);
		vec3 glass=skin(n,water*transmission+radiance,mirror,tint,trapped,reflectivity,pixel,highlight_mix,t,grain);
		result=mix(result,glass,smoothstep(-aa,aa,field.z)*(1.-.31*defocus));
	}
	COLOR=vec4(result,1.);
}
