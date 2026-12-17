shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D tissue : filter_linear_mipmap, repeat_enable;
uniform float hold_ratio;
uniform float solved;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float t = TIME * 0.45;
	float a = atan(p.y, p.x);

	// Organic caustic swirl using the same tissue texture as ocean.gdshader.
	vec2 swirl = vec2(cos(a + t * 0.35), sin(a + t * 0.35)) * r * 0.42;
	vec3 n1 = texture(tissue, swirl + vec2(t * 0.05, -t * 0.04)).rgb;
	vec3 n2 = texture(tissue, p * 0.55 + n1.rg * 0.12 - vec2(0.0, t * 0.07)).rgb;

	float wobble = 0.032 * (n1.r - 0.5) + 0.018 * sin(a * 5.0 - t * 2.2);
	float outer_ring = exp(-pow((r - (0.76 + wobble)) / 0.055, 2.0));
	float inner_ring = exp(-pow((r - (0.50 - wobble * 0.8 + 0.02 * sin(t * 2.0))) / 0.048, 2.0));
	float mist = exp(-r * r * 2.6) * (0.35 + 0.65 * n2.r);

	// Radial docking progress arc when piece rests inside the sanctuary.
	float norm_a = fract((a + 1.5707963) / 6.2831853);
	float arc_mask = smoothstep(norm_a - 0.015, norm_a + 0.015, hold_ratio) * step(0.01, hold_ratio);
	float progress_ring = exp(-pow((r - 0.63) / 0.032, 2.0)) * arc_mask;

	vec3 teal = vec3(0.16, 0.88, 0.84);
	vec3 gold = vec3(1.0, 0.82, 0.36);
	vec3 dye = mix(teal, gold, clamp(hold_ratio * 0.85 + solved, 0.0, 1.0));

	float pulse = 0.78 + 0.22 * sin(t * (5.5 * solved + 2.4));
	vec3 col = dye * (outer_ring * (0.48 + 0.45 * n2.g) + inner_ring * 0.32 + mist * (0.20 + 0.35 * hold_ratio + 0.38 * solved));
	col += gold * progress_ring * 0.95;
	col += mix(teal, vec3(0.85, 0.98, 1.0), 0.5) * pow(n1.b, 3.0) * (1.0 - r) * 0.45;
	col *= pulse * (1.0 - smoothstep(0.84, 1.0, r));

	ALBEDO = col;
	ALPHA = clamp(max(col.r, max(col.g, col.b)), 0.0, 1.0);
}
