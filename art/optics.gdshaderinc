// Wet tissue and cuticle share an illumination environment in view space.
// All materials use the same off-axis key, cool horizon and narrow warm bounce.
uniform sampler2D tissue : filter_linear_mipmap, repeat_enable;
uniform sampler2D background : hint_screen_texture, filter_linear, repeat_disable;
uniform vec3 pigment : source_color;
uniform float seed;
uniform float defocus;
uniform float radius;
uniform vec2 viewport_span;
uniform float angle;
const vec3 KEY = vec3(-0.48,0.70,0.53);
const vec3 ICE = vec3(0.71,0.95,1.);
const vec3 AMBER = vec3(1.,0.49,0.105);

mat2 rotation(float a){
	float s=sin(a),c=cos(a);
	return mat2(vec2(c,s),vec2(-s,c));
}
float sq(float x){return x*x;}
float peak(float x,float width){return exp2(-sq(x/width));}
vec3 iridescence(float t){
	return .58+.42*cos(vec3(.1,2.2,4.15)+t);
}
vec3 lightbox(vec3 n, float roughness){
	vec3 r=reflect(vec3(0.,0.,-1.),n);
	float fres=.048+.952*pow(1.-clamp(n.z,0.,1.),3.7);
	// The reflected ceiling is broad but interrupted by a darker water column.
	float band = r.y+.19*r.x;
	vec3 sky = vec3(.24,.61,.71)*smoothstep(.12,.9,band);
	sky*=.45+.55*smoothstep(-.08,.25,-r.x);
	float spec = max(0.,dot(r,KEY));
	float strake=peak(r.x+.51-.34*(r.y-.72), .085+roughness*.13)*smoothstep(.24,.57,r.y);
	vec3 key = vec3(.91,.99,1.)*(pow(spec,12.)*1.4+pow(spec,135.-roughness*94.)*5.+strake*1.5);
	vec3 kick = vec3(.43,.73,1.)*peak(r.x-.65,.19)*smoothstep(.34,.76,-r.y);
	vec3 slit = vec3(.72,.91,1.)*peak(r.y+.54+.36*r.x,.046+roughness*.1)*smoothstep(.32,.52,r.x);
	vec3 gleam = sky*.69+key*.48+kick*.61+slit*.74;
	return gleam*(.47+fres*1.6)*(1.-roughness*.55);
}
vec3 transmit(vec2 uv,vec2 delta){
	vec2 ofs=delta*radius/viewport_span;
	return vec3(texture(background,uv+ofs*1.042).r,texture(background,uv+ofs).g,texture(background,uv+ofs*.953).b);
}
vec3 shoulder(vec3 radiance){
	// Keep hue in bright tissue while retaining pinpoint white speculars.
	vec3 a=max(radiance,vec3(0.));
	return min(a,vec3(.64))+.39*(1.-exp(-max(a-.64,vec3(0.))*2.7));
}
