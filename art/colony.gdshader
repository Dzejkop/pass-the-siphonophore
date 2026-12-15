shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
#include "res://art/optics.gdshaderinc"

uniform vec2 source;
uniform float radiance;

// Porous rock relief under the same soft key and moving light as the cells.
void fragment(){
	float t=TIME*.36+seed*.78;
	vec2 p=(UV-.5)*2.56;
	float fade=1.-smoothstep(1.18,1.27,max(abs(p.x),abs(p.y)));
	float a=atan(p.y,p.x+.00001);
	vec2 st=rotation(angle)*p*vec2(.32,.3)+seed*.165;
	vec3 low=texture(tissue,st*.36+vec2(sin(t*.6),cos(t*.5))*.001).rgb;
	vec3 tex=texture(tissue,st+.022*low.x+.006*cos(st*20.+t)).rgb;
	vec3 fine=texture(tissue,st*2.28+tex.r*.032+vec2(.006*t,0.)).rgb;
	float aa=.76/radius+.013*defocus;
	float d=length(p)/(.89+.4*(low.x-.39)+.145*(tex.r-.5)+.058*sin(4.*a+seed));
	float wet=pow(max(1.-d*d,0.),.69);
	float inside=1.-smoothstep(.98-aa,1.+aa,d);
	float h=wet*(.53+.37*low.r+.123*tex.r+.026*fine.r-.012*tex.z);
	h+=.043*tex.r+.015*fine.r;
	float veins=.15*tex.g+.06*fine.g;
	float sparkle=.33*tex.z*low.r+.22*pow(fine.z,3.);
	float scatter=.19+.45*wet;
	vec2 grad=vec2(-dFdx(h),-dFdy(h))*radius*VIEWPORT_SIZE.x/viewport_span.x;
	vec3 n=normalize(vec3(grad,1.));
	float fres=pow(1.-n.z,1.85);
	vec2 src=source-p;
	float ds=length(src);
	vec3 toward=normalize(vec3(src.x,-src.y,.36));
	float lamp=radiance/(1.+ds*ds*4.);
	float facing=max(0.,dot(KEY,n));
	float angular=max(0.,dot(n,toward));
	float backlight=max(0.,dot(n,vec3(.48,-.83,.26)));
	vec3 film=iridescence(4.6*low.x+tex.r*2.2+6.8*n.z+3.*d+.16*t);
	vec3 caustic=mix(pigment,film,.54);
	vec2 refr=vec2(n.x,-n.y)*(-.22+.17*fres);
	vec3 transmission=transmit(SCREEN_UV,refr);
	vec3 liquid=mix(transmission,vec3(.008,.038,.068),.86);
	vec3 col=liquid+pigment*(.05+scatter*.18+veins*.16);
	col+=(.08+facing*.83)*scatter*caustic*(.26+veins*.33+.43*fres);
	col+=caustic*(.42+.58*facing)*sparkle;
	col+=mix(caustic,ICE,.4)*(veins*.18+fres*.19)*(.33+.67*backlight);
	col*=.56+.52*facing;
	col+=caustic*peak(d-.75,.22)*(.14+.22*tex.g)*facing;
	col+=pigment*pow(tex.b,3.)*tex.r*.33;
	col+=lamp*vec3(1.,.44,.12)*(.17+angular*.48+fres*.52+sparkle*.74);
	col+=lightbox(n,.67)*.22;
	col+=vec3(.91,.95,1.)*pow(angular,14.)*lamp*.36;
	ALBEDO=shoulder(col);
	ALPHA=inside*fade*(1.-.42*defocus);
}
