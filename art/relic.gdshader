shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
#include "res://art/optics.gdshaderinc"

uniform vec4 capsules[4];
uniform int capsule_count;
uniform float capsule_radius;
uniform vec2 box_size;
uniform vec2 push_local;
uniform float push_energy;
uniform float solved;
uniform vec2 source;
uniform float radiance;

float sdCapsule(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

void fragment() {
	// QuadMesh UV.y is 0 at top and 1 at bottom, matching logical world Y-down.
	vec2 world_rel = (UV - 0.5) * box_size;
	vec2 local = rotation(-angle) * world_rel;

	float t = TIME * 0.38 + seed * 0.7;
	vec2 st = local * 0.0048 + seed * 0.17;
	vec3 low = texture(tissue, st * 0.38 + vec2(sin(t * 0.35), cos(t * 0.31)) * 0.003).rgb;
	vec3 mid = texture(tissue, st * 1.15 + 0.032 * low.rg + vec2(0.004 * sin(t), 0.004 * cos(t))).rgb;
	vec3 fine = texture(tissue, st * 2.95 + mid.r * 0.038 + vec2(0.004 * t, -0.003 * t)).rgb;
	vec3 micro = texture(tissue, st * 6.4 + fine.rg * 0.04).rgb;

	// Subtle domain warp bends the straight capsule spine into a grown organic coral/chitin relic.
	vec2 warp = vec2(
		(low.r - 0.5) * 14.0 + (mid.g - 0.5) * 6.5 + 3.8 * sin(local.y * 0.031 + seed),
		(low.g - 0.5) * 14.0 + (mid.r - 0.5) * 6.5 + 3.8 * cos(local.x * 0.034 - seed)
	);
	vec2 warped = local + warp;

	float sdf = 10000.0;
	for (int i = 0; i < 4; i++) {
		if (i >= capsule_count) break;
		vec4 c = capsules[i];
		// Slightly knobby radius modulation along the relic so ends & nodes feel grown, not milled.
		float knob = 4.2 * sin(length(local - c.xy) * 0.055 + seed * 1.7) * (low.r - 0.35);
		float d = sdCapsule(warped, c.xy, c.zw, capsule_radius + knob);
		sdf = smin(sdf, d, 20.0);
	}

	// Multi-scale irregular coral rim relief.
	float rim_warp = 7.2 * (low.r - 0.48) + 4.1 * (mid.r - 0.5) + 1.9 * (fine.g - 0.45);
	float d_surf = sdf - rim_warp;
	float aa = max(1.3, viewport_span.x / max(VIEWPORT_SIZE.x, 1.0) * 1.45);
	float inside = 1.0 - smoothstep(-aa, aa, d_surf);

	float r_eff = max(capsule_radius, 14.0);
	float depth_in = clamp(-d_surf / (r_eff * 1.18), 0.0, 1.0);
	float dome = pow(depth_in, 0.56);

	// Layered organic heightfield: macro lobes + chitinous ribs + fine porous pits.
	float ribs = 0.048 * sin(d_surf * 0.24 + low.r * 5.2) * smoothstep(0.08, 0.65, depth_in);
	float pores = -0.045 * pow(fine.b, 2.2) - 0.022 * micro.b;
	float h = dome * (0.56 + 0.32 * low.r + 0.14 * mid.r + 0.045 * fine.r) + ribs + pores;
	h += 0.055 * mid.g + 0.028 * fine.g + 0.014 * micro.r;

	vec2 grad = vec2(-dFdx(h), -dFdy(h)) * r_eff * VIEWPORT_SIZE.x / max(viewport_span.x, 1.0);
	vec3 n = normalize(vec3(grad, 1.0));
	float fres = pow(1.0 - clamp(n.z, 0.0, 1.0), 1.85);

	vec2 refr = vec2(n.x, -n.y) * (-0.30 + 0.22 * fres);
	vec3 transmission = transmit(SCREEN_UV, refr);

	// Richer deep-sea amber/ochre/teal-iridescent palette matching the reef & cells.
	vec3 deep_amber = mix(pigment, vec3(0.56, 0.28, 0.19), 0.32 * (1.0 - dome));
	vec3 base_pigment = mix(deep_amber, vec3(1.0, 0.86, 0.42), solved * 0.62);
	vec3 film = iridescence(4.4 * low.r + mid.r * 2.5 + 6.2 * n.z + 2.8 * depth_in + 0.16 * t);
	vec3 caustic = mix(base_pigment, film, 0.42);

	float facing = max(0.0, dot(KEY, n));
	float backlight = max(0.0, dot(n, vec3(0.48, -0.83, 0.26)));
	float veins = 0.26 * mid.g + 0.16 * fine.g + 0.09 * micro.g;
	float sparkle = 0.34 * mid.b * low.r + 0.28 * pow(fine.b, 2.8) + 0.18 * pow(micro.b, 3.0);

	// Bioluminescent cellular vessels pulsing inside the translucent core.
	float vessels = smoothstep(0.28, 0.88, depth_in) * (0.24 + 0.38 * pow(mid.g, 1.6)) * (0.75 + 0.25 * sin(t * 1.9 + low.r * 7.0));
	float rim_ridge = peak(depth_in - 0.18, 0.16) * (0.22 + 0.35 * fine.g);
	float push_d = length(world_rel - push_local);
	float push_spot = push_energy * exp2(-(push_d * push_d) / (115.0 * 115.0));

	vec2 src = source - world_rel / r_eff;
	float ds = length(src);
	vec3 toward = normalize(vec3(src.x, -src.y, 0.42));
	float lamp = radiance / (1.0 + ds * ds * 1.6);
	float angular = max(0.0, dot(n, toward));

	vec3 col = mix(transmission, base_pigment * 0.14, 0.72);
	col += base_pigment * (0.12 + 0.38 * dome + veins * 0.46);
	col += (0.10 + facing * 0.86) * (0.22 + 0.46 * dome) * caustic * (0.34 + veins * 0.40 + 0.54 * fres);
	col += mix(AMBER, vec3(1.0, 0.92, 0.58), 0.50) * (vessels + rim_ridge * 0.32) * (0.82 + 0.55 * solved);
	col += vec3(1.0, 0.88, 0.48) * push_spot * (0.55 + 0.65 * fres + veins);
	col += caustic * (0.42 + 0.58 * facing) * sparkle;
	col += mix(caustic, ICE, 0.48) * (veins * 0.22 + fres * 0.54 + rim_ridge * 0.25) * (0.35 + 0.65 * backlight);
	col *= 0.68 + 0.46 * facing;
	col += lightbox(n, 0.34) * 0.36;
	col += lamp * vec3(1.0, 0.52, 0.16) * (0.18 + angular * 0.52 + fres * 0.48);
	col += vec3(1.0, 0.94, 0.72) * solved * (0.16 + 0.22 * fres);

	ALBEDO = shoulder(col);
	ALPHA = inside * (1.0 - 0.35 * defocus);
}
