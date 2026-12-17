shader_type canvas_item;
render_mode unshaded;
uniform sampler2D frame : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec2 span;
uniform vec2 eye;
uniform float depth;
uniform vec4 subjects[10];
uniform int count;
uniform float zoom;
uniform float focus_kick;
uniform float vision_radius = 0.0;

float noise(vec2 p) {
	return fract(52.982*fract(dot(p,vec2(.06711056,.00583715))));
}

void fragment(){
	vec2 pt=SCREEN_UV*span;
	vec2 uv=SCREEN_UV-.5;
	float edge=length(uv*vec2(1.28,1.12));
	float coc=2.37*smoothstep(.42,.88,edge)+focus_kick*.53;
	for(int i=0;i<10;i++){
		if(i>=count)break;
		vec4 s=subjects[i];
		float dist=length(pt-s.xy);
		coc=mix(coc,min(1.63,abs(depth-s.w)*.94),1.-smoothstep(.76*s.z,1.26*s.z,dist));
	}
	coc*=smoothstep(53.,103.,length(pt-eye)/zoom);
	vec2 split=uv*SCREEN_PIXEL_SIZE*(.7+edge*edge*2.1);
	vec3 scene=textureLod(frame,SCREEN_UV,coc).rgb;
	scene.r=textureLod(frame,SCREEN_UV+split,coc).r;
	scene.b=textureLod(frame,SCREEN_UV-split,coc).b;
	// Soft highlight diffusion at three distinct scattering distances.
	vec3 g1=textureLod(frame,SCREEN_UV,2.6).rgb;
	vec3 g2=textureLod(frame,SCREEN_UV,4.35).rgb;
	vec3 g3=textureLod(frame,SCREEN_UV,6.13).rgb;
	vec3 bloom=max(vec3(0.),g1-.57)*.245+max(vec3(0.),g2-.41)*.25+max(vec3(0.),g3-.29)*.28;
	vec3 col=scene+bloom*(1.-scene);
	col*=1.-smoothstep(.24,.92,edge)*.62;
	if(vision_radius>1.){
		float world_dist=length(pt-eye)/max(zoom,.001);
		float shroud=smoothstep(vision_radius*.58,vision_radius*1.12,world_dist);
		col=mix(col,col*.06+bloom*.22,shroud);
	}
	col=col*vec3(.99,1.02,1.05);
	col+=.012*(noise(FRAGCOORD.xy+floor(TIME*12.))-.5);
	COLOR=vec4(col,1.);
}
